import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

// Sub-view delegate for GARMIN MAP in native MAP_MODE_BROWSE:
// leaves ALL pan/zoom keys (UP/DOWN/START) and touch drag events untouched for Garmin's native 3-mode UI.
// BACK returns to clean MAP_MODE_PREVIEW (.iq) or pops back to TOPO MAP (.prg).
class AnfGarminMapDelegate extends WatchUi.BehaviorDelegate {
    private var mFlight as AnfView;

    function initialize(flight as AnfView) {
        BehaviorDelegate.initialize();
        mFlight = flight;
    }

    function onMenu() as Boolean {
        if (!BM_ON) {
            mFlight.closeGarminBrowse();
        } else {
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        }
        anfMenu(mFlight);
        return true;
    }

    function onKey(evt) as Boolean {
        if (evt.getKey() == WatchUi.KEY_MENU) {
            return onMenu();
        }
        return false;
    }

    function onBack() as Boolean {
        if (!BM_ON) {
            mFlight.closeGarminBrowse();
        } else {
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        }
        return true;
    }
}

// Garmin draws the installed map in PREVIEW (primary MAP in garmin-iq) or native Pan/Zoom (MAP_MODE_BROWSE) with aviation overlays.
class AnfMap extends WatchUi.MapTrackView {
    private var mFlight as AnfView;
    private var mPreviewOnly as Boolean;
    private var mBrowse as Boolean;
    private var mZoomActive = false; // true while +/- zoom or browse UI is visible; BACK clears it to clean map first
    private var mShown = false;
    private var mDirty = true;      // rebuild markers only when data/route changes or aircraft moves > 10 NM
    private var mAsLat = null;      // where the airspace dots were last built
    private var mAsLon = null;
    private var mViewLat = null;    // where setMapVisibleArea was last centered
    private var mViewLon = null;
    private const AS_MAX_DOTS = 220;   // balanced marker budget for snappy fenix 7 MIP rendering
    private const AS_NEAR_NM = 90.0;   // wide default radius so panned / zoomed-out areas keep airspace plotted

    function initialize(flight as AnfView, browse as Boolean) {
        MapTrackView.initialize();
        mFlight = flight;
        mPreviewOnly = !browse;
        mBrowse = browse;
        var screen = System.getDeviceSettings();
        // Always fill the full screen (clipping top Y left a black NO GPS band on fenix 7).
        setScreenVisibleArea(0, 0, screen.screenWidth, screen.screenHeight);
        setMapMode(mBrowse ? WatchUi.MAP_MODE_BROWSE : WatchUi.MAP_MODE_PREVIEW);
        if (mFlight.mLat != null) {
            updateArea(mFlight.mLat, mFlight.mLon);
        } else {
            var center = mFlight.packCenter();
            updateArea(center[0], center[1]);
        }
        refreshOverlays();
    }

    // Only the separate PAN / ZOOM view may follow Garmin into browse mode.
    // Check both before drawing and before routing button/swipe events.
    function isBrowse() as Boolean {
        mBrowse = getMapMode() == WatchUi.MAP_MODE_BROWSE;
        if (mPreviewOnly && mBrowse) {
            setMapMode(WatchUi.MAP_MODE_PREVIEW);
            mBrowse = false;
        }
        return mBrowse;
    }

    function hasZoomOverlay() as Boolean {
        return mZoomActive || isBrowse();
    }

    function setBrowse(on as Boolean) as Void {
        if (mPreviewOnly && on) { return; }
        mBrowse = on;
        mZoomActive = on;
        setMapMode(on ? WatchUi.MAP_MODE_BROWSE : WatchUi.MAP_MODE_PREVIEW);
        if (!on) {
            if (mFlight.mLat != null) {
                updateArea(mFlight.mLat, mFlight.mLon);
            } else {
                var center = mFlight.packCenter();
                updateArea(center[0], center[1]);
            }
        }
        WatchUi.requestUpdate();
    }

    function onShow() as Void {
        mShown = true;
        applyBright();
        if (!mPreviewOnly && mBrowse) {
            setMapMode(WatchUi.MAP_MODE_BROWSE);
        } else {
            mZoomActive = false;
            setMapMode(WatchUi.MAP_MODE_PREVIEW);
            if (mFlight.mLat != null) {
                updateArea(mFlight.mLat, mFlight.mLon);
            } else {
                var center = mFlight.packCenter();
                updateArea(center[0], center[1]);
            }
        }
        if (mDirty) {
            refreshOverlays();
        }
    }

    function onHide() as Void {
        mShown = false;
        mZoomActive = false;
    }

    // Zoom changes only the visible bounding box; Garmin re-projects existing markers natively (instant).
    function updateZoom() as Void {
        mZoomActive = true;
        if (mFlight.mLat != null) {
            updateArea(mFlight.mLat, mFlight.mLon);
        } else {
            var center = mFlight.packCenter();
            updateArea(center[0], center[1]);
        }
        WatchUi.requestUpdate();
    }

    function onPosition() as Void {
        if (!mShown || mFlight.mLat == null) { return; }
        // In PREVIEW mode re-center only after moving > 0.15 NM (avoids 1 Hz full-map redraws when stationary).
        if (!isBrowse() && (mViewLat == null || nmBetween(mViewLat, mViewLon, mFlight.mLat, mFlight.mLon) > 0.15)) {
            updateArea(mFlight.mLat, mFlight.mLon);
        }
        // Rebuild local airspace dots only after flying 10 NM from where they were built.
        if (mAsLat == null || nmBetween(mAsLat, mAsLon, mFlight.mLat, mFlight.mLon) > 10.0) {
            refreshOverlays();
        }
    }

