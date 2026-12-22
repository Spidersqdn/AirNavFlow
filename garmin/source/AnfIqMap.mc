import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.WatchUi;
import Toybox.System;
import Toybox.Application;

// Separate from the USB recovery marker. A failed native render leaves the
// marker in Storage so the next launch can use the flight view safely.
function anfIqCheckpoint(stage) as Void {
    try {
        if (stage == null) { Application.Storage.deleteValue("iqMapStage"); }
        else { Application.Storage.setValue("iqMapStage", stage); }
    } catch (ex) { System.println(ex.toString()); }
}

function anfIqRecovery() as Boolean {
    try { return Application.Storage.getValue("iqMapStage") != null; }
    catch (ex) { return true; }
}

// Store only. Garmin renders the map. Reuse the same view for pan/zoom.
// Keep marker allocation bounded even with two installed countries.
class AnfIqMap extends WatchUi.MapView {
    private var mFlight as AnfView;
    private var mBrowsing = false;
    var mReady = false;
    var mStarted = 0;
    private var mPinReady = false;
    private var mPinCheckpoint = false;
    private var mDirty = true;
    private var mPinLat = null;
    private var mPinLon = null;
    private var mCenterLat = null;
    private var mCenterLon = null;
    private var mLive = false;
    private const MAX_PINS = 40;

    function initialize(flight as AnfView) {
        MapView.initialize();
        mFlight = flight;
        mStarted = System.getTimer();
        var screen = System.getDeviceSettings();
        setScreenVisibleArea(0, 0, screen.screenWidth, screen.screenHeight);
        anfIqCheckpoint("BOUNDS");
        // Establish valid bounds before the first render. Defer pins to the timer.
        var center = initialCenter();
        centerOn(center[0], center[1]);
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
    }

    private function initialCenter() as Array {
        if (mFlight.mLat != null && mFlight.mLon != null) {
            return [mFlight.mLat, mFlight.mLon];
        }
        var route = mFlight.mTrk.mWpts as Array;
        if (route.size() > 0 && route[0] instanceof Array && route[0].size() >= 3) {
            var first = route[0] as Array;
            return [first[1], first[2]];
        }
        return mFlight.packCenter();
    }

    private function location(lat, lon) as Position.Location {
        return new Position.Location({ :latitude => lat.toDouble(), :longitude => lon.toDouble(), :format => :degrees });
    }

    private function centerOn(lat, lon) {
        var span = RANGES[mFlight.mRange] / 60.0;
        var k = Math.cos(Math.toRadians(lat));
        var dx = span / (k < 0.05 ? 0.05 : k);
        var west = lon - dx;
        var east = lon + dx;
        if (west < -180) { west += 360; }
        if (east > 180) { east -= 360; }
        setMapVisibleArea(location(lat + span > 90 ? 90 : lat + span, west),
                          location(lat - span < -90 ? -90 : lat - span, east));
        mCenterLat = lat;
        mCenterLon = lon;
    }

    private function addPins(pins as Array, rows as Array, col, limit, lat, lon, dy, dx) as Void {
        for (var i = 0; i < rows.size() && pins.size() < limit; i++) {
            if (!(rows[i] instanceof Array)) { continue; }
            var row = rows[i] as Array;
            if (row.size() <= col + 1 || !(row[0] instanceof String)) { continue; }
            var y = row[col];
            var x = row[col + 1];
            if (x == null || y == null || x < -180 || x > 180 || y < -90 || y > 90) { continue; }
            var delta = (x - lon).abs();
            if ((y - lat).abs() > dy || (delta > dx && delta < 360 - dx)) { continue; }
            var pin = new WatchUi.MapMarker(location(y, x));
            pin.setLabel(row[0].toString());
            pins.add(pin);
        }
    }

    function refresh() as Void {
        if (!mReady || mBrowsing) { return; }
        if (!(WatchUi has :getCurrentView) || WatchUi.getCurrentView()[0] != self) { return; }
        // Do not modify markers/bounds until the native preview has rendered.
        if (!mPinReady) { mPinReady = true; return; }
        try {
            var lat = mFlight.mLat;
            var lon = mFlight.mLon;
            var live = lat != null && lon != null && !mFlight.gpsLost();
            if (!live && !mDirty && !mLive) { return; }
            if (!live) {
                var center = initialCenter();
                lat = center[0];
                lon = center[1];
            }
            var span = RANGES[mFlight.mRange] / 60.0;
            var k = Math.cos(Math.toRadians(lat));
            var dx = span / (k < 0.05 ? 0.05 : k);
            var reload = mDirty || mLive != live || mPinLat == null ||
                (lat - mPinLat).abs() > span * 0.2 || (lon - mPinLon).abs() > dx * 0.2;
            if (reload) {
                if (!mPinCheckpoint) { anfIqCheckpoint("PINS"); mPinCheckpoint = true; }
                var pins = [] as Array<WatchUi.MapMarker>;
                var trk = mFlight.mTrk;
                // Reserve room for airports even on dense flight plans.
                addPins(pins, trk.mWpts, 1, 30, lat, lon, span * 1.3, dx * 1.3);
                addPins(pins, trk.mOff, 1, 30, lat, lon, span * 1.3, dx * 1.3);
                addPins(pins, mFlight.mAps, 2, MAX_PINS, lat, lon, span * 1.3, dx * 1.3);
                clear();
                if (pins.size() > 0) { setMapMarker(pins); }
                mPinLat = lat;
                mPinLon = lon;
            }
            if (reload || (lat - mCenterLat).abs() > span / 300.0 ||
                (lon - mCenterLon).abs() > dx / 300.0) { centerOn(lat, lon); }
            mDirty = false;
            mLive = live;
        } catch (ex) {
            mLive = false;
            mDirty = false;
            mFlight.mStatus = "MAP DATA ERR";
            mFlight.failIqMap = true;
        }
    }

    function invalidatePins() as Void {
        mDirty = true;
    }

    // Preserve native lifecycle callbacks; do not override onShow/onHide.
    function timedOut() as Boolean {
        return !mReady && System.getTimer() - mStarted >= 5000;
    }

    function beginBrowse() as Void {
        if (!mReady) { return; }
        try {
            setMapMode(WatchUi.MAP_MODE_BROWSE);
            mBrowsing = true;
            WatchUi.requestUpdate();
        } catch (ex) { mFlight.failIqMap = true; }
    }

    function endBrowse() as Boolean {
        if (!mBrowsing) { return false; }
        try {
            setMapMode(WatchUi.MAP_MODE_PREVIEW);
            mBrowsing = false;
            invalidatePins();
            WatchUi.requestUpdate();
        } catch (ex) { mFlight.failIqMap = true; }
        return true;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        // First frame is native only. Draw optional alerts after startup.
        if (!mReady) { anfIqCheckpoint("DRAW"); }
        MapView.onUpdate(dc);
        if (!mReady) {
            mReady = true;
            anfIqCheckpoint("FRAME");
            return;
        }
        if (!mPinReady || mBrowsing) { return; }
        try {
            if (mLive && !mFlight.gpsLost()) {
                var x = dc.getWidth() / 2;
                var y = dc.getHeight() / 2;
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(x, y, 6);
                dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(x, y, 4);
            }
            mFlight.drawAlerts(dc);
        } catch (ex) { mFlight.failIqMap = true; }
    }
}
