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
  const props = PropertiesService.getScriptProperties();
  const token = props.getProperty('GITHUB_TOKEN');
  if (!token) throw new Error('Add Script property GITHUB_TOKEN first');

  let newest = null;
  GmailApp.search(QUERY, 0, 10).forEach(t => t.getMessages().forEach(m => {
    if (!/rtafbaseopr@gmail\.com/i.test(m.getFrom())) return;
    if (!pickAttachment(m)) return;
    if (!newest || m.getDate() > newest.getDate()) newest = m;
  }));
  if (!newest) { console.log('No NOTAM email in the last 4 days'); return; }

  const id = newest.getId();
  if (props.getProperty('LAST_MSG_ID') === id) { console.log('Already sent: ' + newest.getSubject()); return; }

  const att = pickAttachment(newest);
  const data = {
    subject: newest.getSubject(),
    filename: att.getName(),
    mime: att.getContentType(),
    date: newest.getDate().toISOString(),
    data: Utilities.base64Encode(att.getBytes())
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
  // 422 = the same email is already waiting in the inbox folder
  if (code >= 300 && code !== 422) throw new Error('GitHub ' + code + ': ' + res.getContentText().slice(0, 300));
  props.setProperty('LAST_MSG_ID', id);
  console.log('Sent to GitHub: ' + data.subject + ' / ' + data.filename);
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
  const icao = String((e && e.parameter && e.parameter.icao) || '').toUpperCase().trim();
  const jsonOut = obj => ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
  if (!/^[A-Z0-9]{4}$/.test(icao)) return jsonOut({ error: 'invalid_icao' });

  const cache = CacheService.getScriptCache();
  const key = 'wx_' + icao;
  const hit = cache.get(key);
  if (hit) return ContentService.createTextOutput(hit).setMimeType(ContentService.MimeType.JSON);

  const data = fetchNoaaWx(icao);
  const payload = JSON.stringify(data);
  if (data.metar || data.taf) cache.put(key, payload, 180);
  return ContentService.createTextOutput(payload).setMimeType(ContentService.MimeType.JSON);
}

function fetchNoaaWx(icao) {
  const opts = { muteHttpExceptions: true, headers: { 'User-Agent': 'AirNavFlow/1.0' } };
  let metar = '', taf = '';
  try {
    const res = UrlFetchApp.fetch('https://aviationweather.gov/api/data/metar?ids=' + encodeURIComponent(icao) + '&format=json&taf=true', opts);
    if (res.getResponseCode() === 200) {
      const arr = JSON.parse(res.getContentText() || '[]');
      const item = Array.isArray(arr) ? (arr.find(x => x && String(x.icaoId || '').toUpperCase() === icao) || arr[0]) : null;
      if (item) {
        metar = String(item.rawOb || '').trim();
        taf = String(item.rawTaf || item.rawTAF || '').trim();
      }
    }
  } catch (err) {}
  if (!taf) {
    try {
      const res = UrlFetchApp.fetch('https://aviationweather.gov/api/data/taf?ids=' + encodeURIComponent(icao) + '&format=raw', opts);
      if (res.getResponseCode() === 200) taf = String(res.getContentText() || '').trim();
    } catch (err) {}
  }
  const tgftp = url => {
    try {
      const res = UrlFetchApp.fetch(url, opts);
      if (res.getResponseCode() !== 200) return '';
      const lines = String(res.getContentText() || '').split(/\r?\n/).map(l => l.trim()).filter(Boolean);
      return lines.length > 1 ? lines.slice(1).join(' ') : (lines[0] || '');
    } catch (err) { return ''; }
  };
  if (!metar) metar = tgftp('https://tgftp.nws.noaa.gov/data/observations/metar/stations/' + encodeURIComponent(icao) + '.TXT');
  if (!taf) taf = tgftp('https://tgftp.nws.noaa.gov/data/forecasts/taf/stations/' + encodeURIComponent(icao) + '.TXT');
  return { icao, metar, taf, src: 'NOAA' };
}
