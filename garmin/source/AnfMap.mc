import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// Garmin draws the installed map and projects the aviation markers onto it.
class AnfMap extends WatchUi.MapTrackView {
    private var mFlight as AnfView;
    private var mShown = false;
    var mWantBrowse = false;
    private var mAsLat = null;      // where the airspace dots were last built
    private var mAsLon = null;
    private var mAreaTimer = null;  // coalesce rapid zoom/pan presses so MapTrackView does not hang
    private var mLastAreaMs = 0;
    private var mAreaLat = null;
    private var mAreaLon = null;
    private const AREA_MIN_MS = 350;
    private const POS_RECENTER_MS = 3000;
    private const AS_MAX_DOTS = 200;   // memory/render budget for airspace boundary dots (safe with ActivityRecording)
    private const AS_NEAR_NM = 40.0;   // only airspace within this distance of own ship

    function initialize(flight as AnfView) {
        MapTrackView.initialize();
        mFlight = flight;
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
        var screen = System.getDeviceSettings();
        setScreenVisibleArea(0, 0, screen.screenWidth, screen.screenHeight);
        // Center the preview over Thailand until the first GPS fix is available.
        updateArea(13.75, 100.50);
    }

    function onShow() as Void {
        mShown = true;
        // Start in PREVIEW so START / swipe / hold UP / BACK all work; menu PAN/ZOOM enters BROWSE.
        setMapMode(mWantBrowse ? WatchUi.MAP_MODE_BROWSE : WatchUi.MAP_MODE_PREVIEW);
        mWantBrowse = false;
        mFlight.mMapMoved = false;
        refreshOverlays();
        applyArea();
    }

    function onHide() as Void {
        mShown = false;
        if (mAreaTimer != null) { mAreaTimer.stop(); }
    }

    function onPosition() as Void {
        if (!mShown || mFlight.mLat == null) { return; }
        if (!mFlight.mMapMoved && !mFlight.isTopoPanning()) {
            var now = System.getTimer();
            var moved = mAreaLat == null
                || nmBetween(mAreaLat, mAreaLon, mFlight.mLat, mFlight.mLon) > GMAP_RANGES[mFlight.mGRange] * 0.08;
            if (mAreaLat == null || (moved && (now - mLastAreaMs >= POS_RECENTER_MS || now < mLastAreaMs))) {
                setRange();
            }
        }
        // rebuild airspace dots after flying 8 NM from where they were built
        if (mAsLat == null || nmBetween(mAsLat, mAsLon, mFlight.mLat, mFlight.mLon) > 8.0) {
            refreshOverlays();
        }
    }

    function setRange() as Void {
        if (!mShown || mFlight.mLat == null) { return; }
        var now = System.getTimer();
        var elapsed = now - mLastAreaMs;
        if (elapsed >= AREA_MIN_MS || elapsed < 0) {
            applyArea();
            return;
        }
        if (mAreaTimer == null) {
            mAreaTimer = new Timer.Timer();
        }
        mAreaTimer.stop();
        var wait = AREA_MIN_MS - elapsed;
        if (wait < 50) { wait = 50; }
        mAreaTimer.start(method(:applyArea), wait, false);
    }

    function applyArea() as Void {
        if (!mShown || mFlight.mLat == null) { return; }
        mLastAreaMs = System.getTimer();
        mAreaLat = mFlight.mLat + mFlight.mPanLat;
        mAreaLon = mFlight.mLon + mFlight.mPanLon;
        updateArea(mAreaLat, mAreaLon);
        WatchUi.requestUpdate();
    }

    private function updateArea(lat as Numeric, lon as Numeric) as Void {
        var span = GMAP_RANGES[mFlight.mGRange] / 60.0;
        var cosLat = Math.cos(Math.toRadians(lat));
        var lonSpan = span / (cosLat < 0.1 ? 0.1 : cosLat);
        var centerLat = lat + span * (2 * MAP_SHIP_Y - 1);
        var north = centerLat + span;
        var south = centerLat - span;
        setMapVisibleArea(location(north > 90.0 ? 90.0 : north, wrapLongitude(lon - lonSpan)),
                          location(south < -90.0 ? -90.0 : south, wrapLongitude(lon + lonSpan)));
    }

