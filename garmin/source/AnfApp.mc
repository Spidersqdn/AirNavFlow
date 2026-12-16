import Toybox.System;
// AirNavFlow watch app (fenix 7 Pro): nearest airports with BRG/DIST, airport info (RWY, freq, navaids)
// and an onboard Garmin map with a separate schematic for airspace.
// Data: data/garmin-airports.json on the AirNavFlow Pages site, synced before flight, kept in Storage for offline use.
import Toybox.Application;
import Toybox.Lang;
import Toybox.Position;
import Toybox.Timer;
import Toybox.WatchUi;

// ---------- night mode (whole app): every colour becomes a dim red, black stays black ----------
var gNight = false;
var gPaperOn = true;    // TOPO MAP (default on, saved)
var gCover = true;     // forest + water fills on own MAP (default on, saved)
var gPaper = false;     // true only while the own MAP page is drawn cream (not in night mode)

function nc(c) {
    if (gPaper && !gNight && c != null && c > 0) { return paperColor(c); }
    if (!gNight || c == null || c <= 0) { return c; }   // black / transparent unchanged
    var l = (((c >> 16) & 0xFF) * 3 + ((c >> 8) & 0xFF) * 6 + (c & 0xFF)) / 10;
    if (l >= 0x80) { return 0xFF0000; }
    if (l >= 0x30) { return 0xAA0000; }
    return 0x550000;
}

// white map (OSM-like): light colours become dark so they read on a white background
function paperColor(c) {
    if (c == 0xFFFFFF) { return 0x000000; }
    if (c == 0xAAAAAA) { return 0x555555; }
    if (c == 0x555555) { return 0xAAAAAA; }
    if (c == 0xFFFF00) { return 0xFF00FF; }   // own ship: magenta on white
    if (c == 0x55AAFF) { return 0x0055AA; }
    if (c == 0xFFAA00) { return 0xAA5500; }
    return c;
}

function setNight(on) {
    gNight = on;
    Application.Storage.setValue("night", on);
    WatchUi.requestUpdate();
}

class AnfApp extends Application.AppBase {
    var mView = null;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
        var n = Application.Storage.getValue("night");
        gNight = n != null && n;
        var pv = Application.Storage.getValue("paper"); gPaperOn = (pv == null) ? true : (pv == true);
        var cv = Application.Storage.getValue("cover"); gCover = (cv == null) ? true : (cv == true);
        loadQnh();
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPos));
    }

    function onStop(state) {
        finish();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPos));
    }

    // save the REC session so the FIT file is not lost when the app closes
    function finish() {
        if (mView != null) { mView.mTrk.finish(); }
    }

    function onPos(info as Position.Info) as Void {
        if (mView != null) {
            mView.setPos(info);
        }
    }

    // ROUTE pasted in Garmin Connect > Connect IQ apps > AirNavFlow > Settings
    function onSettingsChanged() {
        if (mView != null) {
            try {
                mView.mTrk.loadRoute();
                mView.refreshMapOverlays();
            } catch (ex) {
                mView.mStatus = "ROUTE ERR";
            }
            WatchUi.requestUpdate();
        }
    }

    function getInitialView() {
        mView = new AnfView();
        return [mView.activePage(), new AnfDelegate(mView)];
    }
}

class AnfDelegate extends WatchUi.BehaviorDelegate {
    var mV;

    function initialize(v) {
        BehaviorDelegate.initialize();
        mV = v;
    }

    function onSelect() {
        if (mV.isBrowsingMap()) { return false; }
        if (mV.isTopoPanning()) { mV.cycleTopoPan(); return true; }
        if (mV.mMode == 1) { mV.openAirport(mV.mSel); return true; }
        if (mV.mMode == 2) { return true; }
        mV.movePage(1);
        return true;
    }