    private function updateArea(lat as Numeric, lon as Numeric) as Void {
        mViewLat = lat;
        mViewLon = lon;
        var span = RANGES[mFlight.mRange] / 60.0;
        var cosLat = Math.cos(Math.toRadians(lat));
        var lonSpan = span / (cosLat < 0.1 ? 0.1 : cosLat);
        var north = lat + span;
        var south = lat - span;
        setMapVisibleArea(location(north > 90.0 ? 90.0 : north, wrapLongitude(lon - lonSpan)),
                          location(south < -90.0 ? -90.0 : south, wrapLongitude(lon + lonSpan)));
    }

    function refreshOverlays() as Void {
        mDirty = false;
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
    // dense dot markers along each boundary: Garmin projects them, so they stay right while panning / zooming.
    private function addAirspaceDots(markers as Array) as Void {
        var center = mFlight.packCenter();
        var lat0 = mFlight.mLat != null ? mFlight.mLat : center[0];
        var lon0 = mFlight.mLon != null ? mFlight.mLon : center[1];
        mAsLat = mFlight.mLat;
        mAsLon = mFlight.mLon;
        var all = mFlight.mAs as Array<Array>;
        if (all.size() == 0) { return; }
        var nearR = RANGES[mFlight.mRange] * 3.0;
        if (nearR < AS_NEAR_NM) { nearR = AS_NEAR_NM; }
        if (nearR > 260.0) { nearR = 260.0; }
        var near = [];
        var total = 0.0;
        for (var i = 0; i < all.size(); i++) {
            var z = all[i];
            var d = z[4] as Array<Numeric>;
            var ctr = anfAirspaceCenter(z[3], d);
            if (!mBrowse && nmBetween(lat0, lon0, ctr[0], ctr[1]) > nearR) { continue; }
            var pts = boundary(z[3], d);
            var per = 0.0;
            for (var j = 1; j < pts.size(); j++) { per += nmBetween(pts[j - 1][0], pts[j - 1][1], pts[j][0], pts[j][1]); }
            near.add([z, pts, ctr]);
            total += per;
        }
        if (near.size() == 0) { return; }
        var step = total / AS_MAX_DOTS;
        var minStep = mBrowse ? 1.5 : 0.6;
        if (step < minStep) { step = minStep; }
        for (var a = 0; a < near.size(); a++) {
            var z = near[a][0];
            var pts = near[a][1] as Array<Array>;
            var ctr = near[a][2] as Array<Float>;
            var icon = asIcon(z[0]);
            var lab = new WatchUi.MapMarker(location(ctr[0], ctr[1]));
            lab.setIcon(icon, 3, 3);
            lab.setLabel(z[1]);
            markers.add(lab);
            var carry = 0.0;
            for (var j = 1; j < pts.size(); j++) {
                var la = pts[j - 1][0];
                var lo = pts[j - 1][1];
                var seg = nmBetween(la, lo, pts[j][0], pts[j][1]);
                var t = j == 1 ? 0.0 : (step - carry);
                while (t <= seg) {
                    var f = seg > 0.0 ? (t / seg) : 0.0;
                    var dot = new WatchUi.MapMarker(location(la + (pts[j][0] - la) * f, lo + (pts[j][1] - lo) * f));
                    dot.setIcon(icon, 3, 3);
                    markers.add(dot);
                    t += step;
                }
                carry = seg - (t - step);
            }
        }
    }

    private var mIcons = null;    // dot bitmaps P / R / D, loaded once
    private var mWptIcons = null; // route / off-route Wpt bitmaps, loaded once
    private var mApIcon = null;   // VFR purple airplane airport bitmap, loaded once

    private function apIcon() {
        if (mApIcon == null) {
            mApIcon = WatchUi.loadResource(Rez.Drawables.ApSym);
        }
        return mApIcon;
    }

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

    // Airport symbol matching .prg VFR chart (white disc, purple ring, purple airplane)
    private function marker(label as String, lat as Numeric, lon as Numeric) as WatchUi.MapMarker {
        var pin = new WatchUi.MapMarker(location(lat, lon));
        pin.setIcon(apIcon(), 10, 10);
        pin.setLabel(label);
        return pin;
    }

    // Native MAP_MODE_BROWSE draws its own +/-, ^/v, </>, 3 START dots, and scale bar.
    function onUpdate(dc as Graphics.Dc) as Void {
        isBrowse();
        MapView.onUpdate(dc);
        mFlight.drawAlerts(dc);
    }
}

// Compute the geographic center [lat, lon] of an airspace zone (Circle, Sector, or Polygon).
function anfAirspaceCenter(shape as String, d as Array<Numeric>) as Array<Float> {
    if (shape.equals("C")) {
        return [d[0].toFloat(), d[1].toFloat()];
    }
    if (shape.equals("S")) {
        var b1 = d[3].toFloat();
        var b2 = d[4].toFloat();
        if (b2 <= b1) { b2 += 360.0; }
        var mid = Math.toRadians((b1 + b2) / 2.0);
        var halfR = d[2].toFloat() * 0.5 / 60.0;
        var k = Math.cos(Math.toRadians(d[0]));
        if (k < 0.1) { k = 0.1; }
        return [(d[0] + halfR * Math.cos(mid)).toFloat(), (d[1] + halfR * Math.sin(mid) / k).toFloat()];
    }
    var n = d.size() / 2;
    if (n <= 0) { return [d[0].toFloat(), d[1].toFloat()]; }
    var sumLat = 0.0;
    var sumLon = 0.0;
    for (var i = 0; i + 1 < d.size(); i += 2) {
        sumLat += d[i].toFloat();
        sumLon += d[i + 1].toFloat();
    }
    return [(sumLat / n).toFloat(), (sumLon / n).toFloat()];
}
