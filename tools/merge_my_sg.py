"""Build MS (MY-SG) from separate reviewed source files without altering them."""
import argparse
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
MIRRORED = {"WSD11", "WSD13", "WSD14", "WSD15", "WSD20", "WSD44", "WSD45"}


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")


def limits(text):
    return re.sub(r"\s+", "", text.upper().replace("WATER", "SEA"))


def same_points(a, b, tolerance):
    # The two sources use different starting vertices and decimal precision.
    def covered(source, target):
        return all(any(max(abs(p[0]-q[0]), abs(p[1]-q[1])) <= tolerance
                       for q in target) for p in source)
    return bool(a and b and covered(a, b) and covered(b, a))


def points(row):
    return list(zip(row[4][::2], row[4][1::2]))


def combine_zones(my, sg, watch=False):
    key = (lambda z: z[1]) if watch else (lambda z: z["id"])
    right = {key(z): z for z in sg}
    kept = []
    mirrored = set()
    for zone in my:
        ident = key(zone)
        other = right.get(ident)
        if watch and zone[0] in ("C", "T") and other is not None and other[0] in ("C", "T"):
            continue
        if ident in MIRRORED and other is not None:
            if watch:
                match = (zone[0] == other[0] and zone[3] == other[3] == "P"
                         and limits(zone[2]) == limits(other[2])
                         and same_points(points(zone), points(other), 0.00015))
            else:
                match = (zone["type"] == other["type"]
                         and zone["shape"] == other["shape"] == "polygon"
                         and limits(zone["limits"]) == limits(other["limits"])
                         and same_points(zone["points"], other["points"], 0.000002))
            if not match:
                raise ValueError(f"Mirrored zone changed; review {ident}")
            mirrored.add(ident)
        else:
            kept.append(zone)
    return kept + sg, mirrored


def merge(my, sg, my_watch, sg_watch):
    zones, removed = combine_zones(my["airspace"]["airspace"], sg["airspace"]["airspace"])
    watch_zones, watch_removed = combine_zones(my_watch["as"], sg_watch["as"], True)
    if removed != watch_removed:
        raise ValueError("Web and Garmin sources disagree on mirrored records")
    def airports(a, b):
        # Prefer SG authority when an ICAO appears in both datasets.
        return list({row[0]: row for row in a + b}.values())
    dates = {"MY": my["effectiveDate"], "SG": sg["effectiveDate"]}
    watch_dates = {"MY": my_watch["v"], "SG": sg_watch["v"]}
    source_airports = my["airports"]
    sg_airports = sg["airports"]
    def merge_ctr_tma(a, b):
        return list({z["id"]: z for z in (a or []) + (b or [])}.values())
    ctr_tma = merge_ctr_tma(my["airspace"].get("ctrTma"), sg["airspace"].get("ctrTma"))
    airspace_out = {
        "airspace": zones,
        "training": my["airspace"].get("training", []) + sg["airspace"].get("training", []),
    }
    if ctr_tma:
        airspace_out["ctrTma"] = ctr_tma
    db = {
        "code": "MS", "name": "ANF-Malaysia & Singapore",
        "effectiveDate": min(dates.values()), "sourceDates": dates,
        "releaseReady": False, "notForNavigation": True,
        "approximateAirspace": sg.get("approximateAirspace", []),
        "omittedAirspace": sg.get("omittedAirspace", []),
        "provinces": {**my["provinces"], "features": my["provinces"]["features"] + sg["provinces"]["features"]},
        "airports": {**source_airports, "airports": airports(source_airports["airports"], sg_airports["airports"])},
        "airspace": airspace_out,
    }
    watch = {
        **sg_watch, "v": min(watch_dates.values()), "sourceDates": watch_dates,
        "ap": airports(my_watch["ap"], sg_watch["ap"]), "as": watch_zones,
        "notForNavigation": True, "airspaceComplete": False,
    }
    return db, watch, removed


GARMIN_MAX_PACK_BYTES = 28000


def _perp_dist(pt, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    if dx == 0.0 and dy == 0.0:
        return ((pt[0] - a[0]) ** 2 + (pt[1] - a[1]) ** 2) ** 0.5
    t = max(0.0, min(1.0, ((pt[0] - a[0]) * dx + (pt[1] - a[1]) * dy) / (dx * dx + dy * dy)))
    return ((pt[0] - (a[0] + t * dx)) ** 2 + (pt[1] - (a[1] + t * dy)) ** 2) ** 0.5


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


def _simplify_ring(pts, max_pts):
    ring = list(pts)
    if len(ring) > 1 and ring[0] == ring[-1]:
        ring.pop()
    if len(ring) <= max_pts:
        return ring
    eps = 0.002
    while eps <= 0.25:
        simp = _rdp(ring + [ring[0]], eps)
        if len(simp) > 1 and simp[0] == simp[-1]:
            simp.pop()
        if 3 <= len(simp) <= max_pts:
            return simp
        eps *= 1.5
    step = len(ring) / float(max_pts)
    return [ring[int(i * step)] for i in range(max_pts)]


def compact_watch_payload(payload, ct_pts=10, prd_pts=14, dec=3):
    """Shrink watch JSON below Garmin Connect IQ -402 NETWORK_RESPONSE_TOO_LARGE limit."""
    out = json.loads(json.dumps(payload))
    for ap in out.get("ap") or []:
        ap[2] = round(float(ap[2]), 4)
        ap[3] = round(float(ap[3]), 4)
    for z in out.get("as") or []:
        z[2] = ""
        d = z[4]
        if z[3] == "P":
            pts = [[float(d[i]), float(d[i + 1])] for i in range(0, len(d), 2)]
            simp = _simplify_ring(pts, ct_pts if z[0] in ("C", "T") else prd_pts)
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
    return out


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("my_db", type=Path)
    parser.add_argument("my_watch", type=Path)
    args = parser.parse_args()
    sg = read(ROOT / "data/packs/SG/database.review.json")
    sg_watch = read(ROOT / "data/garmin/SG.json")
    db, watch, removed = merge(read(args.my_db), sg, read(args.my_watch), sg_watch)
    watch = compact_watch_payload(watch)
    ms_size = len(json.dumps(watch, ensure_ascii=False, separators=(",", ":")).encode("utf-8"))
    assert ms_size <= GARMIN_MAX_PACK_BYTES, f"MS.json too large for Garmin sync: {ms_size} bytes"
    write(ROOT / "data/packs/MS/database.review.json", db)
    write(ROOT / "data/garmin/MS.json", watch)
    index_path = ROOT / "data/garmin/index.json"
    index = read(index_path)
    index["packs"] = [p for p in index["packs"] if p["code"] not in {"MY", "SG", "MS"}]
    index["packs"].append({"code": "MS", "name": "Malaysia & Singapore",
                           "url": "https://spidersqdn.github.io/AirNavFlow/data/garmin/MS.json",
                           "lat": 3.14, "lon": 101.69})
    write(index_path, index)
    print(f"MS: {len(watch['ap'])} AP, {len(watch['as'])} AS, {ms_size} bytes; removed: {sorted(removed)}")


if __name__ == "__main__":
    main()