    // touch: PAN mode is entered from Hold UP; outside PAN mode swipe/START switch pages normally.
    // On TOPO MAP a tap on an airport / Wpt opens the info box in the lower third.
    function onTap(evt) {
        if (mV.isBrowsingMap()) { mV.mMapMoved = true; return false; }
        if (mV.usesGarminMap()) { return true; }
        if (mV.isTopoPanning()) { return true; }
        var c = evt.getCoordinates();
        return mV.onTapAt(c[0], c[1]);
    }

    var mDragX = null;
    var mDragY = null;
    var mTouchMs = -1000;
    function onDrag(evt) {
        var c = evt.getCoordinates();
        var t = evt.getType();
        if (mV.isTopoPanning()) {
            mTouchMs = System.getTimer();
            if (mV.mLat != null) {
                if (t == WatchUi.DRAG_TYPE_START) {
                    mV.setTopoDragging(true);
                    mDragX = c[0];
                    mDragY = c[1];
                } else if (t == WatchUi.DRAG_TYPE_STOP) {
                    if (mDragX != null && mDragY != null) {
                        mV.panTopo(c[0] - mDragX, c[1] - mDragY);
                    }
                    mDragX = null;
                    mDragY = null;
                    mV.setTopoDragging(false);
                } else if (mDragX != null && mDragY != null) {
                    var dx = c[0] - mDragX;
                    var dy = c[1] - mDragY;
                    if (dx.abs() >= 3 || dy.abs() >= 3) {
                        mDragX = c[0];
                        mDragY = c[1];
                        mV.panTopo(dx, dy);
                    }
                }
            }
            return true;
        }
        if (mV.mMode == 1 || mV.mMode == 2) {
            var y = c[1];
            if (t != WatchUi.DRAG_TYPE_START && mDragY != null) {
                var height = System.getDeviceSettings().screenHeight;
                var delta = (mDragY - y) / (height * NEAR_ROW_FRACTION);
                if (mV.mMode == 1) { mV.scrollNearest(delta); }
                else { mV.scrollInfo(delta); }
            }
            mDragY = t == WatchUi.DRAG_TYPE_STOP ? null : y;
            return true;
        }
        if (mV.isBrowsingMap()) { mV.mMapMoved = true; }
        return false;
    }

    function onSwipe(evt) {
        if (mV.isBrowsingMap()) { mV.mMapMoved = true; return false; }
        if (mV.isTopoPanning()) { return true; }
        var dir = evt.getDirection();
        if (mV.mMode == 1) {
            if (dir == WatchUi.SWIPE_UP || dir == WatchUi.SWIPE_DOWN) {
                mV.scrollNearest(dir == WatchUi.SWIPE_UP ? 1 : -1);
            } else if (dir == WatchUi.SWIPE_RIGHT) { mV.leaveNearest(); }
            return true;
        }
        if (mV.mMode == 2) {
            if (dir == WatchUi.SWIPE_UP || dir == WatchUi.SWIPE_DOWN) {
                mV.scrollInfo(dir == WatchUi.SWIPE_UP ? 1.0 : -1.0);
            } else if (dir == WatchUi.SWIPE_RIGHT) { mV.closeAirport(); }
            return true;
        }
        if (mV.mMode == 4 && (dir == WatchUi.SWIPE_UP || dir == WatchUi.SWIPE_DOWN)) {
            mV.mHsiDataPage = !mV.mHsiDataPage;
            WatchUi.requestUpdate();
            return true;
        }
        if (mV.mMode == 3 && (dir == WatchUi.SWIPE_UP || dir == WatchUi.SWIPE_DOWN)) {
            var step = dir == WatchUi.SWIPE_UP ? 1 : 2;
            mV.mTrk.mPage = (mV.mTrk.mPage + step) % 3;
            WatchUi.requestUpdate();
            return true;
        }
        if (dir == WatchUi.SWIPE_LEFT || dir == WatchUi.SWIPE_RIGHT) {
            mV.movePage(dir == WatchUi.SWIPE_LEFT ? 1 : -1);
            return true;
        }
        return true;
    }

