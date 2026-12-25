"""Stage the owner-authorized CAAS Singapore chart edition as 1 merged PDF per airport
(excluding ENR enroute charts) with page labels and graticule georeferencing."""
import argparse
import concurrent.futures
import hashlib
import json
import math
import pathlib
import re
import time
import urllib.parse
import urllib.request

import pymupdf

ROOT = pathlib.Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools/singapore_charts.json"
MAX_FILE = 35_000_000
MAX_TOTAL = 185_000_000

SG_ARPS = {
    "WSSS": (1.3592, 103.9894),
    "WSSL": (1.4169, 103.8678),
}
DEG = r"[°ºo]"
PRIME = r"[′'’‘´ʹ]"
GRID_RE = re.compile(rf"^(\d{{1,3}})\s*{DEG}\s*(\d{{1,2}}(?:\.\d+)?)\s*{PRIME}\s*([NSEW])?$", re.I)
SEC_NEXT_RE = re.compile(r'^\d{1,2}(?:\.\d+)?[″"”]|^[″"”]|\'\'')
SKIP_GEO_RE = re.compile(
    r"TABULAR\s+DESCRIPTION|CODING\s+TABLE|WAYPOINT\s+LIST|PATH\s+TERMINATOR|"
    r"NOT\s+TO\s+SCALE|OBSTACLE\s+CHART|PRECISION\s+APPROACH\s+TERRAIN|HOT\s*SPOTS?",
    re.I,
)


def _lsq(pairs):
    n = len(pairs)
    mx = sum(p for p, _ in pairs) / n
    my = sum(v for _, v in pairs) / n
    sxx = sum((p - mx) ** 2 for p, _ in pairs)
    if sxx < 1e-6:
        return None
    a = sum((p - mx) * (v - my) for p, v in pairs) / sxx
    return a, my - a * mx


def _cands(pairs, tol=4.0):
    out, seen = [], set()
    for i in range(len(pairs)):
        for j in range(i + 1, len(pairs)):
            (p1, v1), (p2, v2) = pairs[i], pairs[j]
            if v1 == v2 or abs(p1 - p2) < 10:
                continue
            a = (v2 - v1) / (p2 - p1)
            b = v1 - a * p1
            inl = tuple(k for k, (p, v) in enumerate(pairs) if abs((v - b) / a - p) <= tol)
            if inl in seen or len({pairs[k][1] for k in inl}) < 2:
                continue
            seen.add(inl)
            fit = _lsq([pairs[k] for k in inl])
            if fit:
                ps = [pairs[k][0] for k in inl]
                n_vals = len({round(pairs[k][1], 4) for k in inl})
                out.append(((n_vals, len(inl), max(ps) - min(ps)), fit[0], fit[1]))
    out.sort(key=lambda c: c[0], reverse=True)
    return out[:12]


def _merge_pts(pairs, gap=25.0):
    out = []
    for p, v in sorted(pairs, key=lambda q: (q[1], q[0])):
        if out and out[-1][1] == v and p - out[-1][2] <= gap:
            out[-1][0].append(p)
            out[-1][2] = p
        else:
            out.append([[p], v, p])
    return [(sum(g[0]) / len(g[0]), g[1]) for g in out]


