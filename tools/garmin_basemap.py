"""Build a small vector base map of Thailand for the Garmin watch app (garmin/resources/basemap/).

Source: Natural Earth 1:10m (public domain) GeoJSON from github.com/nvkelso/natural-earth-vector.
Output: one jsonData resource per 2x2 degree cell, so the watch loads only cells near own ship.
Cell JSON: {"c": coast, "b": border, "p": province lines, "v": rivers, "k": lakes, "r": roads,
            "t": [[name, lat1000, lon1000, rank], ...]}; each line = [lat1000, lon1000, lat1000, lon1000, ...].
Run: python3 -I tools/garmin_basemap.py [cache_dir]
"""
import json, math, os, sys, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "garmin", "resources", "basemap")
BASE = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/"
BBOX = (96.0, 4.0, 108.0, 22.0)          # lon0, lat0, lon1, lat1
CELL = 2                                  # degrees
LAYERS = [  # key, file, simplify tolerance (deg), filter
    ("c", "ne_10m_coastline", 0.004, None),
    ("b", "ne_10m_admin_0_boundary_lines_land", 0.004, None),
    ("p", "ne_10m_admin_1_states_provinces_lines", 0.006, lambda p: p.get("ADM0_A3") == "THA"),
    ("v", "ne_10m_rivers_lake_centerlines", 0.006, lambda p: (p.get("scalerank") or 99) <= 9),
    ("k", "ne_10m_lakes", 0.004, None),
    ("r", "ne_10m_roads", 0.006, lambda p: (p.get("scalerank") or 99) <= 7),
]
PLACES = "ne_10m_populated_places_simple"


def load(name, cache):
    path = os.path.join(cache, name + ".geojson")
    if not os.path.exists(path):
        urllib.request.urlretrieve(BASE + name + ".geojson", path)
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def lines_of(geom):
    t, c = geom["type"], geom["coordinates"]
    if t == "LineString": return [c]
    if t == "MultiLineString": return c
    if t == "Polygon": return c
    if t == "MultiPolygon": return [r for p in c for r in p]
    return []


def dp(pts, tol):
    if len(pts) < 3: return pts
    keep = [False] * len(pts); keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        (x1, y1), (x2, y2) = pts[a], pts[b]
        dx, dy = x2 - x1, y2 - y1; L = math.hypot(dx, dy) or 1e-12
        best, idx = 0, -1
        for i in range(a + 1, b):
            d = abs(dy * (pts[i][0] - x1) - dx * (pts[i][1] - y1)) / L
            if d > best: best, idx = d, i
        if best > tol:
            keep[idx] = True; stack += [(a, idx), (idx, b)]
    return [p for p, k in zip(pts, keep) if k]


def inside(p):
    return BBOX[0] <= p[0] <= BBOX[2] and BBOX[1] <= p[1] <= BBOX[3]


def cell_of(p):
    return (int((p[1] - BBOX[1]) // CELL), int((p[0] - BBOX[0]) // CELL))


def main():
    cache = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, ".ne-cache")
    os.makedirs(cache, exist_ok=True); os.makedirs(OUT, exist_ok=True)
    cells = {}
    for key, name, tol, flt in LAYERS:
        for ft in load(name, cache)["features"]:
            if flt and not flt(ft.get("properties") or {}): continue
            for ln in lines_of(ft["geometry"]):
                ln = [p[:2] for p in ln]
                if not any(inside(p) for p in ln): continue
                ln = dp(ln, tol)
                # split into runs per cell; boundary segments go to both cells
                run, cur = [], None
                for i, p in enumerate(ln):
                    c = cell_of(p)
                    if cur is not None and c != cur:
                        run.append(p)
                        if len(run) >= 2: cells.setdefault(cur, {}).setdefault(key, []).append(run)
                        run = [ln[i - 1]]
                    cur = c; run.append(p)
                if cur is not None and len(run) >= 2:
                    cells.setdefault(cur, {}).setdefault(key, []).append(run)
    for ft in load(PLACES, cache)["features"]:
        pr = ft["properties"]; lon, lat = ft["geometry"]["coordinates"][:2]
        if not inside((lon, lat)) or (pr.get("scalerank") or 99) > 8: continue
        nm = (pr.get("nameascii") or pr.get("name") or "")[:14]
        cells.setdefault(cell_of((lon, lat)), {}).setdefault("t", []).append(
            [nm, round(lat * 1000), round(lon * 1000), pr.get("scalerank") or 9])
    for f in os.listdir(OUT): os.remove(os.path.join(OUT, f))
    xml, total, idx = ['<resources>'], 0, []
    for (r, c), d in sorted(cells.items()):
        if not (0 <= r < (BBOX[3] - BBOX[1]) // CELL and 0 <= c < (BBOX[2] - BBOX[0]) // CELL): continue
        out = {}
        for k, v in d.items():
            if k == "t": out[k] = v; continue
            out[k] = [[n for p in ln for n in (round(p[1] * 1000), round(p[0] * 1000))] for ln in v]
        s = json.dumps(out, separators=(",", ":"))
        fn = "bm_%d_%d.json" % (r, c)
        with open(os.path.join(OUT, fn), "w") as f: f.write(s)
        xml.append('    <jsonData id="Bm_%d_%d" filename="%s"/>' % (r, c, fn)); idx.append((r, c)); total += len(s)
    xml.append('</resources>')
    with open(os.path.join(OUT, "basemap.xml"), "w") as f: f.write("\n".join(xml) + "\n")
    src = ["// generated by tools/garmin_basemap.py - do not edit", "import Toybox.Lang;", "",
           "const BM_LAT0 = %.1f;" % BBOX[1], "const BM_LON0 = %.1f;" % BBOX[0], "const BM_CELL = %d;" % CELL, "",
           "function bmIds() as Dictionary {", "    return {"]
    src += ["        %d => Rez.JsonData.Bm_%d_%d," % (r * 100 + c, r, c) for r, c in idx]
    src += ["    };", "}", ""]
    with open(os.path.join(ROOT, "garmin", "source", "AnfBaseIds.mc"), "w") as f: f.write("\n".join(src))
    print("cells", len(idx), "bytes", total, "max", max(os.path.getsize(os.path.join(OUT, "bm_%d_%d.json" % k)) for k in idx))


if __name__ == "__main__":
    main()
