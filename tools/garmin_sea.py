"""Build the optional USB TOPO trial in a new directory. Never rewrite the Thailand pack."""
import argparse
import json
import math
from pathlib import Path
import re
import shutil
import tempfile
import time
import urllib.request
import xml.etree.ElementTree as ET

import garmin_basemap as bm

ROOT = Path(bm.ROOT)
REGION = (90, 0, 120, 30)
PLACES = {  # smoke checks, including both sides of Malaysia and Singapore
    "TH": (100.5, 13.75), "MY": (101.69, 3.14), "MY-east": (116.07, 5.98),
    "MM": (96.16, 16.8), "MM-west": (92.9, 20.14), "MM-north": (97.4, 25.4),
    "LA": (102.61, 17.96), "KH": (104.93, 11.56), "VN": (105.85, 21.03),
    "VN-east": (109.19, 12.24), "SG": (103.82, 1.35),
}
COUNTRIES = {"THA", "MYS", "MMR", "LAO", "KHM", "VNM", "SGP"}
MAX_BYTES = 5400  # limits on new cell input, not an estimate of VM heap
MAX_POINTS = 360
MAX_CELLS = 120
LEVELS = range(1000, 20001, 1000)


def fetch(url, dest):
    if dest.is_file():
        return
    part = dest.with_suffix(".part")
    for attempt in range(4):
        try:
            with urllib.request.urlopen(url, timeout=75) as src, part.open("wb") as tmp:
                shutil.copyfileobj(src, tmp)
            part.replace(dest)
            return
        except OSError:
            if attempt == 3:
                raise
            time.sleep(2 ** attempt)


def features(name, cache):
    print(name, flush=True)
    fetch(bm.BASE + name + ".geojson", cache / (name + ".geojson"))
    return bm.load(name, cache)["features"]


def bounds(rc):
    r, c = rc
    x, y = bm.BBOX[0] + c * bm.CELL, bm.BBOX[1] + r * bm.CELL
    return x, y, x + bm.CELL, y + bm.CELL


def selected_cells(cache):
    from shapely.geometry import box, shape
    countries = {}
    for f in features("ne_10m_admin_0_countries", cache):
        code = f["properties"]["ADM0_A3"]
        if code in COUNTRIES:
            countries[code] = shape(f["geometry"])
    if countries.keys() != COUNTRIES:
        raise ValueError("Missing country polygons")
    cells = set()
    for x in range(REGION[0], REGION[2], bm.CELL):
        for y in range(REGION[1], REGION[3], bm.CELL):
            rc = bm.cell_of((x, y))
            if bm.inside((x + 1, y + 1)):
                continue  # all original cells retain their detailed layers
            area = box(*bounds(rc))
            if any(g.intersects(area) for g in countries.values()):
                cells.add(rc)
    if not 0 < len(cells) <= MAX_CELLS:
        raise ValueError(f"Unexpected extension size: {len(cells)}")
    return cells


def elevations(cache, cells):
    """Sample Mapzen Terrarium on a continuous grid, then contour in geographic coordinates."""
    import contourpy
    import numpy as np
    from PIL import Image
    z = 7
    size = 256 * 2 ** z
    def tile(x, y):
        return tuple(int(v) for v in bm.tile_xy(x, y, z))
    # One-pixel halo prevents seams when a cell boundary falls on a tile edge.
    for rc in sorted(cells):
        west, south, east, north = bounds(rc)
        x0, y0 = tile(west - .02, north + .02)
        x1, y1 = tile(east + .02, south - .02)
        dem = np.empty(((y1-y0+1)*256, (x1-x0+1)*256), dtype=np.float32)
        for x in range(x0, x1 + 1):
            for y in range(y0, y1 + 1):
                file = cache / f"t{z}_{x}_{y}.png"
                fetch(bm.DEM_URL % (z, x, y), file)
                with Image.open(file) as image:
                    rgb = np.asarray(image.convert("RGB"), dtype=np.float32)
                a, b = (y-y0)*256, (x-x0)*256
                dem[a:a+256, b:b+256] = rgb[:,:,0]*256 + rgb[:,:,1] + rgb[:,:,2]/256 - 32768
        xs = (x0*256 + np.arange(dem.shape[1]) + .5) * 360 / size - 180
        ys = np.degrees(np.arctan(np.sinh(np.pi * (1 - 2*(y0*256 + np.arange(dem.shape[0]) + .5)/size))))
        gen = contourpy.contour_generator(x=xs, y=ys, z=dem * 3.28084)
        yield rc, (line for ft in LEVELS for line in gen.lines(ft)
                   if len(line) >= 4 and np.ptp(line, axis=0).max() >= .06)


