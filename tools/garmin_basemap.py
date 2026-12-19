"""Build a small vector base map of Thailand for the Garmin watch app (garmin/resources/basemap/).

Source: Natural Earth 1:10m (public domain) GeoJSON from github.com/nvkelso/natural-earth-vector.
Output: one jsonData resource per 2x2 degree cell, so the watch loads only cells near own ship.
Contours: AWS Terrain Tiles (terrarium, z8 ~600 m, Mapzen/SRTM, open data) every 500 ft -> "e": each line
           starts with its level in hundreds of ft, then lat/lon pairs; stored per 1x1 degree in ce_<row>_<col>.json.
Cell JSON: {"c": coast, "b": border, "p": province lines, "v": rivers, "k": lakes, "r": roads,
            "t": [[name, lat1000, lon1000, rank], ...]}; each line = [lat1000, lon1000, lat1000, lon1000, ...].
Run: python3 tools/garmin_basemap.py [cache_dir]   (needs numpy, pillow, contourpy)
"""
import json, math, os, sys, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "garmin", "resources-basemap", "basemap")
BASE = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/"
BBOX = (96.0, 4.0, 108.0, 22.0)          # lon0, lat0, lon1, lat1
CELL = 2                                  # degrees
CELL_E = 1                                # contour cells (smaller: they are the densest layer)
LAYERS = [  # key, file, simplify tolerance (deg), filter
    ("c", "ne_10m_coastline", 0.004, None),
    ("b", "ne_10m_admin_0_boundary_lines_land", 0.004, None),
    ("p", "ne_10m_admin_1_states_provinces_lines", 0.006, lambda p: p.get("ADM0_A3") == "THA"),
    ("v", "ne_10m_rivers_lake_centerlines", 0.006, lambda p: (p.get("scalerank") or 99) <= 9),
    ("k", "ne_10m_lakes", 0.004, None),
    ("r", "ne_10m_roads", 0.006, lambda p: (p.get("scalerank") or 99) <= 7),
]
PLACES = "ne_10m_populated_places_simple"
DEM_Z = 8
DEM_URL = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/%d/%d/%d.png"
LEVELS_FT = list(range(500, 9000, 500))


