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

// A static Garmin MapView owns the main page. Only the menu creates a MapTrackView.
class AnfMap extends WatchUi.MapView {
    private var mFlight as AnfView;
    private var mLayers as AnfMapLayers;
    private var mShown = false;
    private var mDirty = true;
    private var mAlert = -1;

    function initialize(flight as AnfView) {
        MapView.initialize();
        mFlight = flight;
        mLayers = new AnfMapLayers(flight, false);
        mLayers.setup(self);
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
    }

    function onShow() as Void {
        mShown = true;
        applyBright();
        if (mDirty || mLayers.needsDots()) { refreshOverlays(); }
        else { mLayers.centerMap(self); }
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
    }

    function onHide() as Void {
        mShown = false;
    }

    function refreshOverlays() as Void {
        mDirty = !mShown;
        if (!mShown) { return; }
        mLayers.render(self);
        // Apply the requested bounds AFTER changing markers and the route.
        mLayers.centerMap(self);
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
    }

    function updateZoom() as Void {
        refreshOverlays();
        WatchUi.requestUpdate();
    }

    function onPosition() as Void {
        if (!mShown || mFlight.mLat == null) { return; }
        if (mLayers.needsDots()) { refreshOverlays(); }
        else if (mLayers.needsCenter()) { mLayers.centerMap(self); }
        else { checkAlerts(); return; }
        WatchUi.requestUpdate();
    }

    private function alertState() as Number {
        var now = System.getTimer();
        if (now < mFlight.mGpsOkUntil) { return 1; }
        if (now < mFlight.mBattShowUntil) { return 2; }
        return mFlight.gpsLost() ? 3 : 0;
    }

    function checkAlerts() as Void {
        if (mShown && mAlert != alertState()) { WatchUi.requestUpdate(); }
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        if (getMapMode() != WatchUi.MAP_MODE_PREVIEW) {
            setMapMode(WatchUi.MAP_MODE_PREVIEW);
        }
        MapView.onUpdate(dc);
        // Static MapView has no native own-ship symbol. Never mark the pack
        // center or a stale fix as the device position.
        if (mFlight.mLat != null && !mFlight.gpsLost()) {
            var x = dc.getWidth() / 2;
            var y = dc.getHeight() / 2;
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y, 7);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y, 6);
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y, 4);
        }
        mAlert = alertState();
        mFlight.drawAlerts(dc);
    }
}

class AnfBrowseMap extends WatchUi.MapTrackView {
    private var mFlight as AnfView;
    function initialize(flight as AnfView) {
        MapTrackView.initialize();
        mFlight = flight;
        var layers = new AnfMapLayers(flight, true);
        layers.setup(self);
        layers.render(self);
        layers.centerMap(self);
        setMapMode(WatchUi.MAP_MODE_BROWSE);
    }

    function onShow() as Void {
        applyBright();
        setMapMode(WatchUi.MAP_MODE_BROWSE);
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        MapTrackView.onUpdate(dc);
        mFlight.drawAlerts(dc);
    }
}

class AnfMapLayers {
    private var mFlight as AnfView;
    private var mBrowse as Boolean;
    private var mAsLat = null;
    private var mAsLon = null;
    private var mViewLat = null;
    private var mViewLon = null;
    private const AS_MAX_DOTS = 220;

    function initialize(flight as AnfView, browse as Boolean) {
        mFlight = flight;
        mBrowse = browse;
    }

    function setup(map as WatchUi.MapView) as Void {
        var screen = System.getDeviceSettings();
        map.setScreenVisibleArea(0, 0, screen.screenWidth, screen.screenHeight);
    }

    function needsDots() as Boolean {
        return mFlight.mLat != null && (mAsLat == null ||
            nmBetween(mAsLat, mAsLon, mFlight.mLat, mFlight.mLon) > RANGES[mFlight.mRange] * 0.2);
    }

    function needsCenter() as Boolean {
        // Recenter after roughly half a pixel of movement at the current scale.
        return mViewLat == null || mAsLat == null ||
            nmBetween(mViewLat, mViewLon, mFlight.mLat, mFlight.mLon) >
                RANGES[mFlight.mRange].toFloat() / System.getDeviceSettings().screenWidth;
    }

    function centerMap(map as WatchUi.MapView) as Void {
        var lat = mFlight.mLat;
        var lon = mFlight.mLon;
        if (lat == null) {
            var center = mFlight.packCenter();
            lat = center[0];
            lon = center[1];
        }
        mViewLat = lat;
        mViewLon = lon;
        var span = RANGES[mFlight.mRange] / 60.0;
        var cosLat = Math.cos(Math.toRadians(lat));
        var lonSpan = span / (cosLat < 0.1 ? 0.1 : cosLat);
        var north = lat + span;
        var south = lat - span;
        map.setMapVisibleArea(location(north > 90.0 ? 90.0 : north, wrapLongitude(lon - lonSpan)),
                          location(south < -90.0 ? -90.0 : south, wrapLongitude(lon + lonSpan)));
    }

