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

function anfSortStrings(arr as Array<String>) as Array<String> {
    for (var i = 1; i < arr.size(); i++) {
        var key = arr[i];
        var j = i - 1;
        while (j >= 0 && arr[j].compareTo(key) > 0) {
            arr[j + 1] = arr[j];
            j -= 1;
        }
        arr[j + 1] = key;
    }
    return arr;
}

function anfAllLetters() as Array<String> {
    var out = [] as Array<String>;
    for (var i = 0; i < 26; i++) {
        out.add(ICAO_CHARS.substring(i, i + 1));
    }
    return out;
}

function anfIcaoC1Opts(aps as Array, prefix as String) as Array<String> {
    var out = [] as Array<String>;
    for (var i = 0; i < aps.size(); i++) {
        var icao = aps[i][0] as String;
        if (icao.length() >= 4 && icao.substring(0, 2).equals(prefix)) {
            var ch = icao.substring(2, 3);
            if (out.indexOf(ch) < 0) { out.add(ch); }
        }
    }
    return out.size() > 0 ? anfSortStrings(out) : anfAllLetters();
}

function anfIcaoC2Opts(aps as Array, prefix as String, c1 as String) as Array<String> {
    var out = [] as Array<String>;
    for (var i = 0; i < aps.size(); i++) {
        var icao = aps[i][0] as String;
        if (icao.length() >= 4 && icao.substring(0, 2).equals(prefix) && icao.substring(2, 3).equals(c1)) {
            var ch = icao.substring(3, 4);
            if (out.indexOf(ch) < 0) { out.add(ch); }
        }
    }
    return out.size() > 0 ? anfSortStrings(out) : anfAllLetters();
}

class AnfIcaoView extends WatchUi.View {
    var mAps as Array;
    var mPrefixes as Array<String>;
    var mFixedPrefix as Boolean;
    var mPrefixIdx as Number;
    var mC1Opts as Array<String>;
    var mC2Opts as Array<String>;
    var mC1Idx as Number;
    var mC2Idx as Number;
    var mIdx as Number; // 0 = prefix (only when !mFixedPrefix), 1 = 3rd letter, 2 = 4th letter
    var mW as Number = 260;
    var mH as Number = 260;

    function initialize(aps as Array, prefixes as Array<String>, initIcao as String) {
        View.initialize();
        mAps = aps;
        mPrefixes = prefixes;
        mFixedPrefix = (prefixes.size() <= 1);
        mPrefixIdx = 0;
        if (initIcao.length() >= 2) {
            var p0 = mPrefixes.indexOf(initIcao.substring(0, 2));
            if (p0 >= 0) { mPrefixIdx = p0; }
        }
        mC1Opts = anfIcaoC1Opts(mAps, mPrefixes[mPrefixIdx]);
        mC1Idx = 0;
        if (initIcao.length() >= 3) {
            var i1 = mC1Opts.indexOf(initIcao.substring(2, 3));
            if (i1 >= 0) { mC1Idx = i1; }
        }
        mC2Opts = anfIcaoC2Opts(mAps, mPrefixes[mPrefixIdx], mC1Opts[mC1Idx]);
        mC2Idx = 0;
        if (initIcao.length() >= 4) {
            var i2 = mC2Opts.indexOf(initIcao.substring(3, 4));
            if (i2 >= 0) { mC2Idx = i2; }
        }
        mIdx = mFixedPrefix ? 1 : 0;
    }

    function minIdx() as Number {
        return mFixedPrefix ? 1 : 0;
    }

    function stepWheel(delta as Number) as Void {
        if (mIdx == 0 && !mFixedPrefix) {
            var n = mPrefixes.size();
            mPrefixIdx = (mPrefixIdx + delta + n) % n;
            mC1Opts = anfIcaoC1Opts(mAps, mPrefixes[mPrefixIdx]);
            mC1Idx = 0;
            mC2Opts = anfIcaoC2Opts(mAps, mPrefixes[mPrefixIdx], mC1Opts[mC1Idx]);
            mC2Idx = 0;
        } else if (mIdx == 1) {
            var n1 = mC1Opts.size();
            mC1Idx = (mC1Idx + delta + n1) % n1;
            mC2Opts = anfIcaoC2Opts(mAps, mPrefixes[mPrefixIdx], mC1Opts[mC1Idx]);
            mC2Idx = 0;
        } else {
            var n2 = mC2Opts.size();
            mC2Idx = (mC2Idx + delta + n2) % n2;
        }
        WatchUi.requestUpdate();
    }

