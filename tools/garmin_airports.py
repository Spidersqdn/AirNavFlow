"""Build data/garmin-airports.json for the Garmin watch app (garmin/).
Sources: AP list in index.html (ICAO, name, lat, lon, elev) + data/AD.txt (freq/navaids) + data/RWY.txt.
Run at deploy (build-map-and-deploy.yml). Output is compact: {"v": date, "ap": [[icao, name, lat, lon, elev, [[key, value], ...]], ...],
"as": [[type P/R/D, id, limits, C|S|P, [lat, lon, rNM] | [lat, lon, rNM, brg1, brg2] | [lat, lon, lat, lon, ...]], ...]}"""
import ast, datetime, json, os, re, sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
html = open(os.path.join(root, 'index.html'), encoding='utf-8').read()
m = re.search(r'\nvar AP=\[(.*?)\n\];', html, re.S)
body = re.sub(r'dms\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*\)',
              lambda g: '%.6f' % (float(g[1]) + float(g[2]) / 60 + float(g[3]) / 3600), m.group(1))
aps = ast.literal_eval('[' + body + ']')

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

# Airspace (P/R/D) from AIRSPACES_DB, evaluated with node (JS object literals + dms()/dm()).
asp = []
mm = re.search(r'\nvar AIRSPACES_DB=\[.*?\n\];', html, re.S)
if mm:
    import subprocess
    js = ('function dms(d,m,s){return d+m/60+(s||0)/3600;}function dm(d,m){return d+m/60;}' +
          mm.group(0) + ';process.stdout.write(JSON.stringify(AIRSPACES_DB));')
    for z in json.loads(subprocess.run(['node', '-e', js], capture_output=True, text=True, check=True).stdout):
        r4 = lambda v: round(float(v), 4)
        head = [z.get('type', ''), z.get('id', ''), z.get('limits', '')]
        if z.get('shape') == 'circle':
            asp.append(head + ['C', [r4(z['lat']), r4(z['lng']), float(z['radiusNM'])]])
        elif z.get('shape') == 'sector':
            asp.append(head + ['S', [r4(z['lat']), r4(z['lng']), float(z['radiusNM']),
                                     float(z.get('startBearing', 0)), float(z.get('endBearing', 360))]])
        elif z.get('points'):
            asp.append(head + ['P', [r4(v) for p in z['points'] for v in p[:2]]])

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
