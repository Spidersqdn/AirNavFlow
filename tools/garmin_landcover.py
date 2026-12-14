"""Build forest + inland-water fill data for the Garmin watch MAP (garmin/resources-cover/landcover/).

Source: ESA WorldCover 10 m 2021 v200 (CC BY 4.0, (c) ESA WorldCover project 2021), read from the public
AWS bucket through its COG overviews (no full download). Sea is removed with Natural Earth 10m land.
Grid: 30 arc-seconds (~0.5 NM) per pixel. A pixel is forest when >= 50 % tree cover/mangrove, water when
>= 50 % permanent water or sea (outside Natural Earth land: Gulf of Thailand, Andaman Sea, SPD 14 DEC 2026). Forest gets a 3x3 majority filter so it is smooth and small.
Output per 1x1 degree cell and level L (0 = 30" for 5 NM, 1 = 1' for 10-20 NM, 2 = 3' for 40 NM):
  lc<L>_<row>_<col>.json = {"g": forest runs, "w": water runs}
  runs = flat [row, col0, len, row, col0, len, ...]; row 0 = south edge of the cell, col 0 = west edge.
Also writes garmin/source-cover/AnfCoverIds.mc. Run: python3 tools/garmin_landcover.py [cache_dir]
(needs numpy, rasterio; network to esa-worldcover.s3.eu-central-1.amazonaws.com + raw.githubusercontent.com)
"""
import json, os, sys, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "garmin", "resources-cover", "landcover")
BBOX = (96, 4, 108, 22)       # lon0, lat0, lon1, lat1 (same as garmin_basemap.py)
N = 120                        # pixels per degree (30", ~0.5 NM)
M = 2                          # mid factor (1')
C = 6                          # coarse factor (3')
WC = ("https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/"
      "ESA_WorldCover_10m_2021_v200_%s%02d%s%03d_Map.tif")
LAND = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_10m_land.geojson"
SUB = 3                        # WorldCover samples per output pixel per axis (~300 m)


def wc_name(lat, lon):
    return WC % ("N" if lat >= 0 else "S", abs(lat), "E" if lon >= 0 else "W", abs(lon))


def fractions():
    """forest and water fraction grids, shape (rows, cols) with row 0 = south."""
    import numpy as np, rasterio
    H = (BBOX[3] - BBOX[1]) * N; W = (BBOX[2] - BBOX[0]) * N
    forest = np.zeros((H, W), np.float32); water = np.zeros((H, W), np.float32)
    os.environ.setdefault("GDAL_DISABLE_READDIR_ON_OPEN", "EMPTY_DIR")
    for lat in range(BBOX[1] - BBOX[1] % 3, BBOX[3], 3):
        for lon in range(BBOX[0] - BBOX[0] % 3, BBOX[2], 3):
            try:
                src = rasterio.open("/vsicurl/" + wc_name(lat, lon))
            except Exception:
                continue                     # tile not published = open sea
            with src:
                n = 3 * N * SUB
                a = src.read(1, out_shape=(n, n))[::-1]          # flip: row 0 = south
            blk = a.reshape(3 * N, SUB, 3 * N, SUB)
            f = ((blk == 10) | (blk == 95)).mean(axis=(1, 3))
            w = (blk == 80).mean(axis=(1, 3))
            for i in range(3 * N):
                r = (lat - BBOX[1]) * N + i
                if not 0 <= r < H: continue
                c0 = (lon - BBOX[0]) * N; ca, cb = max(0, -c0), min(3 * N, W - c0)
                if ca >= cb: continue
                forest[r, c0 + ca:c0 + cb] = f[i, ca:cb]; water[r, c0 + ca:c0 + cb] = w[i, ca:cb]
            print("tile", lat, lon, flush=True)
    return forest, water


def land_mask(cache):
    import numpy as np
    from rasterio import features, transform
    fn = os.path.join(cache, "ne_10m_land.geojson")
    if not os.path.exists(fn): urllib.request.urlretrieve(LAND, fn)
    with open(fn, encoding="utf-8") as f: gj = json.load(f)
    H = (BBOX[3] - BBOX[1]) * N; W = (BBOX[2] - BBOX[0]) * N
    tr = transform.from_bounds(BBOX[0], BBOX[1], BBOX[2], BBOX[3], W, H)
    m = features.rasterize([(ft["geometry"], 1) for ft in gj["features"]], out_shape=(H, W), transform=tr,
                           all_touched=False, dtype="uint8")
    return m[::-1].astype(bool)


