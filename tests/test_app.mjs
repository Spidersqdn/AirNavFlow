import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { webcrypto, createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import os from 'node:os';

const ROOT = path.resolve(import.meta.dirname, '..');
const HTML = fs.readFileSync(path.join(ROOT, 'index.html'), 'utf8');
const SW = fs.readFileSync(path.join(ROOT, 'sw.js'), 'utf8');

function extractScriptBlocks(html) {
  const blocks = [];
  const rx = /<script(?:\s([^>]*))?>([\s\S]*?)<\/script>/gi;
  let m;
  while ((m = rx.exec(html))) {
    if (m[1] && /\bsrc\s*=/.test(m[1])) continue;
    if (m[2].trim()) blocks.push(m[2]);
  }
  return blocks;
}

const SCRIPTS = extractScriptBlocks(HTML);
const APP_JS = SCRIPTS[SCRIPTS.length - 1];

/** Extract a named top-level function from APP_JS using brace matching (comment/string aware). */
function extractFunction(src, name) {
  const rx = new RegExp(`(^|\\n)function\\s+${name}\\s*\\(`);
  const m = rx.exec(src);
  if (!m) throw new Error(`Function not found in index.html: ${name}`);
  const start = m.index + m[1].length;
  let i = src.indexOf('{', start);
  if (i < 0) throw new Error(`Body not found for: ${name}`);
  let depth = 0;
  let str = null;
  let inLine = false;
  let inBlock = false;
  let inRegex = false;
  let inCharClass = false;
  let prevTok = '{';
  for (; i < src.length; i++) {
    const ch = src[i];
    const next = src[i + 1];
    if (inLine) {
      if (ch === '\n') inLine = false;
      continue;
    }
    if (inBlock) {
      if (ch === '*' && next === '/') { inBlock = false; i++; }
      continue;
    }
    if (str) {
      if (ch === '\\') { i++; continue; }
      if (ch === str) { str = null; prevTok = 'v'; }
      continue;
    }
    if (inRegex) {
      if (ch === '\\') { i++; continue; }
      if (ch === '[') { inCharClass = true; continue; }
      if (ch === ']') { inCharClass = false; continue; }
      if (ch === '/' && !inCharClass) { inRegex = false; prevTok = 'v'; }
      continue;
    }
    if (ch === '/' && next === '/') { inLine = true; i++; continue; }
    if (ch === '/' && next === '*') { inBlock = true; i++; continue; }
    if (ch === '/' && '([{:;,=!?&|~+-*%^<>'.includes(prevTok)) { inRegex = true; continue; }
    if (ch === "'" || ch === '"' || ch === '`') { str = ch; continue; }
    if (ch === '{') { depth++; prevTok = '{'; continue; }
    if (ch === '}') {
      depth--;
      prevTok = '}';
      if (depth === 0) return src.slice(start, i + 1);
      continue;
    }
    if (!/\s/.test(ch)) {
      // Treat 'return' / 'case' / 'typeof' before '/' as regex-allowing prefix
      if (/[a-zA-Z0-9_$]/.test(ch)) {
        const tail = src.slice(Math.max(0, i - 6), i + 1);
        prevTok = /\b(return|case|throw|in|of)$/.test(tail) ? '=' : 'v';
      } else {
        prevTok = ch;
      }
    }
  }
  throw new Error(`Unclosed brace for: ${name}`);
}

/** Extract a single-line var declaration from APP_JS. */
function extractVarLine(src, name) {
  const rx = new RegExp(`(?:^|\\n)(var\\s+${name}\\b[^\\n]*)`);
  const m = rx.exec(src);
  if (!m) throw new Error(`Var not found in index.html: ${name}`);
  return m[1];
}

function buildSandbox() {
  const ctx = {
    console,
    Math,
    Date,
    Number,
    String,
    Array,
    Object,
    RegExp,
    Error,
    Uint8Array,
    DataView,
    TextEncoder,
    TextDecoder,
    Promise,
    atob: (s) => Buffer.from(s, 'base64').toString('binary'),
    btoa: (s) => Buffer.from(s, 'binary').toString('base64'),
    crypto: webcrypto,
    isFinite,
    isNaN,
    parseFloat,
    parseInt,
    pts: [],
    RWY_INFO: { VTBD: [[{ lat: 13.90, lng: 100.60 }, { lat: 13.92, lng: 100.61 }]] },
    chartMeta: { sel: '', items: {} },
    APX: { VTCC: ['VTCC', 'CNX', 'เชียงใหม่', 'เชียงใหม่', 18.7714, 98.9628, 1036] },
  };
  vm.createContext(ctx);

  const fns = [
    'esc', 'dms', 'dm',
    'parseCoordInput', 'parseCoordPair', 'formatDDM', 'formatDigitsInput', 'formatDDMInput',
    'parseMetar', 'rwyWindComponents', 'densityAltitudeFt', 'windTriangle',
    'formatRawMetar', 'formatRawTaf', 'isValidMetar', 'isValidTaf', 'parseNoaaJson', 'pickBestWx',
    'normalizeBearing', 'smoothBearing', 'rotateMapDelta',
    'destinationPoint', 'sectorPoints',
    'notamCorridor', 'notamCoordToLL', 'notamField', 'notamEndMs', 'notamExpired',
    'parseOneNotam', 'splitNotams',
    'dist', 'course', 'pDistToSegment',
    'xmlEsc', 'buildRouteGpx', 'garminDedupOff', 'garminRouteText', 'buildRouteGarmin',
    'csvCell', 'buildRouteCsv', 'garminSetFile',
    'thinTrack', 'resolveImport', 'parseCsvRoute',
    'chartB64', 'chartOpen', 'chartSha',
    'chartIcao', 'chartDbPreset', 'chartNtsSet', 'chartPageKey', 'cbHasMap', 'cbMapPage',
    'parseDataTxt', 'latLngToMgrs', 'ddmShort', 'mgrsToLatLng',
  ];

  const bundle = [
    extractVarLine(APP_JS, 'R_NM'),
    extractVarLine(APP_JS, 'NOTAM_COORD_RX'),
    ...fns.map((n) => extractFunction(APP_JS, n)),
  ].join('\n\n');

  vm.runInContext(bundle, ctx);
  return ctx;
}

const app = buildSandbox();

/* ---------- 1. Syntax & Repo Integrity ---------- */

test('JS syntax check: inline scripts in index.html, vendored lib/*.js, and sw.js', () => {
  assert.ok(SCRIPTS.length >= 2, 'expected inline startup + app scripts');
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'anf-test-'));
  try {
    SCRIPTS.forEach((code, idx) => {
      const f = path.join(tmpDir, `script_${idx}.js`);
      fs.writeFileSync(f, code, 'utf8');
      execFileSync(process.execPath, ['--check', f], { stdio: 'pipe' });
    });
    for (const f of fs.readdirSync(path.join(ROOT, 'lib'))) {
      if (f.endsWith('.js')) execFileSync(process.execPath, ['--check', path.join(ROOT, 'lib', f)], { stdio: 'pipe' });
    }
    execFileSync(process.execPath, ['--check', path.join(ROOT, 'sw.js')], { stdio: 'pipe' });
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test('PWA manifest, service worker assets, and CONTEXT.md length', () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(ROOT, 'manifest.webmanifest'), 'utf8'));
  assert.ok(manifest.name && manifest.start_url);
  for (const icon of manifest.icons || []) {
    assert.ok(fs.existsSync(path.join(ROOT, icon.src)), `missing manifest icon: ${icon.src}`);
  }
  assert.match(SW, /var\s+APP_CACHE\s*=\s*'fp-app-v\d+'/);
  for (const lib of [
    'lib/leaflet.css', 'lib/leaflet.min.js', 'lib/jszip.min.js',
    'lib/pmtiles.js', 'lib/protomaps-leaflet.min.js',
    'lib/pdf.min.js', 'lib/pdf.worker.min.js',
  ]) {
    assert.ok(fs.existsSync(path.join(ROOT, lib)), `missing vendored lib: ${lib}`);
  }
  // Every local <script src> and <link rel="stylesheet" href> in index.html must exist
  for (const m of HTML.matchAll(/<(?:script[^>]+src|link[^>]+rel="stylesheet"[^>]+href)="([^"]+)"/gi)) {
    const ref = m[1];
    if (/^https?:\/\//i.test(ref)) continue;
    assert.ok(fs.existsSync(path.join(ROOT, ref)), `missing local asset referenced in index.html: ${ref}`);
  }
  // iOS Safari ignores data: URIs for apple-touch-icon; verify real local icon files exist
  const touchIcon = HTML.match(/<link[^>]+rel="apple-touch-icon"[^>]+href="([^"]+)"/i);
  assert.ok(touchIcon && !/^data:/i.test(touchIcon[1]), 'apple-touch-icon must reference a real icon file, not a data URI');
  assert.ok(fs.existsSync(path.join(ROOT, touchIcon[1])), `missing apple-touch-icon: ${touchIcon[1]}`);
  const ctxLines = fs.readFileSync(path.join(ROOT, 'CONTEXT.md'), 'utf8').trimEnd().split('\n').length;
  assert.ok(ctxLines <= 200, `CONTEXT.md exceeds 200 lines (${ctxLines})`);
});

/* ---------- 2. Security / Privacy Guard ---------- */

test('Security: no plaintext POC files or phone numbers in index.html / data/', () => {
  for (const plain of ['มทบ.txt', 'CSAR.txt', 'ผบ.ฝูง.txt']) {
    assert.equal(fs.existsSync(path.join(ROOT, 'data', plain)), false, `plaintext POC file present: data/${plain}`);
  }
  const phoneRx = /0[689]\d-\d{3}-\d{4}/g;
  assert.equal(HTML.match(phoneRx), null, 'found plaintext phone number in index.html');
  for (const f of fs.readdirSync(path.join(ROOT, 'data'))) {
    if (!f.endsWith('.txt')) continue;
    const txt = fs.readFileSync(path.join(ROOT, 'data', f), 'utf8');
    assert.equal(txt.match(phoneRx), null, `found plaintext phone number in data/${f}`);
  }
});

/* ---------- 3. Coordinates & MGRS ---------- */

test('parseCoordInput handles digits-only, DDM, DMS, decimal, and rejects invalid', () => {
  // Digits only: LAT 6 = DDMMmm (N), LONG 7 = DDDMMmm (E)
  assert.ok(Math.abs(app.parseCoordInput('135475', true) - (13 + 54.75 / 60)) < 1e-6);
  assert.ok(Math.abs(app.parseCoordInput('1003645', false) - (100 + 36.45 / 60)) < 1e-6);

  // DDM with prefix/suffix
  assert.ok(Math.abs(app.parseCoordInput("13°54.750'N", true) - (13 + 54.75 / 60)) < 1e-6);
  assert.ok(Math.abs(app.parseCoordInput('N13 54.750', true) - (13 + 54.75 / 60)) < 1e-6);
  assert.ok(Math.abs(app.parseCoordInput('E100 36.450', false) - (100 + 36.45 / 60)) < 1e-6);
  assert.ok(Math.abs(app.parseCoordInput('13 54.750 S', true) + (13 + 54.75 / 60)) < 1e-6);

  // Compact DDM & DMS
  assert.ok(Math.abs(app.parseCoordInput('1354.75N', true) - (13 + 54.75 / 60)) < 1e-6);
  assert.ok(Math.abs(app.parseCoordInput('135445N', true) - (13 + 54 / 60 + 45 / 3600)) < 1e-6);
  assert.ok(Math.abs(app.parseCoordInput('1003627E', false) - (100 + 36 / 60 + 27 / 3600)) < 1e-6);

  // Decimal degrees
  assert.ok(Math.abs(app.parseCoordInput('13.9125', true) - 13.9125) < 1e-9);
  assert.ok(Math.abs(app.parseCoordInput('-100.5', false) + 100.5) < 1e-9);

  // Invalid inputs
  assert.ok(Number.isNaN(app.parseCoordInput('', true)));
  assert.ok(Number.isNaN(app.parseCoordInput('13 60.0 N', true)));
  assert.ok(Number.isNaN(app.parseCoordInput('91 00.0 N', true)));
  assert.ok(Number.isNaN(app.parseCoordInput('181 00.0 E', false)));
  assert.ok(Number.isNaN(app.parseCoordInput('13 54.0 E', true))); // wrong hemisphere for lat
  assert.ok(Number.isNaN(app.parseCoordInput('not-a-coord', true)));
});

