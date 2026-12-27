import Toybox.System;
// AirNavFlow watch app (fenix 7 Pro): nearest airports with BRG/DIST, airport info (RWY, freq, navaids)
// and an onboard Garmin map with a separate schematic for airspace.
// Data: data/garmin/index.json on the AirNavFlow Pages site, synced before flight, kept in Storage for offline use.
import Toybox.Application;
import Toybox.Attention;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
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
    if (c == 0x00AAFF) { return 0x0055FF; }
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
    m.addItem(new WatchUi.MenuItem("AUTO", gBright == null ? "ACTIVE" : "watch default", 0, {}));
    m.addItem(new WatchUi.MenuItem("MANUAL", gBright != null ? brightLabel() : "adjust", 1, {}));
    WatchUi.pushView(m, new AnfBrightDelegate(), WatchUi.SLIDE_UP);
}

class AnfBrightDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }
    function onSelect(item) {
        var id = item.getId() as Number;
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == 0) {
            setBright(null);
            WatchUi.requestUpdate();
        } else {
            if (gBright == null) { setBright(0.5); }
            var view = new AnfBrightView();
            WatchUi.pushView(view, new AnfBrightViewDelegate(view), WatchUi.SLIDE_UP);
        }
    }
}

// Native Garmin-style circular brightness adjuster (+ top, - bottom, sun + arc in center)
class AnfBrightView extends WatchUi.View {
    var mH as Number = 260;

    function initialize() {
        View.initialize();
    }

    function step(deltaPct as Number) as Void {
        var cur = gBright == null ? 50 : ((gBright as Float) * 100.0 + 0.5).toNumber();
        var next = cur + deltaPct;
        if (next < 10) { next = 10; }
        if (next > 100) { next = 100; }
        setBright(next / 100.0);
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        mH = dc.getHeight();
        var cx = w / 2;
        var cy = mH / 2;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        var pct = gBright == null ? 50 : ((gBright as Float) * 100.0 + 0.5).toNumber();
        if (pct < 10) { pct = 10; }
        if (pct > 100) { pct = 100; }

        // Top '+' glyph
        var plusY = mH * 17 / 100;
        var arm = w * 45 / 1000;
        if (arm < 8) { arm = 8; }
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        dc.drawLine(cx - arm, plusY, cx + arm, plusY);
        dc.drawLine(cx, plusY - arm, cx, plusY + arm);

        // Bottom '-' glyph
        var minusY = mH * 83 / 100;
        dc.drawLine(cx - arm, minusY, cx + arm, minusY);

        // Center ring track
        var r = w * 22 / 100;
        dc.setColor(nc(0x555555), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawCircle(cx, cy, r);

        // Active brightness arc sweeping clockwise from 12 o'clock (90 deg)
        dc.setColor(nc(0xDDDDDD), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(6);
        if (pct >= 100) {
            dc.drawCircle(cx, cy, r);
        } else {
            var endDeg = 90 - (pct * 360 / 100);
            if (endDeg < 0) { endDeg += 360; }
            dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, 90, endDeg);
        }

        // Center sun icon (filled core + 8 rays)
        var coreR = w * 35 / 1000;
        if (coreR < 6) { coreR = 6; }
        var rayIn = coreR + 4;
        var rayOut = coreR + 10;
        dc.setColor(nc(0xCCCCCC), Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, coreR);
        dc.setPenWidth(2);
        for (var i = 0; i < 8; i++) {
            var a = Math.toRadians(i * 45.0);
            var ca = Math.cos(a);
            var sa = Math.sin(a);
            dc.drawLine(cx + (ca * rayIn).toNumber(), cy + (sa * rayIn).toNumber(),
                        cx + (ca * rayOut).toNumber(), cy + (sa * rayOut).toNumber());
        }
        dc.setPenWidth(1);
    }
}

class AnfBrightViewDelegate extends WatchUi.BehaviorDelegate {
    private var mView as AnfBrightView;
    private var mDragY as Number or Null = null;
    private var mDidDrag as Boolean = false;

    function initialize(view as AnfBrightView) {
        BehaviorDelegate.initialize();
        mView = view;
    }

    function onPreviousPage() as Boolean {
        mView.step(10);
        return true;
    }

    function onNextPage() as Boolean {
        mView.step(-10);
        return true;
    }

    function onSelect() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }

