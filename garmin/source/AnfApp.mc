// AirNavFlow watch app (fenix 7 Pro): nearest airports with BRG/DIST, airport info (RWY, freq, navaids)
// and a north-up vector map. Route map = Garmin Course (AirNavFlow EXPORT > GARMIN) in the watch's Navigate app.
// Data: data/garmin-airports.json on the AirNavFlow Pages site, synced before flight, kept in Storage for offline use.
import Toybox.Application;
import Toybox.Lang;
import Toybox.Position;
import Toybox.WatchUi;

class AnfApp extends Application.AppBase {
    var mView = null;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPos));
    }

    function onStop(state) {
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPos));
    }

    function onPos(info as Position.Info) as Void {
        if (mView != null) {
            mView.setPos(info);
        }
    }

    // ROUTE pasted in Garmin Connect > Connect IQ apps > AirNavFlow > Settings
    function onSettingsChanged() {
        if (mView != null) {
            mView.mTrk.loadRoute();
            WatchUi.requestUpdate();
        }
    }

    function getInitialView() {
        mView = new AnfView();
        return [mView, new AnfDelegate(mView)];
    }
}

class AnfDelegate extends WatchUi.BehaviorDelegate {
    var mV;

    function initialize(v) {
        BehaviorDelegate.initialize();
        mV = v;
    }

    // START/SELECT: MAP -> NEAREST -> INFO -> TRACK -> MAP
    function onSelect() {
        mV.nextMode();
        return true;
    }

    // DOWN
    function onNextPage() {
        mV.step(1);
        return true;
    }

    // UP
    function onPreviousPage() {
        mV.step(-1);
        return true;
    }

    // hold UP (MENU): TRACK page = EXPORT/RESET/SYNC menu, other pages = download airport data
    function onMenu() {
        if (mV.mMode == 3) {
            anfTrackMenu(mV);
        } else {
            mV.sync();
        }
        return true;
    }
}