test('parseCoordPair handles Google Maps (lat, lng), plain decimal pairs, and N/E pairs', () => {
  const gm = app.parseCoordPair('(17.8990635, 102.1586898)');
  assert.ok(gm);
  assert.equal(gm.latStr, '17.8990635');
  assert.equal(gm.lngStr, '102.1586898');
  assert.ok(Math.abs(gm.lat - 17.8990635) < 1e-9);
  assert.ok(Math.abs(gm.lng - 102.1586898) < 1e-9);

  const gmPlain = app.parseCoordPair('17.8990635, 102.1586898');
  assert.ok(gmPlain);
  assert.ok(Math.abs(gmPlain.lat - 17.8990635) < 1e-9);
  assert.ok(Math.abs(gmPlain.lng - 102.1586898) < 1e-9);

  const gmNeg = app.parseCoordPair('(-33.8688, -151.2093)');
  assert.ok(gmNeg);
  assert.ok(Math.abs(gmNeg.lat + 33.8688) < 1e-9);
  assert.ok(Math.abs(gmNeg.lng + 151.2093) < 1e-9);

  const ne = app.parseCoordPair('N13 54.750 E099 45.000');
  assert.ok(ne);
  assert.ok(Math.abs(ne.lat - (13 + 54.75 / 60)) < 1e-6);
  assert.ok(Math.abs(ne.lng - (99 + 45 / 60)) < 1e-6);

  assert.equal(app.parseCoordPair('(95.0, 102.15)'), null);
  assert.equal(app.parseCoordPair('(17.89, 185.0)'), null);
  assert.equal(app.parseCoordPair('17.8990635'), null);
  assert.equal(app.parseCoordPair('วัดป่านาคำน้อย'), null);
});

test('formatDDM / formatDigitsInput / ddmShort formatting', () => {
  assert.equal(app.formatDDM(13 + 54.75 / 60, true), "13°54.750'N");
  assert.equal(app.formatDDM(100 + 36.45 / 60, false), "100°36.450'E");
  assert.equal(app.formatDigitsInput(13 + 54.75 / 60, true), '135475');
  assert.equal(app.formatDigitsInput(100 + 36.45 / 60, false), '1003645');
  assert.equal(app.ddmShort(13 + 54.75 / 60, true), "N13°54.75'");
  assert.equal(app.ddmShort(100 + 36.45 / 60, false), "E100°36.45'");
});

test('MGRS round-trip accuracy across Thailand (< 5 m)', () => {
  const samples = [
    ['VTBD', 13.9125, 100.60675],
    ['VTCC', 18.76685, 98.96264],
    ['VTSP', 8.1132, 98.31687],
    ['VTUU', 15.25128, 104.87023],
  ];
  for (const [name, lat, lng] of samples) {
    const mgrs = app.latLngToMgrs(lat, lng);
    assert.match(mgrs, /^(47|48)[NPQ]\s[A-Z]{2}\s\d{5}\s\d{5}$/, `${name} bad MGRS: ${mgrs}`);
    const ll = app.mgrsToLatLng(mgrs);
    assert.ok(ll, `${name} mgrsToLatLng returned null for ${mgrs}`);
    assert.ok(Math.abs(ll[0] - lat) < 5e-5, `${name} lat drift: ${ll[0]} vs ${lat}`);
    assert.ok(Math.abs(ll[1] - lng) < 5e-5, `${name} lng drift: ${ll[1]} vs ${lng}`);
  }
  assert.equal(app.mgrsToLatLng('INVALID'), null);
  assert.equal(app.latLngToMgrs(89, 100), '');
});

/* ---------- 4. Navigation Math ---------- */

test('dist, course, destinationPoint, and pDistToSegment', () => {
  const a = { lat: 13.0, lng: 100.0 };
  const bNorth = { lat: 14.0, lng: 100.0 };
  assert.ok(Math.abs(app.dist(a, bNorth) - 60.0) < 0.15);
  assert.ok(Math.abs(app.course(a, bNorth) - 0) < 0.01);
  assert.ok(Math.abs(app.course(bNorth, a) - 180) < 0.01);

  const [lat2, lng2] = app.destinationPoint(13.9125, 100.60675, 45, 100);
  assert.ok(Math.abs(app.dist({ lat: 13.9125, lng: 100.60675 }, { lat: lat2, lng: lng2 }) - 100) < 0.01);
  assert.ok(Math.abs(app.course({ lat: 13.9125, lng: 100.60675 }, { lat: lat2, lng: lng2 }) - 45) < 0.05);

  // Cross-track distance on segment
  const mid = { lat: 13.5, lng: 100.0 };
  assert.ok(app.pDistToSegment(mid, a, bNorth) < 1e-6);
  const [offLat, offLng] = app.destinationPoint(13.5, 100.0, 90, 5);
  assert.ok(Math.abs(app.pDistToSegment({ lat: offLat, lng: offLng }, a, bNorth) - 5) < 0.05);
  // Point south of A -> distance to A
  assert.ok(Math.abs(app.pDistToSegment({ lat: 12.5, lng: 100.0 }, a, bNorth) - 30) < 0.1);
});

/* ---------- 5. NOTAM Parser ---------- */

test('splitNotams & parseOneNotam: circle, polygon, corridor, FIR-wide, expiry', () => {
  const sample = [
    '(A1234/26 NOTAMN',
    'Q) VTBB/QWMLW/IV/BO/W/000/100/1400N10030E005',
    'A) VTBB B) 2612010000 C) 2712312359',
    'E) MIL EXER RADIUS 5 NM CENTERED ON 140000N1003000E',
    'F) GND G) 10000FT AMSL)',
    '',
    '(A1235/26 NOTAMN',
    'Q) VTBB/QRDCA/IV/BO/W/000/150/1500N10100E020',
    'A) VTBB B) 2001010000 C) 2001020000',
    'E) DANGER AREA WI 150000N1010000E 150000N1011000E 151000N1011000E 151000N1010000E 150000N1010000E',
    'F) SFC G) FL150)',
    '',
    '(A1236/26 NOTAMN',
    'Q) VTBB/QARLC/IV/NBO/E/000/999/1400N10030E999',
    'A) VTBB B) 2612010000 C) PERM',
    'E) FIR WIDE CHECKLIST)',
  ].join('\n');

  const chunks = app.splitNotams(sample);
  assert.equal(chunks.length, 3);

  const n1 = app.parseOneNotam(chunks[0]);
  assert.equal(n1.id, 'A1234/26');
  assert.equal(n1.radiusNM, 5);
  assert.equal(n1.poly, null);
  assert.ok(Math.abs(n1.lat - 14.0) < 1e-4 && Math.abs(n1.lng - 100.5) < 1e-4);
  assert.equal(app.notamExpired(n1), false);

  const n2 = app.parseOneNotam(chunks[1]);
  assert.equal(n2.id, 'A1235/26');
  assert.equal(n2.poly.length, 4); // duplicate closing vertex removed
  assert.equal(app.notamExpired(n2), true);

  const n3 = app.parseOneNotam(chunks[2]);
  assert.equal(n3.id, 'A1236/26');
  assert.equal(n3.endMs, 0); // PERM never expires
  assert.equal(app.notamExpired(n3), false);
  assert.equal(n3.listOnly, true); // Q-line radius >= 100 NM

  // Corridor NOTAM
  const corr = app.parseOneNotam(
    '(A1237/26 NOTAMN\nA) VTBB B) 2612010000 C) PERM\nE) AIRCRAFT OPS 2 NM EITHER SIDE OF A LINE 140000N1000000E TO 143000N1000000E)'
  );
  assert.ok(corr && Array.isArray(corr.poly) && corr.poly.length === 4);
});

test('Live notam/latest.txt parses cleanly if present', () => {
  const latestPath = path.join(ROOT, 'notam', 'latest.txt');
  if (!fs.existsSync(latestPath)) return;
  const raw = fs.readFileSync(latestPath, 'utf8')
    .split('\n').filter((l) => !/^#/.test(l)).join('\n');
  const chunks = app.splitNotams(raw);
  assert.ok(chunks.length > 0, 'notam/latest.txt should contain NOTAM blocks');
  const parsed = chunks.map((c) => app.parseOneNotam(c)).filter(Boolean);
  assert.ok(parsed.length > 0, 'at least one NOTAM in latest.txt should parse');
});

/* ---------- 6. Route Export / Import & Data Files ---------- */

test('CSV export -> import round-trip with Thai names & special chars', () => {
  app.pts = [
    { lat: 13.9125, lng: 100.60675, name: 'VTBD ดอนเมือง', remark: 'DEP, RWY "21R"' },
    { lat: 14.874444, lng: 100.663333, name: 'VTBL', remark: 'ARR' },
  ];
  const off = [{ lat: 14.5, lng: 100.8, name: 'OFF 1', remark: 'Landmark' }];

  const csv = app.buildRouteCsv(off);
  assert.ok(csv.startsWith('\uFEFF'), 'CSV should include UTF-8 BOM for Excel');
  const back = app.parseCsvRoute(csv);
  assert.equal(back.route.length, 2);
  assert.equal(back.off.length, 1);
  assert.equal(back.route[0].name, 'VTBD ดอนเมือง');
  assert.equal(back.route[0].remark, 'DEP, RWY "21R"');
  assert.ok(Math.abs(back.route[1].lat - 14.874444) < 1e-5);
  assert.equal(back.off[0].name, 'OFF 1');
});

test('GPX, Garmin GPX, Garmin route text, and .SET binary export', () => {
  app.pts = [
    { lat: 13.9125, lng: 100.60675, name: 'VTBD & Co', remark: 'Start' },
    { lat: 14.874444, lng: 100.663333, name: 'VTBL', remark: '' },
  ];
  const off = [{ lat: 14.2, lng: 100.5, name: 'จุดสำรอง', remark: '' }];

  const gpx = app.buildRouteGpx(off);
  assert.match(gpx, /<rtept lat="13\.9125000" lon="100\.6067500"><name>VTBD &amp; Co<\/name>/);
  assert.match(gpx, /<wpt lat="14\.2000000" lon="100\.5000000">/);

  const gCourse = app.buildRouteGarmin(off);
  assert.match(gCourse, /<trk><name>VTBD &amp; Co - VTBL<\/name>/);
  assert.ok((gCourse.match(/<trkpt /g) || []).length > 2, 'Garmin course should densify legs');

  const rtxt = app.garminRouteText(off);
  assert.equal(rtxt, 'VTBD_&_Co 13.91250 100.60675;VTBL 14.87444 100.66333|OFF1 14.20000 100.50000');

  const dupOff = [
    { lat: 13.91251, lng: 100.60674, name: 'SAME_POS', remark: '' },
    { lat: 14.5, lng: 100.6, name: 'vtbl', remark: '' },
    { lat: 14.2, lng: 100.5, name: 'ALT1', remark: '' },
  ];
  assert.equal(app.garminRouteText(dupOff), 'VTBD_&_Co 13.91250 100.60675;VTBL 14.87444 100.66333|ALT1 14.20000 100.50000');
  const gDedup = app.buildRouteGarmin(dupOff);
  assert.doesNotMatch(gDedup, /SAME_POS/);
  assert.match(gDedup, /ALT1/);

  const setBytes = app.garminSetFile(rtxt);
  const dv = new DataView(setBytes.buffer, setBytes.byteOffset, setBytes.byteLength);
  assert.equal(dv.getUint32(0), 0xabcdabcd);
  const strBlockSize = dv.getUint32(4);
  assert.equal(dv.getUint32(8 + strBlockSize), 0xda7ada7a);
});

test('parseDataTxt parses the public CoWork backups', () => {
  for (const name of ['AD.txt', 'RWY.txt']) {
    const raw = fs.readFileSync(path.join(ROOT, 'data', name), 'utf8');
    const rows = app.parseDataTxt(raw);
    assert.ok(rows.length > 10, `expected >10 rows in data/${name}, got ${rows.length}`);
  }
});

/* ---------- 7. Encryption / Hash Helpers ---------- */

test('chartSha matches Node SHA-256 and chartOpen decrypts ANF1 AES-GCM', async () => {
  for (const s of ['', 'AirNavFlow', 'ทดสอบรหัสผ่าน 2026']) {
    const expected = createHash('sha256').update(s, 'utf8').digest('hex');
    assert.equal(app.chartSha(s), expected);
  }

  const rawKey = webcrypto.getRandomValues(new Uint8Array(32));
  const iv = webcrypto.getRandomValues(new Uint8Array(12));
  const key = await webcrypto.subtle.importKey('raw', rawKey, { name: 'AES-GCM' }, false, ['encrypt', 'decrypt']);
  const plainText = '11 | พ.อ. ทดสอบ | 44 | ตำแหน่ง | 081-000-0000\n';
  const ct = new Uint8Array(await webcrypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode(plainText)));

  const blob = new Uint8Array(4 + 12 + ct.length);
  blob.set(new TextEncoder().encode('ANF1'), 0);
  blob.set(iv, 4);
  blob.set(ct, 16);

  const decrypted = await app.chartOpen(key, blob.buffer);
  assert.equal(new TextDecoder('utf-8').decode(decrypted), plainText);

  // Bad magic & tampered ciphertext must reject
  const badMagic = blob.slice();
  badMagic[0] = 0x00;
  await assert.rejects(() => app.chartOpen(key, badMagic.buffer));

  const tampered = blob.slice();
  tampered[tampered.length - 1] ^= 0xff;
  await assert.rejects(() => app.chartOpen(key, tampered.buffer));
});

