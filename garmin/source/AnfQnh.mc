// ALTIMETER SET (SPD 14 DEC): Hold UP on TRACK / HSI > ALTIMETER SET > AUTO | MANUAL (QNH page, live ALT). AUTO = watch altitude (auto-calibrated, as before);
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

// QNH (hPa, rounded) that makes the barometer read the watch AUTO altitude; null without data
function autoQnh() {
    var ai = Activity.getActivityInfo();
    if (ai == null || ai.altitude == null || ai.ambientPressure == null || ai.ambientPressure <= 0) { return null; }
    var k = 1.0 - ai.altitude * 3.28084 / 145366.45;
    if (k <= 0) { return null; }
    var q = Math.round(ai.ambientPressure / 100.0 / Math.pow(k, 1.0 / 0.190284)).toNumber();
    if (q < QNH_MIN) { q = QNH_MIN; }
    if (q > QNH_MAX) { q = QNH_MAX; }
    return q;
}

function qnhAltAt(pa, q) {
    if (q == null || pa == null || pa <= 0) { return null; }
    return 145366.45 * (1.0 - Math.pow(pa / 100.0 / q, 0.190284));
}

// Hold UP on TRACK > BAROMETER SET > AUTO | MANUAL. MANUAL opens the QNH page:
//   QNH hPa / <1009> / ---- / ALT FT / live altitude (every second)
// UP / swipe down / tap right = +1 hPa, DOWN / swipe up / tap left = -1 hPa, START = set, BACK = exit.
function anfAltimeterMenu() as Void {
    var m = new WatchUi.Menu2({ :title => "BAROMETER SET" });
    m.addItem(new WatchUi.MenuItem("AUTO", gQnh == null ? "ON" : "watch altitude", :auto, {}));
    m.addItem(new WatchUi.MenuItem("MANUAL", gQnh == null ? "QNH" : "QNH " + gQnh, :manual, {}));
    WatchUi.pushView(m, new AnfAltimeterMenuDelegate(), WatchUi.SLIDE_UP);
}

class AnfAltimeterMenuDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item) {
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == :auto) {
            gQnh = null;
            Application.Storage.deleteValue("qnh");
            if (WatchUi has :showToast) { WatchUi.showToast("BAROMETER AUTO", {}); }
        } else if (id == :manual) {
            var v = new AnfQnhView();
            WatchUi.pushView(v, new AnfQnhDelegate(v), WatchUi.SLIDE_UP);
        }
    }
}

class AnfQnhView extends WatchUi.View {
    var mQ;            // candidate hPa
    var mTimer = null;

    function initialize() {
        View.initialize();
        // start: current MANUAL QNH, else the QNH that matches the AUTO altitude now, else last / 1013
        mQ = gQnh != null ? gQnh : autoQnh();
        if (mQ == null) {
            var last = Application.Storage.getValue("qnhLast");
            mQ = (last instanceof Number && last >= QNH_MIN && last <= QNH_MAX) ? last : 1013;
        }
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
        mQ += d;
        if (mQ < QNH_MIN) { mQ = QNH_MIN; }
        if (mQ > QNH_MAX) { mQ = QNH_MAX; }
        WatchUi.requestUpdate();
    }

    // live altitude ft with the candidate QNH (falls back to watch altitude without a pressure reading)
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
        dc.drawText(cx, h * 0.17, Graphics.FONT_SMALL, "QNH hPa", c);
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.34, Graphics.FONT_NUMBER_MEDIUM, mQ.toString(), c);
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(w * 0.14, h * 0.34, Graphics.FONT_MEDIUM, "<", c);
        dc.drawText(w * 0.86, h * 0.34, Graphics.FONT_MEDIUM, ">", c);
        dc.setPenWidth(2);
        dc.drawLine(w * 0.15, h * 0.5, w * 0.85, h * 0.5);
        dc.setPenWidth(1);
        dc.drawText(cx, h * 0.6, Graphics.FONT_SMALL, "ALT FT", c);
        var a = liveAlt();
        dc.setColor(nc(Graphics.COLOR_GREEN), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.77, Graphics.FONT_NUMBER_MEDIUM, a == null ? "---" : a.toNumber().toString(), c);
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
        if (d == WatchUi.SWIPE_DOWN) { mV.step(1); }
        else if (d == WatchUi.SWIPE_UP) { mV.step(-1); }
        return true;
    }

    // tap left / right of the value = -1 / +1
    function onTap(evt) {
        var xy = evt.getCoordinates();
        var w = System.getDeviceSettings().screenWidth;
        var h = System.getDeviceSettings().screenHeight;
        if (xy[1] < h * 0.5) {
            if (xy[0] < w * 0.4) { mV.step(-1); }
            else if (xy[0] > w * 0.6) { mV.step(1); }
        }
        return true;
    }

    function onBack() {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }

    function accept() {
        gQnh = mV.mQ;
        Application.Storage.setValue("qnh", gQnh);
        Application.Storage.setValue("qnhLast", gQnh);
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (WatchUi has :showToast) { WatchUi.showToast("QNH " + gQnh, {}); }
        return true;
    }
}
