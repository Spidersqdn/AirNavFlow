// IMPORT ROUTE by code: web AirNavFlow EXPORT > GARMIN gives a 4-digit code (kept 7 days on the
// Apps Script web app). The watch fetches ROUTE_URL?route=<code> through the paired phone (Garmin Connect),
// saves the text in the "route" property (same as the .SET / phone setting) and reloads the route.
import Toybox.Application;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

const ROUTE_URL = "https://script.google.com/macros/s/AKfycbw_pF9ejPCsPZA2bT-GKdG46ypsH6g_p4ApuDqRX4zA2KlzVfbzZFYIzI5WRYECjbq19Q/exec";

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
        var cy = mH / 2;
        var colW = mW / 5;
        var left = cx - colW * 2;

        // Header
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 11 / 100, Graphics.FONT_XTINY, "ROUTE CODE",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // 4 digit wheels
        var boxH = mH * 28 / 100;
        var boxY = cy - boxH / 2;
        var hintDy = mH * 21 / 100;
        for (var i = 0; i < 4; i++) {
            var x = left + i * colW + colW / 2;
            var d = mDigits[i];
            if (i == mIdx) {
                dc.setColor(nc(0x55AAFF), Graphics.COLOR_TRANSPARENT);
                dc.setPenWidth(2);
                dc.drawRoundedRectangle(left + i * colW + 2, boxY, colW - 4, boxH, 6);
                dc.setPenWidth(1);
                // Dim neighbour digits above / below active wheel
                dc.setColor(nc(0x666666), Graphics.COLOR_TRANSPARENT);
                dc.drawText(x, cy - hintDy, Graphics.FONT_SMALL, ((d + 1) % 10).toString(),
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
                dc.drawText(x, cy + hintDy, Graphics.FONT_SMALL, ((d + 9) % 10).toString(),
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
                dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            } else {
                dc.setColor(nc(0xAAAAAA), Graphics.COLOR_TRANSPARENT);
                dc.drawLine(left + i * colW + 6, boxY + boxH - 2, left + (i + 1) * colW - 6, boxY + boxH - 2);
            }
            dc.drawText(x, cy, Graphics.FONT_NUMBER_MEDIUM, d.toString(),
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // Bottom OK pill (tappable; START also advances / confirms)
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
            var stepPx = mView.mH / 11;
            if (stepPx < 18) { stepPx = 18; }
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
        if (c[1] >= mView.mH * 75 / 100) {
            submit();
            return true;
        }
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

class AnfCodeFetch {
    var mV;

    function initialize(v) {
        mV = v;
    }

    function start(code as String) as Void {
        if (WatchUi has :showToast) { WatchUi.showToast("ROUTE " + code + "...", {}); }
        Communications.makeWebRequest(ROUTE_URL, { "route" => code },
            { :method => Communications.HTTP_REQUEST_METHOD_GET,
              :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
            method(:onRoute));
    }

    function onRoute(code as Number, data as Dictionary or String or Null) as Void {
        var msg;
        if (code == 200 && data instanceof Dictionary && data["route"] instanceof String) {
            var old = Application.Properties.getValue("route");
            Application.Properties.setValue("route", data["route"]);
            if (mV.mTrk.loadRoute()) {
                mV.refreshMapOverlays();
                msg = mV.mTrk.mWpts.size() + " ROUTE / " + mV.mTrk.mOff.size() + " OFF";
            } else {
                Application.Properties.setValue("route", old == null ? "" : old);
                mV.mTrk.loadRoute();
                msg = "BAD ROUTE DATA";
            }
        } else if (code == 200) {
            msg = "CODE NOT FOUND";
        } else if (code == Communications.BLE_CONNECTION_UNAVAILABLE) {
            msg = "NO PHONE";
        } else {
            msg = "ERROR " + code;
        }
        if (WatchUi has :showToast) { WatchUi.showToast(msg, {}); }
        WatchUi.requestUpdate();
    }
}