    function refreshOverlays() as Void {
        if (!mShown) { return; }

        clear();
        var markers = [];
        var airports = mFlight.mAps as Array<Array>;
        for (var i = 0; i < airports.size(); i++) {
            var airport = airports[i];
            markers.add(marker(airport[0], airport[2], airport[3]));
        }

        var route = mFlight.mTrk.mWpts as Array<Array>;
        var offRoute = mFlight.mTrk.mOff as Array<Array>;
        for (var j = 0; j < route.size(); j++) {
            var waypoint = route[j];
            markers.add(wptMarker(waypoint[0], waypoint[1], waypoint[2], 0));
        }
        for (var k = 0; k < offRoute.size(); k++) {
            var off = offRoute[k];
            markers.add(wptMarker(off[0], off[1], off[2], 1));
        }
        addAirspaceDots(markers);
        if (markers.size() > 0) { setMapMarker(markers); }

        if (route.size() >= 2) {
            var line = new WatchUi.MapPolyline();
            line.setColor(Graphics.COLOR_PURPLE);
            line.setWidth(6);
            for (var n = 0; n < route.size(); n++) {
                line.addLocation(location(route[n][1], route[n][2]));
            }
            setPolyline(line);
        }
    }

    // MapView supports only ONE polyline (used by ROUTE), so airspace P/R/D boundaries are drawn as
    // small dot markers along each boundary: Garmin projects them, so they stay right while panning / zooming.
    private function addAirspaceDots(markers as Array) as Void {
        var lat0 = mFlight.mLat != null ? mFlight.mLat : 13.75;
        var lon0 = mFlight.mLon != null ? mFlight.mLon : 100.50;
        mAsLat = mFlight.mLat;
        mAsLon = mFlight.mLon;
        var all = mFlight.mAs as Array<Array>;
        var near = [];
        var total = 0.0;
        for (var i = 0; i < all.size(); i++) {
            var z = all[i];
            var d = z[4] as Array<Numeric>;
            if (nmBetween(lat0, lon0, d[0], d[1]) > AS_NEAR_NM + 30.0) { continue; }
            var pts = boundary(z[3], d);
            var per = 0.0;
            for (var j = 1; j < pts.size(); j++) { per += nmBetween(pts[j - 1][0], pts[j - 1][1], pts[j][0], pts[j][1]); }
            near.add([z, pts, per]);
            total += per;
        }
        if (near.size() == 0) { return; }
        var step = total / AS_MAX_DOTS;
        if (step < 0.8) { step = 0.8; }
        for (var a = 0; a < near.size(); a++) {
            var z = near[a][0];
            var pts = near[a][1] as Array<Array>;
            var icon = asIcon(z[0]);
            var lab = new WatchUi.MapMarker(location(pts[0][0], pts[0][1]));
            lab.setIcon(icon, 2, 2);
            lab.setLabel(z[1]);
            markers.add(lab);
            var carry = 0.0;
            for (var j = 1; j < pts.size(); j++) {
                var la = pts[j - 1][0];
                var lo = pts[j - 1][1];
                var seg = nmBetween(la, lo, pts[j][0], pts[j][1]);
                var t = step - carry;
                while (t <= seg) {
                    var f = t / seg;
                    var dot = new WatchUi.MapMarker(location(la + (pts[j][0] - la) * f, lo + (pts[j][1] - lo) * f));
                    dot.setIcon(icon, 2, 2);
                    markers.add(dot);
                    t += step;
                }
                carry = seg - (t - step);
            }
        }
    }

    private var mIcons = null;   // dot bitmaps P / R / D, loaded once
    private var mWptIcons = null; // route / off-route Wpt bitmaps, loaded once

    private function wptIcon(kind as Number) {
        if (mWptIcons == null) {
            mWptIcons = [WatchUi.loadResource(Rez.Drawables.WptR), WatchUi.loadResource(Rez.Drawables.WptO)];
        }
        return mWptIcons[kind];
    }

    private function asIcon(t as String) {
        if (mIcons == null) {
            mIcons = [WatchUi.loadResource(Rez.Drawables.AsP), WatchUi.loadResource(Rez.Drawables.AsR),
                      WatchUi.loadResource(Rez.Drawables.AsD)];
        }
        return mIcons[t.equals("P") ? 0 : (t.equals("R") ? 1 : 2)];
    }

    // boundary as a closed list of [lat, lon]: C = circle [lat, lon, rNM], S = sector [lat, lon, rNM, brg1, brg2],
    // P = polygon [lat, lon, lat, lon, ...]
    private function boundary(shape as String, d as Array<Numeric>) as Array<Array> {
        var pts = [] as Array<Array>;
        if (shape.equals("C") || shape.equals("S")) {
            var b1 = 0.0;
            var b2 = 360.0;
            if (shape.equals("S")) {
                b1 = d[3].toFloat();
                b2 = d[4].toFloat();
                if (b2 <= b1) { b2 += 360.0; }
                pts.add([d[0], d[1]]);
            }
            var k = Math.cos(Math.toRadians(d[0]));
            for (var b = b1; b <= b2 + 0.01; b += 10.0) {
                var r = Math.toRadians(b);
                pts.add([d[0] + d[2] / 60.0 * Math.cos(r), d[1] + d[2] / 60.0 * Math.sin(r) / k]);
            }
            pts.add(pts[0]);
        } else {
            for (var i = 0; i + 1 < d.size(); i += 2) { pts.add([d[i], d[i + 1]]); }
            pts.add(pts[0]);
        }
        return pts;
    }

