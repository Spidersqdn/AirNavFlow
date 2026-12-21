import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// Reversed so UP scrolls A->B->C and DOWN scrolls Z->Y->X in WatchUi.Picker
const ICAO_CHARS = "ZYXWVUTSRQPONMLKJIHGFEDCBA";

class AnfCodeView extends WatchUi.View {
    var mDigits as Array<Number>;
    var mIdx as Number = 0;
    var mW as Number = 260;
    var mH as Number = 260;

    function initialize(defs as Array<Number>) {
        View.initialize();
        mDigits = defs;
    }

    function stepDigit(delta as Number) as Void {
        mDigits[mIdx] = (mDigits[mIdx] + delta + 10) % 10;
        WatchUi.requestUpdate();
    }

    function selectColAt(x as Number) as Void {
        var colW = mW / 5;
        var left = (mW - colW * 4) / 2;
        var col = (x - left) / colW;
        if (col < 0) { col = 0; }
        if (col > 3) { col = 3; }
        if (col != mIdx) {
            mIdx = col;
            WatchUi.requestUpdate();
        }
    }

    function codeString() as String {
        return mDigits[0].toString() + mDigits[1].toString()
             + mDigits[2].toString() + mDigits[3].toString();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        mW = dc.getWidth();
        mH = dc.getHeight();
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        var cx = mW / 2;
        var cy = mH * 56 / 100;
        var colW = mW / 5;
        var left = cx - colW * 2;

        // Native-style bold white title at top (IMG_1954)
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 21 / 100, Graphics.FONT_MEDIUM, "ROUTE CODE",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Clean digits + crisp ^ / v chevrons on active column only
        var chevW = mW * 6 / 100;
        var chevH = mH * 4 / 100;
        var upTipY = mH * 36 / 100;
        var dnTipY = mH * 77 / 100;
        for (var i = 0; i < 4; i++) {
            var x = left + i * colW + colW / 2;
            var d = mDigits[i];
            dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, cy, Graphics.FONT_NUMBER_MEDIUM, d.toString(),
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            if (i == mIdx) {
                dc.setPenWidth(3);
                // Up chevron ^
                dc.drawLine(x - chevW, upTipY + chevH, x, upTipY);
                dc.drawLine(x, upTipY, x + chevW, upTipY + chevH);
                // Down chevron v
                dc.drawLine(x - chevW, dnTipY - chevH, x, dnTipY);
                dc.drawLine(x, dnTipY, x + chevW, dnTipY - chevH);
                dc.setPenWidth(1);
            }
        }
    }
}

function anfCodePicker(v) as Void {
    var last = Application.Storage.getValue("routeCode");
    var defs = [0, 0, 0, 0] as Array<Number>;
    if (last instanceof String && last.length() == 4) {
        for (var i = 0; i < 4; i++) {
            var d = last.substring(i, i + 1).toNumber();
            defs[i] = d == null ? 0 : d;
        }
    }
    var view = new AnfCodeView(defs);
    WatchUi.pushView(view, new AnfCodeDelegate(v, view), WatchUi.SLIDE_UP);
}

class AnfCodeDelegate extends WatchUi.BehaviorDelegate {
    var mV;
    var mView as AnfCodeView;
    private var mDragY as Number or Null = null;
    private var mDidDrag as Boolean = false;

    function initialize(v, view as AnfCodeView) {
        BehaviorDelegate.initialize();
        mV = v;
        mView = view;
    }

    private function submit() as Void {
        var code = mView.codeString();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        Application.Storage.setValue("routeCode", code);
        new AnfCodeFetch(mV).start(code);
    }

    function onPreviousPage() as Boolean {
        mView.stepDigit(1);
        return true;
    }

    function onNextPage() as Boolean {
        mView.stepDigit(-1);
        return true;
    }

    function onSelect() as Boolean {
        if (mView.mIdx < 3) {
            mView.mIdx += 1;
            WatchUi.requestUpdate();
        } else {
            submit();
        }
        return true;
    }

    function onBack() as Boolean {
        if (mView.mIdx > 0) {
            mView.mIdx -= 1;
            WatchUi.requestUpdate();
            return true;
        }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }

    // Finger drag up/down directly scrolls the touched digit column (wheel feel)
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
            var stepPx = mView.mH / 5;
            if (stepPx < 42) { stepPx = 42; }
            var dy = (mDragY as Number) - c[1];
            while (dy >= stepPx) {
                mView.stepDigit(1);
                mDragY = (mDragY as Number) - stepPx;
                dy -= stepPx;
                mDidDrag = true;
            }
            while (dy <= -stepPx) {
                mView.stepDigit(-1);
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
            mView.stepDigit(1);
        } else if (dir == WatchUi.SWIPE_DOWN) {
            mView.stepDigit(-1);
        } else if (dir == WatchUi.SWIPE_LEFT && mView.mIdx < 3) {
            mView.mIdx += 1;
            WatchUi.requestUpdate();
        } else if (dir == WatchUi.SWIPE_RIGHT && mView.mIdx > 0) {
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
                mView.stepDigit(1);
            } else if (c[1] > mView.mH * 62 / 100) {
                mView.stepDigit(-1);
            }
        }
        return true;
    }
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
                                  label as String, active as Boolean, mainColor as Number) as Void {
        var cy = mH * 56 / 100;
        var x = left + colW / 2;
        dc.setColor(nc(mainColor), Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, cy, Graphics.FONT_MEDIUM, label,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        if (active) {
            var chevW = mW * 6 / 100;
            var chevH = mH * 4 / 100;
            var upTipY = mH * 36 / 100;
            var dnTipY = mH * 77 / 100;
            dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(3);
            dc.drawLine(x - chevW, upTipY + chevH, x, upTipY);
            dc.drawLine(x, upTipY, x + chevW, upTipY + chevH);
            dc.drawLine(x - chevW, dnTipY - chevH, x, dnTipY);
            dc.drawLine(x, dnTipY, x + chevW, dnTipY - chevH);
            dc.setPenWidth(1);
        }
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

        // Native-style bold white title at top (IMG_1955)
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 21 / 100, Graphics.FONT_MEDIUM, "AIRPORT ICAO",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Prefix column (fixed white when single prefix, yellow when multi-prefix)
        drawWheelCol(dc, x0, pColW, mPrefixes[mPrefixIdx],
            !mFixedPrefix && mIdx == 0,
            mFixedPrefix ? Graphics.COLOR_WHITE : Graphics.COLOR_YELLOW);

        // 3rd letter wheel (database airports only)
        drawWheelCol(dc, x1, lColW, mC1Opts[mC1Idx], mIdx == 1, Graphics.COLOR_WHITE);

        // 4th letter wheel (database airports only)
        drawWheelCol(dc, x2, lColW, mC2Opts[mC2Idx], mIdx == 2, Graphics.COLOR_WHITE);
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

function anfInitPacks(v) as Void {
    v.applyPackSetting();
    v.loadStore();
}
