import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// Reversed so UP scrolls A->B->C and DOWN scrolls Z->Y->X in WatchUi.Picker
const ICAO_CHARS = "ZYXWVUTSRQPONMLKJIHGFEDCBA";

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

    function initialize(v) {
        Menu2InputDelegate.initialize();
        mV = v;
    }

    function onSelect(item) {
        var id = item.getId() as Number;
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        var trk = mV.mTrk;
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

// ---------- AIRPORT: VT + 2-letter ICAO picker ----------
class AnfLetterFactory extends WatchUi.PickerFactory {
    function initialize() {
        PickerFactory.initialize();
    }

    function getSize() as Number {
        return 26;
    }

    function getValue(index as Number) as Object? {
        return ICAO_CHARS.substring(index, index + 1);
    }

    function getDrawable(index as Number, selected as Boolean) as Drawable? {
        return new WatchUi.Text({
            :text => ICAO_CHARS.substring(index, index + 1),
            :color => Graphics.COLOR_WHITE,
            :font => Graphics.FONT_MEDIUM,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
    }
}

class AnfPrefixFactory extends WatchUi.PickerFactory {
    var mPrefixes as Array<String>;

    function initialize(prefixes as Array<String>) {
        PickerFactory.initialize();
        mPrefixes = prefixes;
    }

    function getSize() as Number {
        return mPrefixes.size();
    }

    function getValue(index as Number) as Object? {
        return mPrefixes[index];
    }

    function getDrawable(index as Number, selected as Boolean) as Drawable? {
        return new WatchUi.Text({
            :text => mPrefixes[index],
            :color => Graphics.COLOR_YELLOW,
            :font => Graphics.FONT_MEDIUM,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
    }
}

function anfIcaoPrefixes(v) as Array<String> {
    var out = [] as Array<String>;
    var aps = v.mAps as Array;
    for (var i = 0; i < aps.size(); i++) {
        var icao = aps[i][0] as String;
        if (icao.length() >= 2) {
            var p = icao.substring(0, 2);
            if (out.indexOf(p) < 0) { out.add(p); }
        }
    }
    if (out.size() > 0) { return out; }
    if (v.mPackCode.equals("MY")) { return ["WM", "WB"]; }
    if (v.mPackCode.equals("VN")) { return ["VV"]; }
    if (v.mPackCode.equals("MM")) { return ["VY"]; }
    if (v.mPackCode.equals("LA")) { return ["VL"]; }
    if (v.mPackCode.equals("KH")) { return ["VD"]; }
    return ["VT"];
}

function anfDirectIcaoPicker(v, forInfo as Boolean) as Void {
    var f = new AnfLetterFactory();
    var prefixes = anfIcaoPrefixes(v);
    var fixedPrefix = prefixes.size() == 1 ? prefixes[0] : null;
    var firstWheel;
    if (fixedPrefix != null) {
        firstWheel = new WatchUi.Text({
            :text => fixedPrefix,
            :color => Graphics.COLOR_LT_GRAY,
            :font => Graphics.FONT_MEDIUM,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
    } else {
        firstWheel = new AnfPrefixFactory(prefixes);
    }
    var last = Application.Storage.getValue("directIcao");
    var defs = [0, ICAO_CHARS.find("B"), ICAO_CHARS.find("D")];
    if (v.mAps.size() > 0) {
        var first = v.mAps[0][0] as String;
        if (first.length() == 4) {
            var p0 = prefixes.indexOf(first.substring(0, 2));
            var c1 = ICAO_CHARS.find(first.substring(2, 3));
            var c2 = ICAO_CHARS.find(first.substring(3, 4));
            if (p0 >= 0) { defs[0] = p0; }
            if (c1 != null) { defs[1] = c1; }
            if (c2 != null) { defs[2] = c2; }
        }
    }
    if (last instanceof String && last.length() == 4) {
        var lp = prefixes.indexOf(last.substring(0, 2));
        if (lp >= 0) {
            defs[0] = lp;
            var i1 = ICAO_CHARS.find(last.substring(2, 3));
            var i2 = ICAO_CHARS.find(last.substring(3, 4));
            if (i1 != null) { defs[1] = i1; }
            if (i2 != null) { defs[2] = i2; }
        }
    }
    var p = new WatchUi.Picker({
        :title => new WatchUi.Text({ :text => "AIRPORT ICAO", :color => Graphics.COLOR_WHITE,
                                     :locX => WatchUi.LAYOUT_HALIGN_CENTER, :locY => WatchUi.LAYOUT_VALIGN_BOTTOM }),
        :pattern => [firstWheel, f, f],
        :defaults => defs
    });
    WatchUi.pushView(p, new AnfIcaoDelegate(v, forInfo, fixedPrefix), WatchUi.SLIDE_UP);
}

class AnfIcaoDelegate extends WatchUi.PickerDelegate {
    var mV;
    var mForInfo as Boolean;
    var mFixedPrefix as String or Null;

    function initialize(v, forInfo as Boolean, fixedPrefix as String or Null) {
        PickerDelegate.initialize();
        mV = v;
        mForInfo = forInfo;
        mFixedPrefix = fixedPrefix;
    }

    function onAccept(values as Array) as Boolean {
        var icao = mFixedPrefix != null ? mFixedPrefix : "";
        for (var i = 0; i < values.size(); i++) {
            if (values[i] != null) { icao += values[i].toString(); }
        }
        Application.Storage.setValue("directIcao", icao);
        var found = null;
        for (var i = 0; i < mV.mAps.size(); i++) {
            if (mV.mAps[i][0].equals(icao)) {
                found = mV.mAps[i];
                break;
            }
        }
        if (found == null) {
            if (WatchUi has :showToast) { WatchUi.showToast(icao + " NOT FOUND", {}); }
            return true;
        }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (mForInfo) {
            mV.openAirportByIcao(icao);
            return true;
        }
        anfApplyDirect(mV, found, null);
        if (WatchUi has :showToast) { WatchUi.showToast("DIRECT " + icao, {}); }
        return true;
    }

    function onCancel() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }
}
