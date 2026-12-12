import Toybox.Application;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Timer;
import Toybox.WatchUi;

const ANF_URL = "https://spidersqdn.github.io/AirNavFlow/data/garmin-airports.json";
const NM_R = 3440.065;
const RANGES = [5, 10, 20, 40, 80];
const N_NEAR = 6;
const NEAR_TOP = 44;
const NEAR_ROW_HEIGHT = 30;
const TOPO_CREAM = 0xF5EEDC;

class AnfView extends WatchUi.View {
    var mAps = [];      // [icao, name, lat, lon, elev, [[key, value], ...]]
    var mAs = [];       // airspace [type, id, limits, C|S|P, data]
    var mStamp = null;  // data date
    var mStatus = "";
    var mLat = null;
    var mLon = null;
    var mHdg = null;    // degrees true, only when moving
    var mGsKt = 0.0;
    var mMode = 0;      // 0 MAP, 1 NEAREST, 2 INFO, 3 TRACK, 4 HSI
    var mTrk = null;
    var mTimer = null;
    var mBlink = true;  // own-ship dot on MAP
    var mRange = 2;     // index in RANGES
    var mSel = 0;       // selected row in NEAREST
    var mInfoIcao = null; // pin the selected airport even as GPS changes the nearest list
    var mScroll = 0;    // first line in INFO
    var mNear = [];     // [[apIndex, nm, brg], ...] nearest first
    var mPick = null;   // tapped point on MAP: [kind "AD"|"WPT"|"OFF", index]
    var mProj = null;   // last MAP projection [cx, cy, kx, ky] for tap hit-test
    var mAirspaceMap = true;   // MAP opens with the app's own map (base map + airspace); menu GARMIN MAP = device map
    private var mBase = null;  // AnfBase vector base map
    private var mGarminMap as AnfMap or Null;

    function initialize() {
        View.initialize();
        mTrk = new AnfTrack();
        loadStore();
        mTimer = new Timer.Timer();
        mTimer.start(method(:onTick), 1000, true);   // FLIGHT TIME ticks even without new GPS fixes
    }

    function onTick() as Void {
        mTrk.tick();
        mBlink = !mBlink;
        if ((mMode == 0 && !usesGarminMap()) || mMode == 3 || mMode == 4) { WatchUi.requestUpdate(); }
    }

    // ---------- data ----------
    function loadStore() {
        var n = Application.Storage.getValue("n");
        mAps = [];
        if (n == null) {
            mStatus = "NO DATA: hold UP to sync";
            return;
        }
        for (var i = 0; i < n; i++) {
            var a = Application.Storage.getValue("a" + i);
            if (a != null) {
                mAps.add(a);
            }
        }
        mAs = [];
        var ns = Application.Storage.getValue("ns");
        if (ns != null) {
            for (var k = 0; k < ns; k++) {
                var z = Application.Storage.getValue("s" + k);
                if (z != null) {
                    mAs.add(z);
                }
            }
        }
        mStamp = Application.Storage.getValue("v");
    }

