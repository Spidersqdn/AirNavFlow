// Own vector base map for the MAP page (Natural Earth 1:10m, built by tools/garmin_basemap.py).
// Data = jsonData resources, one per 2x2 degree cell (Rez.JsonData.Bm_<row>_<col>), coords in 1/1000 deg.
// Only the 2x2 block of cells around own ship is kept in memory.
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.WatchUi;

class AnfBase {
    private var mCells = {};    // key row*100+col -> Dictionary (or false when the cell has no data)
    private var mIds = null;
    private var mECells = {};   // contour cells (1x1 degree), same key scheme
    private var mEIds = null;

    function initialize() {
        mIds = bmIds();
        mEIds = ceIds();
    }

    private function ecell(key as Number) {
        var c = mECells.get(key);
        if (c != null) { return c; }
        var id = mEIds.get(key);
        c = id == null ? false : WatchUi.loadResource(id);
        mECells.put(key, c);
        return c;
    }

    // 500 ft contours (level in hundreds of ft; olive, every 5000 ft brighter). 500 ft lines only up to 20 NM range,
    // 1000 ft lines up to 40 NM; 2x2 one-degree cells
    private function contours(dc, cx, cy, sx, sy, lat as Float, lon as Float, lat1000, lon1000, rng as Number) as Void {
        var r0 = ((lat - BM_LAT0) / CE_CELL - 0.5).toNumber();
        var c0 = ((lon - BM_LON0) / CE_CELL - 0.5).toNumber();
        var keys = [r0 * 100 + c0, r0 * 100 + c0 + 1, (r0 + 1) * 100 + c0, (r0 + 1) * 100 + c0 + 1];
        var old = mECells.keys();
        for (var i = 0; i < old.size(); i++) {
            if (keys.indexOf(old[i]) < 0) { mECells.remove(old[i]); }
        }
        var w = dc.getWidth();
        var h = dc.getHeight();
        for (var k = 0; k < 4; k++) {
            var lines = ecell(keys[k]);
            if (lines == false) { continue; }
            for (var i = 0; i < lines.size(); i++) {
                var ln = lines[i] as Array<Number>;
                if (rng > 20 && ln[0] % 10 != 0) { continue; }
                if (gPaper && !gNight) {
                    // TOPO: brown contours, 1000 ft darker, 5000 ft bold
                    dc.setColor(ln[0] % 10 == 0 ? 0xAA5500 : 0xFFAA55, Graphics.COLOR_TRANSPARENT);
                    dc.setPenWidth(ln[0] % 50 == 0 ? 2 : 1);
                } else {
                    dc.setColor(nc(ln[0] % 50 == 0 ? 0xAAAA55 : 0x555500), Graphics.COLOR_TRANSPARENT);
                    dc.setPenWidth(1);
                }
                var east = (ln[2] - lon1000) * sx;
                var north = (ln[1] - lat1000) * sy;
                var px = cx + mapRight(east, north);
                var py = cy - mapUp(east, north);
                for (var j = 3; j + 1 < ln.size(); j += 2) {
                    var nextEast = (ln[j + 1] - lon1000) * sx;
                    var nextNorth = (ln[j] - lat1000) * sy;
                    var qx = cx + mapRight(nextEast, nextNorth);
                    var qy = cy - mapUp(nextEast, nextNorth);
                    if (!((px < 0 && qx < 0) || (py < 0 && qy < 0) || (px > w && qx > w) || (py > h && qy > h))) {
                        dc.drawLine(px, py, qx, qy);
                    }
                    px = qx;
                    py = qy;
                }
            }
        }
        dc.setPenWidth(1);
    }

    private function cell(key as Number) {
        var c = mCells.get(key);
        if (c != null) { return c; }
        var id = mIds.get(key);
        c = id == null ? false : WatchUi.loadResource(id);
        mCells.put(key, c);
        return c;
    }

    // keep only the cells of the current 2x2 block (memory)
    private function keepOnly(keys as Array) as Void {
        var old = mCells.keys();
        for (var i = 0; i < old.size(); i++) {
            if (keys.indexOf(old[i]) < 0) { mCells.remove(old[i]); }
        }
    }