def _extract_grid_labels(words):
    raw_lat, raw_lon, used = [], [], set()
    for i, w in enumerate(words):
        if i in used:
            continue
        t0 = w[4]
        if not (re.match(rf"^\d{{1,3}}{DEG}", t0) or
                (re.match(r"^\d{1,3}$", t0) and i + 1 < len(words) and re.fullmatch(DEG, words[i + 1][4]))):
            continue
        for n in range(4, 0, -1):
            if i + n > len(words):
                continue
            grp = words[i:i + n]
            x0, y0 = min(g[0] for g in grp), min(g[1] for g in grp)
            x1, y1 = max(g[2] for g in grp), max(g[3] for g in grp)
            if (x1 - x0) > 85 or (y1 - y0) > 50:
                continue
            m = GRID_RE.fullmatch("".join(g[4] for g in grp))
            if not m:
                continue
            if i + n < len(words):
                nw = words[i + n]
                if SEC_NEXT_RE.match(nw[4]) and abs(nw[0] - x1) < 35 and abs((nw[1] + nw[3]) / 2 - (y0 + y1) / 2) < 20:
                    used.update(range(i, i + n + 1))
                    break
            deg, mn = int(m.group(1)), float(m.group(2))
            hemi = (m.group(3) or "").upper()
            if mn >= 60:
                continue
            val = deg + mn / 60.0
            if hemi == "S":
                val = -val
            if hemi in ("N", "S") or (not hemi and 0 <= deg <= 4 and len(m.group(1)) <= 2):
                if -2 <= val <= 4:
                    raw_lat.append(((x0, y0, x1, y1), val))
                    used.update(range(i, i + n))
                    break
            elif hemi == "E" or (not hemi and 100 <= deg <= 108):
                if 100 <= val <= 108:
                    raw_lon.append(((x0, y0, x1, y1), val))
                    used.update(range(i, i + n))
                    break
    return raw_lat, raw_lon


def _border_segments(page, boxes):
    def overlaps(rect):
        rx0, ry0, rx1, ry1 = rect
        return any(rx1 >= bx0 and rx0 <= bx1 and ry1 >= by0 and ry0 <= by1 for bx0, by0, bx1, by1 in boxes)

    hs, vs = [], []
    for dr in page.get_cdrawings():
        if not overlaps(dr["rect"]):
            continue
        for it in dr["items"]:
            if it[0] != "l":
                continue
            a, b = it[1], it[2]
            if abs(a[1] - b[1]) < 0.35 and abs(a[0] - b[0]) >= 3:
                hs.append((a[1], min(a[0], b[0]), max(a[0], b[0])))
            elif abs(a[0] - b[0]) < 0.35 and abs(a[1] - b[1]) >= 3:
                vs.append((a[0], min(a[1], b[1]), max(a[1], b[1])))
    return hs, vs


def _snap_tick(c, lo, hi, segs, tol=3.5, reach=25.0):
    hits = []
    for pos, s0, s1 in segs:
        d = abs(pos - c)
        if d <= tol and s0 <= hi + reach and s1 >= lo - reach:
            hits.append((d, s1 - s0, pos))
    if not hits:
        return c
    close = [h for h in hits if h[0] <= 2.0]
    if close:
        close.sort(key=lambda h: (-h[1], h[0]))
        return close[0][2]
    hits.sort(key=lambda h: (h[0], -h[1]))
    return hits[0][2]