def tile_xy(lon, lat, z):
    n = 2 ** z
    return (lon + 180) / 360 * n, (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n


def contours(cache):
    """1000 ft contour lines as [(level_kft, [(lon, lat), ...]), ...] from terrarium tiles."""
    import numpy as np, contourpy
    from PIL import Image
    x0, y1 = tile_xy(BBOX[0], BBOX[1], DEM_Z); x1, y0 = tile_xy(BBOX[2], BBOX[3], DEM_Z)
    tx = range(int(x0), int(x1) + 1); ty = range(int(y0), int(y1) + 1)
    dem = np.zeros((len(ty) * 256, len(tx) * 256), dtype=np.float32)
    for j, y in enumerate(ty):
        for i, x in enumerate(tx):
            fn = os.path.join(cache, "t%d_%d_%d.png" % (DEM_Z, x, y))
            if not os.path.exists(fn): urllib.request.urlretrieve(DEM_URL % (DEM_Z, x, y), fn)
            a = np.asarray(Image.open(fn).convert("RGB"), dtype=np.float32)
            dem[j * 256:(j + 1) * 256, i * 256:(i + 1) * 256] = a[..., 0] * 256 + a[..., 1] + a[..., 2] / 256 - 32768
    ft = dem * 3.28084
    k = np.ones(3) / 3   # light smoothing so lines are not jagged
    ft = np.apply_along_axis(lambda r: np.convolve(r, k, "same"), 1, ft)
    ft = np.apply_along_axis(lambda c: np.convolve(c, k, "same"), 0, ft)
    gen = contourpy.contour_generator(z=ft, line_type="Separate")
    n = 2 ** DEM_Z; out = []
    for lv in LEVELS_FT:
        for seg in gen.lines(lv):
            pts = []
            for px, py in seg:
                X = tx[0] + px / 256; Y = ty[0] + py / 256
                pts.append((X / n * 360 - 180, math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * Y / n))))))
            if len(pts) >= 4: out.append((lv // 100, pts))
    return out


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
    if len(pts) > 3 and pts[0][0] == pts[-1][0] and pts[0][1] == pts[-1][1]:   # closed ring: simplify two halves
        m = len(pts) // 2
        return dp(pts[:m + 1], tol)[:-1] + dp(pts[m:], tol)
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


def cell_of(p, size=CELL):
    return (int((p[1] - BBOX[1]) // size), int((p[0] - BBOX[0]) // size))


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
    ecells = {}
    for lv, ln in contours(cache):
        if not any(inside(p) for p in ln): continue
        xs = [p[0] for p in ln]; ys = [p[1] for p in ln]
        if max(xs) - min(xs) < 0.06 and max(ys) - min(ys) < 0.06: continue   # drop small hills (< ~3.5 NM)
        ln = dp(ln, 0.015)
        if len(ln) < 3: continue
        run, cur = [], None
        for i, p in enumerate(ln):
            c = cell_of(p, CELL_E)
            if cur is not None and c != cur:
                run.append(p)
                if len(run) >= 2: ecells.setdefault(cur, []).append((lv, run))
                run = [ln[i - 1]]
            cur = c; run.append(p)
        if cur is not None and len(run) >= 2: ecells.setdefault(cur, []).append((lv, run))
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
    eidx, emax = [], 0
    # contours live in resources-cover/ (left out of the fenix 5/6 lite build, see monkey.jungle)
    OUT_E = os.path.join(ROOT, "garmin", "resources-cover", "contours")
    os.makedirs(OUT_E, exist_ok=True)
    exml = ["<resources>"]
    for (r, c), v in sorted(ecells.items()):
        if not (0 <= r < (BBOX[3] - BBOX[1]) // CELL_E and 0 <= c < (BBOX[2] - BBOX[0]) // CELL_E): continue
        sj = json.dumps([[lv] + [n for p in ln for n in (round(p[1] * 1000), round(p[0] * 1000))] for lv, ln in v],
                        separators=(",", ":"))
        fn = "ce_%d_%d.json" % (r, c)
        with open(os.path.join(OUT_E, fn), "w") as f: f.write(sj)
        exml.append('    <jsonData id="Ce_%d_%d" filename="%s"/>' % (r, c, fn)); eidx.append((r, c))
        total += len(sj); emax = max(emax, len(sj))
    print("contour cells", len(eidx), "max", emax)
    xml.append('</resources>')
    with open(os.path.join(OUT, "basemap.xml"), "w") as f: f.write("\n".join(xml) + "\n")
    exml.append("</resources>")
    with open(os.path.join(OUT_E, "contours.xml"), "w") as f: f.write("\n".join(exml) + "\n")
    src = ["// generated by tools/garmin_basemap.py - do not edit", "import Toybox.Lang;", "",
           "const BM_ON = true;",
           "const BM_LAT0 = %.1f;" % BBOX[1], "const BM_LON0 = %.1f;" % BBOX[0], "const BM_CELL = %d;" % CELL, "",
           "function bmIds() as Dictionary {", "    return {"]
    src += ["        %d => Rez.JsonData.Bm_%d_%d," % (r * 100 + c, r, c) for r, c in idx]
    src += ["    };", "}", ""]
    with open(os.path.join(ROOT, "garmin", "source-basemap", "AnfBaseIds.mc"), "w") as f: f.write("\n".join(src))
    esrc = ["// generated by tools/garmin_basemap.py - do not edit", "import Toybox.Lang;", "",
            "const CE_CELL = %d;" % CELL_E, "", "function ceIds() as Dictionary {", "    return {"]
    esrc += ["        %d => Rez.JsonData.Ce_%d_%d," % (r * 100 + c, r, c) for r, c in eidx]
    esrc += ["    };", "}", ""]
    with open(os.path.join(ROOT, "garmin", "source-cover", "AnfContourIds.mc"), "w") as f: f.write("\n".join(esrc))
    print("cells", len(idx), "bytes", total, "max", max(os.path.getsize(os.path.join(OUT, "bm_%d_%d.json" % k)) for k in idx))


if __name__ == "__main__":
    main()