    function sync() {
        mStatus = "SYNC...";
        WatchUi.requestUpdate();
        Communications.makeWebRequest(ANF_URL, null,
            { :method => Communications.HTTP_REQUEST_METHOD_GET,
              :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
            method(:onData));
    }

    function onData(code as Number, data as Dictionary or String or Null) as Void {
        if (code == 200 && data instanceof Dictionary && data["ap"] instanceof Array) {
            var list = data["ap"];
            // one Storage key per airport keeps each value small
            for (var i = 0; i < list.size(); i++) {
                Application.Storage.setValue("a" + i, list[i]);
            }
            Application.Storage.setValue("n", list.size());
            var asl = data["as"];
            var ns = 0;
            if (asl instanceof Array) {
                for (var k = 0; k < asl.size(); k++) {
                    Application.Storage.setValue("s" + k, asl[k]);
                }
                ns = asl.size();
            }
            Application.Storage.setValue("ns", ns);
            Application.Storage.setValue("v", data["v"]);
            loadStore();
            mStatus = "SYNC OK " + mAps.size() + " AD";
            refreshMapOverlays();
        } else {
            mStatus = "SYNC ERR " + code;
        }
        WatchUi.requestUpdate();
    }

    // ---------- position ----------
    function setPos(info as Position.Info) as Void {
        if (info.position != null) {
            var d = info.position.toDegrees();
            mLat = d[0];
            mLon = d[1];
        }
        if (info.speed != null) {
            mGsKt = info.speed * 1.943844;
        }
        if (info.heading != null && mGsKt > 5) {
            mHdg = Math.toDegrees(info.heading);
            if (mHdg < 0) { mHdg += 360; }
        } else {
            mHdg = null;
        }
        mTrk.onPos(info, mLat, mLon, mGsKt);
        if (mGarminMap != null) { mGarminMap.onPosition(); }
        WatchUi.requestUpdate();
    }

    // [nm, bearing deg true] from (lat1, lon1) to (lat2, lon2)
    function distBrg(lat1, lon1, lat2, lon2) {
        var r = Math.PI / 180.0;
        var p1 = lat1 * r;
        var p2 = lat2 * r;
        var dl = (lon2 - lon1) * r;
        var s1 = Math.sin((p2 - p1) / 2);
        var s2 = Math.sin(dl / 2);
        var a = s1 * s1 + Math.cos(p1) * Math.cos(p2) * s2 * s2;
        var d = 2 * NM_R * Math.asin(Math.sqrt(a));
        var y = Math.sin(dl) * Math.cos(p2);
        var x = Math.cos(p1) * Math.sin(p2) - Math.sin(p1) * Math.cos(p2) * Math.cos(dl);
        var b = Math.toDegrees(Math.atan2(y, x));
        if (b < 0) { b += 360; }
        return [d, b];
    }

    function calcNear() {
        mNear = [];
        if (mLat == null) { return; }
        var all = [];
        for (var i = 0; i < mAps.size(); i++) {
            var a = mAps[i];
            var db = distBrg(mLat, mLon, a[2], a[3]);
            all.add([i, db[0], db[1]]);
        }
        // partial selection sort: nearest N_NEAR
        for (var k = 0; k < N_NEAR && k < all.size(); k++) {
            var best = k;
            for (var j = k + 1; j < all.size(); j++) {
                if (all[j][1] < all[best][1]) { best = j; }
            }
            var t = all[k];
            all[k] = all[best];
            all[best] = t;
            mNear.add(all[k]);
        }
    }

    // ---------- buttons ----------
    function usesGarminMap() as Boolean {
        return mMode == 0 && !mAirspaceMap && !gNight;
    }

    function activePage() as WatchUi.View {
        if (!usesGarminMap()) { return self; }
        if (mGarminMap == null) { mGarminMap = new AnfMap(self); }
        return mGarminMap;
    }

    function changePage(previous as WatchUi.View) as Void {
        var page = activePage();
        if (page != previous) {
            mPick = null;
            WatchUi.switchToView(page, new AnfDelegate(self), WatchUi.SLIDE_IMMEDIATE);
        }
        WatchUi.requestUpdate();
    }

    function refreshMapOverlays() as Void {
        if (mGarminMap != null) { mGarminMap.refreshOverlays(); }
    }

    function isBrowsingMap() as Boolean {
        return usesGarminMap() && mGarminMap != null && mGarminMap.getMapMode() == WatchUi.MAP_MODE_BROWSE;
    }

    var mMapMoved = false;

    function setMapBrowse(on as Boolean) as Void {
        if (mGarminMap == null) { return; }
        mGarminMap.setMapMode(on ? WatchUi.MAP_MODE_BROWSE : WatchUi.MAP_MODE_PREVIEW);
        mMapMoved = false;
        mGarminMap.setRange();
        WatchUi.requestUpdate();
    }

    // back to own position after panning by touch (map stays in touch mode)
    function centerMap() as Void {
        mMapMoved = false;
        if (mGarminMap != null) { mGarminMap.setRange(); }
        WatchUi.requestUpdate();
    }

    function importGpx() as Void {
        var imported = mTrk.loadRoute();
        refreshMapOverlays();
        if (imported) {
            WatchUi.showToast(mTrk.mWpts.size() + " ROUTE / " + mTrk.mOff.size() + " OFF", {});
        } else {
            WatchUi.showToast("Copy garmin.SET over USB", {});
        }
    }

    function movePage(dir) {
        var previous = activePage();
        var next = [3, 0, 1, 4, 1];
        var back = [1, 4, 1, 0, 3];
        mPick = null;
        mMode = dir > 0 ? next[mMode] : back[mMode];
        changePage(previous);
    }

    function showMap() {
        var previous = activePage();
        mMode = 0;
        changePage(previous);
    }

    function openAirport(row) {
        if (mMode != 1 || row < 0 || row >= mNear.size()) { return false; }
        mSel = row;
        mInfoIcao = mAps[mNear[row][0]][0];
        mScroll = 0;
        mMode = 2;
        WatchUi.requestUpdate();
        return true;
    }

    function closeAirport() {
        if (mMode != 2) { return false; }
        for (var i = 0; i < mNear.size(); i++) {
            if (mAps[mNear[i][0]][0].equals(mInfoIcao)) { mSel = i; break; }
        }
        mInfoIcao = null;
        mMode = 1;
        WatchUi.requestUpdate();
        return true;
    }

    function step(dir) {
        if (mMode == 0) {
            mRange = mRange + dir;
            if (mRange < 0) { mRange = 0; }
            if (mRange >= RANGES.size()) { mRange = RANGES.size() - 1; }
            if (mGarminMap != null) { mGarminMap.setRange(); }
        } else if (mMode == 1) {
            mSel = mSel + dir;
            if (mSel < 0) { mSel = 0; }
            if (mSel >= mNear.size()) { mSel = mNear.size() > 0 ? mNear.size() - 1 : 0; }
        } else if (mMode == 3) {
            if (dir < 0) { mTrk.toggle(); } else { mTrk.toggleRoute(); }
        } else if (mMode == 4) {
            mTrk.stepWpt(dir);
        } else {
            mScroll = mScroll + dir;
            if (mScroll < 0) { mScroll = 0; }
        }
        WatchUi.requestUpdate();
    }

    // ---------- drawing ----------
    function fmtNm(d) {
        return d < 100 ? d.format("%.1f") : d.format("%d");
    }

    function fmtBrg(b) {
        return b.toNumber().format("%03d");
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        gPaper = mMode == 0 && gPaperOn && !gNight;
        dc.setColor(nc(Graphics.COLOR_BLACK), gPaper ? TOPO_CREAM : Graphics.COLOR_BLACK);
        dc.clear();
        calcNear();
        if (mMode == 0) {
            drawMap(dc);
        } else if (mMode == 1) {
            drawNear(dc);
        } else if (mMode == 2) {
            drawInfo(dc);
        } else if (mMode == 3) {
            mTrk.draw(dc);
        } else {
            drawHsi(dc, mTrk);
        }
    }

    function drawMap(dc) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var cy = h / 2;
        var rng = RANGES[mRange];
        var rad = cx - 8;
        var s = rad.toFloat() / rng;

        dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, rad);
        dc.drawCircle(cx, cy, rad / 2);
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 4, Graphics.FONT_XTINY, "N", Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(cx + rad / 2 + 2, cy, Graphics.FONT_XTINY, (rng / 2.0).format("%.1f"), Graphics.TEXT_JUSTIFY_LEFT);

