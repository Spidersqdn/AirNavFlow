/**
 * AirNavFlow daily NOTAM (runs in Google Apps Script, no Claude needed).
 * Every hour: finds the newest email from rtafbaseopr@gmail.com with a NOTAM .docx/.pdf,
 * and, if it is new, uploads it to GitHub as notam/inbox/<id>.json. The GitHub workflow
 * "NOTAM import" converts it to notam/NOTAMyyMMMdd.txt + notam/latest.txt.
 * Setup: Project Settings > Script properties > GITHUB_TOKEN = fine-grained token
 * (repo Spidersqdn/AirNavFlow, Contents: Read and write). Then run setup() once.
 * It never sends, changes or deletes email.
 */
const REPO = 'Spidersqdn/AirNavFlow';
const QUERY = 'from:rtafbaseopr@gmail.com subject:NOTAM has:attachment newer_than:4d';

/** Run once: creates the hourly trigger and asks for permission. */
function setup() {
  ScriptApp.getProjectTriggers().forEach(t => ScriptApp.deleteTrigger(t));
  ScriptApp.newTrigger('run').timeBased().everyHours(1).create();
  run();
}

function run() {
  const lock = LockService.getScriptLock();
  if (!lock.tryLock(5000)) { console.log('Another run() is already active'); return; }
  try {
    const props = PropertiesService.getScriptProperties();
    const token = props.getProperty('GITHUB_TOKEN');
    if (!token) throw new Error('Add Script property GITHUB_TOKEN first');

    let newest = null, newestAtt = null;
    GmailApp.search(QUERY, 0, 10).forEach(t => t.getMessages().forEach(m => {
      if (!/rtafbaseopr@gmail\.com/i.test(m.getFrom())) return;
      const att = pickAttachment(m);
      if (!att) return;
      if (!newest || m.getDate() > newest.getDate()) { newest = m; newestAtt = att; }
    }));
    if (!newest || !newestAtt) { console.log('No NOTAM email in the last 4 days'); return; }

    const id = newest.getId();
    if (props.getProperty('LAST_MSG_ID') === id) { console.log('Already sent: ' + newest.getSubject()); return; }

    const data = {
      subject: newest.getSubject(),
      filename: newestAtt.getName(),
      mime: newestAtt.getContentType(),
      date: newest.getDate().toISOString(),
      data: Utilities.base64Encode(newestAtt.getBytes())
    };
    const res = UrlFetchApp.fetch('https://api.github.com/repos/' + REPO + '/contents/notam/inbox/' + id + '.json', {
      method: 'put',
      contentType: 'application/json',
      muteHttpExceptions: true,
      headers: { Authorization: 'Bearer ' + token, Accept: 'application/vnd.github+json' },
      payload: JSON.stringify({
        message: 'NOTAM inbox: ' + data.subject,
        branch: 'main',
        content: Utilities.base64Encode(JSON.stringify(data), Utilities.Charset.UTF_8)
      })
    });
    const code = res.getResponseCode();
    const txt = res.getContentText();
    // 422 with "sha" / "already exists" = the same email is already waiting in the inbox folder
    const alreadyExists = code === 422 && /"sha"|already exists/i.test(txt);
    if (code >= 300 && !alreadyExists) throw new Error('GitHub ' + code + ': ' + txt.slice(0, 300));
    props.setProperty('LAST_MSG_ID', id);
    console.log('Sent to GitHub: ' + data.subject + ' / ' + data.filename);
  } finally {
    lock.releaseLock();
  }
}

function pickAttachment(m) {
  return m.getAttachments().find(a =>
    /\.(docx|pdf)$/i.test(a.getName()) || /wordprocessingml|pdf/i.test(a.getContentType())) || null;
}

/**
 * Optional Web App proxy for NOAA METAR/TAF (?icao=VTBD).
 * Deploy once as Web App (Execute as: Me, Who has access: Anyone) and set WX_NOAA_PROXY in index.html.
 */
