"""Build data/garmin-airports.json for the Garmin watch app (garmin/).
Sources: AP list in index.html (ICAO, name, lat, lon, elev) + data/AD.txt (freq/navaids) + data/RWY.txt.
Run at deploy (build-map-and-deploy.yml). Output is compact: {"v": date, "ap": [[icao, name, lat, lon, elev, [[key, value], ...]], ...]}"""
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

out, seen = [], set()
for a in aps:
    icao = a[0].upper()
    if icao in seen:
        continue
    seen.add(icao)
    out.append([icao, a[2], round(float(a[4]), 5), round(float(a[5]), 5), int(a[6] or 0), info.get(icao, [])])
dst = os.path.join(root, 'data', 'garmin-airports.json')
json.dump({'v': datetime.date.today().isoformat(), 'ap': out}, open(dst, 'w', encoding='utf-8'),
          ensure_ascii=False, separators=(',', ':'))
print('garmin-airports.json:', len(out), 'airports,', os.path.getsize(dst), 'bytes', file=sys.stderr)
