import Toybox.System;
// AirNavFlow watch app (fenix 7 Pro): nearest airports with BRG/DIST, airport info (RWY, freq, navaids)
// and an onboard Garmin map with a separate schematic for airspace.
// Data: data/garmin/index.json on the AirNavFlow Pages site, synced before flight, kept in Storage for offline use.
import Toybox.Application;
import Toybox.Attention;
import Toybox.Lang;
import Toybox.Position;
import Toybox.WatchUi;

// ---------- night mode (whole app): every colour becomes a dim red, black stays black ----------
var gNight = false;
var gBright = null;     // backlight override: null = AUTO, or 0.1..1.0 (saved)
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

function loadBright() as Void {
    var b = Application.Storage.getValue("bright");
    if (b instanceof Float || b instanceof Number) {
        var f = b.toFloat();
        gBright = (f >= 0.0 && f <= 1.0) ? f : null;
    } else {
        gBright = null;
    }
    applyBright();
}

function applyBright() as Void {
    if (gBright == null || !(Attention has :backlight)) { return; }
    try {
        Attention.backlight(gBright as Float);
    } catch (ex) {
        // Ignore AMOLED burn-in timeout (BacklightOnTooLongException) or unsupported float levels.
    }
}

function setBright(val as Float or Null) as Void {
    gBright = val;
    if (val == null) {
        Application.Storage.deleteValue("bright");
    } else {
        Application.Storage.setValue("bright", val);
    }
    applyBright();
}

function brightLabel() as String {
    if (gBright == null) { return "AUTO"; }
    return ((gBright as Float) * 100.0 + 0.5).toNumber().toString() + "%";
}

function anfBrightMenu() as Void {
    var m = new WatchUi.Menu2({ :title => "BRIGHTNESS" });
    m.addItem(new WatchUi.MenuItem("AUTO", gBright == null ? "ACTIVE" : "watch default", -1, {}));
    var pcts = [10, 20, 40, 60, 80, 100];
    for (var i = 0; i < pcts.size(); i++) {
        var p = pcts[i];
        var cur = gBright != null && (((gBright as Float) * 100.0 + 0.5).toNumber() == p);
        m.addItem(new WatchUi.MenuItem(p.toString() + "%", cur ? "ACTIVE" : null, p, {}));
    }
    WatchUi.pushView(m, new AnfBrightDelegate(), WatchUi.SLIDE_UP);
}

class AnfBrightDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }
    function onSelect(item) {
        var id = item.getId() as Number;
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        setBright(id < 0 ? null : (id / 100.0));
        WatchUi.requestUpdate();
    }
}

class AnfApp extends Application.AppBase {
    var mView = null;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
        var n = Application.Storage.getValue("night");
        gNight = n != null && n;
        loadBright();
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

