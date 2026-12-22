import Toybox.Lang;
import Toybox.Graphics;
import Toybox.Position;
import Toybox.Application;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;

// Persist a short checkpoint across VM exits that cannot be caught by Monkey C.
function anfMapStage(value) as Void {
    try {
        if (value == null) { Application.Storage.deleteValue("nativeStage"); }
        else { Application.Storage.setValue("nativeStage", value); }
    } catch (ex) { System.println("Map checkpoint unavailable"); }
}

function anfLastMapStage() {
    try { return Application.Storage.getValue("nativeStage"); }
    catch (ex) { return null; }
}

function anfMapLabel() {
    var last = anfLastMapStage();
    return last instanceof String ? "Last: " + last : "Pan / Zoom";
}

// No track session, marker list, synced coordinates or drawing overlays.
// Only enter browse from the flight timer after a native preview has rendered.
class AnfUsbMap extends WatchUi.MapView {
    var mReady = false;
    var mShown = false;
    var mPending = true;
    var mChecking = false;
    var mManual = false;

    function initialize(lat, lon, rangeNm, manual) {
        MapView.initialize();
        mManual = manual;
        anfMapStage("BOUNDS");
        var dy = rangeNm / 60.0;
        var k = Math.cos(Math.toRadians(lat));
        var dx = dy / (k < 0.05 ? 0.05 : k);
        var west = lon - dx;
        var east = lon + dx;
        if (west < -180) { west += 360; }
        if (east > 180) { east -= 360; }
        setMapVisibleArea(point(lat + dy > 90 ? 90 : lat + dy, west),
                          point(lat - dy < -90 ? -90 : lat - dy, east));
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
    }

    private function point(lat, lon) as Position.Location {
        return new Position.Location({ :latitude => lat.toDouble(),
            :longitude => lon.toDouble(), :format => :degrees });
    }

    function onShow() as Void { mShown = true; }
    function onHide() as Void { mShown = false; }

    function onUpdate(dc as Graphics.Dc) as Void {
        MapView.onUpdate(dc);
        mReady = true;
        if (mChecking) {
            mChecking = false;
            anfMapStage(null);
        }
    }

    function startBrowse() as Void {
        mPending = false;
        anfMapStage("BROWSE");
        try {
            setMapMode(WatchUi.MAP_MODE_BROWSE);
            mChecking = true;
            WatchUi.requestUpdate();
        } catch (ex) {
            if (WatchUi has :showToast) { WatchUi.showToast("MAP BROWSE ERR", {}); }
        }
    }

    function afterFrame() as Void {
        if (!mPending || !mShown || !mReady) { return; }
        mPending = false;
        if (mManual) {
            anfMapStage(null);
            if (WatchUi has :showToast) { WatchUi.showToast("START: PAN / ZOOM", {}); }
        } else { startBrowse(); }
    }
}

// Native browse only. The delegate owns navigation, never the sync layers.
class AnfGarminMapDelegate extends WatchUi.BehaviorDelegate {
    private var mFlight as AnfView;

    private var mMap as AnfUsbMap;
    private var mLastBack = null;

    function initialize(flight as AnfView, map as AnfUsbMap) {
        BehaviorDelegate.initialize();
        mFlight = flight;
        mMap = map;
    }

    function onMenu() as Boolean {
        mFlight.mUsbMap = null;
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        anfMenu(mFlight);
        return true;
    }

    function onKey(evt) as Boolean {
        var key = evt.getKey();
        if (BM_ON && (key == WatchUi.KEY_ESC || key == WatchUi.KEY_LAP)) {
            return onBack();
        }
        if (BM_ON && key == WatchUi.KEY_ENTER) { return onSelect(); }
        if (key == WatchUi.KEY_MENU) {
            return onMenu();
        }
        return false;
    }

    function onSelect() as Boolean {
        if (!BM_ON || mMap.getMapMode() != WatchUi.MAP_MODE_PREVIEW) { return false; }
        mMap.startBrowse();
        return true;
    }

    function onBack() as Boolean {
        if (BM_ON) {
            // Some watches deliver both a behavior and a raw key for one press.
            var now = System.getTimer();
            if (mLastBack != null && now - mLastBack >= 0 && now - mLastBack < 120) { return true; }
            mLastBack = now;
            // Read the native state: firmware may have already left browse mode.
            if (mMap.getMapMode() == WatchUi.MAP_MODE_BROWSE) {
                mMap.setMapMode(WatchUi.MAP_MODE_PREVIEW);
                WatchUi.requestUpdate();
                return true;
            }
        }
        // Consume a duplicate raw BACK delivered to the newly revealed MAP.
        mFlight.mUsbMap = null;
        if (BM_ON) { mFlight.mNativeBackMs = System.getTimer(); }
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        return true;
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