        if (mLat == null) {
            dc.setColor(nc(Graphics.COLOR_YELLOW), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, cy - 20, Graphics.FONT_SMALL, "WAITING GPS", Graphics.TEXT_JUSTIFY_CENTER);
            drawStatus(dc);
            return;
        }

        mProj = [cx, cy, Math.cos(Math.toRadians(mLat)) * 60.0 * s, 60.0 * s];
        if (mBase == null) { mBase = new AnfBase(); }
        mBase.draw(dc, cx, cy, mProj[2], mProj[3], mLat, mLon, rng);
        drawAirspace(dc, cx, cy, s, rng);
        mTrk.drawWpts(dc, cx, cy, Math.cos(Math.toRadians(mLat)) * 60.0 * s, 60.0 * s, mLat, mLon);
        mTrk.drawPath(dc, cx, cy, Math.cos(Math.toRadians(mLat)) * 60.0 * s, 60.0 * s, mLat, mLon);

        // airports inside the range
        for (var i = 0; i < mAps.size(); i++) {
            var a = mAps[i];
            var db = distBrg(mLat, mLon, a[2], a[3]);
            if (db[0] <= rng) {
                var br = Math.toRadians(db[1]);
                var x = cx + db[0] * s * Math.sin(br);
                var y = cy - db[0] * s * Math.cos(br);
                drawAirportSym(dc, x, y);
                dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
                dc.drawText(x + 11, y - 10, Graphics.FONT_XTINY, a[0], Graphics.TEXT_JUSTIFY_LEFT);
            }
        }