    function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }

    function onTap(evt) as Boolean {
        var c = evt.getCoordinates();
        if (c[1] < mView.mH / 2) {
            mView.step(10);
        } else {
            mView.step(-10);
        }
        return true;
    }

    function onDrag(evt) as Boolean {
        var c = evt.getCoordinates();
        var t = evt.getType();
        if (t == WatchUi.DRAG_TYPE_START) {
            mDragY = c[1];
            mDidDrag = false;
        } else if (t == WatchUi.DRAG_TYPE_STOP) {
            mDragY = null;
        } else if (mDragY != null) {
            var stepPx = mView.mH / 5;
            if (stepPx < 40) { stepPx = 40; }
            var dy = (mDragY as Number) - c[1];
            while (dy >= stepPx) {
                mView.step(10);
                mDragY = (mDragY as Number) - stepPx;
                dy -= stepPx;
                mDidDrag = true;
            }
            while (dy <= -stepPx) {
                mView.step(-10);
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
            mView.step(10);
        } else if (dir == WatchUi.SWIPE_DOWN) {
            mView.step(-10);
        }
        return true;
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
        startGps();
    }

    private function bestGpsConfig() {
        if (!(Position has :hasConfigurationSupport)) { return null; }
        if ((Position has :CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1_L5) &&
            Position.hasConfigurationSupport(Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1_L5)) {
            return Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1_L5;
        }
        if ((Position has :CONFIGURATION_SAT_IQ_MAX_ACCURACY) &&
            Position.hasConfigurationSupport(Position.CONFIGURATION_SAT_IQ_MAX_ACCURACY)) {
            return Position.CONFIGURATION_SAT_IQ_MAX_ACCURACY;
        }
        if ((Position has :CONFIGURATION_SAT_IQ) &&
            Position.hasConfigurationSupport(Position.CONFIGURATION_SAT_IQ)) {
            return Position.CONFIGURATION_SAT_IQ;
        }
        if ((Position has :CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1) &&
            Position.hasConfigurationSupport(Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1)) {
            return Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1;
        }
        if ((Position has :CONFIGURATION_GPS_GLONASS) &&
            Position.hasConfigurationSupport(Position.CONFIGURATION_GPS_GLONASS)) {
            return Position.CONFIGURATION_GPS_GLONASS;
        }
        if ((Position has :CONFIGURATION_GPS_GALILEO) &&
            Position.hasConfigurationSupport(Position.CONFIGURATION_GPS_GALILEO)) {
            return Position.CONFIGURATION_GPS_GALILEO;
        }
        return null;
    }

    private function startGps() as Void {
        var cfg = bestGpsConfig();
        var opts = { :acquisitionType => Position.LOCATION_CONTINUOUS } as Dictionary;
        var useOpts = false;
        if (Position has :POSITIONING_MODE_AVIATION) {
            opts[:mode] = Position.POSITIONING_MODE_AVIATION;
            useOpts = true;
        }
        if (cfg != null) {
            opts[:configuration] = cfg;
            useOpts = true;
        } else if (!(Position has :hasConfigurationSupport) && (Position has :CONSTELLATION_GLONASS)) {
            opts[:constellations] = [Position.CONSTELLATION_GPS, Position.CONSTELLATION_GLONASS];
            useOpts = true;
        }
        if (useOpts) {
            try {
                Position.enableLocationEvents(opts, method(:onPos));
                return;
            } catch (ex) {
                // Fall through if device rejects :mode or :constellations combination.
            }
            if (cfg != null) {
                try {
                    Position.enableLocationEvents({
                        :acquisitionType => Position.LOCATION_CONTINUOUS,
                        :configuration => cfg
                    }, method(:onPos));
                    return;
                } catch (ex) {
                }
            }
        }
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPos));
    }

    function onStop(state) {
        finish();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPos));
    }

    // save the REC session so the FIT file is not lost when the app closes
    function finish() {
        if (mView != null) {
            mView.saveLastPos();
            mView.mTrk.finish();
        }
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

// A page switch installs a new delegate before the same gesture can finish.
var anfDragMs = null;
var anfSwipeMs = null;

function anfRecentMs(now as Number or Null, since as Number or Null, limit as Number) as Boolean {
    if (now == null || since == null) { return false; }
    var elapsed = now - since;
    return elapsed >= 0 && elapsed < limit;
}

class AnfDelegate extends WatchUi.BehaviorDelegate {
    var mV;

    function initialize(v) {
        BehaviorDelegate.initialize();
        mV = v;
    }

    function onSelect() {
        // Request the raw key or tap so a tap cannot act as START on MAP.
        if (mV.mMode == 0 && !mV.isTopoPanning()) { return false; }
        if (mV.isTopoPanning()) { mV.cycleTopoPan(); return true; }
        if (mV.mMode == 1) { mV.openAirport(mV.mSel); return true; }
        if (mV.mMode == 2) { return true; }
        mV.movePage(1);
        return true;
    }

    // touch: on TOPO MAP (.prg) tapping an airport/Wpt opens the info box in the lower third.
    // On MAP (.iq), GARMIN MAP is opened explicitly from the menu so a casual tap never traps Hold UP.
    function onTap(evt) {
        if (!BM_ON && mV.mMode == 0) {
            return true;
        }
        if (mV.isTopoPanning()) { return true; }
        var c = evt.getCoordinates();
        return mV.onTapAt(c[0], c[1]);
    }

    var mDragX = null;
    var mDragY = null;
    var mBackPressed = false;
    var mMapBackMs = null;

    // Vertical scroll/swipe action on TRACK (cycle 3 sub-pages) and HSI (step route WPT, or toggle view if no route)
    private function scrollNavVertical(dir as Number) as Void {
        if (mV.mMode == 3) {
            var step = dir > 0 ? 1 : 2;
            mV.mTrk.mPage = (mV.mTrk.mPage + step) % 3;
            WatchUi.requestUpdate();
        } else if (mV.mMode == 4) {
            if (mV.mTrk.mHsiAirport == null && mV.mTrk.mWpts.size() > 0) {
                mV.mTrk.stepWpt(dir);
            } else {
                mV.mHsiDataPage = !mV.mHsiDataPage;
            }
            WatchUi.requestUpdate();
        }
    }

    function onDrag(evt) {
        mBackPressed = false;
        anfDragMs = System.getTimer();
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
                    if (dx.abs() >= 6 || dy.abs() >= 6) {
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
        if (mV.mMode == 0 || mV.mMode == 3 || mV.mMode == 4) {
            if (t == WatchUi.DRAG_TYPE_START) {
                mDragX = c[0];
                mDragY = c[1];
            } else if (t == WatchUi.DRAG_TYPE_STOP && mDragX != null && mDragY != null) {
                var dx = c[0] - mDragX;
                var dy = c[1] - mDragY;
                mDragX = null;
                mDragY = null;
                if (anfRecentMs(anfDragMs, anfSwipeMs, 550)) { return true; }
                var threshold = System.getDeviceSettings().screenWidth / 3;
                if (dx.abs() >= threshold && dx.abs() * 2 >= dy.abs() * 3) {
                    anfSwipeMs = anfDragMs;
                    mV.movePage(dx < 0 ? 1 : -1);
                } else if (dy.abs() >= threshold && dy.abs() * 2 >= dx.abs() * 3) {
                    anfSwipeMs = anfDragMs;
                    if (!BM_ON && mV.mMode == 0 && dy < 0) {
                        anfMenu(mV);
                    } else if (mV.mMode == 3 || mV.mMode == 4) {
                        scrollNavVertical(dy < 0 ? 1 : -1);
                    }
                }
            }
            return true;
        }
        return false;
    }

    // A stationary hold uses the same menu as holding UP.
    function onHold(evt) as Boolean {
        if (mV.mMode != 0) { return false; }
        mDragX = null;
        mDragY = null;
        if (mV.isTopoPanning()) { mV.setTopoDragging(false); }
        anfDragMs = System.getTimer();
        return onMenu();
    }

    function onSwipe(evt) {
        var now = System.getTimer();
        mBackPressed = false;
        // A short or diagonal drag must not be accepted again as a native swipe.
        if (anfRecentMs(now, anfDragMs, 400) || anfRecentMs(now, anfSwipeMs, 550)) { return true; }
        anfSwipeMs = now;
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
        if ((mV.mMode == 3 || mV.mMode == 4) && (dir == WatchUi.SWIPE_UP || dir == WatchUi.SWIPE_DOWN)) {
            scrollNavVertical(dir == WatchUi.SWIPE_UP ? 1 : -1);
            return true;
        }
        if (dir == WatchUi.SWIPE_LEFT || dir == WatchUi.SWIPE_RIGHT) {
            mV.movePage(dir == WatchUi.SWIPE_LEFT ? 1 : -1);
            return true;
        }
        return true;
    }

    // A watch may deliver BACK without a preceding onKeyPressed.
    // Give the MAP page ownership of both the behavior and raw ESC/LAP.
    private function takeMapBack() as Boolean {
        if (mV.mMode != 0) { return false; }
        var now = System.getTimer();
        if (BM_ON && mV.mUsbQueued) {
            mV.mUsbQueued = false;
            mBackPressed = false;
            mMapBackMs = now;
            return true;
        }
        if (!BM_ON && mV.mIqMap != null) {
            if (anfRecentMs(now, mMapBackMs, 120)) { return true; }
            if (!mV.mIqMap.endBrowse()) { mV.closeIqMap(false); }
            mBackPressed = false;
            mMapBackMs = now;
            return true;
        }
        if (mV.mNativeBackMs != null) {
            if (!mBackPressed && anfRecentMs(now, mV.mNativeBackMs, 200)) { return true; }
            mV.mNativeBackMs = null;
        }
        // Ignore a second callback from the same press, even after leaving PAN.
        if (anfRecentMs(now, mMapBackMs, 120)) { return true; }
        var pan = mV.isTopoPanning();
        // Swipes/drags (especially left-to-right) can emit a synthetic BACK without a physical key press.
        if (!mBackPressed && (anfRecentMs(now, anfDragMs, 550) || anfRecentMs(now, anfSwipeMs, 550))) { return true; }
        mMapBackMs = now;
        mBackPressed = false;
        if (!pan) { return handleBack(); }
        mDragX = null;
        mDragY = null;
        mV.setTopoDragging(false);
        return mV.backTopoPan();
    }

    function onBack() as Boolean {
        if (takeMapBack()) { return true; }
        var now = System.getTimer();
        if (!mBackPressed && (anfRecentMs(now, anfDragMs, 550) || anfRecentMs(now, anfSwipeMs, 550))) { return true; }
        if (mBackPressed) {
            mBackPressed = false;
            return handleBack();
        }
        return false;
    }

    function onKeyPressed(evt) as Boolean {
        var key = evt.getKey();
        mBackPressed = key == WatchUi.KEY_ESC || key == WatchUi.KEY_LAP;
        if (mBackPressed) { mMapBackMs = null; }
        return false;
    }

    // Physical BACK key only:
    // Close subviews first, then HSI -> TRACK -> MAP -> exit confirmation.
    function handleBack() {
        if (mV.closeAirport() || mV.leaveNearest()) { return true; }
        if (mV.closePick()) { return true; }
        if (mV.backTopoPan()) { return true; }
        if (mV.mMode == 3 || mV.mMode == 4) {
            mV.movePage(-1);
            return true;
        }
        // confirm so a stray press does not stop GPS and REC
        WatchUi.pushView(new WatchUi.Confirmation("EXIT APP?"), new AnfExitDelegate(), WatchUi.SLIDE_IMMEDIATE);
        return true;
    }

    // Page behaviors may originate from swipes. On MAP defer to raw keys
    // and gestures so only KEY_UP / KEY_DOWN can change range.
    function onPreviousPage() as Boolean {
        if (mV.mMode == 0) { return false; }
        mV.step(-1);
        return true;
    }

    function onNextPage() as Boolean {
        if (mV.mMode == 0) { return false; }
        mV.step(1);
        return true;
    }

    // Handle physical MENU and BACK keys here so mapped swipes can reach onSwipe.
    function onKey(evt) {
        var key = evt.getKey();
        if (mV.mMode == 0) {
            if (key == WatchUi.KEY_ENTER) {
                if (mV.isTopoPanning()) { mV.cycleTopoPan(); }
                else { mV.movePage(1); }
                return true;
            }
            if (key == WatchUi.KEY_UP) { mV.step(-1); return true; }
            if (key == WatchUi.KEY_DOWN) { mV.step(1); return true; }
        }
        if (key == WatchUi.KEY_MENU) {
            anfMenu(mV);
            return true;
        }
        if (key == WatchUi.KEY_ESC || key == WatchUi.KEY_LAP) {
            if (takeMapBack()) { return true; }
            var physical = mBackPressed;
            mBackPressed = false;
            var now = System.getTimer();
            // Some devices generate ESC after a touch drag, without a button-down.
            if (!physical && (anfRecentMs(now, anfDragMs, 550) || anfRecentMs(now, anfSwipeMs, 550))) { return true; }
            return handleBack();
        }
        return false;
    }

    // hold UP (MENU) on any page: NIGHT MODE, BRIGHTNESS, PACK, SYNC DATA (+ EXPORT / RESET on TRACK)
    function onMenu() {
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