def parts(geom):
    if geom.is_empty:
        return
    if geom.geom_type == "LineString":
        yield geom
    elif hasattr(geom, "geoms"):
        for part in geom.geoms:
            yield from parts(part)


def vectors(cache, cells):
    from shapely.geometry import LineString, box
    from shapely.strtree import STRtree
    areas = [box(*bounds(rc)) for rc in cells]
    index = STRtree(areas)
    data = {rc: {} for rc in cells}
    for key, name, tol, accept in bm.LAYERS:
        for feature in features(name, cache):
            props = feature.get("properties") or {}
            if key == "p":
                if props.get("ADM0_A3") not in COUNTRIES:
                    continue
            elif accept and not accept(props):
                continue
            for coords in bm.lines_of(feature["geometry"]):
                if len(coords) < 2:
                    continue
                geom = LineString(coords)
                for i in index.query(geom, predicate="intersects"):
                    lines = parts(geom.intersection(areas[i]))
                    data[cells[i]].setdefault(key, []).extend(
                        ln.simplify(tol, preserve_topology=False) for ln in lines)
    for feature in features(bm.PLACES, cache):
        p = feature["properties"]
        x, y = feature["geometry"]["coordinates"][:2]
        rc = bm.cell_of((x, y))
        rank = p.get("scalerank")
        if rc in data and rank is not None and rank <= 8:
            name = (p.get("nameascii") or p.get("name") or "")[:14]
            data[rc].setdefault("t", []).append([name, round(y*1000), round(x*1000), rank])
    print("Building overview contours", flush=True)
    for rc, segments in elevations(cache, cells):
        area = box(*bounds(rc))
        data[rc]["e"] = [ln for seg in segments for ln in parts(LineString(seg).intersection(area))]
    return data