        // own ship: blinking yellow dot (1 s on / 1 s off), track line when moving
        dc.setColor(nc(Graphics.COLOR_YELLOW), Graphics.COLOR_TRANSPARENT);
        if (mHdg != null) {
            var t = Math.toRadians(mHdg);
            dc.drawLine(cx + 8 * Math.sin(t), cy - 8 * Math.cos(t), cx + rad * Math.sin(t), cy - rad * Math.cos(t));
        }
        if (mBlink) {
            dc.fillCircle(cx, cy, 6);
        } else {
            dc.drawCircle(cx, cy, 6);
        }

        if (mPick != null) { drawPick(dc, w, h); }
    }

    // ---------- tap on MAP: info box in the lower 1/3 ----------
    // returns true when the tap was used (MAP page only)
    function onTapAt(x, y) {
        if (mMode == 1 && y >= NEAR_TOP) {
            var row = ((y - NEAR_TOP) / NEAR_ROW_HEIGHT).toNumber();
            return openAirport(row);
        }
        if (mMode != 0) { return false; }
        if (mProj == null || mLat == null) { return true; }
        if (mPick != null) { mPick = null; WatchUi.requestUpdate(); return true; }   // tap again = close
        var best = null;
        var bestD = 22 * 22;   // px^2 touch radius
        for (var i = 0; i < mAps.size(); i++) {
            var d = hitD(x, y, mAps[i][2], mAps[i][3]);
            if (d < bestD) { bestD = d; best = ["AD", i]; }
        }
        for (var j = 0; j < mTrk.mWpts.size(); j++) {
            var d2 = hitD(x, y, mTrk.mWpts[j][1], mTrk.mWpts[j][2]);
            if (d2 < bestD) { bestD = d2; best = ["WPT", j]; }
        }
        for (var k = 0; k < mTrk.mOff.size(); k++) {
            var d3 = hitD(x, y, mTrk.mOff[k][1], mTrk.mOff[k][2]);
            if (d3 < bestD) { bestD = d3; best = ["OFF", k]; }
        }
        mPick = best;
        WatchUi.requestUpdate();
        return true;   // consume every tap on MAP so it never turns the page
    }

    function hitD(x, y, lat, lon) {
        var px = mProj[0] + (lon - mLon) * mProj[2];
        var py = mProj[1] - (lat - mLat) * mProj[3];
        return (px - x) * (px - x) + (py - y) * (py - y);
    }

    function closePick() {
        if (mPick == null) { return false; }
        mPick = null;
        WatchUi.requestUpdate();
        return true;
    }

    // radial (deg magnetic) / DME (NM) of point (lat2, lon2) from (lat1, lon1)
    function radDme(lat1, lon1, lat2, lon2) {
        var db = distBrg(lat1, lon1, lat2, lon2);
        var m = db[1] - MAG_VAR;
        if (m < 0) { m += 360; }
        if (m >= 360) { m -= 360; }
        return "R-" + fmtBrg(m) + " / " + db[0].format("%.1f");
    }

    // info box (lower third): name, radial/DME from present position, radial/DME from the nearest airport
    function drawPick(dc, w, h) {
        var cx = w / 2;
        var top = h * 2 / 3;
        var VC = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var kind = mPick[0];
        var p;
        if (kind.equals("AD")) {
            var a = mAps[mPick[1]];
            p = [a[0], a[2], a[3]];
        } else {
            p = kind.equals("WPT") ? mTrk.mWpts[mPick[1]] : mTrk.mOff[mPick[1]];
        }
        // nearest airport to the point (not the point itself)
        var nb = null;
        var nd = 99999.0;
        for (var i = 0; i < mAps.size(); i++) {
            if (kind.equals("AD") && i == mPick[1]) { continue; }
            var d = distBrg(mAps[i][2], mAps[i][3], p[1], p[2])[0];
            if (d < nd) { nd = d; nb = mAps[i]; }
        }

        dc.setColor(nc(Graphics.COLOR_BLACK), Graphics.COLOR_BLACK);
        dc.fillRectangle(0, top, w, h - top);
        dc.setColor(nc(kind.equals("AD") ? 0x8A2D9E : (kind.equals("OFF") ? Graphics.COLOR_BLUE : Graphics.COLOR_GREEN)), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(0, top, w, top);
        dc.setPenWidth(1);

        dc.setColor(nc(Graphics.COLOR_YELLOW), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, top + 15, Graphics.FONT_TINY, p[0], VC);
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        var lines = ["PPOS " + radDme(mLat, mLon, p[1], p[2])];
        if (nb != null) { lines.add(nb[0] + " " + radDme(nb[2], nb[3], p[1], p[2])); }
        var y = top + 38;
        for (var j = 0; j < lines.size(); j++) {
            var dy = (y - h / 2).abs() + 8;
            var maxW = 2 * Math.sqrt(cx * cx - dy * dy) - 12;
            dc.drawText(cx, y, Graphics.FONT_XTINY, fitText(dc, lines[j], maxW), VC);
            y += 20;
        }
    }

    function fitText(dc, t, maxW) {
        if (dc.getTextWidthInPixels(t, Graphics.FONT_XTINY) <= maxW) { return t; }
        var n = t.length();
        while (n > 3 && dc.getTextWidthInPixels(t.substring(0, n) + "..", Graphics.FONT_XTINY) > maxW) { n -= 1; }
        return t.substring(0, n) + "..";
    }

    // Airspace outlines, north-up, local flat projection around own position (fine for <= 80 NM)
    function asColor(t) {
        if (t.equals("P")) { return Graphics.COLOR_RED; }
        if (t.equals("R")) { return Graphics.COLOR_ORANGE; }
        return Graphics.COLOR_PINK;
    }

    function drawAirspace(dc, cx, cy, s, rng) {
        var kx = Math.cos(Math.toRadians(mLat)) * 60.0 * s;
        var ky = 60.0 * s;
        var lim = (rng * 2.5) / 60.0;   // degrees: skip shapes far outside the view
        for (var i = 0; i < mAs.size(); i++) {
            var z = mAs[i];
            var d = z[4];
            if ((d[0] - mLat).abs() > lim + 1.0 || (d[1] - mLon).abs() > lim + 1.0) { continue; }
            var lx = cx + (d[1] - mLon) * kx;
            var ly = cy - (d[0] - mLat) * ky;
            if (gPaper && (dc has :setFill)) {
                drawAirspaceFill(dc, z, lx, ly, s, kx, ky);
            }
            dc.setColor(nc(asColor(z[0])), Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(z[0].equals("D") ? 1 : 2);
            if (z[3].equals("C")) {
                dc.drawCircle(lx, ly, d[2] * s);
            } else if (z[3].equals("S")) {
                var rr = d[2] * s;
                // drawArc: degrees, 0 = east, counter-clockwise; bearings run clockwise from north
                dc.drawArc(lx, ly, rr, Graphics.ARC_CLOCKWISE, 90 - d[3], 90 - d[4]);
                var b1 = Math.toRadians(d[3]);
                var b2 = Math.toRadians(d[4]);
                dc.drawLine(lx, ly, lx + rr * Math.sin(b1), ly - rr * Math.cos(b1));
                dc.drawLine(lx, ly, lx + rr * Math.sin(b2), ly - rr * Math.cos(b2));
            } else {
                var n = d.size() / 2;
                var px = lx;
                var py = ly;
                for (var j = 1; j <= n; j++) {
                    var q = (j % n) * 2;
                    var qx = cx + (d[q + 1] - mLon) * kx;
                    var qy = cy - (d[q] - mLat) * ky;
                    dc.drawLine(px, py, qx, qy);
                    px = qx;
                    py = qy;
                }
            }
            dc.drawText(lx + 3, ly + 2, Graphics.FONT_XTINY, z[1], Graphics.TEXT_JUSTIFY_LEFT);
        }
        dc.setPenWidth(1);
    }

    // Draw translucent fills over terrain. Keep full-resolution boundaries above each fill.
    function drawAirspaceFill(dc, z, x, y, s, kx, ky) {
        var d = z[4];
        var shape = z[3];
        var kind = z[0];
        if (kind.equals("P")) {
            dc.setFill(0x30E15367);
        } else if (kind.equals("R")) {
            dc.setFill(0x30A86CCC);
        } else if (kind.equals("D")) {
            dc.setFill(0x32EA9A39);
        } else {
            return;
        }
        if (shape.equals("C")) {
            dc.fillCircle(x, y, d[2] * s);
            return;
        }
        var points = [] as Array<Graphics.Point2D>;
        if (shape.equals("S")) {
            var sweep = d[4] - d[3];
            if (sweep <= 0) { sweep += 360; }
            var radius = d[2] * s;
            points.add([x, y]);
            for (var i = 0; i <= 36; i++) {
                var b = Math.toRadians(d[3] + sweep * i / 36.0);
                points.add([x + radius * Math.sin(b), y - radius * Math.cos(b)]);
            }
        } else {
            for (var j = 0; j + 1 < d.size(); j += 2) {
                points.add([x + (d[j + 1] - d[1]) * kx, y - (d[j] - d[0]) * ky]);
            }
        }
        if (points.size() >= 3 && points.size() <= 64) { dc.fillPolygon(points); }
    }

    // airport symbol like the VFR chart: white disc, purple ring, purple airplane (north up)
    function drawAirportSym(dc, x, y) {
        dc.setColor(gPaper ? Graphics.COLOR_WHITE : nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, 9);
        dc.setColor(nc(0x8A2D9E), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawCircle(x, y, 9);
        dc.setPenWidth(1);
        var u = [[0, -7], [1, -4], [1, -2], [7, 2], [7, 3], [1, 1.5], [1, 5], [3, 7], [3, 8], [0, 7], [-3, 8], [-3, 7], [-1, 5], [-1, 1.5], [-7, 3], [-7, 2], [-1, -2], [-1, -4]];
        var pts = [];
        for (var i = 0; i < u.size(); i++) {
            pts.add([x + u[i][0] * 0.8, y + u[i][1] * 0.8]);
        }
        dc.fillPolygon(pts);
    }

    function drawNear(dc) {
        var w = dc.getWidth();
        var cx = w / 2;
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 18, Graphics.FONT_XTINY, "NEAREST  BRG°T  NM", Graphics.TEXT_JUSTIFY_CENTER);
        if (mNear.size() == 0) {
            dc.drawText(cx, 100, Graphics.FONT_SMALL, mLat == null ? "WAITING GPS" : "NO DATA", Graphics.TEXT_JUSTIFY_CENTER);
            drawStatus(dc);
            return;
        }
        if (mSel >= mNear.size()) { mSel = mNear.size() - 1; }
        var y = NEAR_TOP;
        for (var i = 0; i < mNear.size(); i++) {
            var n = mNear[i];
            dc.setColor(nc(i == mSel ? Graphics.COLOR_YELLOW : Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y, Graphics.FONT_TINY,
                mAps[n[0]][0] + "  " + fmtBrg(n[2]) + "  " + fmtNm(n[1]), Graphics.TEXT_JUSTIFY_CENTER);
            y += NEAR_ROW_HEIGHT;
        }
        drawStatus(dc);
    }

    function drawInfo(dc) {
        var w = dc.getWidth();
        var cx = w / 2;
        var a = null;
        for (var i = 0; i < mAps.size(); i++) {
            if (mAps[i][0].equals(mInfoIcao)) { a = mAps[i]; break; }
        }
        if (a == null) {
            dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, 100, Graphics.FONT_SMALL, "NO AIRPORT", Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        var db = distBrg(mLat, mLon, a[2], a[3]);
        var lines = [
            a[1],
            fmtBrg(db[1]) + "°T  " + fmtNm(db[0]) + " NM",
            "ELEV " + a[4] + " FT"
        ];
        var inf = a[5];
        for (var i = 0; i < inf.size(); i++) {
            lines.add(inf[i][0] + " " + inf[i][1]);
        }
        if (mScroll > lines.size() - 1) { mScroll = lines.size() - 1; }

        dc.setColor(nc(Graphics.COLOR_YELLOW), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 14, Graphics.FONT_SMALL, a[0], Graphics.TEXT_JUSTIFY_CENTER);
        var y = 50;
        for (var j = mScroll; j < lines.size() && y < dc.getHeight() - 30; j++) {
            dc.setColor(nc(j < 3 ? Graphics.COLOR_GREEN : Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y, Graphics.FONT_XTINY, lines[j], Graphics.TEXT_JUSTIFY_CENTER);
            y += 22;
        }
    }

    function drawStatus(dc) {
        var t = mStatus;
        if (t.equals("") && mStamp != null) { t = "DATA " + mStamp; }
        dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() - 30, Graphics.FONT_XTINY, t, Graphics.TEXT_JUSTIFY_CENTER);
    }
}
