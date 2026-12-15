// QNH (SPD 14 DEC): Hold UP on TRACK / HSI > QNH page with live altitude. AUTO = watch altitude (auto-calibrated, as before);
// 950-1050 hPa = altimeter from the barometer: ISA formula on Activity ambientPressure.
// Saved in Storage "qnh" (Number hPa, or null = AUTO).
import Toybox.Activity;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

const QNH_MIN = 950;
const QNH_MAX = 1050;

var gQnh = null;   // hPa or null = AUTO

function loadQnh() {
    var q = Application.Storage.getValue("qnh");
    gQnh = (q instanceof Number && q >= QNH_MIN && q <= QNH_MAX) ? q : null;
}

function qnhLabel() {
    return gQnh == null ? "AUTO" : gQnh.toString();
}

// altitude ft from static pressure (Pa) and QNH (hPa), ISA troposphere; null if no data
function qnhAltFt(pa) {
    return qnhAltAt(pa, gQnh);
}

function qnhAltAt(pa, q) {
    if (q == null || pa == null || pa <= 0) { return null; }
    return 145366.45 * (1.0 - Math.pow(pa / 100.0 / q, 0.190284));
}

// QNH page: big QNH value + live altitude with that QNH (updates every second).
// UP / swipe down / tap top = +1 hPa, DOWN / swipe up / tap bottom = -1 hPa (below 950 = AUTO),
// START = save, BACK = cancel.
class AnfQnhView extends WatchUi.View {
    var mQ;            // candidate hPa or null = AUTO
    var mTimer = null;

    function initialize() {
        View.initialize();
        mQ = gQnh;
    }

    function onShow() as Void {
        mTimer = new Timer.Timer();
        mTimer.start(method(:onTick), 1000, true);
    }

    function onHide() as Void {
        if (mTimer != null) { mTimer.stop(); mTimer = null; }
    }

    function onTick() as Void {
        WatchUi.requestUpdate();
    }

    function step(d) {
        if (mQ == null) { mQ = d > 0 ? QNH_MIN : null; }
        else {
            mQ += d;
            if (mQ < QNH_MIN) { mQ = null; }
            if (mQ > QNH_MAX) { mQ = QNH_MAX; }
        }
        WatchUi.requestUpdate();
    }

    // live altitude ft for the candidate QNH (AUTO = watch altitude)
    function liveAlt() {
        var ai = Activity.getActivityInfo();
        if (ai == null) { return null; }
        var qa = qnhAltAt(ai.ambientPressure, mQ);
        if (qa != null) { return qa; }
        return ai.altitude == null ? null : ai.altitude * 3.28084;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var c = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.14, Graphics.FONT_XTINY, "QNH hPa", c);
        dc.drawText(cx, h * 0.25, Graphics.FONT_XTINY, "\u25B2", c);
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.38, Graphics.FONT_NUMBER_MEDIUM, mQ == null ? "AUTO" : mQ.toString(), c);
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.52, Graphics.FONT_XTINY, "\u25BC", c);
        dc.drawLine(w * 0.2, h * 0.59, w * 0.8, h * 0.59);
        var a = liveAlt();
        dc.drawText(cx, h * 0.65, Graphics.FONT_XTINY, mQ == null ? "ALT (AUTO) FT" : "ALT FT", c);
        dc.setColor(nc(Graphics.COLOR_GREEN), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.77, Graphics.FONT_NUMBER_MILD, a == null ? "---" : a.toNumber().toString(), c);
        dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.9, Graphics.FONT_XTINY, "START = SET", c);
    }
}

class AnfQnhDelegate extends WatchUi.BehaviorDelegate {
    var mV;

    function initialize(v) {
        BehaviorDelegate.initialize();
        mV = v;
    }

    function onKey(evt) {
        var k = evt.getKey();
        if (k == WatchUi.KEY_UP) { mV.step(1); return true; }
        if (k == WatchUi.KEY_DOWN) { mV.step(-1); return true; }
        if (k == WatchUi.KEY_ENTER) { return accept(); }
        return false;
    }

    function onSelect() {
        return accept();
    }

    function onSwipe(evt) {
        var d = evt.getDirection();
        if (d == WatchUi.SWIPE_DOWN) { mV.step(1); return true; }
        if (d == WatchUi.SWIPE_UP) { mV.step(-1); return true; }
        return true;
    }

    function onTap(evt) {
        var y = evt.getCoordinates()[1];
        var h = System.getDeviceSettings().screenHeight;
        if (y < h * 0.3) { mV.step(1); }
        else if (y < h * 0.6) { mV.step(-1); }
        else { accept(); }
        return true;
    }

    function onBack() {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }

    function accept() {
        gQnh = mV.mQ;
        if (gQnh == null) { Application.Storage.deleteValue("qnh"); }
        else { Application.Storage.setValue("qnh", gQnh); }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (WatchUi has :showToast) { WatchUi.showToast("QNH " + qnhLabel(), {}); }
        return true;
    }
}

function anfQnhPicker() as Void {
    var v = new AnfQnhView();
    WatchUi.pushView(v, new AnfQnhDelegate(v), WatchUi.SLIDE_UP);
}
