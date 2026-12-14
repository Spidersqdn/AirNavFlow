import Toybox.Lang;
import Toybox.WatchUi;

// HSI Hold UP > DIRECT TO (SPD 14 DEC, replaces NEAREST there): nearest airports, then every route Wpt,
// then every off-route Wpt. The HSI then flies a leg from present position to the choice.
function anfDirectMenu(v) {
    v.calcNear();
    var trk = v.mTrk;
    var m = new WatchUi.Menu2({ :title => "DIRECT TO" });
    for (var i = 0; i < v.mNear.size(); i++) {
        var row = v.mNear[i];
        m.addItem(new WatchUi.MenuItem(v.mAps[row[0]][0], "AD " + row[1].format("%.1f") + " NM", 10000 + row[0], {}));
    }
    for (var j = 0; j < trk.mWpts.size(); j++) {
        var w = trk.mWpts[j];
        m.addItem(new WatchUi.MenuItem(w[0], anfDirectSub(trk, "ROUTE", w), 20000 + j, {}));
    }
    for (var k = 0; k < trk.mOff.size(); k++) {
        var o = trk.mOff[k];
        m.addItem(new WatchUi.MenuItem(o[0], anfDirectSub(trk, "OFF ROUTE", o), 30000 + k, {}));
    }
    if (v.mNear.size() == 0 && trk.mWpts.size() == 0 && trk.mOff.size() == 0) {
        if (WatchUi has :showToast) { WatchUi.showToast("NO WPT", {}); }
        return;
    }
    WatchUi.pushView(m, new AnfDirectDelegate(v), WatchUi.SLIDE_UP);
}

function anfDirectSub(trk, kind, w) {
    if (trk.mLat == null) { return kind; }
    return kind + " " + trk.nm(trk.mLat, trk.mLon, w[1], w[2]).format("%.1f") + " NM";
}

class AnfDirectDelegate extends WatchUi.Menu2InputDelegate {
    var mV;

    function initialize(v) {
        Menu2InputDelegate.initialize();
        mV = v;
    }

    function onSelect(item) {
        var id = item.getId() as Number;
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        var trk = mV.mTrk;
        if (trk.mLat == null) {
            if (WatchUi has :showToast) { WatchUi.showToast("WAIT FOR GPS", {}); }
            return;
        }
        var target;
        trk.mHsiRouteIdx = null;
        if (id >= 30000) {
            var o = trk.mOff[id - 30000];
            target = [o[0], o[0], o[1], o[2]];
        } else if (id >= 20000) {
            var n = id - 20000;
            var w = trk.mWpts[n];
            target = [w[0], w[0], w[1], w[2]];
            trk.mNext = n;              // the route carries on from this Wpt once it is reached
            trk.mHsiRouteIdx = n;
            trk.updateNext(trk.mLat, trk.mLon);
        } else {
            target = mV.mAps[id - 10000];
        }
        trk.mHsiAirport = target;
        trk.mHsiOrigin = [trk.mLat, trk.mLon];
        WatchUi.requestUpdate();
    }
}