function doGet(e) {
  try {
    if (e && e.parameter && e.parameter.routes != null) return routeList();
    if (e && e.parameter && e.parameter.route != null) return routeGet(String(e.parameter.route));
    const icao = String((e && e.parameter && e.parameter.icao) || '').toUpperCase().trim();
    const jsonOut = obj => ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
    if (!/^[A-Z0-9]{4}$/.test(icao)) return jsonOut({ error: 'invalid_icao' });

    const cache = CacheService.getScriptCache();
    const key = 'wx_' + icao;
    const hit = cache.get(key);
    if (hit) return ContentService.createTextOutput(hit).setMimeType(ContentService.MimeType.JSON);

    const data = fetchNoaaWx(icao);
    const payload = JSON.stringify(data);
    cache.put(key, payload, (data.metar || data.taf) ? 180 : 90);
    return ContentService.createTextOutput(payload).setMimeType(ContentService.MimeType.JSON);
  } catch (err) {
    console.warn('doGet error:', err);
    return routeJson({ error: 'internal' });
  }
}

function fetchNoaaWx(icao) {
  const opts = { muteHttpExceptions: true, headers: { 'User-Agent': 'AirNavFlow/1.0' } };
  const enc = encodeURIComponent(icao);
  let metar = '', taf = '';
  try {
    const res = UrlFetchApp.fetch('https://aviationweather.gov/api/data/metar?ids=' + enc + '&format=json&taf=true', opts);
    if (res.getResponseCode() === 200) {
      const arr = JSON.parse(res.getContentText() || '[]');
      const item = Array.isArray(arr) ? (arr.find(x => x && String(x.icaoId || '').toUpperCase() === icao) || arr[0]) : null;
      if (item) {
        metar = String(item.rawOb || '').trim();
        taf = String(item.rawTaf || item.rawTAF || '').trim();
      }
    }
  } catch (err) { console.warn('AWC metar err:', err); }
  const parseTgftp = res => {
    if (!res || res.getResponseCode() !== 200) return '';
    const lines = String(res.getContentText() || '').split(/\r?\n/).map(l => l.trim()).filter(Boolean);
    return lines.length > 1 ? lines.slice(1).join(' ') : (lines[0] || '');
  };
  const reqs = [];
  const tags = [];
  if (!taf) {
    reqs.push(Object.assign({ url: 'https://aviationweather.gov/api/data/taf?ids=' + enc + '&format=raw' }, opts));
    tags.push('awc_taf');
  }
  if (!metar) {
    reqs.push(Object.assign({ url: 'https://tgftp.nws.noaa.gov/data/observations/metar/stations/' + enc + '.TXT' }, opts));
    tags.push('tg_metar');
  }
  if (!taf) {
    reqs.push(Object.assign({ url: 'https://tgftp.nws.noaa.gov/data/forecasts/taf/stations/' + enc + '.TXT' }, opts));
    tags.push('tg_taf');
  }
  if (reqs.length) {
    try {
      const results = UrlFetchApp.fetchAll(reqs);
      for (let i = 0; i < tags.length; i++) {
        const res = results[i];
        if (tags[i] === 'awc_taf' && !taf && res && res.getResponseCode() === 200) {
          taf = String(res.getContentText() || '').trim();
        } else if (tags[i] === 'tg_metar' && !metar) {
          metar = parseTgftp(res);
        } else if (tags[i] === 'tg_taf' && !taf) {
          taf = parseTgftp(res);
        }
      }
    } catch (err) { console.warn('WX fallback fetchAll err:', err); }
  }
  return { icao, metar, taf, src: 'NOAA' };
}

/**
 * GARMIN code: the web app (EXPORT > GARMIN) posts the route text for the AirNavFlow watch app and gets a
 * 4-digit code; the watch (Hold UP > IMPORT ROUTE) asks ?route=<code> through the paired phone.
 * Stored in Script properties as r_<code> = {"t": route text, "ts": ms}; kept 7 days, oldest dropped first when
 * there are 50 routes or they pass ROUTE_MAX_BYTES (~400 KB). No login on either side.
 */
const ROUTE_DAYS = 7;
const ROUTE_RE = /^[\x21-\x7E]{1,15} -?\d{1,2}(\.\d+)? -?\d{1,3}(\.\d+)?(;[\x21-\x7E]{1,15} -?\d{1,2}(\.\d+)? -?\d{1,3}(\.\d+)?)*$/;

function routeJson(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}

function routeValid(t) {
  if (typeof t !== 'string' || t.length < 5 || t.length > 8000) return false;
  const parts = t.split('|');
  if (parts.length > 2) return false;
  return parts.every(p => ROUTE_RE.test(p));
}

// Script properties hold ~500 KB in total [Unverified: Apps Script quota]; keep routes under ROUTE_MAX_BYTES
// (rest stays free for GITHUB_TOKEN etc.). Drops routes older than 7 days, then the oldest until the new one fits.
const ROUTE_MAX_BYTES = 400000;
const ROUTE_MAX_COUNT = 50;     // SPD 13 DEC 2026: keep at most 50 routes