/* ---------- 8. METAR Parser, Crosswind & Density Altitude ---------- */

test('parseMetar decodes Thai & international METARs and flight categories', () => {
  // VFR standard Thai METAR
  const vfr = app.parseMetar('METAR VTBD 120700Z 11007KT 090V150 9999 FEW020 35/22 Q1010 NOSIG=');
  assert.equal(vfr.icao, 'VTBD');
  assert.equal(vfr.time, '120700Z');
  assert.equal(vfr.wdir, 110);
  assert.equal(vfr.wspd, 7);
  assert.equal(vfr.wgust, null);
  assert.equal(vfr.wvar, '090V150');
  assert.equal(vfr.visM, 9999);
  assert.equal(vfr.ceilFt, null);
  assert.equal(vfr.temp, 35);
  assert.equal(vfr.dewp, 22);
  assert.equal(vfr.qnh, 1010);
  assert.equal(vfr.fltCat, 'VFR');

  // CAVOK + VRB wind
  const cavok = app.parseMetar('VTCC 120700Z VRB04KT CAVOK 31/18 Q1012 NOSIG=');
  assert.equal(cavok.wdir, 'VRB');
  assert.equal(cavok.wspd, 4);
  assert.equal(cavok.cavok, true);
  assert.equal(cavok.fltCat, 'VFR');

  // MVFR (BKN020 ceiling <= 3000 ft) + gust + weather + stop before TEMPO
  const mvfr = app.parseMetar('VTSP 120700Z 09012G20KT 6000 -TSRA FEW018CB BKN020 29/25 Q1009 TEMPO 1500 +TSRA OVC004=');
  assert.equal(mvfr.wspd, 12);
  assert.equal(mvfr.wgust, 20);
  assert.equal(mvfr.visM, 6000);
  assert.equal(mvfr.ceilFt, 2000);
  assert.deepEqual([...mvfr.wx], ['-TSRA']);
  assert.equal(mvfr.fltCat, 'MVFR');

  // IFR (ceiling 800 ft)
  const ifr = app.parseMetar('VTBS 120700Z 18008KT 4000 BR OVC008 26/25 Q1011=');
  assert.equal(ifr.ceilFt, 800);
  assert.equal(ifr.fltCat, 'IFR');

  // LIFR (vis 800 m) + negative temp + inHg altimeter
  const lifr = app.parseMetar('KORD 120700Z 27015KT 1/2SM FG VV003 M02/M03 A2992 RMK AO2');
  assert.equal(lifr.temp, -2);
  assert.equal(lifr.dewp, -3);
  assert.equal(lifr.qnh, 1013);
  assert.equal(lifr.ceilFt, 300);
  assert.equal(lifr.fltCat, 'LIFR');
});

test('rwyWindComponents and densityAltitudeFt accuracy', () => {
  // Pure headwind (wind 210° 10 kt on RWY 210°)
  const hw = app.rwyWindComponents(210, 10, null, 210);
  assert.equal(hw.hw, 10);
  assert.equal(hw.xw, 0);

  // Pure tailwind (wind 030° 10 kt on RWY 210°)
  const tw = app.rwyWindComponents(30, 10, null, 210);
  assert.equal(tw.hw, -10);
  assert.equal(tw.xw, 0);

  // Pure crosswind from right (wind 300° 12G20 kt on RWY 210°)
  const xr = app.rwyWindComponents(300, 12, 20, 210);
  assert.equal(xr.hw, 0);
  assert.equal(xr.xw, 12);
  assert.equal(xr.xwSide, 'R');
  assert.equal(xr.gXw, 20);

  // Pure crosswind from left (wind 120° 10 kt on RWY 210°)
  const xl = app.rwyWindComponents(120, 10, null, 210);
  assert.equal(xl.hw, 0);
  assert.equal(xl.xw, 10);
  assert.equal(xl.xwSide, 'L');

  // Calm & VRB
  assert.equal(app.rwyWindComponents(0, 0, null, 210).hw, 0);
  assert.equal(app.rwyWindComponents('VRB', 5, null, 210).vrb, true);

  // Density altitude at sea level ISA (0 ft, 15°C, 1013.25 hPa) == 0 ft
  assert.equal(app.densityAltitudeFt(0, 15, 1013.25), 0);
  // Hot Bangkok day: VTBD 9 ft, 35°C, QNH 1010 (~2,500 ft DA)
  const da = app.densityAltitudeFt(9, 35, 1010);
  assert.ok(da > 2400 && da < 2600, `unexpected VTBD DA: ${da}`);
});

test('Raw METAR/TAF formatting, validation, NOAA JSON parsing, and multi-source merge', () => {
  // Raw METAR prefix normalization & trailing '=' removal
  assert.equal(
    app.formatRawMetar('VTBD 130430Z VRB03KT 9999 FEW030 32/24 Q1012 NOSIG='),
    'METAR VTBD 130430Z VRB03KT 9999 FEW030 32/24 Q1012 NOSIG'
  );
  assert.equal(
    app.formatRawMetar('SPECI VTBD 130445Z 21015G25KT 3000 TSRA='),
    'SPECI VTBD 130445Z 21015G25KT 3000 TSRA'
  );

  // Raw TAF formatting keeps PROB30 TEMPO together and indents change groups
  const fmtTaf = app.formatRawTaf(
    'VTBD 122300Z 1300/1406 08005KT 9999 FEW020 PROB30 TEMPO 1306/1312 4000 TSRA BECMG 1312/1314 21005KT='
  );
  assert.equal(
    fmtTaf,
    'TAF VTBD 122300Z 1300/1406 08005KT 9999 FEW020\n  PROB30 TEMPO 1306/1312 4000 TSRA\n  BECMG 1312/1314 21005KT'
  );

  // Validators accept valid reports and reject HTML/error pages or mismatched ICAO
  assert.equal(app.isValidMetar('METAR VTBD 130430Z VRB03KT CAVOK', 'VTBD'), true);
  assert.equal(app.isValidMetar('VTBD 130430Z VRB03KT CAVOK=', 'VTBD'), true);
  assert.equal(app.isValidMetar('<html>502 Bad Gateway</html>', 'VTBD'), false);
  assert.equal(app.isValidMetar('METAR VTCC 130430Z VRB03KT CAVOK', 'VTBD'), false);
  assert.equal(app.isValidTaf('TAF AMD VTBD 122300Z 1300/1406 08005KT', 'VTBD'), true);
  assert.equal(app.isValidTaf('<!DOCTYPE html>', 'VTBD'), false);

  // NOAA JSON parsing (AWC array + GAS proxy object + empty)
  const awc = app.parseNoaaJson(JSON.stringify([
    { icaoId: 'VTBD', rawOb: 'METAR VTBD 130430Z VRB03KT 9999 FEW030 32/24 Q1012 NOSIG', rawTaf: 'TAF VTBD 122300Z 1300/1406 08005KT 9999 FEW020' }
  ]), 'VTBD');
  assert.ok(awc.metar.startsWith('METAR VTBD'));
  assert.ok(awc.taf.startsWith('TAF VTBD'));
  const gasObj = app.parseNoaaJson(JSON.stringify({ icao: 'VTCC', metar: 'METAR VTCC 130430Z CAVOK', taf: '' }), 'VTCC');
  assert.equal(gasObj.metar, 'METAR VTCC 130430Z CAVOK');
  assert.deepEqual({ ...app.parseNoaaJson('not json', 'VTBD') }, { metar: '', taf: '' });

  // Multi-source merge: NOAA primary beats MET.NO & VATSIM; fills missing TAF from MET.NO into one dataset
  const merged = app.pickBestWx([
    { src: 'VATSIM', prio: 3, metar: 'VTBD 130400Z 06004KT 9999 FEW030', taf: '' },
    { src: 'MET.NO', prio: 2, metar: 'VTBD 130430Z 08005KT 9999 FEW030=', taf: 'VTBD 122300Z 1300/1406 08005KT 9999 FEW020=' },
    { src: 'NOAA', prio: 1, metar: 'METAR VTBD 130430Z VRB03KT 9999 FEW030 32/24 Q1012 NOSIG', taf: '' },
  ], 'VTBD');
  assert.equal(merged.src, 'NOAA');
  assert.equal(merged.tafSrc, 'MET.NO');
  assert.equal(merged.metar, 'METAR VTBD 130430Z VRB03KT 9999 FEW030 32/24 Q1012 NOSIG');
  assert.equal(merged.taf, 'TAF VTBD 122300Z 1300/1406 08005KT 9999 FEW020');

  // Skips NIL from primary when secondary has non-NIL report
  const nonNil = app.pickBestWx([
    { src: 'NOAA', prio: 1, metar: 'METAR VTBD 130430Z NIL', taf: '' },
    { src: 'MET.NO', prio: 2, metar: 'VTBD 130430Z VRB03KT CAVOK=', taf: '' },
  ], 'VTBD');
  assert.equal(nonNil.src, 'MET.NO');
  assert.equal(nonNil.metar, 'METAR VTBD 130430Z VRB03KT CAVOK');

  // Returns null when all sources invalid/empty
  assert.equal(app.pickBestWx([{ src: 'NOAA', prio: 1, metar: '<html>err</html>', taf: '' }], 'VTBL'), null);
});

test('windTriangle E6B accuracy (WCA, HDG, GS, wraparound, and WIND>TAS)', () => {
  // Zero wind -> HDG == CRS, GS == TAS
  const calm = app.windTriangle(120, 45, 90, 0);
  assert.equal(calm.hdg, 45);
  assert.equal(calm.wca, 0);
  assert.equal(calm.gs, 120);

  // Pure headwind (CRS 000, wind 000/20kt, TAS 120) -> GS 100, WCA 0
  const hw = app.windTriangle(120, 0, 0, 20);
  assert.ok(Math.abs(hw.gs - 100) < 1e-6);
  assert.ok(Math.abs(hw.wca) < 1e-6);

  // Pure tailwind (CRS 000, wind 180/20kt, TAS 120) -> GS 140, WCA 0
  const tw = app.windTriangle(120, 0, 180, 20);
  assert.ok(Math.abs(tw.gs - 140) < 1e-6);
  assert.ok(Math.abs(tw.wca) < 1e-6);

  // Right crosswind (CRS 000, wind 090/20kt, TAS 120) -> crab right (+9.59 deg), GS ~118.32
  const rx = app.windTriangle(120, 0, 90, 20);
  assert.ok(Math.abs(rx.wca - 9.594) < 0.02);
  assert.ok(Math.abs(rx.hdg - 9.594) < 0.02);
  assert.ok(Math.abs(rx.gs - 118.32) < 0.05);

  // Left crosswind wrapping across 360° (CRS 005, wind 275/20kt, TAS 120) -> HDG ~355.4°
  const lx = app.windTriangle(120, 5, 275, 20);
  assert.ok(Math.abs(lx.wca + 9.594) < 0.02);
  assert.ok(Math.abs(lx.hdg - 355.406) < 0.02);

  // Unflyable wind >= TAS
  const bad = app.windTriangle(50, 0, 90, 60);
  assert.equal(bad.unflyable, true);
  assert.equal(bad.gs, 0);
  const badHead = app.windTriangle(50, 0, 0, 55);
  assert.equal(badHead.unflyable, true);
});