def majority3(b):
    import numpy as np
    p = np.pad(b.astype(np.uint8), 1)
    s = sum(p[1 + dy:p.shape[0] - 1 + dy, 1 + dx:p.shape[1] - 1 + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1))
    return s >= 5


def runs(b):
    out = []
    for r in range(b.shape[0]):
        row = b[r]; c = 0; n = len(row)
        while c < n:
            if row[c]:
                s = c
                while c < n and row[c]: c += 1
                out += [r, s, c - s]
            else:
                c += 1
    return out


def main():
    import numpy as np
    cache = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, ".ne-cache")
    os.makedirs(cache, exist_ok=True); os.makedirs(OUT, exist_ok=True)
    forest, water = fractions()
    land = land_mask(cache)
    water = np.where(land, water, 1.0)          # sea counts as water
    wat = water >= 0.5
    fst = majority3(forest >= 0.5) & ~wat
    def coarse(f):
        fc = forest.reshape(forest.shape[0] // f, f, -1, f).mean(axis=(1, 3)) >= 0.5
        wc = water.reshape(water.shape[0] // f, f, -1, f).mean(axis=(1, 3)) >= 0.5
        return fc & ~wc, wc
    fstM, watM = coarse(M)
    fstC, watC = coarse(C)
    for f in os.listdir(OUT): os.remove(os.path.join(OUT, f))
    xml, idx, total, mx = ["<resources>"], [], 0, 0
    for r in range((BBOX[3] - BBOX[1])):
        for c in range((BBOX[2] - BBOX[0])):
            sl = (slice(r * N, (r + 1) * N), slice(c * N, (c + 1) * N))
            sl2 = lambda f: (slice(r * N // f, (r + 1) * N // f), slice(c * N // f, (c + 1) * N // f))
            lv = [{"g": runs(fst[sl]), "w": runs(wat[sl])},
                  {"g": runs(fstM[sl2(M)]), "w": runs(watM[sl2(M)])},
                  {"g": runs(fstC[sl2(C)]), "w": runs(watC[sl2(C)])}]
            ids = []
            for li, d in enumerate(lv):
                d = {k: v for k, v in d.items() if v}
                if not d: ids.append("null"); continue
                s = json.dumps(d, separators=(",", ":"))
                fn = "lc%d_%d_%d.json" % (li, r, c)
                with open(os.path.join(OUT, fn), "w") as f: f.write(s)
                xml.append('    <jsonData id="Lc%d_%d_%d" filename="%s"/>' % (li, r, c, fn))
                ids.append("Rez.JsonData.Lc%d_%d_%d" % (li, r, c)); total += len(s); mx = max(mx, len(s))
            if any(i != "null" for i in ids): idx.append((r, c, ids))
    xml.append("</resources>")
    with open(os.path.join(OUT, "landcover.xml"), "w") as f: f.write("\n".join(xml) + "\n")
    src = ["// generated by tools/garmin_landcover.py - do not edit", "import Toybox.Lang;", "",
           "const LC_CELL = 1;", "const LC_N = %d;" % N, "const LC_M = %d;" % M, "const LC_C = %d;" % C, "const LC_ON = true;", "",
           "// key row*100+col -> [30\" id, 1' id, 3' id] (null = nothing in that level)",
           "function lcIds() as Dictionary {", "    return {"]
    src += ["        %d => [%s]," % (r * 100 + c, ", ".join(ids)) for r, c, ids in idx]
    src += ["    };", "}", ""]
    with open(os.path.join(ROOT, "garmin", "source-cover", "AnfCoverIds.mc"), "w") as f: f.write("\n".join(src))
    print("cells", len(idx), "bytes", total, "max", mx, "forest px", int(fst.sum()), "water px", int(wat.sum()))


if __name__ == "__main__":
    main()