function routeClean(props, need) {
  const all = props.getProperties();
  const old = Date.now() - ROUTE_DAYS * 864e5;
  const list = [];
  Object.keys(all).forEach(k => {
    if (k.indexOf('r_') !== 0) return;
    let ts = 0;
    try { ts = JSON.parse(all[k]).ts || 0; } catch (err) {}
    if (ts < old) props.deleteProperty(k);
    else list.push({ k: k, ts: ts, n: k.length + all[k].length });
  });
  list.sort((a, b) => a.ts - b.ts);
  let bytes = list.reduce((t, x) => t + x.n, 0);
  while (list.length && (bytes + need > ROUTE_MAX_BYTES || list.length >= ROUTE_MAX_COUNT)) {
    const x = list.shift();
    props.deleteProperty(x.k);
    bytes -= x.n;
  }
  return list;
}

function routeOldest(props) {
  const all = props.getProperties();
  let best = null, bts = Infinity;
  Object.keys(all).forEach(k => {
    if (k.indexOf('r_') !== 0) return;
    let ts = 0;
    try { ts = JSON.parse(all[k]).ts || 0; } catch (err) {}
    if (ts < bts) { bts = ts; best = k; }
  });
  if (best) props.deleteProperty(best);
  return !!best;
}

function doPost(e) {
  let body = {};
  try { body = JSON.parse((e && e.postData && e.postData.contents) || '{}'); } catch (err) {}
  const t = String(body.t || '');
  if (!routeValid(t)) return routeJson({ error: 'invalid_route' });
  const val = JSON.stringify({ t: t, ts: Date.now() });
  if (val.length > 8800) return routeJson({ error: 'route_too_large' });
  const lock = LockService.getScriptLock();
  if (!lock.tryLock(10000)) return routeJson({ error: 'busy' });
  try {
    const props = PropertiesService.getScriptProperties();
    routeClean(props, val.length + 6);
    let code = '';
    for (let i = 0; i < 50 && !code; i++) {
      const c = String(1000 + Math.floor(Math.random() * 9000));
      if (props.getProperty('r_' + c) == null) code = c;
    }
    if (!code) return routeJson({ error: 'full' });
    for (let i = 0; ; i++) {          // quota still hit (other properties grew): drop oldest and retry
      try { props.setProperty('r_' + code, val); break; }
      catch (err) {
        const quotaErr = /quota|limit|size|space|exceed/i.test(String(err));
        if (!quotaErr || i >= 10 || !routeOldest(props)) return routeJson({ error: 'storage_error' });
      }
    }
    return routeJson({ code: code, days: ROUTE_DAYS });
  } finally {
    lock.releaseLock();
  }
}

function routeGet(code) {
  if (!/^\d{4}$/.test(code)) return routeJson({ error: 'invalid_code' });
  const v = PropertiesService.getScriptProperties().getProperty('r_' + code);
  if (!v) return routeJson({ error: 'not_found' });
  let o = {};
  try { o = JSON.parse(v); } catch (err) {}
  if (!o.t || o.ts < Date.now() - ROUTE_DAYS * 864e5) return routeJson({ error: 'not_found' });
  return routeJson({ route: o.t });
}

function routeList() {
  const props = PropertiesService.getScriptProperties();
  const all = props.getProperties();
  const now = Date.now();
  const ttl = ROUTE_DAYS * 864e5;
  const list = [];
  Object.keys(all).forEach(k => {
    if (!/^r_\d{4}$/.test(k)) return;
    let o = {};
    try { o = JSON.parse(all[k]); } catch (err) { return; }
    if (!o.t || !o.ts || o.ts < now - ttl) return;
    const parts = String(o.t).split('|');
    const main = parts[0] ? parts[0].split(';').filter(Boolean) : [];
    const off = parts[1] ? parts[1].split(';').filter(Boolean) : [];
    const nm = s => String(s || '').trim().split(/\s+/)[0] || '';
    list.push({
      code: k.slice(2),
      from: nm(main[0]),
      to: nm(main[main.length - 1]),
      pts: main.length,
      off: off.length,
      ts: o.ts,
      exp: o.ts + ttl
    });
  });
  list.sort((a, b) => b.ts - a.ts);
  return routeJson({ routes: list, days: ROUTE_DAYS, max: ROUTE_MAX_COUNT });
}
