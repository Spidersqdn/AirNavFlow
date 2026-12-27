"""Build Garmin watch app data files at deploy (build-map-and-deploy.yml):
- data/garmin-airports.json (legacy TH endpoint kept for existing .prg builds)
- data/garmin/TH.json       (Thailand country pack in compact Garmin schema)
- data/garmin/index.json    (catalogue of available country packs for multi-pack watch builds)

Sources: Thailand pack JSON + data/AD.txt (freq/navaids) + data/RWY.txt.
Compact pack schema:
  {"v": date, "ap": [[icao, name, lat, lon, elev, [[key, value], ...]], ...],
   "as": [[type P/R/D, id, limits, C|S|P, [lat, lon, rNM] | [lat, lon, rNM, brg1, brg2] | [lat, lon, ...]], ...]}
"""
import datetime
import json
import math
import os
import sys
from pathlib import Path

ANF_BASE = "https://spidersqdn.github.io/AirNavFlow/data/garmin"
DB_PACKS_BASE = "https://spidersqdn.github.io/DataBase/AirNavFlow/packs"

# Country packs published in Spidersqdn/DataBase (add VN, MM, LA, KH here as they launch).
EXTERNAL_PACKS = [
    {
        "code": "MY",
        "name": "Malaysia",
        "url": f"{DB_PACKS_BASE}/MY/garmin.json",
        "lat": 3.14,
        "lon": 101.69,
    },
    {
        "code": "KH",
        "name": "Cambodia",
        "url": f"{DB_PACKS_BASE}/KH/garmin.json",
        "lat": 11.55,
        "lon": 104.92,
    },
    {
        "code": "VN",
        "name": "Vietnam",
        "url": f"{DB_PACKS_BASE}/VN/garmin.json",
        "lat": 16.05,
        "lon": 108.20,
    },
]

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
pack = Path(root, "data", "packs", "TH")
aps = json.loads((pack / "airports.json").read_text(encoding="utf-8"))["airports"]
airspace_doc = json.loads((pack / "airspace.json").read_text(encoding="utf-8"))
zones = airspace_doc["airspace"]
th_ctr_tma = airspace_doc.get("ctrTma") or []