test('North Up / Track Up bearing helpers and screen-to-map delta rotation', () => {
  assert.equal(app.normalizeBearing(370), 10);
  assert.equal(app.normalizeBearing(-15), 345);
  assert.ok(Number.isNaN(app.normalizeBearing('')));

  // Shortest-arc smoothing across 359° <-> 001°
  assert.ok(Math.abs(app.smoothBearing(350, 10, 0.5) - 0) < 1e-6);
  assert.ok(Math.abs(app.smoothBearing(10, 350, 0.5) - 0) < 1e-6);

  // Heading East (090°): map rotates -90° CCW so East is UP;
  // tapping/dragging UP on screen (0, -100) maps to +East (+100, 0) in Leaflet pane coords
  const [rx, ry] = app.rotateMapDelta(0, -100, 90);
  assert.ok(Math.abs(rx - 100) < 1e-6 && Math.abs(ry) < 1e-6);
  // Heading South (180°): dragging UP (0, -100) maps to +South (0, +100)
  const [sx, sy] = app.rotateMapDelta(0, -100, 180);
  assert.ok(Math.abs(sx) < 1e-6 && Math.abs(sy - 100) < 1e-6);
});

test('eAIP chart ICAO extraction, grid georef preset, and NTS fallback', () => {
  assert.equal(app.chartIcao({ db: 'eAIP/2026-11-26/VTBD.pdf', name: 'VTBD' }), 'VTBD');
  assert.equal(app.chartIcao({ db: 'VTCC JEPP.pdf', name: 'VTCC JEPP' }), 'VTCC');

  // 1. eAIP page with grid geo -> exact preset georeference
  const withGeo = {
    db: 'eAIP/2026-11-26/VTBD.pdf', name: 'VTBD', aip: true, page: 1,
    geo: [[[100, 100, 14.2, 100.4], [900, 100, 14.2, 100.8], [100, 900, 13.8, 100.4], [900, 900, 13.8, 100.8]]],
    gcp: [],
  };
  app.chartDbPreset(withGeo, true);
  assert.equal(withGeo.nts, false);
  assert.equal(withGeo.gcpAuto, true);
  assert.equal(withGeo.gcp.length, 4);
  assert.equal(withGeo.onMap, true);

  // 2. eAIP page without grid geo (table / text / aerodrome plan) -> preview only, never on the map (SPD 2026-12-13)
  const aerodrome = {
    db: 'eAIP/2026-11-26/VTBD.pdf', name: 'VTBD', aip: true, page: 1,
    labels: ['Aerodrome Chart - ICAO (AD 2-VTBD-2-1)'],
    geo: [null], gcp: [], w: 1800, h: 2600,
  };
  app.chartDbPreset(aerodrome, true);
  assert.equal(aerodrome.noMap, true);
  assert.equal(aerodrome.nts, false);
  assert.equal(aerodrome.onMap, false);
  assert.equal(aerodrome.gcp.length, 0);

  // 2b. no grid fit but one known grid crossing (index.json 'nts') -> still NOT TO SCALE on the map
  const pinned = {
    db: 'eAIP/2026-11-26/VTBD.pdf', name: 'VTBD', aip: true, page: 1,
    labels: ['Aerodrome Chart - ICAO (AD 2-VTBD-2-1)'],
    geo: [null], ntsIdx: [[500, 600, 13.9, 100.6]], gcp: [], w: 1800, h: 2600,
  };
  app.chartDbPreset(pinned, true);
  assert.equal(pinned.noMap, false);
  assert.equal(pinned.nts, true);

  // 3. Manual user georeference wins over preset / NTS
  const manual = {
    db: 'eAIP/2026-11-26/VTCC.pdf', name: 'VTCC', aip: true, page: 1,
    geo: [null], gcpAuto: false,
    gcp: [{ x: 10, y: 10, lat: 18.8, lng: 98.9 }, { x: 500, y: 500, lat: 18.7, lng: 99.0 }],
  };
  app.chartDbPreset(manual, true);
  assert.equal(manual.gcpAuto, false);
  assert.equal(manual.gcp[0].x, 10);
});

test('eAIP SHOW jumps from a text / table page to the next page that can sit on the map', () => {
  const g = [[0, 0, 14, 100], [1, 0, 14, 101], [0, 1, 13, 100]];
  const x = { key: 'db:eAIP/2026-11-26/VTBD.pdf', aip: true, pages: 5, geo: [null, null, g, null, null], ntsIdx: [null, null, null, null, [1, 1, 13.9, 100.6]] };
  assert.equal(app.cbMapPage(x, 1), 3);
  assert.equal(app.cbMapPage(x, 3), 3);
  assert.equal(app.cbMapPage(x, 4), 5);
  // wraps round
  assert.equal(app.cbMapPage({ ...x, ntsIdx: null }, 4), 3);
  // own SET CHART on a text page counts as a map page
  app.chartMeta.items['db:eAIP/2026-11-26/VTBD.pdf#p2'] = { gcp: [{}, {}] };
  assert.equal(app.cbMapPage(x, 1), 2);
  delete app.chartMeta.items['db:eAIP/2026-11-26/VTBD.pdf#p2'];
  // no map page at all, or not an eAIP chart: stay
  assert.equal(app.cbMapPage({ ...x, geo: [], ntsIdx: [] }, 2), 2);
  assert.equal(app.cbMapPage({ key: 'k', pages: 3 }, 2), 2);
});

test('PPOS moving map toggle and flight resume backup / restore', () => {
  const store = new Map();
  const views = [];
  const intervals = [];
  let dragging = false;
  let watchId = 0;
  const activeWatches = new Set();
  const btnClasses = new Set();
  const btnAttrs = {};
  const wakeCalls = [];
  let lineLatLngs = [];

  const ctx = {
    Math, Date, Number, String, Array, Object, JSON, isFinite,
    localStorage: {
      getItem: (k) => (store.has(k) ? store.get(k) : null),
      setItem: (k, v) => store.set(k, String(v)),
      removeItem: (k) => store.delete(k),
    },
    document: {
      getElementById: (id) => (id === 'navPrstPosBtn' ? {
        classList: {
          add: (c) => btnClasses.add(c),
          remove: (c) => btnClasses.delete(c),
        },
        setAttribute: (k, v) => { btnAttrs[k] = v; },
      } : null),
    },
    navigator: {
      geolocation: {
        watchPosition: () => { const id = ++watchId; activeWatches.add(id); return id; },
        clearWatch: (id) => activeWatches.delete(id),
      },
    },
    map: {
      getZoom: () => 11,
      setView: (ll, z, opts) => views.push({ ll, z, opts }),
      getContainer: () => ({ classList: { contains: (c) => c === 'map-dragging' && dragging } }),
    },
    setInterval: (fn, ms) => { const h = { fn, ms, cleared: false }; intervals.push(h); return h; },
    clearInterval: (h) => { if (h) h.cleared = true; },
    alert: () => {},
    drawGpsPosition: () => {},
    gpsWakeLockOn: () => wakeCalls.push('on'),
    gpsWakeLockOff: () => wakeCalls.push('off'),
    navTrackRender: () => {},
    navToggleRoute: () => { ctx.navRouteShown = !ctx.navRouteShown; },
    setGpsTrack: (on) => { ctx.gpsTrackTimer = on ? {} : null; },
    normalizeBearing: (d) => d,
    applyMapBearing: () => {},
    mapTrackUp: false,
    gpsTrackHeading: NaN,
    gpsTrackWatch: null,
    gpsTrackTimer: null,
    gpsTrackFix: null,
    gpsTrackFirst: false,
    navPposFollow: false,
    navPposTimer: null,
    navPposWatch: null,
    navMapZooming: false,
    navTrackPts: [],
    navTrackNm: 0,
    navTrackMs: 0,
    navTrackSince: null,
    navTrackGs: null,
    navTrackAlt: null,
    navRouteShown: false,
    navTrackLine: { setLatLngs: (arr) => { lineLatLngs = arr; } },
  };
  vm.createContext(ctx);

  const bundle = [
    extractVarLine(APP_JS, 'NAV_RESUME_KEY'),
    'navCenterOnFix', 'navPposStopWatch', 'navPposStartWatch', 'setNavPposFollow',
    'navTrackCompactPts', 'navTrackHasFlight', 'navTrackBuildResume',
    'navTrackSaveResume', 'navTrackClearResume', 'navTrackReadResume', 'navTrackApplyResume',
  ].map((x, i) => (i === 0 ? x : extractFunction(APP_JS, x))).join('\n\n');
  vm.runInContext(bundle, ctx);

  // 1. PPOS toggles on, centers immediately & every 1 s, skips while dragging, and toggles off cleanly
  ctx.gpsTrackFix = { coords: { latitude: 13.9125, longitude: 100.6067, accuracy: 10, altitude: 30, speed: 50, heading: 180 }, timestamp: 1000 };
  ctx.setNavPposFollow(true);
  assert.equal(ctx.navPposFollow, true);
  assert.equal(btnClasses.has('active'), true);
  assert.equal(btnAttrs['aria-pressed'], 'true');
  assert.equal(activeWatches.size, 1);
  assert.equal(intervals.length, 1);
  assert.equal(intervals[0].ms, 1000);
  assert.equal(views.length, 1);
  assert.deepEqual(Array.from(views[0].ll), [13.9125, 100.6067]);
  assert.equal(views[0].z, 11);

  // Tick 1 s with updated position -> re-centers at current zoom
  ctx.gpsTrackFix = { coords: { latitude: 13.92, longitude: 100.61, accuracy: 8 }, timestamp: 2000 };
  intervals[0].fn();
  assert.equal(views.length, 2);
  assert.deepEqual(Array.from(views[1].ll), [13.92, 100.61]);

  // While dragging or zooming -> skips centering until gesture ends
  dragging = true;
  intervals[0].fn();
  assert.equal(views.length, 2);
  dragging = false;
  ctx.navMapZooming = true;
  intervals[0].fn();
  assert.equal(views.length, 2);
  ctx.navMapZooming = false;

  // Toggle PPOS off -> clears timer, watch, active class, wake lock
  ctx.setNavPposFollow(false);
  assert.equal(ctx.navPposFollow, false);
  assert.equal(btnClasses.has('active'), false);
  assert.equal(intervals[0].cleared, true);
  assert.equal(activeWatches.size, 0);
  assert.equal(wakeCalls[wakeCalls.length - 1], 'off');

  // 2. Compact points preserves endpoints when over cap
  const big = Array.from({ length: 100 }, (_, i) => ({ lat: 13 + i * 0.01, lng: 100 + i * 0.01, t: 1000 + i * 1000, alt: 100, gs: 90 }));
  const slim = ctx.navTrackCompactPts(big, 10);
  assert.equal(slim.length, 10);
  assert.equal(slim[0].lat, 13);
  assert.equal(slim[9].lat, 13.99);

  // 3. Save & read flight resume snapshot, 6 h expiry, and apply restore
  const t0 = 1765850000000;
  ctx.navTrackPts = [
    { lat: 13.91, lng: 100.60, t: t0 - 60000, alt: 100, gs: 95 },
    { lat: 13.95, lng: 100.62, t: t0, alt: 300, gs: 100 },
  ];
  ctx.navTrackNm = 4.25;
  ctx.navTrackMs = 125000;
  ctx.navTrackGs = 100;
  ctx.navTrackAlt = 984;
  ctx.navRouteShown = true;
  ctx.gpsTrackTimer = {};
  ctx.navPposFollow = true;
  const snap = ctx.navTrackBuildResume(t0, 2000);
  store.set(ctx.NAV_RESUME_KEY, JSON.stringify(snap));

  const readOk = ctx.navTrackReadResume(t0 + 3600 * 1000);
  assert.ok(readOk);
  assert.equal(readOk.nm, 4.25);
  assert.equal(readOk.ms, 125000);
  assert.equal(readOk.tracking, true);
  assert.equal(readOk.ppos, true);
  assert.equal(readOk.pts.length, 2);

  // Expired after 6 h -> cleared and returns null
  assert.equal(ctx.navTrackReadResume(t0 + 6 * 3600 * 1000 + 1), null);
  assert.equal(store.has(ctx.NAV_RESUME_KEY), false);

  // Apply restore repopulates track, line, GPS fix, TRACK and PPOS
  ctx.navTrackPts = [];
  ctx.navTrackNm = 0;
  ctx.navTrackMs = 0;
  ctx.navRouteShown = false;
  ctx.gpsTrackTimer = null;
  ctx.navPposFollow = false;
  ctx.gpsTrackFix = null;
  ctx.navTrackApplyResume(readOk);
  assert.equal(ctx.navTrackPts.length, 2);
  assert.equal(lineLatLngs.length, 2);
  assert.equal(ctx.navTrackNm, 4.25);
  assert.equal(ctx.navTrackMs, 125000);
  assert.equal(ctx.navRouteShown, true);
  assert.ok(ctx.gpsTrackTimer !== null);
  assert.equal(ctx.navPposFollow, true);
  assert.equal(ctx.gpsTrackFix.coords.latitude, 13.92);
});