    // kx, ky = pixels per degree of longitude / latitude; rng = map range NM
    function draw(dc as Graphics.Dc, cx as Number, cy as Number, kx as Float, ky as Float,
                  lat as Float, lon as Float, rng as Number) as Void {
        var fr = (lat - BM_LAT0) / BM_CELL;
        var fc = (lon - BM_LON0) / BM_CELL;
        var r0 = (fr - 0.5).toNumber();
        var c0 = (fc - 0.5).toNumber();
        var keys = [r0 * 100 + c0, r0 * 100 + c0 + 1, (r0 + 1) * 100 + c0, (r0 + 1) * 100 + c0 + 1];
        keepOnly(keys);
        var half = rng / 60.0 + 0.1;   // degrees of latitude visible from centre (+ margin)
        var detail = rng <= 40;          // roads + province lines only up to 40 NM
        var lat1000 = lat * 1000.0;
        var lon1000 = lon * 1000.0;
        var sx = kx / 1000.0;
        var sy = ky / 1000.0;
        if (detail) {
            contours(dc, cx, cy, sx, sy, lat, lon, lat1000, lon1000, rng);
        } else {
            mECells = {};
        }
        for (var i = 0; i < 4; i++) {
            var row = keys[i] / 100;
            var col = keys[i] % 100;
            var la = BM_LAT0 + row * BM_CELL;
            var lo = BM_LON0 + col * BM_CELL;
            if (la > lat + half || la + BM_CELL < lat - half) { continue; }
            if (lo > lon + half * 2 || lo + BM_CELL < lon - half * 2) { continue; }
            var d = cell(keys[i]);
            if (d == false) { continue; }
            if (gPaper) {
                // TOPO style (white map, like Garmin TopoActive): coloured, weighted lines
                if (detail) {
                    layer(dc, d, "p", 0xAAAAAA, 1, cx, cy, sx, sy, lat1000, lon1000);
                    layer(dc, d, "r", 0x555555, 4, cx, cy, sx, sy, lat1000, lon1000);   // road casing
                    layer(dc, d, "r", 0xFF5500, 2, cx, cy, sx, sy, lat1000, lon1000);
                }
                layer(dc, d, "v", 0x00AAFF, 3, cx, cy, sx, sy, lat1000, lon1000);
                layer(dc, d, "k", 0x00AAFF, 2, cx, cy, sx, sy, lat1000, lon1000);
                layer(dc, d, "c", 0x0055AA, 2, cx, cy, sx, sy, lat1000, lon1000);
                layer(dc, d, "b", 0xAA00AA, 3, cx, cy, sx, sy, lat1000, lon1000);
            } else {
                if (detail) {
                    layer(dc, d, "p", Graphics.COLOR_DK_GRAY, 1, cx, cy, sx, sy, lat1000, lon1000);
                    layer(dc, d, "r", 0xAA5500, 1, cx, cy, sx, sy, lat1000, lon1000);
                }
                layer(dc, d, "v", 0x0055AA, 1, cx, cy, sx, sy, lat1000, lon1000);
                layer(dc, d, "k", 0x0055AA, 1, cx, cy, sx, sy, lat1000, lon1000);
                layer(dc, d, "c", 0x55AAFF, 1, cx, cy, sx, sy, lat1000, lon1000);
                layer(dc, d, "b", Graphics.COLOR_LT_GRAY, 1, cx, cy, sx, sy, lat1000, lon1000);
            }
            towns(dc, d, cx, cy, sx, sy, lat1000, lon1000, rng);
        }
    }

    private function layer(dc, d as Dictionary, key as String, color as Number, pen as Number,
                           cx, cy, sx, sy, lat1000, lon1000) as Void {
        var lines = d.get(key);
        if (lines == null) { return; }
        var w = dc.getWidth();
        var h = dc.getHeight();
        // TOPO colours are final (not remapped by the white-map palette)
        dc.setColor(gPaper && !gNight ? color : nc(color), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(pen);
        for (var i = 0; i < lines.size(); i++) {
            var ln = lines[i] as Array<Number>;
            var east = (ln[1] - lon1000) * sx;
            var north = (ln[0] - lat1000) * sy;
            var px = cx + mapRight(east, north);
            var py = cy - mapUp(east, north);
            for (var j = 2; j + 1 < ln.size(); j += 2) {
                var nextEast = (ln[j + 1] - lon1000) * sx;
                var nextNorth = (ln[j] - lat1000) * sy;
                var qx = cx + mapRight(nextEast, nextNorth);
                var qy = cy - mapUp(nextEast, nextNorth);
                // skip segments fully outside the screen
                if (!((px < 0 && qx < 0) || (py < 0 && qy < 0) || (px > w && qx > w) || (py > h && qy > h))) {
                    dc.drawLine(px, py, qx, qy);
                }
                px = qx;
                py = qy;
            }
        }
        dc.setPenWidth(1);
    }

    // towns: bigger range -> only bigger towns (Natural Earth scalerank)
    private function towns(dc, d as Dictionary, cx, cy, sx, sy, lat1000, lon1000, rng as Number) as Void {
        var t = d.get("t");
        if (t == null) { return; }
        var maxRank = rng <= 10 ? 8 : (rng <= 20 ? 7 : (rng <= 40 ? 5 : 3));
        dc.setColor(gPaper && !gNight ? Graphics.COLOR_BLACK : nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < t.size(); i++) {
            var p = t[i] as Array;
            if (p[3] > maxRank) { continue; }
            var east = (p[2] - lon1000) * sx;
            var north = (p[1] - lat1000) * sy;
            var x = cx + mapRight(east, north);
            var y = cy - mapUp(east, north);
            if (x < 0 || y < 0 || x > dc.getWidth() || y > dc.getHeight()) { continue; }
            dc.fillCircle(x, y, 2);
            dc.drawText(x + 4, y - 9, Graphics.FONT_XTINY, p[0], Graphics.TEXT_JUSTIFY_LEFT);
        }
    }
}
