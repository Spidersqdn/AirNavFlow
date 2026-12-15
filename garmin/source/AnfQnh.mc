// QNH (SPD 14 DEC): Hold UP on TRACK / HSI > QNH. AUTO = watch altitude (auto-calibrated, as before);
// 950-1050 hPa = altimeter from the barometer: ISA formula on Activity ambientPressure.
// Saved in Storage "qnh" (Number hPa, or null = AUTO).
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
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
    if (gQnh == null || pa == null || pa <= 0) { return null; }
    return 145366.45 * (1.0 - Math.pow(pa / 100.0 / gQnh, 0.190284));
}

// index 0 = AUTO, 1.. = QNH_MIN..QNH_MAX hPa
class AnfQnhFactory extends WatchUi.PickerFactory {
    function initialize() {
        PickerFactory.initialize();
    }

    function getSize() as Number {
        return QNH_MAX - QNH_MIN + 2;
    }

    function getValue(index as Number) as Object? {
        return index == 0 ? null : QNH_MIN + index - 1;
    }

    function getDrawable(index as Number, selected as Boolean) as Drawable? {
        return new WatchUi.Text({
            :text => index == 0 ? "AUTO" : (QNH_MIN + index - 1).toString(),
            :color => Graphics.COLOR_WHITE,
            :font => Graphics.FONT_NUMBER_MEDIUM,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
    }
}

function anfQnhPicker() as Void {
    var p = new WatchUi.Picker({
        :title => new WatchUi.Text({ :text => "QNH hPa", :color => Graphics.COLOR_WHITE,
                                     :locX => WatchUi.LAYOUT_HALIGN_CENTER, :locY => WatchUi.LAYOUT_VALIGN_BOTTOM }),
        :pattern => [new AnfQnhFactory()],
        :defaults => [gQnh == null ? 0 : gQnh - QNH_MIN + 1]
    });
    WatchUi.pushView(p, new AnfQnhDelegate(), WatchUi.SLIDE_UP);
}

class AnfQnhDelegate extends WatchUi.PickerDelegate {
    function initialize() {
        PickerDelegate.initialize();
    }

    function onAccept(values as Array) as Boolean {
        var q = values[0];
        gQnh = q instanceof Number ? q : null;
        if (gQnh == null) { Application.Storage.deleteValue("qnh"); }
        else { Application.Storage.setValue("qnh", gQnh); }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (WatchUi has :showToast) { WatchUi.showToast("QNH " + qnhLabel(), {}); }
        return true;
    }

    function onCancel() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }
}