def sg_page_geo(page, title="", arp=None):
    """Return (geo, nts) in app-render pixels (long side 2600 px) for a Singapore AIP chart page."""
    text = page.get_text("text")
    if SKIP_GEO_RE.search(title + "\n" + text):
        return None, None
    raw_lat, raw_lon = _extract_grid_labels(page.get_text("words"))
    if not raw_lat or not raw_lon:
        return None, None

    W, H = page.rect.width, page.rect.height
    scale = min(6, 2600 / max(W, H))
    boxes = [(r[0] - 25, r[1] - 25, r[2] + 25, r[3] + 25) for r, _ in raw_lat + raw_lon]
    hs, vs = _border_segments(page, boxes)

    # Orientation 0: north-up (lat along Y, lon along X)
    lat_y = _merge_pts([(_snap_tick((r[1] + r[3]) / 2, r[0], r[2], hs), v) for r, v in raw_lat])
    lon_x = _merge_pts([(_snap_tick((r[0] + r[2]) / 2, r[1], r[3], vs), v) for r, v in raw_lon])
    cy = _cands(lat_y, tol=4.0)
    cx = _cands(lon_x, tol=4.0)
    best_nu = None
    if lat_y:
        cos = math.cos(math.radians(sorted(v for _, v in lat_y)[len(lat_y) // 2]))
        for ny, ay, by in cy:
            for nx, ax, bx in cx:
                if ay >= 0 or ax <= 0:
                    continue
                k = (-ay) / (ax * cos)
                sc = (ny[0] + nx[0], ny[1] + nx[1], ny[2] + nx[2])
                if 0.85 < k < 1.18 and (best_nu is None or sc > best_nu[0]):
                    best_nu = (sc, ay, by, ax, bx)
        if not best_nu and cx and not cy and len({round(v, 4) for _, v in lat_y}) == 1 and cx[0][1] > 0:
            ax, bx = cx[0][1], cx[0][2]
            ay = -ax * cos
            by = lat_y[0][1] - ay * lat_y[0][0]
            best_nu = (cx[0][0], ay, by, ax, bx)
        elif not best_nu and cy and not cx and len({round(v, 4) for _, v in lon_x}) == 1 and cy[0][1] < 0:
            ay, by = cy[0][1], cy[0][2]
            ax = -ay / cos
            bx = lon_x[0][1] - ax * lon_x[0][0]
            best_nu = (cy[0][0], ay, by, ax, bx)

    # Orientation 1: 90-degree rotated chart on portrait page (lat along X, lon along Y)
    best_rot = None
    if not best_nu:
        lat_x = _merge_pts([(_snap_tick((r[0] + r[2]) / 2, r[1], r[3], vs), v) for r, v in raw_lat])
        lon_y = _merge_pts([(_snap_tick((r[1] + r[3]) / 2, r[0], r[2], hs), v) for r, v in raw_lon])
        c_lx = _cands(lat_x, tol=4.0)
        c_ly = _cands(lon_y, tol=4.0)
        if lat_x:
            cos = math.cos(math.radians(sorted(v for _, v in lat_x)[len(lat_x) // 2]))
            for nx, ax, bx in c_lx:
                for ny, ay, by in c_ly:
                    if not ((ax < 0 and ay < 0) or (ax > 0 and ay > 0)):
                        continue
                    k = abs(ax) / (abs(ay) * cos)
                    sc = (nx[0] + ny[0], nx[1] + ny[1], nx[2] + ny[2])
                    if 0.85 < k < 1.18 and (best_rot is None or sc > best_rot[0]):
                        best_rot = (sc, ax, bx, ay, by)

    if best_nu:
        _, ay, by, ax, bx = best_nu
        pts = [(u, v, ay * v * H + by, ax * u * W + bx)
               for u, v in ((0.1, 0.1), (0.9, 0.1), (0.1, 0.9), (0.9, 0.9))]
    elif best_rot:
        _, ax, bx, ay, by = best_rot
        pts = [(u, v, ax * u * W + bx, ay * v * H + by)
               for u, v in ((0.1, 0.1), (0.9, 0.1), (0.1, 0.9), (0.9, 0.9))]
    else:
        return None, None

    lats = [p[2] for p in pts]
    lons = [p[3] for p in pts]
    if not (-3 <= min(lats) < max(lats) <= 6 and 99 <= min(lons) < max(lons) <= 109):
        return None, None
    if arp:
        mid_lat = (min(lats) + max(lats)) / 2
        mid_lon = (min(lons) + max(lons)) / 2
        if abs(mid_lat - arp[0]) > 2.5 or abs(mid_lon - arp[1]) > 2.5:
            return None, None

    geo = [[round(u * W * scale, 1), round(v * H * scale, 1), round(la, 6), round(lo, 6)]
           for u, v, la, lo in pts]
    return geo, None


def _item_title(name, group):
    title = name.removesuffix(".pdf").removeprefix("SG-AD-2-").removeprefix("SG-")
    title = title.replace(group + "-AD-2-" + group + "-", group + "-")
    return title


def _page_label(title, page_idx, total_pages, text):
    short = re.sub(r"^WS[A-Z]{2}-", "", title).replace("_", "/").replace("-", " ")
    if total_pages > 1:
        if page_idx > 0 and re.search(r"TABULAR\s+DESCRIPTION|CODING\s+TABLE|WAYPOINT\s+LIST", text, re.I):
            return f"{short} (Tabular)"
        return f"{short} (p{page_idx + 1})"
    return short


def stage(out, from_dir=None):
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    base = manifest["base"]
    assert base.startswith("https://aim-sg.caas.gov.sg/aim-content/uploads/aip/") and base.endswith("/pdf/")
    out = pathlib.Path(out)
    out.mkdir(parents=True, exist_ok=True)

    # Keep airport groups only (exclude ENR / enroute charts from the CHART box)
    items = [it for it in manifest["charts"] if re.fullmatch(r"WS[A-Z]{2}", str(it.get("group", "")))]
    names = [urllib.parse.unquote(it["f"]) for it in items]
    if len(names) != len(set(names)) or len(names) < 100:
        raise ValueError("Incomplete Singapore airport chart manifest")

    def load_pdf(it):
        name = urllib.parse.unquote(it["f"])
        if not re.fullmatch(r"SG-[A-Za-z0-9_.() -]+\.pdf", name):
            raise ValueError(name)
        title = _item_title(name, it["group"])
        if from_dir is not None:
            for cand in (from_dir / (title + ".pdf"), from_dir / name):
                if cand.is_file():
                    data = cand.read_bytes()
                    break
            else:
                raise FileNotFoundError(f"Missing local SG chart: {title}.pdf")
        else:
            url = base + urllib.parse.quote(name)
            for attempt in range(3):
                try:
                    req = urllib.request.Request(url, headers={"User-Agent": "AirNavFlow chart archive"})
                    with urllib.request.urlopen(req, timeout=60) as response:
                        if urllib.parse.urlsplit(response.url).hostname != "aim-sg.caas.gov.sg":
                            raise ValueError("Unexpected source host")
                        data = response.read(MAX_FILE + 1)
                    break
                except (OSError, ValueError):
                    if attempt == 2:
                        raise
                    time.sleep(2 ** attempt)
        if len(data) > MAX_FILE or len(data) < 1024 or not data.startswith(b"%PDF-") or b"%%EOF" not in data[-2048:]:
            raise ValueError("Invalid PDF: " + name)
        return it["group"], title, data

    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        loaded = list(pool.map(load_pdf, items))

    by_group = {}
    for group, title, data in loaded:
        by_group.setdefault(group, []).append((title, data))

    charts = []
    for icao in sorted(by_group):
        arp = SG_ARPS.get(icao)
        merged = pymupdf.open()
        labels, geo, nts = [], [], []
        for title, data in by_group[icao]:
            with pymupdf.open(stream=data, filetype="pdf") as src:
                n_pages = len(src)
                for pi, pg in enumerate(src):
                    txt = pg.get_text("text")
                    if "INTENTIONALLY BLANK" in txt.upper():
                        continue
                    labels.append(_page_label(title, pi, n_pages, txt))
                    g, n = sg_page_geo(pg, title=title, arp=arp)
                    geo.append(g)
                    nts.append(n)
                    merged.insert_pdf(src, from_page=pi, to_page=pi)
        out_pdf = out / f"{icao}.pdf"
        merged.save(str(out_pdf), garbage=4, deflate=True)
        merged.close()
        raw = out_pdf.read_bytes()
        entry = {
            "f": out_pdf.name,
            "k": f"SG/{out_pdf.name}",
            "title": icao,
            "aip": True,
            "bytes": len(raw),
            "sha256": hashlib.sha256(raw).hexdigest(),
            "pages": len(labels),
            "labels": labels,
            "geo": geo,
            "nts": nts,
            "reviewRequired": True,
        }
        charts.append(entry)
        geo_ok = sum(1 for x in geo if x)
        print(f"  {icao}.pdf: {len(labels)} pages, {geo_ok} georeferenced, {len(raw) / 1e6:.2f} MB")

    size = sum(c["bytes"] for c in charts)
    if size > MAX_TOTAL:
        raise ValueError(f"Singapore charts exceed deploy allocation: {size}")
    (out / "index.json").write_text(json.dumps({
        "source": "CAAS AIM-SG",
        "effectiveDate": manifest["effectiveDate"],
        "publicationDate": manifest["publicationDate"],
        "notForNavigation": True,
        "charts": charts,
    }, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"{len(charts)} Singapore airport PDFs, {size / 1e6:.2f} MB total")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out_dir")
    ap.add_argument("--from-dir", type=pathlib.Path, default=None,
                    help="Optional directory containing already-downloaded CAAS PDFs")
    args = ap.parse_args()
    stage(pathlib.Path(args.out_dir), from_dir=args.from_dir)


if __name__ == "__main__":
    main()
