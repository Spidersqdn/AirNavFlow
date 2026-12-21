import Toybox.Lang;
import Toybox.Math;
import Toybox.WatchUi;

// Native browse only. The delegate owns navigation, never the sync layers.
class AnfGarminMapDelegate extends WatchUi.BehaviorDelegate {
    private var mFlight as AnfView;

    function initialize(flight as AnfView) {
        BehaviorDelegate.initialize();
        mFlight = flight;
    }

    function onMenu() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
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
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }
}

class AnfBrowseMap extends WatchUi.MapTrackView {
    function initialize() {
        MapTrackView.initialize();
    }

    function onShow() as Void {
        applyBright();
        setMapMode(WatchUi.MAP_MODE_BROWSE);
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