test('country downloads exclude encrypted entries and confidential charts require a key', () => {
  const publicChartIndex = vm.runInNewContext(
    '(' + extractFunction(APP_JS, 'publicChartIndex') + ')'
  );
  const index = publicChartIndex({enc:{},charts:[
    {f:'public.pdf'}, {f:'restricted.pdf',u:'restricted.enc'}, null
  ]});
  assert.equal(JSON.stringify(index), '{"charts":[{"f":"public.pdf"}]}');
  const ctx = { chartDbIdx: { charts: [{f:'a.pdf'}, {f:'b.pdf',u:'b.enc'}] },
    chartKey: null, localPack: false, localCharts: [{f:'local.pdf'}], publicChartIndex };
  vm.runInNewContext(['chartDbEntries', 'confidentialCharts'].map(name => extractFunction(APP_JS, name)).join('\n'), ctx);
  assert.equal(ctx.confidentialCharts().length, 0);
  ctx.chartKey = {};
  assert.equal(ctx.confidentialCharts()[0].f, 'b.pdf');
  assert.equal(ctx.chartDbEntries().length, 1);
  ctx.localPack = true;
  assert.equal(ctx.chartDbEntries()[0].f, 'local.pdf');
  assert.equal(ctx.confidentialCharts()[0].f, 'b.pdf');
  assert.doesNotMatch(APP_JS, /loadRtaAirfields/);
  assert.equal(fs.existsSync(path.join(ROOT, 'data', 'สนามบิน ทบ.txt')), false);
});

test('country tile sites split MY while preserving TH and local pack archive keys', async () => {
  const config = APP_JS.slice(APP_JS.indexOf('const ANF_SITE='), APP_JS.indexOf('let packCodes='));
  const helpers = ['packMapSite','packTerrainSite','packEnrouteSite','packTileSite','packSettings','packCacheSuffix','mapSrc','packArchiveTargets'];
  const requested = [];
  const ctx = { packCode:'MY', mapSrcMemo:{}, localStorage:{getItem:()=>null},
    fetch:async (url,options)=>{requested.push([url,options.method]);return {ok:true};},
    UMAP_CACHE:'fp-user-maps-v1', COUNTRY_DATA_CACHE:'country-db',
    umapKey:id=>'user-maps/'+id+'.pmtiles', packDataUrl:(code,kind)=>code+'/'+kind };
  vm.runInNewContext(config+'\n'+helpers.map(name=>extractFunction(APP_JS,name)).join('\n'),ctx);
  const base='https://spidersqdn.github.io/';
  const db=base+'DataBase/AirNavFlow/packs/MY/';
  for(const [code,name,url] of [
    ['MY','MY.pmtiles',base+'MapData/MY.pmtiles'],
    ['MY','MY-terrain.pmtiles',base+'TerrainData/MY-terrain.pmtiles'],
    ['MY','enroute.pmtiles',db+'enroute.pmtiles'],
    ['TH','thailand.pmtiles',base+'AirNavFlow/map/thailand.pmtiles'],
    ['TH','elevation.pmtiles',base+'AirNavFlow/map/elevation.pmtiles'],
    ['TH','enroute.pmtiles',base+'AirNavFlow/map/enroute.pmtiles'],
  ]){
    assert.equal(await ctx.mapSrc(name,code),url);
    assert.deepEqual(requested.at(-1),[url,'HEAD']);
  }
  assert.equal(ctx.packTileSite('ZZ.pmtiles','ZZ'),'');
  await assert.rejects(ctx.mapSrc('ZZ.pmtiles','ZZ'));
  const keys=ctx.packArchiveTargets('MY');
  assert.equal(keys.osm.join('|'),'fp-offline-map-v1-MY|map/MY.pmtiles');
  assert.equal(keys.terrain.join('|'),'fp-offline-elev-v1-MY|map/MY-terrain.pmtiles');
  assert.equal(keys.enroute.join('|'),'fp-user-maps-v1|user-maps/aip-enroute-MY.pmtiles');
  for(const name of ['umapBuiltinOpen','umapBuiltinCopy','umapBuiltinCheck']){
    assert.match(extractFunction(APP_JS,name),/packEnrouteSite\(m.code\|\|packCode\)/);
  }
});