    private function nmBetween(la1 as Numeric, lo1 as Numeric, la2 as Numeric, lo2 as Numeric) as Float {
        var dy = (la2 - la1) * 60.0;
        var dx = (lo2 - lo1) * 60.0 * Math.cos(Math.toRadians((la1 + la2) / 2.0));
        return Math.sqrt(dx * dx + dy * dy).toFloat();
    }

    private function wrapLongitude(degrees as Numeric) as Numeric {
        if (degrees < -180) { return degrees + 360; }
        if (degrees > 180) { return degrees - 360; }
        return degrees;
    }

    private function location(lat as Numeric, lon as Numeric) as Position.Location {
        return new Position.Location({ :latitude => lat, :longitude => lon, :format => :degrees });
    }

    // SPD 14 DEC: route Wpts purple squares, off-route Wpts blue triangles (kind 0 / 1)
    private function wptMarker(label as String, lat as Numeric, lon as Numeric, kind as Number) as WatchUi.MapMarker {
        var pin = new WatchUi.MapMarker(location(lat, lon));
        pin.setIcon(wptIcon(kind), kind == 0 ? 5 : 7, kind == 0 ? 5 : 8);
        pin.setLabel(label);
        return pin;
    }

    private function marker(label as String, lat as Numeric, lon as Numeric) as WatchUi.MapMarker {
        var pin = new WatchUi.MapMarker(location(lat, lon));
        pin.setIcon(WatchUi.MAP_MARKER_ICON_PIN, 0, 0);
        pin.setLabel(label);
        return pin;
    }

    // SPD 14 DEC: no status text; scale bar at the bottom like the Garmin map's own (map height = 2 x range NM)
    function onUpdate(dc as Graphics.Dc) as Void {
        MapView.onUpdate(dc);
        var w = dc.getWidth();
        var h = dc.getHeight();
        var nmPerPx = 2.0 * GMAP_RANGES[mFlight.mGRange] / h;
        // short bars in metres, longer in NM
        var steps = [10 / 1852.0, 20 / 1852.0, 50 / 1852.0, 100 / 1852.0, 0.1, 0.2, 0.5, 1, 2, 5, 10, 20, 50];
        var labels = ["10 m", "20 m", "50 m", "100 m", "0.1 NM", "0.2 NM", "0.5 NM", "1 NM", "2 NM", "5 NM",
                      "10 NM", "20 NM", "50 NM"];
        var nm = steps[0];
        var lbl = labels[0];
        for (var i = 0; i < steps.size(); i++) {
            if (steps[i] / nmPerPx <= w * 0.3) { nm = steps[i]; lbl = labels[i]; }
        }
        var len = (nm / nmPerPx).toNumber();
        var cx = w / 2;
        var y = h - 22;
        var x0 = cx - len / 2;
        var x1 = cx + len / 2;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        dc.drawLine(x0, y, x1, y);
        dc.drawLine(x0, y - 6, x0, y + 1);
        dc.drawLine(x1, y - 6, x1, y + 1);
        dc.setPenWidth(1);
        dc.drawText(cx, y - 26, Graphics.FONT_XTINY, lbl, Graphics.TEXT_JUSTIFY_CENTER);
        if (mFlight.mTopoPanMode) {
            var cy = h / 2;
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(cx - 6, cy, cx + 6, cy);
            dc.drawLine(cx, cy - 6, cx, cy + 6);
            drawPanHud(dc, mFlight.mTopoPanTool);
        } else {
            // menu icon at START button (top-right, like native Garmin Map)
            var mx = (w * 0.78).toNumber();
            var my = (h * 0.25).toNumber();
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(mx, my, 20, 18);
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(2);
            dc.drawRectangle(mx, my, 20, 18);
            dc.drawLine(mx + 3, my + 6, mx + 17, my + 6);
            dc.drawLine(mx + 3, my + 12, mx + 17, my + 12);
            dc.setPenWidth(1);
        }
        mFlight.drawAlerts(dc);
    }
}
