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
    private var mDragX as Number or Null = null;
    private var mDragY as Number or Null = null;
    private var mDragAxis as Number = 0; // 0=none, 1=horizontal, 2=vertical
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

    // Finger drag: vertical scrolls digit up/down, horizontal switches column left/right
    function onDrag(evt) as Boolean {
        var c = evt.getCoordinates();
        var t = evt.getType();
        if (t == WatchUi.DRAG_TYPE_START) {
            mDragX = c[0];
            mDragY = c[1];
            mDragAxis = 0;
            mDidDrag = false;
        } else if (t == WatchUi.DRAG_TYPE_STOP) {
            mDragX = null;
            mDragY = null;
            mDragAxis = 0;
        } else if (mDragX != null && mDragY != null) {
            var dx = c[0] - (mDragX as Number);
            var dy = (mDragY as Number) - c[1];
            var hThresh = mView.mW / 5;
            if (hThresh < 36) { hThresh = 36; }
            var stepPx = mView.mH / 5;
            if (stepPx < 42) { stepPx = 42; }
            if (mDragAxis == 0) {
                if (dx.abs() >= hThresh && dx.abs() > dy.abs()) {
                    mDragAxis = 1;
                    mDidDrag = true;
                    if (dx < 0 && mView.mIdx < 3) { mView.mIdx += 1; WatchUi.requestUpdate(); }
                    else if (dx > 0 && mView.mIdx > 0) { mView.mIdx -= 1; WatchUi.requestUpdate(); }
                    mDragX = c[0];
                } else if (dy.abs() >= stepPx && dy.abs() > dx.abs()) {
                    mDragAxis = 2;
                }
            }
            if (mDragAxis == 2) {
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