    function render(map as WatchUi.MapView) as Void {
        map.clear();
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
        if (markers.size() > 0) { map.setMapMarker(markers); }

        if (route.size() >= 2) {
            var line = new WatchUi.MapPolyline();
            line.setColor(Graphics.COLOR_PURPLE);
            line.setWidth(6);
            for (var n = 0; n < route.size(); n++) {
                line.addLocation(location(route[n][1], route[n][2]));
            }
            map.setPolyline(line);
        }
    }

    // Clip each boundary edge to the preview plus a margin for movement.
    // A zone can cross the screen even if its center and both ends are outside.
    private function clipEdge(a, b, lat, lon, halfLat, halfLon) {
        var lo = 0.0;
        var hi = 1.0;
        for (var axis = 0; axis < 2; axis++) {
            var delta = b[axis] - a[axis];
            var offset = (axis == 0 ? lat : lon) - a[axis];
            var half = axis == 0 ? halfLat : halfLon;
            if (delta == 0) {
                if (offset.abs() > half) { return null; }
            } else {
                var t1 = (offset - half) / delta;
                var t2 = (offset + half) / delta;
                if (t1 > t2) { var tmp = t1; t1 = t2; t2 = tmp; }
                if (t1 > lo) { lo = t1; }
                if (t2 < hi) { hi = t2; }
                if (hi <= lo) { return null; }
            }
        }
        var dy = b[0] - a[0];
        var dx = b[1] - a[1];
        return [a[0] + lo * dy, a[1] + lo * dx, a[0] + hi * dy, a[1] + hi * dx];
    }

    // Keep the route polyline free. Distribute the marker budget by visible
    // edge length, without drawing connections between disjoint clipped edges.
    private function addAirspaceDots(markers as Array) as Void {
        var center = mFlight.packCenter();
        var lat = mFlight.mLat != null ? mFlight.mLat : center[0];
        var lon = mFlight.mLon != null ? mFlight.mLon : center[1];
        mAsLat = mFlight.mLat;
        mAsLon = mFlight.mLon;
        var range = RANGES[mFlight.mRange];
        var halfLat = range * 1.35 / 60.0;
        var k = Math.cos(Math.toRadians(lat));
        var halfLon = halfLat / (k < 0.1 ? 0.1 : k);
        // Two passes bound temporary storage to one zone on small watches.
        var total = sampleEdges(markers, lat, lon, halfLat, halfLon, 0.0);
        if (total <= 0.0) { return; }
        var step = total / AS_MAX_DOTS;
        var target = 2.0 * range * 6.0 / System.getDeviceSettings().screenWidth;
        if (step < target) { step = target; }
        sampleEdges(markers, lat, lon, halfLat, halfLon, step);
    }

    private function sampleEdges(markers, lat, lon, halfLat, halfLon, step) {
        var all = mFlight.mAs as Array<Array>;
        var total = 0.0;
        var t = 0.0;
        var count = 0;
        for (var i = 0; i < all.size(); i++) {
            var z = all[i];
            var d = z[4] as Array<Numeric>;
            var icon = asIcon(z[0]);
            if (step == 0.0) {
                var ctr = anfAirspaceCenter(z[3], d);
                if (mBrowse || ((ctr[0] - lat).abs() <= halfLat && (ctr[1] - lon).abs() <= halfLon)) {
                    var lab = new WatchUi.MapMarker(location(ctr[0], ctr[1]));
                    lab.setIcon(icon, 3, 3);
                    lab.setLabel(z[1]);
                    markers.add(lab);
                }
            }
            if (!mBrowse && (z[3].equals("C") || z[3].equals("S")) &&
                ((d[0] - lat).abs() > halfLat + d[2] / 60.0 ||
                 (d[1] - lon).abs() > halfLon + d[2] / (60.0 * Math.cos(Math.toRadians(d[0]))))) {
                continue;
            }
            var pts = boundary(z[3], d);
            for (var j = 1; j < pts.size(); j++) {
                var a = pts[j - 1];
                var b = pts[j];
                var edge = mBrowse ? [a[0], a[1], b[0], b[1]] : clipEdge(a, b, lat, lon, halfLat, halfLon);
                if (edge == null) { continue; }
                var len = nmBetween(edge[0], edge[1], edge[2], edge[3]);
                if (len <= 0.0) { continue; }
                if (step == 0.0) { total += len; continue; }
                while (t < len) {
                    var f = t / len;
                    var dot = new WatchUi.MapMarker(location(edge[0] + (edge[2] - edge[0]) * f,
                                                             edge[1] + (edge[3] - edge[1]) * f));
                    dot.setIcon(icon, 3, 3);
                    markers.add(dot);
                    count++;
                    if (count >= AS_MAX_DOTS) { return total; }
                    t += step;
                }
                t -= len;
            }
        }
        return total;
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
            for (var b = b1; b < b2 + 10.0; b += 10.0) {
                var r = Math.toRadians(b < b2 ? b : b2);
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