    function selectColAt(x as Number) as Void {
        var colW = mW / 4;
        var left = (mW - colW * 3) / 2;
        var col = (x - left) / colW;
        if (col < minIdx()) { col = minIdx(); }
        if (col > 2) { col = 2; }
        if (col != mIdx) {
            mIdx = col;
            WatchUi.requestUpdate();
        }
    }

    function icaoString() as String {
        return mPrefixes[mPrefixIdx] + mC1Opts[mC1Idx] + mC2Opts[mC2Idx];
    }

    private function drawWheelCol(dc as Graphics.Dc, left as Number, colW as Number,
                                  label as String, prevLabel as String, nextLabel as String,
                                  active as Boolean, mainColor as Number) as Void {
        var cy = mH / 2;
        var boxH = mH * 28 / 100;
        var boxY = cy - boxH / 2;
        var hintDy = mH * 21 / 100;
        var x = left + colW / 2;
        if (active) {
            dc.setColor(nc(0x55AAFF), Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(2);
            dc.drawRoundedRectangle(left + 2, boxY, colW - 4, boxH, 6);
            dc.setPenWidth(1);
            dc.setColor(nc(0x666666), Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, cy - hintDy, Graphics.FONT_SMALL, prevLabel,
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.drawText(x, cy + hintDy, Graphics.FONT_SMALL, nextLabel,
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        } else {
            dc.setColor(nc(0x666666), Graphics.COLOR_TRANSPARENT);
            dc.drawLine(left + 6, boxY + boxH - 2, left + colW - 6, boxY + boxH - 2);
        }
        dc.setColor(nc(mainColor), Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, cy, Graphics.FONT_MEDIUM, label,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        mW = dc.getWidth();
        mH = dc.getHeight();
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        var cx = mW / 2;
        var pColW = mW * 28 / 100;
        var lColW = mW * 22 / 100;
        var totalW = pColW + lColW * 2;
        var x0 = cx - totalW / 2;
        var x1 = x0 + pColW;
        var x2 = x1 + lColW;

        // Header
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 11 / 100, Graphics.FONT_XTINY, "AIRPORT ICAO",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Prefix column (fixed grey when single prefix, yellow scrollable wheel when multi-prefix)
        var pn = mPrefixes.size();
        var pLabel = mPrefixes[mPrefixIdx];
        var pNext = mPrefixes[(mPrefixIdx + 1) % pn];
        var pPrev = mPrefixes[(mPrefixIdx + pn - 1) % pn];
        drawWheelCol(dc, x0, pColW, pLabel, pNext, pPrev,
            !mFixedPrefix && mIdx == 0,
            mFixedPrefix ? 0xAAAAAA : Graphics.COLOR_YELLOW);

        // 3rd letter wheel (database airports only)
        var n1 = mC1Opts.size();
        var c1Next = mC1Opts[(mC1Idx + 1) % n1];
        var c1Prev = mC1Opts[(mC1Idx + n1 - 1) % n1];
        drawWheelCol(dc, x1, lColW, mC1Opts[mC1Idx], c1Next, c1Prev,
            mIdx == 1,
            mIdx == 1 ? Graphics.COLOR_WHITE : 0xAAAAAA);

        // 4th letter wheel (database airports only)
        var n2 = mC2Opts.size();
        var c2Next = mC2Opts[(mC2Idx + 1) % n2];
        var c2Prev = mC2Opts[(mC2Idx + n2 - 1) % n2];
        drawWheelCol(dc, x2, lColW, mC2Opts[mC2Idx], c2Next, c2Prev,
            mIdx == 2,
            mIdx == 2 ? Graphics.COLOR_WHITE : 0xAAAAAA);
    }
}

function anfDirectIcaoPicker(v, forInfo as Boolean) as Void {
    var prefixes = anfIcaoPrefixes(v);
    var initIcao = prefixes[0] + "BD";
    if (v.mAps.size() > 0) {
        initIcao = v.mAps[0][0] as String;
    }
    var last = Application.Storage.getValue("directIcao");
    if (last instanceof String && last.length() == 4 && prefixes.indexOf(last.substring(0, 2)) >= 0) {
        initIcao = last;
    }
    var view = new AnfIcaoView(v.mAps as Array, prefixes, initIcao);
    WatchUi.pushView(view, new AnfIcaoDelegate(v, forInfo, view), WatchUi.SLIDE_UP);
}

class AnfIcaoDelegate extends WatchUi.BehaviorDelegate {
    var mV;
    var mForInfo as Boolean;
    var mView as AnfIcaoView;
    private var mDragY as Number or Null = null;
    private var mDidDrag as Boolean = false;

    function initialize(v, forInfo as Boolean, view as AnfIcaoView) {
        BehaviorDelegate.initialize();
        mV = v;
        mForInfo = forInfo;
        mView = view;
    }

    private function submit() as Void {
        var icao = mView.icaoString();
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
            return;
        }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (mForInfo) {
            mV.openAirportByIcao(icao);
            return;
        }
        anfApplyDirect(mV, found, null);
        if (WatchUi has :showToast) { WatchUi.showToast("DIRECT " + icao, {}); }
    }

    function onPreviousPage() as Boolean {
        mView.stepWheel(1);
        return true;
    }

    function onNextPage() as Boolean {
        mView.stepWheel(-1);
        return true;
    }

    function onSelect() as Boolean {
        if (mView.mIdx < 2) {
            mView.mIdx += 1;
            WatchUi.requestUpdate();
        } else {
            submit();
        }
        return true;
    }

    function onBack() as Boolean {
        if (mView.mIdx > mView.minIdx()) {
            mView.mIdx -= 1;
            WatchUi.requestUpdate();
            return true;
        }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }

    // Finger drag up/down directly scrolls the touched ICAO column (wheel feel)
    function onDrag(evt) as Boolean {
        var c = evt.getCoordinates();
        var t = evt.getType();
        if (t == WatchUi.DRAG_TYPE_START) {
            mView.selectColAt(c[0]);
            mDragY = c[1];
            mDidDrag = false;
        } else if (t == WatchUi.DRAG_TYPE_STOP) {
            mDragY = null;
        } else if (mDragY != null) {
            var stepPx = mView.mH / 12;
            if (stepPx < 16) { stepPx = 16; }
            var dy = (mDragY as Number) - c[1];
            while (dy >= stepPx) {
                mView.stepWheel(1);
                mDragY = (mDragY as Number) - stepPx;
                dy -= stepPx;
                mDidDrag = true;
            }
            while (dy <= -stepPx) {
                mView.stepWheel(-1);
                mDragY = (mDragY as Number) + stepPx;
                dy += stepPx;
                mDidDrag = true;
            }
        }
        return true;
    }

    function onSwipe(evt) as Boolean {
        if (mDidDrag) {
            mDidDrag = false;
            return true;
        }
        var dir = evt.getDirection();
        if (dir == WatchUi.SWIPE_UP) {
            mView.stepWheel(1);
        } else if (dir == WatchUi.SWIPE_DOWN) {
            mView.stepWheel(-1);
        } else if (dir == WatchUi.SWIPE_LEFT && mView.mIdx < 2) {
            mView.mIdx += 1;
            WatchUi.requestUpdate();
        } else if (dir == WatchUi.SWIPE_RIGHT && mView.mIdx > mView.minIdx()) {
            mView.mIdx -= 1;
            WatchUi.requestUpdate();
        }
        return true;
    }

    function onTap(evt) as Boolean {
        var c = evt.getCoordinates();
        var prevIdx = mView.mIdx;
        mView.selectColAt(c[0]);
        if (mView.mIdx == prevIdx) {
            if (c[1] < mView.mH * 38 / 100) {
                mView.stepWheel(1);
            } else if (c[1] > mView.mH * 62 / 100) {
                mView.stepWheel(-1);
            }
        }
        return true;
    }
}