    // ROUTE / PACK updated in Garmin Connect > Connect IQ apps > AirNavFlow > Settings
    function onSettingsChanged() {
        if (mView != null) {
            var packChanged = false;
            try {
                mView.mTrk.loadRoute();
                packChanged = mView.applyPackSetting();
                mView.refreshMapOverlays();
            } catch (ex) {
                mView.mStatus = "SETTINGS ERR";
            }
            if (packChanged) {
                mView.sync();
            } else {
                WatchUi.requestUpdate();
            }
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
        if (mV.isGarminBrowsing()) { return false; }
        if (mV.isTopoPanning()) { mV.cycleTopoPan(); return true; }
        if (mV.mMode == 1) { mV.openAirport(mV.mSel); return true; }
        if (mV.mMode == 2) { return true; }
        mV.movePage(1);
        return true;
    }

    // touch: on GARMIN MAP (.iq) tapping enters native 3-mode Pan/Zoom (MAP_MODE_BROWSE) like Garmin's Map app;
    // on TOPO MAP (.prg) tapping an airport/Wpt opens the info box in the lower third.
    function onTap(evt) {
        if (mV.isGarminBrowsing()) { return false; }
        if (!BM_ON && mV.mMode == 0) {
            mV.openGarminMap();
            return true;
        }
        if (mV.isTopoPanning()) { return true; }
        var c = evt.getCoordinates();
        return mV.onTapAt(c[0], c[1]);
    }

    var mDragX = null;
    var mDragY = null;
    var mTouchMs = -1000;
    var mSwipeMs = -1000;
    function onDrag(evt) {
        if (mV.isGarminBrowsing()) { return false; }
        mTouchMs = System.getTimer();
        var c = evt.getCoordinates();
        var t = evt.getType();
        if (mV.isTopoPanning()) {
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
        return false;
    }

    // Long-press screen on GARMIN MAP (.iq): open AirNavFlow menu reliably
    // (fenix 7 firmware intercepts Hold UP as native '+' zoom on MapTrackView).
    function onHold(evt) as Boolean {
        if (!BM_ON && mV.mMode == 0) {
            anfMenu(mV);
            return true;
        }
        return false;
    }

    function onSwipe(evt) {
        if (mV.isGarminBrowsing()) { return false; }
        mSwipeMs = System.getTimer();
        if (mV.isTopoPanning()) { return true; }
        var dir = evt.getDirection();
        if (!BM_ON && mV.mMode == 0 && dir == WatchUi.SWIPE_UP) {
            anfMenu(mV);
            return true;
        }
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

    // Return false so SWIPE_RIGHT is NOT swallowed as Back and reaches onSwipe() instead;
    // the physical BACK button (KEY_ESC / KEY_LAP) is handled in onKey() -> handleBack().
    function onBack() {
        if (mV.exitGarminBrowse()) { return true; }
        return false;
    }

    // Physical BACK key only:
    // close INFO/NEAREST -> HSI goes to TRACK -> TRACK goes to MAP -> close pick / step back PAN -> EXIT APP? on MAP
    function handleBack() {
        if (mV.exitGarminBrowse()) { return true; }
        if (mV.closeAirport() || mV.leaveNearest()) { return true; }
        if (mV.mMode == 4) { mV.showTrack(); return true; }
        if (mV.mMode != 0) { mV.showMap(); return true; }
        if (mV.closePick()) { return true; }
        if (mV.backTopoPan()) { return true; }
        // last BACK on MAP: confirm so a stray press does not stop GPS and REC
        WatchUi.pushView(new WatchUi.Confirmation("EXIT APP?"), new AnfExitDelegate(), WatchUi.SLIDE_IMMEDIATE);
        return true;
    }

    // Short-press UP / DOWN handled via BehaviorDelegate page callbacks so Hold UP (onMenu)
    // is cleanly separated from short-press UP (zoom) by Garmin firmware.
    function onPreviousPage() as Boolean {
        if (mV.isGarminBrowsing()) { return false; }
        mV.step(-1);
        return true;
    }

    function onNextPage() as Boolean {
        if (mV.isGarminBrowsing()) { return false; }
        mV.step(1);
        return true;
    }

    // Handle physical MENU and BACK keys here so mapped swipes can reach onSwipe.
    function onKey(evt) {
        var key = evt.getKey();
        if (key == WatchUi.KEY_MENU) {
            mV.exitGarminBrowse();
            anfMenu(mV);
            return true;
        }
        if (mV.isGarminBrowsing()) { return false; }
        if (key == WatchUi.KEY_ESC || key == WatchUi.KEY_LAP) {
            // On fenix 7, SWIPE_RIGHT can arrive as a synthetic KEY_ESC right after onDrag:
            // never exit PAN or trigger EXIT APP? from a touch swipe; cycle page instead.
            var now = System.getTimer();
            if (now - mTouchMs < 350) {
                if (now - mSwipeMs >= 350 && !mV.isTopoPanning()
                    && (mV.mMode == 0 || mV.mMode == 3 || mV.mMode == 4)) {
                    mV.movePage(-1);
                }
                return true;
            }
            return handleBack();
        }
        return false;
    }

    // hold UP (MENU) on any page: NIGHT MODE, BRIGHTNESS, PACK, SYNC DATA (+ EXPORT / RESET on TRACK)
    function onMenu() {
        mV.exitGarminBrowse();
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
