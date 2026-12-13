// IMPORT ROUTE by code: web AirNavFlow EXPORT > WATCH CODE gives a 4-digit code (kept 7 days on the
// Apps Script web app). The watch fetches ROUTE_URL?route=<code> through the paired phone (Garmin Connect),
// saves the text in the "route" property (same as the .SET / phone setting) and reloads the route.
import Toybox.Application;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

const ROUTE_URL = "https://script.google.com/macros/s/AKfycbw_pF9ejPCsPZA2bT-GKdG46ypsH6g_p4ApuDqRX4zA2KlzVfbzZFYIzI5WRYECjbq19Q/exec";

class AnfDigitFactory extends WatchUi.PickerFactory {
    function initialize() {
        PickerFactory.initialize();
    }

    function getSize() as Number {
        return 10;
    }

    function getValue(index as Number) as Object? {
        return index;
    }

    function getDrawable(index as Number, selected as Boolean) as Drawable? {
        return new WatchUi.Text({
            :text => index.toString(),
            :color => Graphics.COLOR_WHITE,
            :font => Graphics.FONT_NUMBER_MEDIUM,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
    }
}

function anfCodePicker(v) as Void {
    var f = new AnfDigitFactory();
    var last = Application.Storage.getValue("routeCode");
    var defs = [0, 0, 0, 0];
    if (last instanceof String && last.length() == 4) {
        for (var i = 0; i < 4; i++) {
            var d = last.substring(i, i + 1).toNumber();
            defs[i] = d == null ? 0 : d;
        }
    }
    var p = new WatchUi.Picker({
        :title => new WatchUi.Text({ :text => "ROUTE CODE", :color => Graphics.COLOR_WHITE,
                                     :locX => WatchUi.LAYOUT_HALIGN_CENTER, :locY => WatchUi.LAYOUT_VALIGN_BOTTOM }),
        :pattern => [f, f, f, f],
        :defaults => defs
    });
    WatchUi.pushView(p, new AnfCodeDelegate(v), WatchUi.SLIDE_UP);
}

class AnfCodeDelegate extends WatchUi.PickerDelegate {
    var mV;

    function initialize(v) {
        PickerDelegate.initialize();
        mV = v;
    }

    function onAccept(values as Array) as Boolean {
        var code = "";
        for (var i = 0; i < values.size(); i++) { code += values[i].toString(); }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        Application.Storage.setValue("routeCode", code);
        new AnfCodeFetch(mV).start(code);
        return true;
    }

    function onCancel() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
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