test('four countries offer map and terrain only; no Thai database or ENROUTE fallback', async () => {
  const config = APP_JS.slice(APP_JS.indexOf('const ANF_SITE='), APP_JS.indexOf('let packCodes='));
  const requested=[];
  const ctx={packCode:'MM',mapSrcMemo:{},localStorage:{getItem:()=>null},fetch:async(url,options)=>{requested.push(url);return {ok:true};}};
  const helpers=['packName','packMapSite','packTerrainSite','packEnrouteSite','packTileSite','packChartsSite','packHasOnlineDatabase','packMapsOnly','packSettings','mapSrc','fetchPackData'];
  // fetchPackData is async, so extract its complete source between neighboring functions.
  const dbSource=APP_JS.slice(APP_JS.indexOf('async function fetchPackData('),APP_JS.indexOf('async function storedPackResponse('));
  vm.runInNewContext(config+'\n'+helpers.filter(n=>n!=='fetchPackData').map(n=>extractFunction(APP_JS,n)).join('\n')+'\n'+dbSource+'\nthis.codes=BUILTIN_PACK_CODES',ctx);
  assert.deepEqual(Array.from(ctx.codes),['TH','MM','LA','KH','VN','MS']);
  for(const code of ['LA']){
    assert.equal(await ctx.mapSrc(code+'.pmtiles',code),'https://spidersqdn.github.io/MapData/'+code+'.pmtiles');
    assert.equal(await ctx.mapSrc(code+'-terrain.pmtiles',code),'https://spidersqdn.github.io/TerrainData/'+code+'-terrain.pmtiles');
    assert.equal(ctx.packMapsOnly(code),true);
    assert.equal(ctx.packHasOnlineDatabase(code),false);
    assert.equal(ctx.packChartsSite(code),'');
    assert.equal(ctx.packEnrouteSite(code),'');
    await assert.rejects(ctx.mapSrc('enroute.pmtiles',code));
    await assert.rejects(ctx.fetchPackData('airports',code),/Database/);
  }
  assert.equal(await ctx.mapSrc('MM.pmtiles','MM'),'https://spidersqdn.github.io/MapData/MM.pmtiles');
  assert.equal(await ctx.mapSrc('MM-terrain.pmtiles','MM'),'https://spidersqdn.github.io/TerrainData/MM-terrain.pmtiles');
  assert.equal(ctx.packMapsOnly('MM'),false);
  assert.equal(ctx.packHasOnlineDatabase('MM'),true);
  assert.equal(await ctx.mapSrc('KH.pmtiles','KH'),'https://spidersqdn.github.io/MapData/KH.pmtiles');
  assert.equal(await ctx.mapSrc('KH-terrain.pmtiles','KH'),'https://spidersqdn.github.io/TerrainData/KH-terrain.pmtiles');
  assert.equal(await ctx.mapSrc('enroute.pmtiles','KH'),'https://spidersqdn.github.io/DataBase/AirNavFlow/packs/KH/enroute.pmtiles');
  assert.equal(ctx.packMapsOnly('KH'),false);
  assert.equal(ctx.packHasOnlineDatabase('KH'),true);
  assert.equal(ctx.packChartsSite('KH'),'https://spidersqdn.github.io/DataBase/AirNavFlow/packs/KH/charts/');
  assert.equal(ctx.packEnrouteSite('KH'),'https://spidersqdn.github.io/DataBase/AirNavFlow/packs/KH/');
  assert.equal(await ctx.mapSrc('VN.pmtiles','VN'),'https://spidersqdn.github.io/MapData/VN.pmtiles');
  assert.equal(await ctx.mapSrc('VN-terrain.pmtiles','VN'),'https://spidersqdn.github.io/TerrainData/VN-terrain.pmtiles');
  assert.equal(await ctx.mapSrc('enroute.pmtiles','VN'),'https://spidersqdn.github.io/DataBase/AirNavFlow/packs/VN/enroute.pmtiles');
  assert.equal(ctx.packMapsOnly('VN'),false);
  assert.equal(ctx.packHasOnlineDatabase('VN'),true);
  assert.equal(ctx.packEnrouteSite('VN'),'https://spidersqdn.github.io/DataBase/AirNavFlow/packs/VN/');
  assert.equal(ctx.packChartsSite('VN'),'https://spidersqdn.github.io/DataBase/AirNavFlow/packs/VN/charts/');
  assert.equal(requested.length,10);
  assert.equal(ctx.packMapsOnly('MS'),false);
  assert.equal(ctx.packHasOnlineDatabase('MS'),true);
  assert.equal(await ctx.mapSrc('MY-SG.pmtiles','MS'),'https://spidersqdn.github.io/MapData/MY-SG.pmtiles');
  assert.equal(await ctx.mapSrc('MY-SG-terrain.pmtiles','MS'),'https://spidersqdn.github.io/TerrainData/MY-SG-terrain.pmtiles');
  assert.equal(ctx.packMapsOnly('SG'),false);
  assert.equal(ctx.packHasOnlineDatabase('SG'),true);
  assert.equal(ctx.packChartsSite('SG'),'https://spidersqdn.github.io/AirNavFlow/data/packs/SG/charts/');
  assert.equal(ctx.packEnrouteSite('SG'),'');
  assert.equal(await ctx.mapSrc('SG.pmtiles','SG'),'https://spidersqdn.github.io/MapData/SG.pmtiles');
  assert.equal(ctx.packHasOnlineDatabase('TH'),true);
  assert.equal(ctx.packHasOnlineDatabase('MY'),true);
  assert.equal(ctx.packMapsOnly('MY'),false);
  assert.match(APP_JS,/localDatabaseOnly\?await importPackDatabase\(/);
  assert.match(APP_JS,/MAP\/TERRAIN ONLY — AIP NOT INCLUDED/);
  assert.match(APP_JS,/\['OSM','TERRAIN'\]\.includes\(label\)/);
});

test('live pack switching updates all pack globals without location.reload()', () => {
  const config = APP_JS.slice(APP_JS.indexOf('const ANF_SITE='), APP_JS.indexOf('let packCodes='));
  const helpers = ['packName','packMapSite','packTerrainSite','packEnrouteSite','packChartsSite','packHasOnlineDatabase','packMapsOnly','packSettings','packCacheSuffix','syncPackGlobals'];
  const ctx = {
    packCode:'TH', packSuffix:'', countryPack:null, localPack:false, localChartsOnly:false, localDatabaseOnly:false,
    MAP_SITE:'', OFFLINE_MAP_URL:'', OFFLINE_CACHE:'', ELEV_URL:'', ELEV_CACHE:'', PLACES_URL:'', PLACES_CACHE:'',
    CHART_CONF_URL:'https://spidersqdn.github.io/DataBase/AirNavFlow/charts/', CHART_DB_URL:'', CHART_DB_CACHE:'',
    localStorage:{getItem:()=>null},
  };
  vm.runInNewContext(config+'\n'+helpers.map(n=>extractFunction(APP_JS,n)).join('\n'),ctx);

  ctx.syncPackGlobals('MY');
  assert.equal(ctx.packCode,'MY');
  assert.equal(ctx.packSuffix,'-MY');
  assert.equal(ctx.localPack,false);
  assert.equal(ctx.localChartsOnly,false);
  assert.equal(ctx.localDatabaseOnly,false);
  assert.equal(ctx.OFFLINE_CACHE,'fp-offline-map-v1-MY');
  assert.equal(ctx.ELEV_CACHE,'fp-offline-elev-v1-MY');
  assert.equal(ctx.CHART_DB_CACHE,'fp-charts-db-v1-MY');

  ctx.syncPackGlobals('MM');
  assert.equal(ctx.packCode,'MM');
  assert.equal(ctx.packSuffix,'-MM');
  assert.equal(ctx.localPack,false);
  assert.equal(ctx.localChartsOnly,true);
  assert.equal(ctx.localDatabaseOnly,false);
  assert.equal(ctx.OFFLINE_MAP_URL,'map/MM.pmtiles');
  assert.equal(ctx.ELEV_URL,'map/MM-terrain.pmtiles');

  ctx.syncPackGlobals('LA');
  assert.equal(ctx.packCode,'LA');
  assert.equal(ctx.localDatabaseOnly,true);

  ctx.syncPackGlobals('TH');
  assert.equal(ctx.packCode,'TH');
  assert.equal(ctx.packSuffix,'');
  assert.equal(ctx.localPack,false);
  assert.equal(ctx.localChartsOnly,false);
  assert.equal(ctx.localDatabaseOnly,false);
  assert.equal(ctx.OFFLINE_CACHE,'fp-offline-map-v1');
  assert.equal(ctx.ELEV_CACHE,'fp-offline-elev-v1');
  assert.equal(ctx.CHART_DB_CACHE,'fp-charts-db-v1');

  assert.doesNotMatch(APP_JS,/location\.reload\(/);
});


test('local chart keys are stable across packs and legacy imports remain readable', async () => {
  const config = APP_JS.slice(APP_JS.indexOf('const ANF_SITE='), APP_JS.indexOf('let packCodes='));
  const common='https://spidersqdn.github.io/DataBase/AirNavFlow/charts/';
  const th='https://spidersqdn.github.io/AirNavFlow/charts/';
  const my='https://spidersqdn.github.io/DataBase/AirNavFlow/packs/MY/charts/';
  const keys=[{url:common+'local/LA/new.pdf'},{url:th+'local/LA/old.pdf'},{url:my+'local/LA/old.pdf'},{url:my+'local/MM/other.pdf'}];
  const cache={keys:async()=>keys,match:async()=>({json:async()=>[{f:'local/LA/old.pdf',title:'Old chart'}]})};
  const ctx={CHART_CONF_URL:common,CHART_DB_URL:th,window:{caches:true},caches:{open:async()=>cache},packChartIndexUrl:code=>code+'/chart-index'};
  const read=APP_JS.slice(APP_JS.indexOf('async function readLocalPackCharts('),APP_JS.indexOf('async function listCountryCharts('));
  const helpers=['chartDbUrl','localPackChartBases','packCacheSuffix','packChartFile'];
  vm.runInNewContext(config+'\n'+helpers.map(n=>extractFunction(APP_JS,n)).join('\n')+'\n'+read,ctx);
  assert.equal(ctx.chartDbUrl('local/LA/chart 1.pdf'),common+'local/LA/chart%201.pdf');
  ctx.CHART_DB_URL=my;
  assert.equal(ctx.chartDbUrl('local/LA/chart 1.pdf'),common+'local/LA/chart%201.pdf');
  const charts=await ctx.readLocalPackCharts('LA');
  assert.equal(charts.length,2);
  assert.equal(charts[0].f,'local/LA/new.pdf');
  assert.equal(charts[0].base,common);
  assert.equal(charts[1].title,'Old chart');
  assert.equal(ctx.chartDbUrl(charts[1].f,charts[1].base),th+'local/LA/old.pdf');
  assert.match(APP_JS,/cache\.match\(chartDbUrl\(chart\.f,chart\.base\)\)/);
});

test('country archive import/export round trip when starting in another pack', async () => {
  const config=APP_JS.slice(APP_JS.indexOf('const ANF_SITE='),APP_JS.indexOf('let packCodes='));
  const common='https://spidersqdn.github.io/DataBase/AirNavFlow/charts/';
  const th='https://spidersqdn.github.io/AirNavFlow/charts/';
  const state=new Map(), stores=new Map();
  const absolute=key=>new URL(key,'https://spidersqdn.github.io/AirNavFlow/').href;
  const caches={open:async name=>{
    if(!stores.has(name))stores.set(name,new Map());
    const entries=stores.get(name);
    return {match:async key=>entries.get(absolute(key))?.clone(),
      put:async(key,response)=>entries.set(absolute(key),response.clone()),
      delete:async key=>entries.delete(absolute(key)),
      keys:async()=>Array.from(entries.keys(),url=>({url}))};
  }};
  const ctx={Blob,File,Response,TextDecoder,Uint8Array,URL,caches,window:{caches},CHART_CONF_URL:common,CHART_DB_URL:th,
    packCode:'TH',packCodes:['TH','LA'],visiblePackCodes:['TH'],COUNTRY_DATA_CACHE:'country-db',UMAP_CACHE:'user-maps',
    PACK_ARCHIVE_FORMAT:'AirNavFlow Country Pack',PACK_MANIFEST_LIMIT:4*1024*1024,
    PACK_ARCHIVE_SECTIONS:['database','osm','terrain','enroute'],DATABASE_PARTS:['provinces','airports','airspace'],
    packDataUrl:(code,kind)=>'data/packs/'+code+'/'+kind+'.json',umapKey:id=>'user-maps/'+id+'.pmtiles',
    localStorage:{getItem:key=>state.get(key)??null,setItem:(key,value)=>state.set(key,value),removeItem:key=>state.delete(key)},
    pmtiles:{FileSource:class{constructor(file){this.file=file;}},PMTiles:class{
      constructor(source){this.source=source;}
      async getHeader(){return {tileType:this.source.file.name==='osm.pmtiles'?1:2,maxZoom:this.source.file.name==='osm.pmtiles'?13:10,centerLat:18,centerLon:104};}
    }},
    savePacks:()=>{},switchPack:code=>{ctx.packCode=code;ctx.CHART_DB_URL=common;}
  };
  const helpers=['packCacheSuffix','packSettings','packName','packChartsSite','chartDbUrl','localPackChartBases','mergePackCharts','packArchiveTargets','packChartIndexUrl','packChartFile','safePackChartName','chartPackMetadata','validatePackData','validatePackReference','historicalCacheName','historicalKey','historicalMeta'];
  const local=APP_JS.slice(APP_JS.indexOf('async function readLocalPackCharts('),APP_JS.indexOf('function clearPackChartSlot('));
  const archive=APP_JS.slice(APP_JS.indexOf('async function readPackArchive('),APP_JS.indexOf('function setupPackArchive('));
  vm.runInNewContext(config+'\n'+helpers.map(n=>extractFunction(APP_JS,n)).join('\n')+'\n'+local+'\n'+archive,ctx);
  const parts=[new Blob([JSON.stringify({provinces:{type:'FeatureCollection',features:[]},airports:{airports:[]},airspace:{airspace:[]}})]),
    new Blob(['osm']),new Blob(['terrain']),new Blob(['enroute']),new Blob(['%PDF-synthetic test'])];
  const entries=['database','osm','terrain','enroute','chart'].map((kind,i)=>({kind,size:parts[i].size,...(kind==='chart'?{name:'test.pdf',meta:{title:'Test'}}:{})}));
  const file=new Blob([JSON.stringify({format:ctx.PACK_ARCHIVE_FORMAT,version:1,code:'LA',entries})+'\n',...parts]);
  await ctx.installPackArchive(file,{textContent:''});
  assert.equal(ctx.packCode,'LA');
  assert.equal((await ctx.readLocalPackCharts('LA')).length,1);
  // Export while another country's chart URL is active, with no online chart index.
  ctx.CHART_DB_URL=th;
  const exported=await ctx.makePackArchive('LA',{textContent:''});
  const result=await ctx.readPackArchive(exported);
  assert.equal(result.code,'LA');
  assert.equal(result.sections.size,4);
  assert.equal(await result.charts[0].contents.text(),'%PDF-synthetic test');
  // Geographic MM package contains no aviation database, charts or enroute.
  const reference={format:'AirNavFlow geographic reference',code:'MM',notForNavigation:true,releaseReady:false,
    provinces:{type:'FeatureCollection',features:Array.from({length:15},()=>({type:'Feature',geometry:{type:'Polygon'}}))}};
  const geoParts=[new Blob([JSON.stringify(reference)]),new Blob(['osm']),new Blob(['terrain']),new Blob(['%PDF-synthetic expired'])];
  const geoEntries=['reference','osm','terrain','historical-document'].map((kind,i)=>({kind,size:geoParts[i].size,
    ...(kind==='historical-document'?{name:'MM-ENR2.1-EXPIRED.pdf',expired:true,notForNavigation:true,documentKind:'airspace-source'}:{})}));
  const geoManifest={format:ctx.PACK_ARCHIVE_FORMAT,version:1,scope:'geographic',code:'MM',entries:geoEntries};
  const geo=new Blob([JSON.stringify(geoManifest)+'\n',...geoParts]);
  await ctx.installPackArchive(geo,{textContent:''});
  assert.equal(ctx.packCode,'MM');
  const geoResult=await ctx.readPackArchive(await ctx.makePackArchive('MM',{textContent:''}));
  assert.equal(geoResult.geographic,true);
  assert.equal(geoResult.sections.size,3);
  assert.equal(geoResult.charts.length,0);
  assert.equal(geoResult.historical.length,1);
  assert.equal(geoResult.historical[0].meta.expired,true);
  assert.equal((await ctx.readLocalPackCharts('MM')).length,0);
  assert.equal(state.has('fp-user-maps-bi-MM'),false);
  assert.equal(await (await caches.open('country-db')).match('data/packs/MM/database.json'),undefined);
  await ctx.installPackArchive(geo,{textContent:''});
  await assert.rejects(ctx.readPackArchive(new Blob([JSON.stringify({...geoManifest,code:'TH'})+'\n',...geoParts])));
});

test('MM and LA geographic reference is not an aviation database and caches separately', async () => {
  const config=APP_JS.slice(APP_JS.indexOf('const ANF_SITE='),APP_JS.indexOf('let packCodes='));
  const source=APP_JS.slice(APP_JS.indexOf('async function loadPackReference('),APP_JS.indexOf('function pickDatabaseFiles('));
  const saved=new Map();
  const data={format:'AirNavFlow geographic reference',code:'LA',notForNavigation:true,releaseReady:false,
    provinces:{type:'FeatureCollection',features:Array.from({length:18},()=>({type:'Feature',geometry:{type:'Polygon'}}))},
    airportNamesReference:[{name:'Example',icao:'TEST'}]};
  let online=true;
  const ctx={Response,packCode:'LA',COUNTRY_DATA_CACHE:'country-db',DATABASE_PARTS:['provinces','airports','airspace'],
    packDataUrl:(code,kind)=>code+'/'+kind,storedPackResponse:async(code,kind)=>saved.get(code+'/'+kind)?.clone(),
    caches:{open:async()=>({put:async(key,value)=>saved.set(key,value.clone())})},
    fetch:async()=>{if(!online)throw Error('offline');return {ok:true,json:async()=>data};},refreshCountryLayers:()=>{}};
  const funcs=['packReferenceUrl','packHasOnlineDatabase','validatePackReference','validatePackData'];
  vm.runInNewContext(config+'\n'+funcs.map(n=>extractFunction(APP_JS,n)).join('\n')+'\n'+source,ctx);
  assert.equal(ctx.packReferenceUrl('KH'),'');
  assert.equal(ctx.packHasOnlineDatabase('LA'),false);
  assert.equal((await ctx.countryDatabase('LA'))[0].value.features.length,18);
  assert.equal(await ctx.savePackReference(),true);
  assert.equal(saved.has('LA/reference'),true);
  assert.equal(saved.has('LA/database'),false);
  online=false;
  const result=await ctx.countryDatabase('LA');
  assert.equal(result[0].value.features.length,18);
  assert.equal(result[1].value,null);
  assert.equal(result[2].value,null);
  assert.throws(()=>ctx.validatePackReference('MM',data));
  assert.throws(()=>ctx.validatePackReference('LA',{...data,releaseReady:true}));
});

test('civil airport references are separate from the AIP dataset', async () => {
  const row={iata:'ABC',name:'Example',lat:18,lon:104};
  const calls=[];
  const ctx={fetch:async()=>({ok:true,json:async()=>({source:'OurAirports',notForNavigation:true,countries:{LA:[row,{...row,lat:999}],MM:[],SG:[row]}})}),
    esc:s=>s,aptLayer:{},L:{divIcon:o=>o,marker:(p,o)=>({addTo:()=>({bindPopup:s=>calls.push([p,o,s])})})}};
  vm.runInNewContext(APP_JS.slice(APP_JS.indexOf('async function loadCivilAirportReference('),APP_JS.indexOf('async function refreshCountryLayers(')),ctx);
  assert.equal((await ctx.loadCivilAirportReference('TH')).length,0);
  assert.equal((await ctx.loadCivilAirportReference('SG')).length,1);
  const refs=await ctx.loadCivilAirportReference('LA');
  assert.equal(refs.length,1);
  ctx.drawCivilAirportReference(refs[0]);
  assert.match(calls[0][1].icon.html,/✈ ABC<\/span>/);
  assert.doesNotMatch(calls[0][1].icon.html,/REF/);
  assert.match(calls[0][2],/NOT FOR NAVIGATION/);
  assert.doesNotMatch(extractFunction(APP_JS,'drawCivilAirportReference'),/APX|visibleAirports|drawPackAirport/);
});

test('legacy Malaysia and Singapore selections migrate to combined MS without merging unrelated packs', () => {
  const config=APP_JS.slice(APP_JS.indexOf('const ANF_SITE='),APP_JS.indexOf('function packName('));
  const ctx={localStorage:{getItem:()=>JSON.stringify({codes:['MY','SG','TH','ZZ'],active:'SG',visible:['MY','SG','TH']})}};
  vm.runInNewContext(config+'\nthis.result={packCodes,packCode,visiblePackCodes}',ctx);
  assert.equal(ctx.result.packCode,'MS');
  assert.equal(ctx.result.packCodes.includes('MY'),false);
  assert.equal(ctx.result.packCodes.includes('SG'),false);
  assert.deepEqual(Array.from(ctx.result.visiblePackCodes).sort(),['MS','TH']);
});

test('route table shows Radial/DME instead of MGRS and omits HDG prefix on wind HDG', () => {
  const helpers = ['esc', 'ddmShort', 'mmPad3', 'outputAirport', 'mmRadial', 'wpRouteCoordHtml', 'dist', 'course', 'nearestAirportForPoint'];
  const vtbd = ['VTBD', 'DMK', 'Don Mueang', 'Bangkok', 13.9125, 100.6067, 9];
  const vtbk = ['VTBK', 'KPS', 'Kamphaeng Saen', 'Nakhon Pathom', 14.1017, 99.9175, 33];
  const ctx = {
    R_NM: 3440.065,
    rad: Math.PI / 180,
    deg: 180 / Math.PI,
    APX: { VTBD: vtbd, VTBK: vtbk },
    visibleAirports: [vtbd, vtbk],
    Math,
  };
  vm.runInNewContext(helpers.map(n => extractFunction(APP_JS, n)).join('\n'), ctx);

  const p = { lat: 14.0, lng: 100.8, name: 'WP1', refIcao: '', outputRef: '' };
  const htmlAuto = ctx.wpRouteCoordHtml(p);
  assert.match(htmlAuto, /N14°00\.00'/);
  assert.match(htmlAuto, /E100°48\.00'/);
  assert.match(htmlAuto, /R-\d{3}\/[\d.]+ VTBD/);
  assert.doesNotMatch(htmlAuto, /MGRS/);

  p.outputRef = 'VTBK';
  const htmlOverride = ctx.wpRouteCoordHtml(p);
  assert.match(htmlOverride, /R-\d{3}\/[\d.]+ VTBK/);

  const drawSrc = extractFunction(APP_JS, 'drawLines');
  assert.match(drawSrc, /wpRouteCoordHtml\(p\)/);
  assert.doesNotMatch(drawSrc, /<span class="leg-sub">HDG /);
  assert.match(drawSrc, /<span class="leg-sub">'\+String\(Math\.round\(lg\.wt\.hdg\)%360\)\.padStart\(3,'0'\)\+'° \(/);
});

test('RADIAL / DME REF adjusts both route and off-route waypoints and persists outputRef', () => {
  const makeSelect = () => {
    const el = {
      options: [],
      value: '',
      _innerHTML: '',
      get innerHTML() { return this._innerHTML; },
      set innerHTML(v) { this._innerHTML = v; if (v === '') this.options = []; },
      add(opt) { this.options.push(opt); },
      onchange: null,
    };
    return el;
  };
  const els = {
    outputRef: { hidden: true },
    refScope: makeSelect(),
    refAirport: makeSelect(),
    refStatus: { textContent: '' },
    refSearch: { value: '', oninput: null },
  };
  const storage = {};
  let drawLinesCalls = 0, drawOffCalls = 0;
  const ctx = {
    APX: {
      VTBD: ['VTBD', 'DMK', 'Don Mueang', 'Bangkok', 13.9125, 100.6067, 9],
      VTBK: ['VTBK', 'KPS', 'Kamphaeng Saen', 'Nakhon Pathom', 14.1017, 99.9175, 33],
    },
    pts: [{ lat: 14.0, lng: 100.5, name: 'WP1', outputRef: '' }],
    offRoutePts: [{ lat: 14.2, lng: 100.2, name: 'OFF1', outputRef: '' }],
    OFFROUTE_KEY: 'fp-offroute-v1',
    Option: function(text, value) { return { text, value: String(value), disabled: false, hidden: false, selected: false }; },
    document: { getElementById: id => els[id] },
    localStorage: {
      getItem: k => (k in storage ? storage[k] : null),
      setItem: (k, v) => { storage[k] = String(v); },
    },
    saveRoute: () => {},
    drawLines: () => { drawLinesCalls++; },
    drawOffRouteMarkers: () => { drawOffCalls++; },
    Array, Object, Number, String, JSON, isFinite,
  };
  const helpers = ['refreshOutputRef', 'saveOffRoute', 'loadOffRoute'];
  vm.runInNewContext(helpers.map(n => extractFunction(APP_JS, n)).join('\n'), ctx);

  ctx.refreshOutputRef();
  assert.equal(els.outputRef.hidden, false);
  assert.deepEqual(els.refScope.options.map(o => o.value), ['all', 'route', 'offroute', 'r:0', 'o:0']);
  assert.equal(els.refStatus.textContent, 'AUTO');

  // Apply to all (route + off-route)
  els.refAirport.value = 'VTBK';
  els.refAirport.onchange();
  assert.equal(ctx.pts[0].outputRef, 'VTBK');
  assert.equal(ctx.offRoutePts[0].outputRef, 'VTBK');
  assert.equal(els.refStatus.textContent, 'VTBK');
  assert.equal(drawLinesCalls, 1);

  // Apply only to off-route waypoint
  els.refScope.value = 'o:0';
  els.refScope.onchange();
  els.refAirport.value = 'VTBD';
  els.refAirport.onchange();
  assert.equal(ctx.pts[0].outputRef, 'VTBK');
  assert.equal(ctx.offRoutePts[0].outputRef, 'VTBD');
  assert.equal(els.refStatus.textContent, 'หลายค่า');

  // Verify off-route outputRef survives saveOffRoute -> loadOffRoute
  ctx.offRoutePts = [];
  ctx.loadOffRoute();
  assert.equal(ctx.offRoutePts.length, 1);
  assert.equal(ctx.offRoutePts[0].outputRef, 'VTBD');
  assert.equal(drawOffCalls, 1);
});

test('waypoint editors place RADIAL / DME before LAT / LONG and default to radial mode', () => {
  for (const fn of ['openWaypointEditor', 'openOffRouteEditor', 'openImportedRoutePopup']) {
    const src = extractFunction(APP_JS, fn);
    const radIdx = src.indexOf('>RADIAL / DME<');
    const latIdx = src.indexOf('>LAT / LONG<');
    assert.ok(radIdx > 0 && latIdx > radIdx, `${fn}: RADIAL / DME should appear before LAT / LONG`);
    assert.match(src, /RadBtn" class="active">RADIAL \/ DME</);
    assert.match(src, /var mode='radial'/);
  }
});

test('GAS ?routes=1 lists active saved Garmin routes newest-first and skips expired', () => {
  const gasSrc = fs.readFileSync(path.join(ROOT, 'gas/Code.js'), 'utf8');
  const now = Date.now();
  const propsData = {
    GITHUB_TOKEN: 'secret',
    r_1111: JSON.stringify({ t: 'VTBD 13.91 100.60;WP2 14.00 100.20;VTBK 14.10 99.92|OFF1 14.05 100.30', ts: now - 1000 }),
    r_2222: JSON.stringify({ t: 'VTBS 13.69 100.75;VTCC 18.77 98.96', ts: now - 3600000 }),
    r_3333: JSON.stringify({ t: 'OLD1 13.00 100.00;OLD2 14.00 100.00', ts: now - 8 * 864e5 }),
  };
  const ctx = {
    PropertiesService: { getScriptProperties: () => ({ getProperties: () => propsData }) },
    ContentService: {
      MimeType: { JSON: 'application/json' },
      createTextOutput: s => ({ text: s, setMimeType() { return this; } }),
    },
    Date, Math, JSON, Object, String,
  };
  vm.runInNewContext(gasSrc, ctx);
  const out = ctx.doGet({ parameter: { routes: '1' } });
  const parsed = JSON.parse(out.text);
  assert.equal(parsed.days, 7);
  assert.equal(parsed.max, 50);
  assert.equal(parsed.routes.length, 2);
  assert.equal(parsed.routes[0].code, '1111');
  assert.equal(parsed.routes[0].from, 'VTBD');
  assert.equal(parsed.routes[0].to, 'VTBK');
  assert.equal(parsed.routes[0].pts, 3);
  assert.equal(parsed.routes[0].off, 1);
  assert.equal(parsed.routes[1].code, '2222');
  assert.equal(parsed.routes[1].from, 'VTBS');
  assert.equal(parsed.routes[1].to, 'VTCC');
  assert.equal(parsed.routes[1].off, 0);
  assert.match(extractFunction(APP_JS, 'openGarminCodeList'), /WX_NOAA_PROXY\+'\?routes=1'/);
});

test('parseGarminRouteText parses main route and off-route points from GAS route text', () => {
  const ctx = { Math, String, parseFloat, isFinite };
  vm.runInNewContext(extractFunction(APP_JS, 'parseGarminRouteText'), ctx);
  const res = ctx.parseGarminRouteText('VTBD 13.91250 100.60670;WP2 14.00000 100.20000|OFF1 14.05000 100.30000;BAD 999 999');
  assert.equal(res.route.length, 2);
  assert.equal(res.route[0].name, 'VTBD');
  assert.equal(res.route[0].lat, 13.9125);
  assert.equal(res.route[1].name, 'WP2');
  assert.equal(res.off.length, 1);
  assert.equal(res.off[0].name, 'OFF1');
  assert.equal(res.off[0].lng, 100.3);
  assert.match(extractFunction(APP_JS, 'importGarminCode'), /WX_NOAA_PROXY\+'\?route='\+encodeURIComponent\(code\)/);
});

test('fetchPackChartIndex excludes ENR / enroute / WAC charts from pack catalogues', async () => {
  const storage = {};
  const ctx = {
    packChartsSite: code => (code === 'SG' ? 'https://example.test/SG/charts/' : ''),
    packCacheSuffix: code => (code === 'TH' ? '' : '-' + code),
    CHART_CONF_URL: 'https://example.test/conf/',
    packChartIndexCache: {},
    localStorage: {
      getItem: k => (k in storage ? storage[k] : null),
      setItem: (k, v) => { storage[k] = String(v); },
    },
    fetch: async () => ({
      ok: true,
      json: async () => ({
        charts: [
          { f: 'WSSL.pdf', title: 'WSSL' },
          { f: 'WSSS.pdf', title: 'WSSS' },
          { f: 'ENR-6-ENROUTE-CHART-ICAO.pdf', title: 'ENR-6-ENROUTE-CHART-ICAO' },
          { f: 'ENR-6-WORLD-AERONAUTICAL-CHART-ICAO.pdf', title: 'ENR-6-WORLD-AERONAUTICAL-CHART-ICAO' },
        ],
      }),
    }),
    Array, Promise, JSON, String,
  };
  const fnSrc = APP_JS.slice(APP_JS.indexOf('async function fetchPackChartIndex('), APP_JS.indexOf('function chartDbLoadIndex('));
  vm.runInNewContext(fnSrc, ctx);
  const res = await ctx.fetchPackChartIndex('SG');
  assert.deepEqual(res.map(e => e.f), ['WSSL.pdf', 'WSSS.pdf']);
});

test('builtinMapsForPack includes stitched WAC 1:1M (TH) alongside ENROUTE for Thailand', () => {
  const ctx = { DB_SITE: 'https://spidersqdn.github.io/DataBase/AirNavFlow/' };
  vm.runInNewContext(
    extractFunction(APP_JS, 'packCacheSuffix') + '\n' + extractFunction(APP_JS, 'builtinMapsForPack'),
    ctx
  );
  const th = Array.from(ctx.builtinMapsForPack('TH'), m => ({ ...m }));
  assert.equal(th.length, 2);
  assert.equal(th[0].id, 'aip-enroute');
  assert.equal(th[0].name, 'ENROUTE (TH)');
  assert.equal(th[1].id, 'aip-wac');
  assert.equal(th[1].name, 'WAC 1:1M (TH)');
  assert.equal(th[1].file, 'wac.pmtiles');
  assert.equal(th[1].site, 'https://spidersqdn.github.io/DataBase/AirNavFlow/');
  assert.equal(th[1].bgClear, false);
  assert.equal(th[1].optional, true);
  const ms = Array.from(ctx.builtinMapsForPack('MS'), m => ({ ...m }));
  assert.equal(ms.length, 1);
  assert.equal(ms[0].id, 'aip-enroute-MS');
});

test('sw.js clones index.html before returning, skips Range/chart packs, and scopes cache lookup', async () => {
  const swSrc = fs.readFileSync(path.join(ROOT, 'sw.js'), 'utf8');
  const listeners = {};
  const stores = {
    'fp-charts-db-v1': new Map([['https://spidersqdn.github.io/AirNavFlow/charts/VTBD.pdf', { ok: true, body: 'old-chart' }]]),
  };
  const openStore = name => {
    if (!stores[name]) stores[name] = new Map();
    const m = stores[name];
    return {
      match: async req => m.get(typeof req === 'string' ? req : req.url) || undefined,
      put: async (req, res) => { m.set(typeof req === 'string' ? req : req.url, res); },
    };
  };
  let netCalls = 0;
  const ctx = {
    URL, Promise,
    self: {
      location: { origin: 'https://spidersqdn.github.io' },
      addEventListener: (ev, fn) => { listeners[ev] = fn; },
    },
    caches: {
      open: async name => openStore(name),
      match: async () => { throw new Error('global caches.match should not be used'); },
    },
    fetch: async req => {
      netCalls++;
      let bodyUsed = false;
      const mkRes = () => ({
        ok: true,
        url: req.url,
        clone() {
          if (bodyUsed) throw new TypeError('Response body is already used');
          return mkRes();
        },
        consume() { bodyUsed = true; },
      });
      return mkRes();
    },
  };
  vm.runInNewContext(swSrc, ctx);
  assert.equal(typeof listeners.fetch, 'function');

  // 1) Navigate to index.html: must clone synchronously before caller consumes body
  let navRespP, navWait = [];
  listeners.fetch({
    request: { method: 'GET', mode: 'navigate', url: 'https://spidersqdn.github.io/AirNavFlow/index.html', headers: new Headers() },
    respondWith: p => { navRespP = p; },
    waitUntil: p => { navWait.push(p); },
  });
  const navRes = await navRespP;
  navRes.consume();
  await Promise.all(navWait);
  assert.ok(stores[ctx.APP_CACHE].has('./'));
  assert.ok(stores[ctx.APP_CACHE].has('https://spidersqdn.github.io/AirNavFlow/index.html'));

  // 2) Range requests must bypass SW completely
  let rangeIntercepted = false;
  listeners.fetch({
    request: { method: 'GET', mode: 'cors', url: 'https://spidersqdn.github.io/AirNavFlow/charts/VTBD.pdf', headers: new Headers({ range: 'bytes=0-1023' }) },
    respondWith: () => { rangeIntercepted = true; },
    waitUntil: () => {},
  });
  assert.equal(rangeIntercepted, false);

  // 3) TH and regional pack chart URLs must bypass SW (never hijacked by fp-charts-db-v1)
  for (const u of [
    'https://spidersqdn.github.io/AirNavFlow/charts/VTBD.pdf',
    'https://spidersqdn.github.io/DataBase/AirNavFlow/packs/VN/charts/VVNB.pdf',
  ]) {
    let intercepted = false;
    listeners.fetch({
      request: { method: 'GET', mode: 'cors', url: u, headers: new Headers() },
      respondWith: () => { intercepted = true; },
      waitUntil: () => {},
    });
    assert.equal(intercepted, false, `expected SW bypass for ${u}`);
  }

  // 4) Other same-origin fetches only consult APP_CACHE/LIB_CACHE, not fp-charts-db-v1
  let otherRespP;
  const beforeNet = netCalls;
  listeners.fetch({
    request: { method: 'GET', mode: 'cors', url: 'https://spidersqdn.github.io/AirNavFlow/other.json', headers: new Headers() },
    respondWith: p => { otherRespP = p; },
    waitUntil: () => {},
  });
  await otherRespP;
  assert.equal(netCalls, beforeNet + 1);
});

test('addPt and addPtToRoute return the created waypoint for imported route metadata', () => {
  const ctx = {
    routeActive: 'main',
    pts: [],
    otherPts: [],
    pendingInsertIndex: null,
    Math,
    refresh: () => {},
    geocode: () => {},
    updateInsertModeBanner: () => {},
  };
  vm.runInNewContext(
    extractFunction(APP_JS, 'addPtToRoute') + '\n' + extractFunction(APP_JS, 'addPt'),
    ctx
  );
  const pMain = ctx.addPtToRoute('main', 13.9, 100.6, 'VTBD', 'vtbd', 'base');
  const pAlt = ctx.addPtToRoute('alt', 14.1, 100.7, 'ALT1', '', '');
  assert.equal(pMain.name, 'VTBD');
  assert.equal(pMain.refIcao, 'VTBD');
  assert.equal(ctx.pts[0], pMain);
  assert.equal(pAlt.name, 'ALT1');
  assert.equal(ctx.otherPts[0], pAlt);
});

test('lruGet/lruPut maintains true LRU order and contourSegs caches chains once per parent tile', async () => {
  const ctx = {
    Map, Float32Array, Uint8Array, Promise, Math,
    FT: 0.3048,
    CHART_MOBILE: false,
    contourTiles: new Map(),
    contourGrid: async () => {
      // 2x2 grid with peak in center crossing 500 ft (~152.4 m)
      const g = new Float32Array([0, 0, 0, 0, 300, 0, 0, 0, 0]);
      return { w: 2, h: 2, g };
    },
  };
  vm.runInNewContext(
    extractFunction(APP_JS, 'lruGet') + '\n' +
    extractFunction(APP_JS, 'lruPut') + '\n' +
    extractFunction(APP_JS, 'contourChains') + '\n' +
    extractFunction(APP_JS, 'contourSegs'),
    ctx
  );
  const m = new Map();
  ctx.lruPut(m, 'a', 1, 2);
  ctx.lruPut(m, 'b', 2, 2);
  assert.equal(ctx.lruGet(m, 'a'), 1); // 'a' refreshed -> 'b' is oldest
  ctx.lruPut(m, 'c', 3, 2);
  assert.equal(m.has('a'), true);
  assert.equal(m.has('b'), false);
  assert.equal(m.has('c'), true);

  const res = await ctx.contourSegs(10, 1, 2, 500, 500);
  assert.ok(res && res.levels.length >= 1);
  const lv = res.levels.find(x => x.ft === 500);
  assert.ok(lv && lv.idx && Array.isArray(lv.chains) && lv.chains.length >= 1);
  // Second call returns the exact cached promise
  assert.equal(ctx.contourSegs(10, 1, 2, 500, 500), ctx.contourSegs(10, 1, 2, 500, 500));
});

test('streamToCache streams chunks to Cache Storage without accumulating chunks[] in JS', async () => {
  const stored = new Map();
  const ctx = {
    Number, Date, String, Promise, ReadableStream, Response,
    caches: {
      open: async () => ({
        put: async (url, res) => {
          const buf = await res.arrayBuffer();
          stored.set(url, { bytes: buf.byteLength, savedAt: res.headers.get('x-saved-at') });
        },
      }),
    },
  };
  vm.runInNewContext(extractFunction(APP_JS, 'streamToCache'), ctx);
  const chunks = [new Uint8Array([1, 2, 3, 4]), new Uint8Array([5, 6, 7, 8, 9])];
  let idx = 0;
  const fakeRes = {
    headers: new Headers({ 'content-length': '9' }),
    body: {
      getReader: () => ({
        read: async () => (idx < chunks.length ? { done: false, value: chunks[idx++] } : { done: true }),
        cancel: async () => {},
      }),
    },
  };
  let lastGot = 0;
  await ctx.streamToCache(fakeRes, 'fp-offline-map-v1', 'map/thailand.pmtiles', got => { lastGot = got; });
  assert.equal(lastGot, 9);
  assert.equal(stored.get('map/thailand.pmtiles').bytes, 9);
  assert.ok(Number(stored.get('map/thailand.pmtiles').savedAt) > 0);
});

test('fetchNearestWx stops after the first batch that returns valid WX instead of querying all 6 at once', async () => {
  const queried = [];
  const ctx = {
    Date, Math, Promise, RegExp,
    navigator: { onLine: true },
    WX_TTL: 300000,
    wxNearMem: {},
    visibleAirports: [
      ['VTBL', '', '', '', 14.9, 100.6],
      ['VTBD', '', '', '', 14.95, 100.6],
      ['VTBS', '', '', '', 15.0, 100.6],
      ['VTCC', '', '', '', 15.1, 100.6],
      ['VTBU', '', '', '', 15.2, 100.6],
    ],
    fetchAirportWx: async icao => {
      queried.push(icao);
      if (icao === 'VTBD') return { metar: 'METAR VTBD 120000Z 18005KT CAVOK', taf: '' };
      return { metar: '', taf: '' };
    },
  };
  vm.runInNewContext(
    extractFunction(APP_JS, 'wxNmDist') + '\n' + extractFunction(APP_JS, 'fetchNearestWx'),
    ctx
  );
  const hit = await ctx.fetchNearestWx(['VTBL', '', '', '', 14.9, 100.6]);
  assert.equal(hit.icao, 'VTBD');
  assert.deepEqual(queried, ['VTBD', 'VTBS']); // only first batch of 2 queried, VTCC/VTBU skipped
});

test('Thailand CTR•TMA layer data validates and draws blue TMA solid below CTR dashed', () => {
  const thAirspace = JSON.parse(fs.readFileSync(path.join(ROOT, 'data/packs/TH/airspace.json'), 'utf8'));
  assert.ok(Array.isArray(thAirspace.ctrTma) && thAirspace.ctrTma.length >= 70);
  const ctrs = thAirspace.ctrTma.filter(a => a.kind === 'CTR');
  const tmas = thAirspace.ctrTma.filter(a => a.kind === 'TMA');
  assert.ok(ctrs.length >= 35 && tmas.length >= 30);

  const drawn = [];
  const makeStub = (shape, geom, opts) => ({
    shape, geom, opts, popup: '',
    bindPopup(html) { this.popup = html; return this; },
    addTo(target) { drawn.push({ shape, opts, popup: this.popup, target }); return this; },
  });
  const ctx = {
    Array, Number, Math, Object, Error,
    L: {
      circle: (c, o) => makeStub('circle', c, o),
      polygon: (p, o) => makeStub('polygon', p, o),
    },
    ctrTmaLayer: { name: 'ctrTmaLayer' },
    esc: s => String(s ?? ''),
  };
  vm.runInNewContext(
    extractFunction(APP_JS, 'validatePackData') + '\n' + extractFunction(APP_JS, 'drawCtrTma'),
    ctx
  );

  // Valid Thailand & Singapore packs + backward-compatible pack without ctrTma
  assert.equal(ctx.validatePackData('airspace', thAirspace), thAirspace);
  const sgDb = JSON.parse(fs.readFileSync(path.join(ROOT, 'data/packs/SG/database.review.json'), 'utf8'));
  assert.ok(Array.isArray(sgDb.airspace.ctrTma) && sgDb.airspace.ctrTma.length >= 5);
  assert.equal(ctx.validatePackData('airspace', sgDb.airspace), sgDb.airspace);
  assert.ok(ctx.validatePackData('airspace', { airspace: [] }));
  assert.throws(() => ctx.validatePackData('airspace', {
    airspace: [],
    ctrTma: [{ id: 'BAD', kind: 'ATZ', shape: 'circle', lat: 13.9, lng: 100.6, radiusNM: 5 }],
  }));

  // Draw order: TMAs first (solid blue), then CTRs (dashed blue)
  ctx.drawCtrTma([ctrs[0], tmas[0]]);
  assert.equal(drawn.length, 2);
  assert.equal(drawn[0].opts.color, '#38bdf8');
  assert.equal(drawn[0].opts.dashArray, null);
  assert.equal(drawn[1].opts.color, '#38bdf8');
  assert.equal(drawn[1].opts.dashArray, '7 5');
  assert.ok(drawn[1].popup.includes(ctrs[0].name));
  assert.match(APP_JS, /color:#38bdf8;font-weight:600">CTR•TMA<\/span>':ctrTmaLayer/);
});

