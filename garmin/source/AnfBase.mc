// Own vector base map for the MAP page (Natural Earth 1:10m, built by tools/garmin_basemap.py).
// Data = jsonData resources, one per 2x2 degree cell (Rez.JsonData.Bm_<row>_<col>), coords in 1/1000 deg.
// Only the 2x2 block of cells around own ship is kept in memory.
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;

class AnfBase {
    private var mCells = {};    // key row*100+col -> Dictionary (or false when the cell has no data)
    private var mIds = null;
    private var mECells = {};   // contour cells (1x1 degree), same key scheme
    private var mEIds = null;
    private var mLCells = {};   // forest/water cells (1x1 degree), same key scheme
    private var mLIds = null;
    private var mLLevel = -1;   // detail level of the cached cover cells (0 = 30", 1 = 1', 2 = 3')
    // reused fill polygon (no allocation per run)
    private var mQ as Array<Graphics.Point2D> = [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]] as Array<Graphics.Point2D>;
    private var mLoads = 0;     // cap new WatchUi.loadResource calls per frame
    private var mOps = 0;       // instruction-budget guard against VM watchdog
    private var mDeadline = 0;  // wall-clock ms deadline per frame against VM watchdog

    private const MAX_LOADS = 1;
    private const MAX_CE_OPS = 800;
    private const MAX_BM_OPS = 1500;
    private const MAX_LC_OPS = 900;    // <= 300 fills per frame
    // Minimum free heap required before WatchUi.loadResource (OOM is fatal and cannot be caught).
    private const MIN_FREE_BM = 55000;
    private const MIN_FREE_LC = 65000;
    private const MIN_FREE_CE = 95000;

    function initialize() {
        mIds = bmIds();
        mEIds = ceIds();
        mLIds = lcIds();
    }

    function beginFrame(budgetMs as Number) as Void {
        mLoads = 0;
        mDeadline = System.getTimer() + budgetMs;
    }

    private function overTime() as Boolean {
        return System.getTimer() - mDeadline >= 0;
    }

    // Evict cached layers in priority order (landcover -> contours -> basemap) before loadResource().
    private function ensureFreeMem(need as Number, kind as Number) as Boolean {
        var free = System.getSystemStats().freeMemory;
        if (free >= need) { return true; }
        if (mLCells.size() > 0) {
            mLCells = {};
            free = System.getSystemStats().freeMemory;
            if (free >= need) { return true; }
        }
        if (kind != 2 && mECells.size() > 0) {
            mECells = {};
            free = System.getSystemStats().freeMemory;
            if (free >= need) { return true; }
        }
        if (kind == 0 && mCells.size() > 0) {
            mCells = {};
            free = System.getSystemStats().freeMemory;
        }
        return free >= need;
    }

    private function lcell(key as Number, lv as Number) {
        var c = mLCells.get(key);
        if (c != null) { return c; }
        var ids = mLIds.get(key);
        var id = ids == null ? null : (ids as Array)[lv];
        if (id == null) {
            mLCells.put(key, false);
            return false;
        }
        if (mLoads >= MAX_LOADS || overTime()) { return false; }
        if (!ensureFreeMem(MIN_FREE_LC, 2)) { return false; }
        mLoads += 1;
        try {
            c = WatchUi.loadResource(id);
            mLCells.put(key, c);
            return c;
        } catch (ex) {
            mLCells = {};
            return false;
        }
    }

    // Forest (green) + inland water (blue) fills from ESA WorldCover (tools/garmin_landcover.py).
    // Call BEFORE draw() so contours, rivers, airspace and airports stay on top. Not in night mode, not at 80 NM.
    function drawCover(dc as Graphics.Dc, cx as Number, cy as Number, kx as Numeric, ky as Numeric,
                       lat as Numeric, lon as Numeric, rng as Number) as Void {
        if (!gCover || gNight || rng > 40) {   // 80 NM view is wider than the 2x2 cells kept in memory
            mLCells = {};
            mLLevel = -1;
            return;
        }
        var lv = rng <= 5 ? 0 : (rng <= 20 ? 1 : 2);   // 30" at 5 NM, 1' at 10-20 NM, 3' at 40 NM
        if (lv != mLLevel) {
            mLCells = {};
            mLLevel = lv;
        }
        var fr = (lat - BM_LAT0) / LC_CELL;
        var fc = (lon - BM_LON0) / LC_CELL;
        var cr = Math.floor(fr).toNumber();
        var cc = Math.floor(fc).toNumber();
        var dr = (fr - cr) < 0.5 ? -1 : 1;
        var dc1 = (fc - cc) < 0.5 ? -1 : 1;
        var rows = [cr, cr, cr + dr, cr + dr];
        var cols = [cc, cc + dc1, cc, cc + dc1];
        var keys = [rows[0] * 100 + cols[0], rows[1] * 100 + cols[1],
                    rows[2] * 100 + cols[2], rows[3] * 100 + cols[3]];
        keepOnly(mLCells, keys);

        var half = rng / 54.0 + 0.04;
        var cosLat = ky > 0 ? kx.toFloat() / ky.toFloat() : 1.0;
        if (cosLat < 0.1) { cosLat = 0.1; }
        var halfLon = half / cosLat;
        var lat1000 = lat * 1000.0;
        var lon1000 = lon * 1000.0;
        var minLat = (lat1000 - half * 1000.0).toFloat();
        var maxLat = (lat1000 + half * 1000.0).toFloat();
        var minLon = (lon1000 - halfLon * 1000.0).toFloat();
        var maxLon = (lon1000 + halfLon * 1000.0).toFloat();
        var sx = kx / 1000.0;
        var sy = ky / 1000.0;
        var ax = (sx * gMapCos).toFloat();
        var bx = (-sy * gMapSin).toFloat();
        var ay = (-sx * gMapSin).toFloat();
        var by = (-sy * gMapCos).toFloat();
        var ox = (cx - lon1000 * ax - lat1000 * bx).toFloat();
        var oy = (cy - lon1000 * ay - lat1000 * by).toFloat();

        var n = lv == 0 ? LC_N : (lv == 1 ? LC_N / LC_M : LC_N / LC_C);
        var step = 1000.0 * LC_CELL / n;
        var paperDay = gPaper && !gNight;
        mOps = 0;
        for (var pass = 0; pass < 2; pass++) {          // forest first, water/sea on top
            var key = pass == 0 ? "g" : "w";
            if (paperDay) {
                dc.setColor(pass == 0 ? 0xAAFFAA : 0x55AAFF, Graphics.COLOR_TRANSPARENT);
            } else {
                dc.setColor(pass == 0 ? 0x005500 : 0x0055AA, Graphics.COLOR_TRANSPARENT);
            }
            for (var k = 0; k < 4; k++) {
                if (mOps >= MAX_LC_OPS || overTime()) { break; }
                var laCell = (BM_LAT0 + rows[k] * LC_CELL) * 1000.0;
                var loCell = (BM_LON0 + cols[k] * LC_CELL) * 1000.0;
                if (laCell > maxLat || laCell + 1000.0 * LC_CELL < minLat) { continue; }
                if (loCell > maxLon || loCell + 1000.0 * LC_CELL < minLon) { continue; }
                var d = lcell(keys[k], lv);
                if (d == false || d == null) { continue; }
                var ao = (d as Dictionary).get(key);
                if (ao == null) { continue; }
                var a = ao as Array<Number>;
                var rLo = ((minLat - laCell) / step).toNumber() - 1;
                var rHi = ((maxLat - laCell) / step).toNumber() + 1;
                var na = a.size();
                for (var i = 0; i + 2 < na; i += 3) {
                    var r = a[i];
                    if (r < rLo) {
                        mOps += 1;
                        if (mOps >= MAX_LC_OPS || ((mOps & 31) == 0 && overTime())) { break; }
                        continue;
                    }
                    if (r > rHi) { break; }                    // runs are sorted by row
                    var la0 = laCell + r * step;
                    var la1 = la0 + step;
                    var lo0 = loCell + a[i + 1] * step;
                    var lo1 = lo0 + a[i + 2] * step;
                    if (lo1 < minLon || lo0 > maxLon) {
                        mOps += 1;
                        if (mOps >= MAX_LC_OPS || ((mOps & 31) == 0 && overTime())) { break; }
                        continue;
                    }
                    var q = mQ;
                    var p0 = q[0]; var p1 = q[1]; var p2 = q[2]; var p3 = q[3];
                    p0[0] = ox + lo0 * ax + la0 * bx; p0[1] = oy + lo0 * ay + la0 * by;
                    p1[0] = ox + lo1 * ax + la0 * bx; p1[1] = oy + lo1 * ay + la0 * by;
                    p2[0] = ox + lo1 * ax + la1 * bx; p2[1] = oy + lo1 * ay + la1 * by;
                    p3[0] = ox + lo0 * ax + la1 * bx; p3[1] = oy + lo0 * ay + la1 * by;
                    dc.fillPolygon(q);
                    mOps += 3;
                    if (mOps >= MAX_LC_OPS || ((mOps & 31) == 0 && overTime())) { break; }
                }
            }
        }
    }

    private function ecell(key as Number) {
        var c = mECells.get(key);
        if (c != null) { return c; }
        var id = mEIds.get(key);
        if (id == null) {
            mECells.put(key, false);
            return false;
        }
        if (mLoads >= MAX_LOADS || overTime()) { return false; }
        if (!ensureFreeMem(MIN_FREE_CE, 1)) { return false; }
        mLoads += 1;
        try {
            c = WatchUi.loadResource(id);
            mECells.put(key, c);
            return c;
        } catch (ex) {
            mECells = {};
            return false;
        }
    }

    private function cell(key as Number) {
        var c = mCells.get(key);
        if (c != null) { return c; }
        var id = mIds.get(key);
        if (id == null) {
            mCells.put(key, false);
            return false;
        }
        if (mLoads >= MAX_LOADS || overTime()) { return false; }
        if (!ensureFreeMem(MIN_FREE_BM, 0)) { return false; }
        mLoads += 1;
        try {
            c = WatchUi.loadResource(id);
            mCells.put(key, c);
            return c;
        } catch (ex) {
            mLCells = {};
            mECells = {};
            return false;
        }
    }

    private function keepOnly(cache as Dictionary, keys as Array) as Void {
        var old = cache.keys();
        for (var i = 0; i < old.size(); i++) {
            if (keys.indexOf(old[i]) < 0) { cache.remove(old[i]); }
        }
    }

    private var mVMinLat as Float = 0.0;
    private var mVMaxLat as Float = 0.0;
    private var mVMinLon as Float = 0.0;
    private var mVMaxLon as Float = 0.0;
    private var mVOx as Float = 0.0;
    private var mVOy as Float = 0.0;
    private var mVAx as Float = 0.0;
    private var mVBx as Float = 0.0;
    private var mVAy as Float = 0.0;
    private var mVBy as Float = 0.0;

    // 500 ft contours (level in hundreds of ft). 500 ft lines only up to 20 NM range, 1000 ft up to 40 NM.
    private function contours(dc, lat as Numeric, lon as Numeric, half as Float, halfLon as Float,
                              rng as Number) as Void {
        // view transform from members (fenix 5/6: at most 9 arguments per method)
        var minLat = mVMinLat;
        var maxLat = mVMaxLat;
        var minLon = mVMinLon;
        var maxLon = mVMaxLon;
        var ox = mVOx;
        var oy = mVOy;
        var ax = mVAx;
        var bx = mVBx;
        var ay = mVAy;
        var by = mVBy;
        var fr = (lat - BM_LAT0) / CE_CELL;
        var fc = (lon - BM_LON0) / CE_CELL;
        var cr = Math.floor(fr).toNumber();
        var cc = Math.floor(fc).toNumber();
        var dr = (fr - cr) < 0.5 ? -1 : 1;
        var dc1 = (fc - cc) < 0.5 ? -1 : 1;
        var rows = [cr, cr, cr + dr, cr + dr];
        var cols = [cc, cc + dc1, cc, cc + dc1];
        var keys = [rows[0] * 100 + cols[0], rows[1] * 100 + cols[1],
                    rows[2] * 100 + cols[2], rows[3] * 100 + cols[3]];
        keepOnly(mECells, keys);
        mOps = 0;
        var paperDay = gPaper && !gNight;
        for (var k = 0; k < 4; k++) {
            if (mOps >= MAX_CE_OPS || overTime()) { break; }
            var laCell = BM_LAT0 + rows[k] * CE_CELL;
            var loCell = BM_LON0 + cols[k] * CE_CELL;
            if (laCell > lat + half || laCell + CE_CELL < lat - half) { continue; }
            if (loCell > lon + halfLon || loCell + CE_CELL < lon - halfLon) { continue; }
            var lines = ecell(keys[k]);
            if (lines == false || lines == null) { continue; }
            var nLines = lines.size();
            for (var i = 0; i < nLines; i++) {
                if (mOps >= MAX_CE_OPS || overTime()) { break; }
                var ln = lines[i] as Array<Number>;
                var lvl = ln[0];
                if (rng > 20 && lvl % 10 != 0) { mOps += 1; continue; }
                var nPts = ln.size();
                if (nPts < 5) { continue; }
                var colored = false;
                var la0 = ln[1];
                var lo0 = ln[2];
                for (var j = 3; j + 1 < nPts; j += 2) {
                    var la1 = ln[j];
                    var lo1 = ln[j + 1];
                    if ((la0 < minLat && la1 < minLat) || (la0 > maxLat && la1 > maxLat) ||
                        (lo0 < minLon && lo1 < minLon) || (lo0 > maxLon && lo1 > maxLon)) {
                        mOps += 1;
                        if (mOps >= MAX_CE_OPS || ((mOps & 31) == 0 && overTime())) { break; }
                    } else {
                        if (!colored) {
                            if (paperDay) {
                                dc.setColor(lvl % 10 == 0 ? 0xAA5500 : 0xFFAA55, Graphics.COLOR_TRANSPARENT);
                                dc.setPenWidth(lvl % 50 == 0 ? 2 : 1);
                            } else {
                                dc.setColor(nc(lvl % 50 == 0 ? 0xAAAA55 : 0x555500), Graphics.COLOR_TRANSPARENT);
                                dc.setPenWidth(1);
                            }
                            colored = true;
                        }
                        dc.drawLine(ox + lo0 * ax + la0 * bx, oy + lo0 * ay + la0 * by,
                                    ox + lo1 * ax + la1 * bx, oy + lo1 * ay + la1 * by);
                        mOps += 4;
                        if (mOps >= MAX_CE_OPS || ((mOps & 31) == 0 && overTime())) { break; }
                    }
                    la0 = la1;
                    lo0 = lo1;
                }
            }
        }
        dc.setPenWidth(1);
    }

    // kx, ky = pixels per degree of longitude / latitude; rng = map range NM
    function draw(dc as Graphics.Dc, cx as Number, cy as Number, kx as Numeric, ky as Numeric,
                  lat as Numeric, lon as Numeric, rng as Number) as Void {
        var fr = (lat - BM_LAT0) / BM_CELL;
        var fc = (lon - BM_LON0) / BM_CELL;
        var cr = Math.floor(fr).toNumber();
        var cc = Math.floor(fc).toNumber();
        var dr = (fr - cr) < 0.5 ? -1 : 1;
        var dc1 = (fc - cc) < 0.5 ? -1 : 1;
        var rows = [cr, cr, cr + dr, cr + dr];
        var cols = [cc, cc + dc1, cc, cc + dc1];
        var keys = [rows[0] * 100 + cols[0], rows[1] * 100 + cols[1],
                    rows[2] * 100 + cols[2], rows[3] * 100 + cols[3]];
        keepOnly(mCells, keys);

        var half = rng / 54.0 + 0.04;
        var cosLat = ky > 0 ? kx.toFloat() / ky.toFloat() : 1.0;
        if (cosLat < 0.1) { cosLat = 0.1; }
        var halfLon = half / cosLat;
        var lat1000 = lat * 1000.0;
        var lon1000 = lon * 1000.0;
        var minLat = (lat1000 - half * 1000.0).toFloat();
        var maxLat = (lat1000 + half * 1000.0).toFloat();
        var minLon = (lon1000 - halfLon * 1000.0).toFloat();
        var maxLon = (lon1000 + halfLon * 1000.0).toFloat();

        var sx = kx / 1000.0;
        var sy = ky / 1000.0;
        var ax = (sx * gMapCos).toFloat();
        var bx = (-sy * gMapSin).toFloat();
        var ay = (-sx * gMapSin).toFloat();
        var by = (-sy * gMapCos).toFloat();
        var ox = (cx - lon1000 * ax - lat1000 * bx).toFloat();
        var oy = (cy - lon1000 * ay - lat1000 * by).toFloat();

        mVMinLat = minLat;
        mVMaxLat = maxLat;
        mVMinLon = minLon;
        mVMaxLon = maxLon;
        mVOx = ox;
        mVOy = oy;
        mVAx = ax;
        mVBx = bx;
        mVAy = ay;
        mVBy = by;

        var detail = rng <= 40;          // roads + province lines + contours only up to 40 NM
        if (detail) {
            contours(dc, lat, lon, half, halfLon, rng);
        } else {
            mECells = {};
        }

        mOps = 0;
        for (var i = 0; i < 4; i++) {
            if (mOps >= MAX_BM_OPS || overTime()) { break; }
            var la = BM_LAT0 + rows[i] * BM_CELL;
            var lo = BM_LON0 + cols[i] * BM_CELL;
            if (la > lat + half || la + BM_CELL < lat - half) { continue; }
            if (lo > lon + halfLon || lo + BM_CELL < lon - halfLon) { continue; }
            var d = cell(keys[i]);
            if (d == false || d == null) { continue; }
            // SEA trial cells outside the fine contour grid carry overview contours.
            if (detail && (d as Dictionary).hasKey("e")) {
                layer(dc, d, "e", gPaper && !gNight ? 0xAA5500 : 0x555500, 1);
            }
            if (gPaper) {
                if (detail) {
                    layer(dc, d, "p", 0xAAAAAA, 1);
                    layer(dc, d, "r", 0xDD4400, 2);
                }
                layer(dc, d, "v", 0x00AAFF, 3);
                layer(dc, d, "k", 0x00AAFF, 2);
                layer(dc, d, "c", 0x0055AA, 2);
                layer(dc, d, "b", 0xAA00AA, 3);
            } else {
                if (detail) {
                    layer(dc, d, "p", Graphics.COLOR_DK_GRAY, 1);
                    layer(dc, d, "r", 0xAA5500, 1);
                }
                layer(dc, d, "v", 0x0055AA, 1);
                layer(dc, d, "k", 0x0055AA, 1);
                layer(dc, d, "c", 0x55AAFF, 1);
                layer(dc, d, "b", Graphics.COLOR_LT_GRAY, 1);
            }
            towns(dc, d, rng);
        }
    }

    private function layer(dc, d as Dictionary, key as String, color as Number, pen as Number) as Void {
        // view transform from members (fenix 5/6: at most 9 arguments per method)
        var minLat = mVMinLat;
        var maxLat = mVMaxLat;
        var minLon = mVMinLon;
        var maxLon = mVMaxLon;
        var ox = mVOx;
        var oy = mVOy;
        var ax = mVAx;
        var bx = mVBx;
        var ay = mVAy;
        var by = mVBy;
        if (mOps >= MAX_BM_OPS || overTime()) { return; }
        var lines = d.get(key);
        if (lines == null) { return; }
        dc.setColor(gPaper && !gNight ? color : nc(color), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(pen);
        var nLines = lines.size();
        for (var i = 0; i < nLines; i++) {
            if (mOps >= MAX_BM_OPS || overTime()) { break; }
            var ln = lines[i] as Array<Number>;
            var nPts = ln.size();
            if (nPts < 4) { continue; }
            var la0 = ln[0];
            var lo0 = ln[1];
            for (var j = 2; j + 1 < nPts; j += 2) {
                var la1 = ln[j];
                var lo1 = ln[j + 1];
                if ((la0 < minLat && la1 < minLat) || (la0 > maxLat && la1 > maxLat) ||
                    (lo0 < minLon && lo1 < minLon) || (lo0 > maxLon && lo1 > maxLon)) {
                    mOps += 1;
                    if (mOps >= MAX_BM_OPS || ((mOps & 31) == 0 && overTime())) { break; }
                } else {
                    dc.drawLine(ox + lo0 * ax + la0 * bx, oy + lo0 * ay + la0 * by,
                                ox + lo1 * ax + la1 * bx, oy + lo1 * ay + la1 * by);
                    mOps += 4;
                    if (mOps >= MAX_BM_OPS || ((mOps & 31) == 0 && overTime())) { break; }
                }
                la0 = la1;
                lo0 = lo1;
            }
        }
        dc.setPenWidth(1);
    }

    // towns: bigger range -> only bigger towns (Natural Earth scalerank)
    private function towns(dc, d as Dictionary, rng as Number) as Void {
        if (overTime()) { return; }
        // view transform from members (fenix 5/6: at most 9 arguments per method)
        var minLat = mVMinLat;
        var maxLat = mVMaxLat;
        var minLon = mVMinLon;
        var maxLon = mVMaxLon;
        var ox = mVOx;
        var oy = mVOy;
        var ax = mVAx;
        var bx = mVBx;
        var ay = mVAy;
        var by = mVBy;
        var t = d.get("t");
        if (t == null) { return; }
        var maxRank = rng <= 10 ? 8 : (rng <= 20 ? 7 : (rng <= 40 ? 5 : 3));
        var w = dc.getWidth();
        var h = dc.getHeight();
        dc.setColor(gPaper && !gNight ? Graphics.COLOR_BLACK : nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < t.size(); i++) {
            var p = t[i] as Array;
            if (p[3] > maxRank) { continue; }
            var la = p[1];
            var lo = p[2];
            if (la < minLat || la > maxLat || lo < minLon || lo > maxLon) { continue; }
            var x = ox + lo * ax + la * bx;
            var y = oy + lo * ay + la * by;
            if (x < 0 || y < 0 || x > w || y > h) { continue; }
            dc.fillCircle(x, y, 2);
            dc.drawText(x + 4, y - 9, Graphics.FONT_XTINY, p[0], Graphics.TEXT_JUSTIFY_LEFT);
        }
    }
}
