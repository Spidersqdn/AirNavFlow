import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// MAP Hold UP > AIRPORT DATA: choose NEAREST (10 airports -> INFO) or AIRPORT (VT + 2-letter ICAO -> INFO).
function anfAirportDataMenu(v) as Void {
    var m = new WatchUi.Menu2({ :title => "AIRPORT DATA" });
    m.addItem(new WatchUi.MenuItem("NEAREST", "10 airports", :near, {}));
    m.addItem(new WatchUi.MenuItem("AIRPORT", "enter ICAO", :icao, {}));
    WatchUi.pushView(m, new AnfAirportDataDelegate(v), WatchUi.SLIDE_UP);
}

class AnfAirportDataDelegate extends WatchUi.Menu2InputDelegate {
    var mV;

    function initialize(v) {
        Menu2InputDelegate.initialize();
        mV = v;
    }

    function onSelect(item) {
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == :near) {
            mV.showNearest();
        } else if (id == :icao) {
            anfDirectIcaoPicker(mV, true);
        }
    }
}

// TRACK / HSI Hold UP > DIRECT TO: choose NEAREST (10 airports), WAYPOINT (imported route), or AIRPORT (VT + 2-letter ICAO).
function anfDirectMenu(v) as Void {
    var m = new WatchUi.Menu2({ :title => "DIRECT TO" });
    m.addItem(new WatchUi.MenuItem("NEAREST", "10 airports", :near, {}));
    m.addItem(new WatchUi.MenuItem("WAYPOINT", "imported route", :wpt, {}));
    m.addItem(new WatchUi.MenuItem("AIRPORT", "enter ICAO", :icao, {}));
    WatchUi.pushView(m, new AnfDirectCategoryDelegate(v), WatchUi.SLIDE_UP);
}

class AnfDirectCategoryDelegate extends WatchUi.Menu2InputDelegate {
    var mV;

    function initialize(v) {
        Menu2InputDelegate.initialize();
        mV = v;
    }

    function onSelect(item) {
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == :near) {
            anfDirectNearest(mV);
        } else if (id == :wpt) {
            anfDirectWaypoints(mV);
        } else if (id == :icao) {
            anfDirectIcaoPicker(mV, false);
        }
    }
}

function anfDirectNearest(v) as Void {
    v.calcNear();
    if (v.mNear.size() == 0) {
        if (WatchUi has :showToast) { WatchUi.showToast("NO AIRPORT / GPS", {}); }
        return;
    }
    var m = new WatchUi.Menu2({ :title => "NEAREST" });
    for (var i = 0; i < v.mNear.size(); i++) {
        var row = v.mNear[i];
        var sub = row[1].format("%.1f") + " NM  " + row[2].toNumber().format("%03d") + "T";
        m.addItem(new WatchUi.MenuItem(v.mAps[row[0]][0], sub, 10000 + row[0], {}));
    }
    WatchUi.pushView(m, new AnfDirectDelegate(v), WatchUi.SLIDE_UP);
}

function anfDirectWaypoints(v) as Void {
    var trk = v.mTrk;
    if (trk.mWpts.size() == 0 && trk.mOff.size() == 0) {
        if (WatchUi has :showToast) { WatchUi.showToast("NO ROUTE", {}); }
        return;
    }
    var m = new WatchUi.Menu2({ :title => "WAYPOINT" });
    for (var j = 0; j < trk.mWpts.size(); j++) {
        var w = trk.mWpts[j];
        m.addItem(new WatchUi.MenuItem(w[0], anfDirectSub(trk, "ROUTE", w), 20000 + j, {}));
    }
    for (var k = 0; k < trk.mOff.size(); k++) {
        var o = trk.mOff[k];
        m.addItem(new WatchUi.MenuItem(o[0], anfDirectSub(trk, "OFF ROUTE", o), 30000 + k, {}));
    }
    WatchUi.pushView(m, new AnfDirectDelegate(v), WatchUi.SLIDE_UP);
}

