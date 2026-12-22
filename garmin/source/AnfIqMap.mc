import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.WatchUi;

// Store only. Garmin renders the map. Reuse the same view for pan/zoom.
// Keep marker allocation bounded even with two installed countries.
class AnfIqMap extends WatchUi.MapView {
    private var mFlight;
    private var mBrowsing = false;
    private var mShown = false;
    private var mDirty = true;
    private var mPinLat = null;
    private var mPinLon = null;
    private var mCenterLat = null;
    private var mCenterLon = null;
    private var mLive = false;
    private const MAX_PINS = 40;

    function initialize(flight) {
        MapView.initialize();
        mFlight = flight;
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
        // Establish valid bounds before the first render. Defer pins to the timer.
        var center = initialCenter();
        centerOn(center[0], center[1]);
    }

    private function initialCenter() {
        if (mFlight.mLat != null && mFlight.mLon != null) {
            return [mFlight.mLat, mFlight.mLon];
        }
        if (mFlight.mTrk.mWpts.size() > 0) {
            var first = mFlight.mTrk.mWpts[0];
            return [first[1], first[2]];
        }
        return mFlight.packCenter();
    }

    private function location(lat, lon) {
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

    private function addPins(pins, rows, col, limit, lat, lon, dy, dx) {
        for (var i = 0; i < rows.size() && pins.size() < limit; i++) {
            var row = rows[i];
            var y = row[col];
            var x = row[col + 1];
            var delta = (x - lon).abs();
            if ((y - lat).abs() > dy || (delta > dx && delta < 360 - dx)) { continue; }
            var pin = new WatchUi.MapMarker(location(y, x));
            pin.setLabel(row[0].toString());
            pins.add(pin);
        }
    }

    function refresh() as Void {
        if (!mShown || mBrowsing) { return; }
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
                var pins = [];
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
            if (reload || lat != mCenterLat || lon != mCenterLon) { centerOn(lat, lon); }
            mDirty = false;
            mLive = live;
        } catch (ex) {
            mLive = false;
            mDirty = false;
            mFlight.mStatus = "MAP DATA ERR";
        }
    }

    function invalidatePins() as Void {
        mDirty = true;
        refresh();
    }

    function onShow() as Void { mShown = true; }
    function onHide() as Void { mShown = false; }

    function beginBrowse() as Void {
        setMapMode(WatchUi.MAP_MODE_BROWSE);
        mBrowsing = true;
        WatchUi.requestUpdate();
    }

    function endBrowse() as Boolean {
        if (!mBrowsing) { return false; }
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
        mBrowsing = false;
        invalidatePins();
        WatchUi.requestUpdate();
        return true;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        MapView.onUpdate(dc);
        if (mBrowsing) { return; }
        if (mLive && !mFlight.gpsLost()) {
            var x = dc.getWidth() / 2;
            var y = dc.getHeight() / 2;
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y, 6);
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y, 4);
        }
        mFlight.drawAlerts(dc);
    }
}
