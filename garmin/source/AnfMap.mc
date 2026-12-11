import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

// Garmin draws the installed map and projects the aviation markers onto it.
class AnfMap extends WatchUi.MapTrackView {
    private var mFlight as AnfView;
    private var mShown = false;
    private var mAreaSet = false;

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
        // TOUCH on = map opens ready for touch (BROWSE), so Map Only touch setting works here too
        setMapMode(gTouch ? WatchUi.MAP_MODE_BROWSE : WatchUi.MAP_MODE_PREVIEW);
        mFlight.mMapMoved = false;
        refreshOverlays();
        setRange();
    }

    function onHide() as Void {
        mShown = false;
    }

    function onPosition() as Void {
        if (!mAreaSet) { setRange(); }
    }

    function setRange() as Void {
        if (!mShown || mFlight.mLat == null) { return; }

        updateArea(mFlight.mLat, mFlight.mLon);
        mAreaSet = true;
    }

    private function updateArea(lat as Numeric, lon as Numeric) as Void {
        var span = RANGES[mFlight.mRange] / 60.0;
        var cosLat = Math.cos(Math.toRadians(lat));
        var lonSpan = span / (cosLat < 0.1 ? 0.1 : cosLat);
        var north = lat + span;
        var south = lat - span;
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
            markers.add(marker(waypoint[0], waypoint[1], waypoint[2]));
        }
        for (var k = 0; k < offRoute.size(); k++) {
            var off = offRoute[k];
            markers.add(marker(off[0], off[1], off[2]));
        }
        if (markers.size() > 0) { setMapMarker(markers); }

        if (route.size() >= 2) {
            var line = new WatchUi.MapPolyline();
            line.setColor(Graphics.COLOR_BLUE);
            line.setWidth(3);
            for (var n = 0; n < route.size(); n++) {
                line.addLocation(location(route[n][1], route[n][2]));
            }
            setPolyline(line);
        }
    }

    private function wrapLongitude(degrees as Numeric) as Numeric {
        if (degrees < -180) { return degrees + 360; }
        if (degrees > 180) { return degrees - 360; }
        return degrees;
    }

    private function location(lat as Numeric, lon as Numeric) as Position.Location {
        return new Position.Location({ :latitude => lat, :longitude => lon, :format => :degrees });
    }

    private function marker(label as String, lat as Numeric, lon as Numeric) as WatchUi.MapMarker {
        var pin = new WatchUi.MapMarker(location(lat, lon));
        pin.setIcon(WatchUi.MAP_MARKER_ICON_PIN, 0, 0);
        pin.setLabel(label);
        return pin;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        MapView.onUpdate(dc);
        var cx = dc.getWidth() / 2;
        var h = dc.getHeight();
        var status = !mFlight.mStatus.equals("") ? mFlight.mStatus
            : (mFlight.mMapMoved ? "BACK = GPS" : (gTouch ? "GARMIN MAP  TOUCH" : "GARMIN MAP"));
        var readout = mFlight.mLat == null ? "WAITING GPS"
            : "GS " + mFlight.mGsKt.toNumber() + " KT  R" + RANGES[mFlight.mRange];
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.drawText(cx, h - 48, Graphics.FONT_XTINY, status, Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(cx, h - 29, Graphics.FONT_XTINY, readout, Graphics.TEXT_JUSTIFY_CENTER);
    }
}
