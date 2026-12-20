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

class AnfIcaoView extends WatchUi.View {
    var mPrefixes as Array<String>;
    var mFixedPrefix as Boolean;
    var mPrefixIdx as Number;
    var mC1 as Number;
    var mC2 as Number;
    var mIdx as Number; // 0 = prefix (only when !mFixedPrefix), 1 = 3rd letter, 2 = 4th letter
    var mW as Number = 260;
    var mH as Number = 260;

    function initialize(prefixes as Array<String>, defs as Array<Number>) {
        View.initialize();
        mPrefixes = prefixes;
        mFixedPrefix = (prefixes.size() <= 1);
        mPrefixIdx = defs[0];
        mC1 = defs[1];
        mC2 = defs[2];
        mIdx = mFixedPrefix ? 1 : 0;
    }

    function minIdx() as Number {
        return mFixedPrefix ? 1 : 0;
    }

    function stepWheel(delta as Number) as Void {
        if (mIdx == 0 && !mFixedPrefix) {
            var n = mPrefixes.size();
            mPrefixIdx = (mPrefixIdx + delta + n) % n;
        } else if (mIdx == 1) {
            mC1 = (mC1 + delta + 26) % 26;
        } else {
            mC2 = (mC2 + delta + 26) % 26;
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
        return mPrefixes[mPrefixIdx]
             + ICAO_CHARS.substring(mC1, mC1 + 1)
             + ICAO_CHARS.substring(mC2, mC2 + 1);
    }

    private function drawWheelCol(dc as Graphics.Dc, x as Number, left as Number, colW as Number,
                                  boxY as Number, boxH as Number, cy as Number, hintDy as Number,
                                  label as String, prevLabel as String, nextLabel as String,
                                  active as Boolean, mainColor as Number) as Void {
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
        var cy = mH / 2;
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

        var boxH = mH * 28 / 100;
        var boxY = cy - boxH / 2;
        var hintDy = mH * 21 / 100;

        // Prefix column (fixed grey when single prefix, yellow scrollable wheel when multi-prefix)
        var pn = mPrefixes.size();
        var pLabel = mPrefixes[mPrefixIdx];
        var pNext = mPrefixes[(mPrefixIdx + 1) % pn];
        var pPrev = mPrefixes[(mPrefixIdx + pn - 1) % pn];
        drawWheelCol(dc, x0 + pColW / 2, x0, pColW, boxY, boxH, cy, hintDy,
            pLabel, pNext, pPrev,
            !mFixedPrefix && mIdx == 0,
            mFixedPrefix ? 0xAAAAAA : Graphics.COLOR_YELLOW);

        // 3rd letter wheel (A-Z)
        var c1Next = ICAO_CHARS.substring((mC1 + 1) % 26, ((mC1 + 1) % 26) + 1);
        var c1Prev = ICAO_CHARS.substring((mC1 + 25) % 26, ((mC1 + 25) % 26) + 1);
        drawWheelCol(dc, x1 + lColW / 2, x1, lColW, boxY, boxH, cy, hintDy,
            ICAO_CHARS.substring(mC1, mC1 + 1), c1Next, c1Prev,
            mIdx == 1,
            mIdx == 1 ? Graphics.COLOR_WHITE : 0xAAAAAA);

        // 4th letter wheel (A-Z)
        var c2Next = ICAO_CHARS.substring((mC2 + 1) % 26, ((mC2 + 1) % 26) + 1);
        var c2Prev = ICAO_CHARS.substring((mC2 + 25) % 26, ((mC2 + 25) % 26) + 1);
        drawWheelCol(dc, x2 + lColW / 2, x2, lColW, boxY, boxH, cy, hintDy,
            ICAO_CHARS.substring(mC2, mC2 + 1), c2Next, c2Prev,
            mIdx == 2,
            mIdx == 2 ? Graphics.COLOR_WHITE : 0xAAAAAA);

        // Bottom OK pill
        var okW = mW * 32 / 100;
        var okH = mH * 13 / 100;
        var okY = mH * 85 / 100;
        dc.setColor(nc(0x224466), Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(cx - okW / 2, okY - okH / 2, okW, okH, 10);
        dc.setColor(nc(0x55AAFF), Graphics.COLOR_TRANSPARENT);
        dc.drawRoundedRectangle(cx - okW / 2, okY - okH / 2, okW, okH, 10);
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, okY, Graphics.FONT_XTINY, "OK",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

function anfDirectIcaoPicker(v, forInfo as Boolean) as Void {
    var prefixes = anfIcaoPrefixes(v);
    var last = Application.Storage.getValue("directIcao");
    var defs = [0, ICAO_CHARS.find("B"), ICAO_CHARS.find("D")] as Array<Number>;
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
    var view = new AnfIcaoView(prefixes, defs);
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
        if (c[1] >= mView.mH * 75 / 100) {
            submit();
            return true;
        }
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