function anfDirectSub(trk, kind, w) {
    if (trk.mLat == null) { return kind; }
    var d = trk.nm(trk.mLat, trk.mLon, w[1], w[2]).format("%.1f");
    var b = trk.brg(trk.mLat, trk.mLon, w[1], w[2]).toNumber().format("%03d");
    return d + " NM  " + b + "T";
}

function anfApplyDirect(v, target, routeIdx) as Void {
    var trk = v.mTrk;
    if (v.mMode == 3) {
        trk.mTrackAirport = target;
        trk.mPage = TRACK_AIRPORT;
        WatchUi.requestUpdate();
        return;
    }
    if (trk.mLat == null) {
        if (WatchUi has :showToast) { WatchUi.showToast("WAIT FOR GPS", {}); }
        return;
    }
    trk.mHsiRouteIdx = null;
    if (routeIdx != null) {
        trk.mNext = routeIdx;       // the route carries on from this Wpt once it is reached
        trk.mHsiRouteIdx = routeIdx;
        trk.updateNext(trk.mLat, trk.mLon);
    }
    trk.mHsiAirport = target;
    trk.mHsiOrigin = [trk.mLat, trk.mLon];
    WatchUi.requestUpdate();
}

class AnfDirectDelegate extends WatchUi.Menu2InputDelegate {
    var mV;
    private var mAirports;
    private var mWaypoints;
    private var mOffRoute;

    function initialize(v) {
        Menu2InputDelegate.initialize();
        mV = v;
        mAirports = v.mAps;
        mWaypoints = v.mTrk.mWpts;
        mOffRoute = v.mTrk.mOff;
    }

    function onSelect(item) {
        var id = item.getId() as Number;
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        var trk = mV.mTrk;
        // A sync or route import may have replaced the list behind this menu.
        if ((id >= 30000 && (mOffRoute != trk.mOff || id - 30000 >= trk.mOff.size())) ||
            (id >= 20000 && id < 30000 && (mWaypoints != trk.mWpts || id - 20000 >= trk.mWpts.size())) ||
            (id < 20000 && (id < 10000 || mAirports != mV.mAps || id - 10000 >= mV.mAps.size()))) {
            if (WatchUi has :showToast) { WatchUi.showToast("REOPEN DIRECT TO", {}); }
            return;
        }
        var target;
        var routeIdx = null;
        if (id >= 30000) {
            var o = trk.mOff[id - 30000];
            target = [o[0], o[0], o[1], o[2]];
        } else if (id >= 20000) {
            var n = id - 20000;
            var w = trk.mWpts[n];
            target = [w[0], w[0], w[1], w[2]];
            routeIdx = n;
        } else {
            target = mV.mAps[id - 10000];
        }
        anfApplyDirect(mV, target, routeIdx);
    }
}

// Prefixes come from every airport in the active data set.
function anfIcaoPrefixes(v) as Array<String> {
    var out = [] as Array<String>;
    var aps = v.mAps as Array;
    for (var i = 0; i < aps.size(); i++) {
        var icao = aps[i][0] as String;
        if (icao.length() == 4) {
            var p = icao.substring(0, 2);
            if (out.indexOf(p) < 0) { out.add(p); }
        }
    }
    if (out.size() > 0) { return out; }
    if (v.mPackCode.equals("MS")) { return ["WM", "WB", "WS"]; }
    if (v.mPackCode.equals("MY")) { return ["WM", "WB"]; }
    if (v.mPackCode.equals("SG")) { return ["WS"]; }
    if (v.mPackCode.equals("VN")) { return ["VV"]; }
    if (v.mPackCode.equals("MM")) { return ["VY"]; }
    if (v.mPackCode.equals("LA")) { return ["VL"]; }
    if (v.mPackCode.equals("KH")) { return ["VD"]; }
    return ["VT"];
}