def encode(layers):
    """Bound total points, including separate short lines. Prioritize borders and coastline."""
    out = {}
    points = 0
    if layers.get("t"):
        towns = sorted(layers["t"], key=lambda t: t[3])[:12]
        out["t"] = towns
        points += 3 * len(towns)
    for key, share in [("b", .20), ("c", .24), ("v", .10), ("k", .06),
                       ("r", .08), ("p", .06), ("e", .26)]:
        # Carry unused space into the final contour layer.
        available = MAX_POINTS - points if key == "e" else int(MAX_POINTS * share)
        lines = sorted(layers.get(key, []), key=lambda ln: -ln.length)
        for tolerance in (.008, .016, .032, .064):
            kept = []
            cost = 0
            for line in lines:
                flat = [n for x, y, *_ in line.simplify(tolerance, preserve_topology=False).coords
                        for n in (round(y*1000), round(x*1000))]
                if len(flat) < 4 or (len(flat) == 4 and flat[:2] == flat[2:]):
                    continue
                # Charge for each nested array, too.
                cost += 2 + len(flat)//2
                if cost > available:
                    break
                kept.append(flat)
            if cost <= available:
                break
        if kept:
            out[key] = kept
            points += sum(2 + len(ln)//2 for ln in kept)
    raw = json.dumps(out, separators=(",", ":"))
    if len(raw) > MAX_BYTES or points > MAX_POINTS:
        raise ValueError("Cell over budget")
    return raw


def write_project(source, out, extra):
    # Keep lite paths and the original resources intact. Only the full USB build
    # sees the additional IDs. Nothing in garmin-iq uses this output.
    for folder in ("source", "resources", "source-basemap", "resources-basemap",
                   "source-cover", "resources-cover", "source-lite"):
        shutil.copytree(source / folder, out / folder)
    shutil.copy2(source / "manifest.xml", out)
    shutil.copytree(source / "source-basemap", out / "source-region")
    jungle = (source / "monkey.jungle").read_text()
    for setting, replacement in (
        ("base.sourcePath = source;source-basemap;source-cover",
         "base.sourcePath = source;source-region;source-cover"),
        ("base.resourcePath = resources;resources-basemap;resources-cover",
         "base.resourcePath = resources;resources-basemap;resources-cover;resources-region"),
    ):
        if jungle.count(setting) != 1:
            raise ValueError("Review changed jungle paths")
        jungle = jungle.replace(setting, replacement)
    (out / "monkey.jungle").write_text(jungle)
    ids = out / "source-region/AnfBaseIds.mc"
    src = ids.read_text()
    if src.count("    };") != 1 or bm.BBOX != (96, 4, 108, 22) or bm.CELL != 2:
        raise ValueError("Review changed grid")
    keys = set(map(int, re.findall(r"(-?\d+) => Rez.JsonData.Bm_", src)))
    original = len(keys)
    xml = ET.Element("resources")
    folder = out / "resources-region"
    folder.mkdir()
    entries = []
    contour_cells = 0
    sizes = []
    for rc, raw in sorted(extra.items()):
        if raw == "{}":
            continue
        r, c = rc
        key = r*100 + c
        if key in keys:
            raise ValueError(f"Overlapping grid key {key}")
        keys.add(key)
        name = f"Sea_{r+2}_{c+3}"
        file = name.lower() + ".json"
        (folder / file).write_text(raw, encoding="ascii")
        ET.SubElement(xml, "jsonData", id=name, filename=file)
        entries.append(f"        {key} => Rez.JsonData.{name},\n")
        contour_cells += int('"e":' in raw)
        sizes.append(len(raw))
    ET.indent(xml)
    ET.ElementTree(xml).write(folder / "sea.xml", encoding="utf-8")
    ids.write_text(src.replace("    };", "".join(entries) + "    };"))
    for label, pos in PLACES.items():
        r, c = bm.cell_of(pos)
        if r*100 + c not in keys:
            raise ValueError(f"{label} has no vectors at {pos}")
    if not contour_cells:
        raise ValueError("No overview contour data")
    resources = list(out.glob("resources-*/**/*.json"))
    report = dict(original_vectors=original, extra_vectors=len(entries),
                  extra_with_contours=contour_cells, extra_json_bytes=sum(sizes),
                  largest_extra_bytes=max(sizes), map_json_count=len(resources),
                  map_json_bytes=sum(f.stat().st_size for f in resources),
                  checked_locations=list(PLACES))
    print(json.dumps(report, indent=2))
    (out / "sea-report.json").write_text(json.dumps(report, indent=2))
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "build/garmin-sea")
    parser.add_argument("--cache", type=Path, default=ROOT / "build/sea-cache")
    args = parser.parse_args()
    if args.output.exists():
        parser.error("Use a new --output directory")
    args.cache.mkdir(exist_ok=True, parents=True)
    cells = sorted(selected_cells(args.cache))
    print("Extension cells:", len(cells))
    data = vectors(args.cache, cells)
    extra = {rc: encode(d) for rc, d in data.items()}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.output.parent) as tmp:
        out = Path(tmp) / "garmin"
        write_project(ROOT / "garmin", out, extra)
        shutil.copy2(ROOT / "garmin/SEA-TOPO.md", out)
        out.rename(args.output)


if __name__ == "__main__":
    main()
