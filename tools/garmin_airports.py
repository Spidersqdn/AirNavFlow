"""Build data/garmin-airports.json for the Garmin watch app (garmin/).
Sources: Thailand pack JSON + data/AD.txt (freq/navaids) + data/RWY.txt.
Run at deploy (build-map-and-deploy.yml). Output is compact: {"v": date, "ap": [[icao, name, lat, lon, elev, [[key, value], ...]], ...],
"as": [[type P/R/D, id, limits, C|S|P, [lat, lon, rNM] | [lat, lon, rNM, brg1, brg2] | [lat, lon, lat, lon, ...]], ...]}"""
import datetime, json, os, sys
from pathlib import Path

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
pack = Path(root, 'data', 'packs', 'TH')
aps = json.loads((pack / 'airports.json').read_text(encoding='utf-8'))['airports']
zones = json.loads((pack / 'airspace.json').read_text(encoding='utf-8'))['airspace']

def rows(name):
    out = []
    for ln in open(os.path.join(root, 'data', name), encoding='utf-8'):
        ln = ln.strip()
        if ln and not ln.startswith('#'):
            out.append([c.strip() for c in ln.split('|')])
    return out

info = {}
for r in rows('AD.txt'):
    if len(r) >= 3 and r[1].upper() != 'MORSE':
        info.setdefault(r[0].upper(), []).append([r[1], r[2]])
rwy = {}
for r in rows('RWY.txt'):
    if len(r) >= 2:
        rwy.setdefault(r[0].upper(), []).append(r)
for icao, ends in rwy.items():
    txt = []
    for i in range(0, len(ends) - 1, 2):
        a, b = ends[i], ends[i + 1]
        txt.append(a[1] + '/' + b[1] + (' ' + a[3] if len(a) > 3 and a[3] else ''))
    if txt:
        info.setdefault(icao, []).insert(0, ['RWY', ', '.join(txt)])

# Keep the legacy Garmin P/R/D payload and endpoint for existing watch apps.
asp = []
for zone in zones:
    head = [zone['type'], zone['id'], zone['limits']]
    if zone['shape'] in ('circle', 'sector'):
        data = [round(zone['lat'], 4), round(zone['lng'], 4), zone['radiusNM']]
        if zone['shape'] == 'sector':
            data.extend([zone.get('startBearing', 0), zone.get('endBearing', 360)])
        asp.append(head + ['C' if zone['shape'] == 'circle' else 'S', data])
    elif zone.get('points'):
        asp.append(head + ['P', [round(value, 4) for point in zone['points'] for value in point[:2]]])

out, seen = [], set()
for a in aps:
    icao = a[0].upper()
    if icao in seen:
        continue
    seen.add(icao)
    out.append([icao, a[2], round(float(a[4]), 5), round(float(a[5]), 5), int(a[6] or 0), info.get(icao, [])])
dst = os.path.join(root, 'data', 'garmin-airports.json')
json.dump({'v': datetime.date.today().isoformat(), 'ap': out, 'as': asp}, open(dst, 'w', encoding='utf-8'),
          ensure_ascii=False, separators=(',', ':'))
print('garmin-airports.json:', len(out), 'airports,', len(asp), 'airspaces,', os.path.getsize(dst), 'bytes', file=sys.stderr)