def _perp_dist(pt, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    if dx == 0.0 and dy == 0.0:
        return math.hypot(pt[0] - a[0], pt[1] - a[1])
    t = max(0.0, min(1.0, ((pt[0] - a[0]) * dx + (pt[1] - a[1]) * dy) / (dx * dx + dy * dy)))
    return math.hypot(pt[0] - (a[0] + t * dx), pt[1] - (a[1] + t * dy))


def _rdp(pts, eps):
    if len(pts) <= 2:
        return pts
    max_d, idx = -1.0, 0
    for i in range(1, len(pts) - 1):
        d = _perp_dist(pts[i], pts[0], pts[-1])
        if d > max_d:
            max_d, idx = d, i
    if max_d > eps:
        return _rdp(pts[: idx + 1], eps)[:-1] + _rdp(pts[idx:], eps)
    return [pts[0], pts[-1]]


def simplify_ring(pts, max_pts=24):
    ring = list(pts)
    if len(ring) > 1 and ring[0][0] == ring[-1][0] and ring[0][1] == ring[-1][1]:
        ring.pop()
    if len(ring) <= max_pts:
        return ring
    eps = 0.002
    while eps <= 0.2:
        simp = _rdp(ring + [ring[0]], eps)
        if len(simp) > 1 and simp[0] == simp[-1]:
            simp.pop()
        if 3 <= len(simp) <= max_pts:
            return simp
        eps *= 1.5
    step = len(ring) / float(max_pts)
    return [ring[int(i * step)] for i in range(max_pts)]


def convert_ctr_tma(items, max_pts=24):
    out = []
    for zone in items or []:
        kind = (zone.get("kind") or "").upper()
        if kind not in ("CTR", "TMA"):
            continue
        ztype = "C" if kind == "CTR" else "T"
        head = [ztype, str(zone.get("id") or ""), str(zone.get("limits") or "")]
        if zone.get("shape") == "circle":
            out.append(head + ["C", [round(float(zone["lat"]), 4), round(float(zone["lng"]), 4), round(float(zone["radiusNM"]), 2)]])
        elif zone.get("points"):
            pts = [[float(p[0]), float(p[1])] for p in zone["points"] if len(p) >= 2]
            if len(pts) < 3:
                continue
            simp = simplify_ring(pts, max_pts=max_pts)
            if len(simp) >= 3:
                out.append(head + ["P", [round(v, 4) for p in simp for v in p[:2]]])
    return out


GARMIN_MAX_PACK_BYTES = 28000


def compact_watch_pack(payload, ct_pts=10, prd_pts=14, dec=3, clear_limits=True):
    """Shrink watch JSON below Garmin Connect IQ -402 NETWORK_RESPONSE_TOO_LARGE limit."""
    for ap in payload.get("ap") or []:
        ap[2] = round(float(ap[2]), 4)
        ap[3] = round(float(ap[3]), 4)
    for z in payload.get("as") or []:
        if clear_limits:
            z[2] = ""
        d = z[4]
        if z[3] == "P":
            pts = [[float(d[i]), float(d[i + 1])] for i in range(0, len(d), 2)]
            simp = simplify_ring(pts, max_pts=ct_pts if z[0] in ("C", "T") else prd_pts)
            z[4] = [round(v, dec) for p in simp for v in p]
        elif z[3] == "C":
            z[4] = [round(float(d[0]), dec), round(float(d[1]), dec), round(float(d[2]), 1)]
        elif z[3] == "S":
            z[4] = [
                round(float(d[0]), dec),
                round(float(d[1]), dec),
                round(float(d[2]), 1),
                round(float(d[3]), 1),
                round(float(d[4]), 1),
            ]
    return payload


def rows(name):
    out = []
    with open(os.path.join(root, "data", name), encoding="utf-8") as fh:
        for ln in fh:
            ln = ln.strip()
            if ln and not ln.startswith("#"):
                out.append([c.strip() for c in ln.split("|")])
    return out


info = {}
for r in rows("AD.txt"):
    if len(r) >= 3 and r[1].upper() != "MORSE":
        info.setdefault(r[0].upper(), []).append([r[1], r[2]])
rwy = {}
for r in rows("RWY.txt"):
    if len(r) >= 2:
        rwy.setdefault(r[0].upper(), []).append(r)
for icao, ends in rwy.items():
    txt = []
    for i in range(0, len(ends) - 1, 2):
        a, b = ends[i], ends[i + 1]
        txt.append(a[1] + "/" + b[1] + (" " + a[3] if len(a) > 3 and a[3] else ""))
    if txt:
        info.setdefault(icao, []).insert(0, ["RWY", ", ".join(txt)])

# Keep the legacy Garmin P/R/D payload and endpoint for existing watch apps.
asp = []
for zone in zones:
    head = [zone["type"], zone["id"], zone["limits"]]
    if zone["shape"] in ("circle", "sector"):
        data = [round(zone["lat"], 4), round(zone["lng"], 4), zone["radiusNM"]]
        if zone["shape"] == "sector":
            data.extend([zone.get("startBearing", 0), zone.get("endBearing", 360)])
        asp.append(head + ["C" if zone["shape"] == "circle" else "S", data])
    elif zone.get("points"):
        asp.append(head + ["P", [round(value, 4) for point in zone["points"] for value in point[:2]]])
asp.extend(convert_ctr_tma(th_ctr_tma))

out, seen = [], set()
for a in aps:
    icao = a[0].upper()
    if icao in seen:
        continue
    seen.add(icao)
    out.append([icao, a[2], round(float(a[4]), 5), round(float(a[5]), 5), int(a[6] or 0), info.get(icao, [])])

today = datetime.date.today().isoformat()
th_payload = compact_watch_pack({"v": today, "ap": out, "as": asp})
th_json = json.dumps(th_payload, ensure_ascii=False, separators=(",", ":"))
assert len(th_json.encode("utf-8")) <= GARMIN_MAX_PACK_BYTES, (
    f"TH.json too large for Garmin sync: {len(th_json.encode('utf-8'))} bytes"
)

dst = Path(root, "data", "garmin-airports.json")
dst.write_text(th_json, encoding="utf-8")

garmin_dir = Path(root, "data", "garmin")
garmin_dir.mkdir(parents=True, exist_ok=True)
th_dst = garmin_dir / "TH.json"
th_dst.write_text(th_json, encoding="utf-8")

packs = [
    {
        "code": "TH",
        "name": "Thailand",
        "url": f"{ANF_BASE}/TH.json",
        "lat": 13.75,
        "lon": 100.5,
    },
    *EXTERNAL_PACKS,
]
sg_db = json.loads((Path(root) / 'data/packs/SG/database.review.json').read_text(encoding='utf-8'))
sg_ap = [[a[0], a[2], a[4], a[5], a[6], [['SOURCE', 'CAAS'], ['AIRSPACE', '20/20 ENR5.1; WSR6 APPROX']]] for a in sg_db['airports']['airports']]
sg_as = []
for zone in sg_db['airspace']['airspace']:
    approximate = zone.get('geometryApproximate') is True
    head = [zone['type'], zone['id'] + ('~' if approximate else ''), zone['limits'] + (' APPROX' if approximate else '')]
    if zone['shape'] == 'circle':
        sg_as.append(head + ['C', [zone['lat'], zone['lng'], zone['radiusNM']]])
    elif zone['shape'] == 'sector':
        sg_as.append(head + ['S', [zone['lat'], zone['lng'], zone['radiusNM'], zone['startBearing'], zone['endBearing']]])
    else:
        assert 3 <= len(zone['points']) <= 64, zone['id']
        sg_as.append(head + ['P', [value for point in zone['points'] for value in point]])
assert len(sg_ap) == 2 and len(sg_as) == 20 and not sg_db['omittedAirspace']
sg_as.extend(convert_ctr_tma(sg_db['airspace'].get('ctrTma')))
assert sg_db['approximateAirspace'] == ['WSR6']
sg_payload = {'v': sg_db['effectiveDate'], 'ap': sg_ap, 'as': sg_as, 'notForNavigation': True, 'airspaceComplete': False, 'enr51RecordsComplete': True, 'approximateAirspace': sg_db['approximateAirspace'], 'omittedAirspace': []}
(garmin_dir / 'SG.json').write_text(json.dumps(sg_payload, separators=(',', ':')), encoding='utf-8')
packs.append({'code': 'SG', 'name': 'Singapore', 'url': f'{ANF_BASE}/SG.json', 'lat': 1.35, 'lon': 103.82})
# Myanmar is a dated, incomplete review pack, not an operational AIRAC release.
# Snapshot of DataBase review PR #69; never stamp it with today's date.
mm = json.loads((Path(root) / "data/packs/MM/garmin.review.json").read_text(encoding="utf-8"))
assert mm["releaseReady"] is False and mm["notForNavigation"] is True
assert mm["airspaceComplete"] is False and len(mm["withheldAirspace"]) == 12
mm_prd = [z for z in mm["as"] if z[0] in ("P", "R", "D")]
assert len(mm["ap"]) == 34 and len(mm_prd) == 98
assert len({a[0] for a in mm["ap"]}) == 34
assert not set(mm["withheldAirspace"]) & {z[1].split("-S")[0] for z in mm_prd}
for a in mm["ap"]:
    assert len(a) == 6 and len(a[0]) == 4 and -90 <= a[2] <= 90 and -180 <= a[3] <= 180
    assert all(len(row) == 2 and all(isinstance(x, str) for x in row) for row in a[5])
    a[5].insert(0, ["STATUS", "REVIEW - NOT FOR NAVIGATION"])
    a[5].insert(1, ["LAST REVIEW", mm["lastReviewedAt"]])
for z in mm["as"]:
    assert len(z) == 5 and z[0] in ("P", "R", "D", "C", "T")
    d = z[4]
    if z[3] == "P":
        assert 6 <= len(d) <= 128 and len(d) % 2 == 0
        assert all(-90 <= lat <= 90 and -180 <= lon <= 180 for lat, lon in zip(d[::2], d[1::2]))
    else:
        assert z[3] in ("C", "S") and len(d) == (3 if z[3] == "C" else 5)
        assert -90 <= d[0] <= 90 and -180 <= d[1] <= 180 and d[2] > 0
        assert all(0 <= bearing <= 360 for bearing in d[3:])
    z[2] = "REVIEW: " + z[2]
# Existing Garmin builds use v to detect stale data. Use the actual ENR source
# date, not the future candidate effective date or the review/build date.
mm["v"] = mm["sourcePageDate"]
compact_watch_pack(mm)
mm_json = json.dumps(mm, ensure_ascii=False, separators=(",", ":"))
assert len(mm_json.encode("utf-8")) <= GARMIN_MAX_PACK_BYTES, (
    f"MM.json too large for Garmin sync: {len(mm_json.encode('utf-8'))} bytes"
)
(garmin_dir / "MM.json").write_text(mm_json, encoding="utf-8")
packs.append({"code": "MM", "name": "Myanmar REVIEW", "url": f"{ANF_BASE}/MM.json",
              "lat": 21.0, "lon": 96.0, "notForNavigation": True,
              "lastReviewedAt": mm["lastReviewedAt"], "sourcePageDate": mm["sourcePageDate"]})
index_dst = garmin_dir / "index.json"
index_payload = {"v": today, "packs": packs}
index_dst.write_text(json.dumps(index_payload, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

print(
    f"garmin-airports.json & data/garmin/TH.json: {len(out)} airports, {len(asp)} airspaces, {dst.stat().st_size} bytes; "
    f"index.json: {len(packs)} packs ({index_dst.stat().st_size} bytes)",
    file=sys.stderr,
)