    // Return false on custom views so SWIPE_RIGHT is NOT swallowed as Back and reaches onSwipe();
    // on MapTrackView (GARMIN MAP), returning false lets the native view pop/exit the app, so handle it here.
    function onBack() {
        if (mV.usesGarminMap()) {
            if (mV.isTopoPanning() && System.getTimer() - mTouchMs < 250) { return true; }
            return handleBack();
        }
        return false;
    }

    // Physical BACK key only: close overlays -> return to MAP -> step back / exit PAN -> EXIT APP? on MAP
    function handleBack() {
        if (mV.closeAirport() || mV.leaveNearest()) { return true; }
        if (mV.mMode != 0) { mV.showMap(); return true; }
        if (mV.exitMapBrowse()) { return true; }
        if (mV.closePick()) { return true; }
        if (mV.backTopoPan()) { return true; }
        // last BACK on MAP: confirm so a stray press does not stop GPS and REC
        WatchUi.pushView(new WatchUi.Confirmation("EXIT APP?"), new AnfExitDelegate(), WatchUi.SLIDE_IMMEDIATE);
        return true;
    }

    var mUpHeld = false;
    var mMenuTimer = null;

    function cancelUpHold() as Void {
        mUpHeld = false;
        if (mMenuTimer != null) { mMenuTimer.stop(); }
    }

    function onUpHold() as Void {
        if (!mUpHeld) { return; }
        mUpHeld = false;
        anfMenu(mV);
    }

    // On GARMIN MAP (MapTrackView), native + zoom can swallow Hold UP before onMenu() fires;
    // detect Hold UP (>= 650 ms) directly vs short-press UP (zoom / pan).
    function onKeyPressed(evt) {
        if (mV.usesGarminMap() && evt.getKey() == WatchUi.KEY_UP) {
            mUpHeld = true;
            if (mMenuTimer == null) { mMenuTimer = new Timer.Timer(); }
            mMenuTimer.stop();
            mMenuTimer.start(method(:onUpHold), 650, false);
            return true;
        }
        return false;
    }

    function onKeyReleased(evt) {
        if (mV.usesGarminMap() && evt.getKey() == WatchUi.KEY_UP) {
            if (mUpHeld) {
                cancelUpHold();
                mV.step(-1);
            }
            return true;
        }
        return false;
    }

    // Handle physical keys here so mapped swipes can reach onSwipe.
    function onKey(evt) {
        var key = evt.getKey();
        if (mV.isBrowsingMap()) {
            if (key == WatchUi.KEY_ESC || key == WatchUi.KEY_LAP) { return mV.exitMapBrowse(); }
            return false;
        }
        if (key == WatchUi.KEY_MENU) {
            cancelUpHold();
            anfMenu(mV);
            return true;
        }
        if (key == WatchUi.KEY_UP && mV.usesGarminMap()) {
            return true;   // handled by onKeyPressed / onKeyReleased
        }
        if (key == WatchUi.KEY_DOWN || key == WatchUi.KEY_UP) {
            mV.step(key == WatchUi.KEY_DOWN ? 1 : -1);
            return true;
        }
        if (key == WatchUi.KEY_ESC || key == WatchUi.KEY_LAP) {
            // Ignore synthetic KEY_ESC right after a touch drag in PAN mode
            if (mV.isTopoPanning() && System.getTimer() - mTouchMs < 250) { return true; }
            return handleBack();
        }
        return false;
    }

    // hold UP (MENU) on any page: NIGHT MODE, SYNC DATA (+ EXPORT / RESET on the TRACK page)
    function onMenu() {
        cancelUpHold();
        anfMenu(mV);
        return true;
    }
}

class AnfExitDelegate extends WatchUi.ConfirmationDelegate {
    function initialize() { ConfirmationDelegate.initialize(); }
    function onResponse(response) {
        if (response == WatchUi.CONFIRM_YES) {
            (Application.getApp() as AnfApp).finish();
            System.exit();
        }
        return true;
    }
}
