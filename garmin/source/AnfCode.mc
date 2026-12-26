// IMPORT ROUTE by code: web AirNavFlow EXPORT > GARMIN gives a 4-digit code (kept 7 days on the
// Apps Script web app). The watch fetches ROUTE_URL?route=<code> through the paired phone (Garmin Connect),
// saves the text in the "route" property (same as the .SET / phone setting) and reloads the route.
import Toybox.Application;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

const ROUTE_URL = "https://script.google.com/macros/s/AKfycbw_pF9ejPCsPZA2bT-GKdG46ypsH6g_p4ApuDqRX4zA2KlzVfbzZFYIzI5WRYECjbq19Q/exec";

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
            try {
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
            } catch (ex) {
                msg = "ROUTE SAVE ERR";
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
