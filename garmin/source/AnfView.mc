import Toybox.System;
import Toybox.Application;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.Timer;
import Toybox.WatchUi;

const NM_R = 3440.065;
const RANGES = [5, 10, 20, 40, 80];
const N_NEAR = 10;

const NEAR_VISIBLE = 3;
const NEAR_ROW_FRACTION = 0.255;
const NEAR_TOP_FRACTION = 0.18;
const MAP_SHIP_Y = 2.0 / 3.0;
const TOPO_CREAM = 0xF5EEDC;

// Rotation from local east/north to screen right/up, shared by every map layer.
var gMapCos = 1.0;
var gMapSin = 0.0;
function mapRight(east, north) { return east * gMapCos - north * gMapSin; }
function mapUp(east, north) { return east * gMapSin + north * gMapCos; }

const DATA_OLD_DAYS = 28;   // one AIRAC cycle
const BATT_LOW = 20;        // % battery banner

class AnfView extends WatchUi.View {
    var mAps = [];      // [icao, name, lat, lon, elev, [[key, value], ...]]
    var mAs = [];       // airspace [type, id, limits, C|S|P, data]
    var mStamp = null;  // data date
    var mPackCode = "TH";
    var mPackUrl = null;
    var mUsbSync = null;
    var mPacks = null;
    private var mSyncAfterIndex = false;
    var mStatus = "";
    var mLat = null;
    var mLon = null;
    var mTrackUp = false;
    var mLastTrack = null;  // no reliable ground track yet
    var mTopoTrack = null;  // current GPS ground track for TOPO MAP (>= 2 kt)
    var mMapAngle = 0.0;
    var mHdg = null;    // degrees true, only when moving
    var mGsKt = 0.0;
    var mMode = 0;      // 0 MAP, 1 NEAREST, 2 INFO, 3 TRACK, 4 HSI
    var mTrk = null;
    var mHsiDataPage = false;
    var mUsbMap = null;
    var mUsbQueued = false;
    private var mUsbQueuedAt = 0;
    var mNativeBackMs = null;
    var mIqMap = null;
    var mMapFailed = false;
    var failIqMap = false;
    private var mIqQueued = false;
    private var mIqFrame = false;
    private var mIqBootAt = 0;
    private var mIqClosePending = false;
    private var mIqCloseFailed = false;
    var mTimer = null;
    var mBlink = true;  // own-ship dot on MAP
    var mRange = 2;     // index in RANGES
    var mSel = 0;       // selected row in NEAREST
    var mInfoIcao = null; // pin the selected airport even as GPS changes the nearest list
    var mInfoFromNear = true;
    var mScroll = 0.0;  // first row in INFO (float for drag scrolling)
    var mInfoCount = 0; // total rows in INFO
    var mNearFrom = 0;
    var mNearFirst = 0.0;
    var mNear = [];     // [[apIndex, nm, brg], ...] nearest first
    var mPick = null;   // tapped point on MAP: [kind "AD"|"WPT"|"OFF", index]
    var mProj = null;   // last MAP projection [cx, cy, kx, ky] for tap hit-test
    var mPanLat = 0.0;  // TOPO MAP pan offset (deg)
    var mPanLon = 0.0;
    var mTopoPanMode = false;  // explicit PAN mode entered from Hold UP menu
    var mTopoPanTool = 0;      // in PAN mode, START cycles UP/DN: 0 ZOOM, 1 UP/DN, 2 L/R
    var mTopoDragging = false; // true while finger is dragging: skip heavy basemap until lift
    private var mLastPanDrawMs = null;
    var mFixMs = null;         // System.getTimer() of the last usable GPS fix
    var mResumeAsked = false;
    var mBattShowAt = null;    // show top battery banner for 5 s on start + every 10% drop
    var mBattStep = null;      // battery / 10
    var mGpsOkAt = null;       // show green GPS banner for 3 s when GPS locks
    var mHadGps = false;
    private var mSavedLastPos = false;
    private var mBase = null;  // AnfBase vector base map

    function initialize() {
        View.initialize();
        mTrackUp = Application.Storage.getValue("trackUp") == true;
        mTrk = new AnfTrack();
        loadPackState();
        anfInitPacks(self);
        loadLastPos();
        mBattShowAt = System.getTimer();
        var b = System.getSystemStats().battery;
        if (b != null) { mBattStep = b.toNumber() / 10; }
        if (!BM_ON) {
            mMapFailed = anfIqRecovery();
            mIqQueued = !mMapFailed;
            mIqBootAt = System.getTimer();
            if (mMapFailed) { mStatus = "MAP RECOVERY: hold UP"; }
        }
        mTimer = new Timer.Timer();
        mTimer.start(method(:onTick), 1000, true);   // FLIGHT TIME ticks even without new GPS fixes
    }

    function onTick() as Void {
        if (!mResumeAsked) { mResumeAsked = true; askResume(); }
        mTrk.tick();
        if (mUsbQueued) {
            // Menu2 may still own the screen on the first tick after pop.
            if (mMode != 0 || !anfRecentMs(System.getTimer(), mUsbQueuedAt, 3000)) {
                mUsbQueued = false;
                if (mMode == 0 && (WatchUi has :showToast)) { WatchUi.showToast("MAP OPEN TIMEOUT", {}); }
            } else if (!(WatchUi has :getCurrentView) || WatchUi.getCurrentView()[0] == self) {
                mUsbQueued = false;
                pushGarminMap();
            }
        } else if (mUsbMap != null) {
            var map = mUsbMap;
            if (!(WatchUi has :getCurrentView) || WatchUi.getCurrentView()[0] == map) {
                if (map.timedOut()) {
                    // A failed browse transition can reuse the working preview.
                    if (map.mReady && map.mChecking) {
                        map.returnToPreview();
                        if (WatchUi has :showToast) { WatchUi.showToast("PAN TIMEOUT", {}); }
                    } else {
                        closeUsbMap(map);
                        if (WatchUi has :showToast) { WatchUi.showToast("MAP TIMEOUT", {}); }
                    }
                } else { map.afterFrame(); }
            }
        }
        if (!BM_ON) { tickIqMap(); }
        mBlink = !mBlink;
        var now = System.getTimer();
        // Recover if firmware dropped DRAG_TYPE_STOP when finger slid off the screen edge.
        if (mTopoDragging && !anfRecentMs(now, anfDragMs, 1200)) {
            mTopoDragging = false;
        }
        var b = System.getSystemStats().battery;
        if (b != null) {
            var step = b.toNumber() / 10;
            if (mBattStep != null && step < mBattStep) {
                mBattShowAt = now;
            }
            mBattStep = step;
        }
        // Update GPS/battery transitions even if position callbacks stop, but skip if another view is on top.
        if ((mMode == 3 || mMode == 4 || mMode == 0) &&
            (!(WatchUi has :getCurrentView) || WatchUi.getCurrentView()[0] == self)) {
            WatchUi.requestUpdate();
        }
    }

    // first tick after start: offer to continue the last flight
    function askResume() as Void {
        if (dataOld() && WatchUi has :showToast) { WatchUi.showToast("DATA OLD: SYNC", {}); }
        var r = mTrk.readResume();
        if (r == null) { return; }
        WatchUi.pushView(new WatchUi.Confirmation("RESUME FLIGHT?"), new AnfResumeDelegate(self, r), WatchUi.SLIDE_IMMEDIATE);
    }

    // no position or none for > 10 s
    function gpsLost() {
        return !anfRecentMs(System.getTimer(), mFixMs, 10001);
    }

    // days since the synced data date "YYYY-MM-DD" (null if unknown)
    function dataAgeDays() {
        try {
            if (!(mStamp instanceof String) || mStamp.length() < 10) { return null; }
            var t = Gregorian.moment({ :year => mStamp.substring(0, 4).toNumber(),
                :month => mStamp.substring(5, 7).toNumber(), :day => mStamp.substring(8, 10).toNumber(),
                :hour => 0, :minute => 0, :second => 0 });
            return (Time.now().value() - t.value()) / 86400;
        } catch (ex) { return null; }
    }

    function dataOld() {
        var d = dataAgeDays();
        return d != null && d > DATA_OLD_DAYS;
    }

    // alerts on MAP (TOPO & GARMIN) / TRACK / HSI:
    // top curved dome: green GPS ready (3 s) -> battery (5 s on start + every 10% drop) -> red NO GPS
    function drawAlerts(dc) {
        var now = System.getTimer();
        if (anfRecentMs(now, mGpsOkAt, 3000)) {
            drawTopGps(dc);
        } else if (anfRecentMs(now, mBattShowAt, 5000)) {
            drawTopBatt(dc);
        } else if (gpsLost()) {
            drawNoGps(dc);
        }
    }

    function drawTopDome(dc, arcColor) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var capH = (h * 0.21).toNumber();
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(0, 0, w, capH);
        dc.setColor(gNight ? 0xAA0000 : arcColor, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(5);
        dc.drawArc(cx, h / 2, cx - 6, Graphics.ARC_COUNTER_CLOCKWISE, 54, 126);
        dc.setPenWidth(1);
    }

    function drawTopGps(dc) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        drawTopDome(dc, Graphics.COLOR_GREEN);
        dc.setColor(gNight ? 0xFF0000 : Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, (h * 0.12).toNumber(), Graphics.FONT_SMALL, "GPS",
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function drawTopBatt(dc) {
        var b = System.getSystemStats().battery;
        if (b == null) { return; }
        var pct = b.toNumber();
        if (pct < 0) { pct = 0; }
        if (pct > 100) { pct = 100; }
        var col = pct <= 10 ? Graphics.COLOR_RED : (pct < 30 ? Graphics.COLOR_ORANGE : Graphics.COLOR_GREEN);
        drawTopDome(dc, col);
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var cy = (h * 0.125).toNumber();
        var fg = gNight ? 0xFF0000 : Graphics.COLOR_WHITE;
        var fill = gNight ? 0xAA0000 : col;
        // battery icon left of percentage (matches native fenix 7 top status bar)
        var bx = cx - 42;
        var by = cy - 7;
        var bw = 24;
        var bh = 14;
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawRectangle(bx, by, bw, bh);
        dc.fillRectangle(bx + bw, by + 4, 3, bh - 8);
        var fw = ((bw - 4) * pct / 100).toNumber();
        if (fw > 0) {
            dc.setColor(fill, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(bx + 2, by + 2, fw, bh - 4);
        }
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(bx + bw + 8, cy, Graphics.FONT_SMALL, pct.toString() + "%",
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function drawNoGps(dc) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var txt = "NO GPS";
        if (mFixMs != null) { txt += " " + ((System.getTimer() - mFixMs) / 1000) + "s"; }
        drawTopDome(dc, Graphics.COLOR_RED);
        dc.setColor(gNight ? 0xFF0000 : Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, (h * 0.125).toNumber(), Graphics.FONT_XTINY, txt,
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // ---------- country pack & data ----------
    function loadPackState() as Void {
        mPacks = anfLoadPacks();
        var code = Application.Storage.getValue("packCode");
        if (code instanceof String && code.length() >= 2) {
            mPackCode = code.toUpper();
        } else {
            mPackCode = "TH";
        }
        var url = Application.Storage.getValue("packUrl");
        mPackUrl = (url instanceof String && url.length() > 0) ? url : null;
    }

    function getPacks() as Array<Dictionary> {
        if (mPacks == null || mPacks.size() == 0) {
            mPacks = anfLoadPacks();
        }
        return mPacks as Array<Dictionary>;
    }

    function packLabel() as String {
        if (mAps.size() > 0) {
            return mPackCode + " · " + mAps.size().toString() + " AP";
        }
        return mPackCode + " · NO DATA";
    }

    function packCenter() as Array<Float> {
        var c = mUsbSync != null ? null : Application.Storage.getValue("packCenter");
        if (c instanceof Array && c.size() >= 2 && c[0] != null && c[1] != null) {
            return [c[0].toFloat(), c[1].toFloat()];
        }
        var p = anfFindPack(getPacks(), mUsbSync != null ? mUsbSync.primaryCode() : mPackCode);
        if (p != null && p["lat"] != null && p["lon"] != null) {
            return [p["lat"].toFloat(), p["lon"].toFloat()];
        }
        if (mAps.size() > 0) {
            var sLat = 0.0;
            var sLon = 0.0;
            for (var i = 0; i < mAps.size(); i++) {
                sLat += mAps[i][2].toFloat();
                sLon += mAps[i][3].toFloat();
            }
            return [sLat / mAps.size(), sLon / mAps.size()];
        }
        return [13.75, 100.50];
    }

    function activePackUrl() as String {
        if (mPackUrl instanceof String && (mPackUrl as String).length() > 0) {
            return mPackUrl as String;
        }
        return anfPackUrlForCode(getPacks(), mPackCode);
    }

    function selectPack(pack as Dictionary, doSync as Boolean) as Void {
        var code = (pack["code"] as String).toUpper();
        mPackCode = code;
        mPackUrl = (pack["url"] instanceof String && (pack["url"] as String).length() > 0) ? (pack["url"] as String) : null;
        Application.Storage.setValue("packCode", mPackCode);
        if (mPackUrl != null) {
            Application.Storage.setValue("packUrl", mPackUrl);
        } else {
            Application.Storage.deleteValue("packUrl");
        }
        if (pack["lat"] != null && pack["lon"] != null) {
            Application.Storage.setValue("packCenter", [pack["lat"].toFloat(), pack["lon"].toFloat()]);
        } else {
            Application.Storage.deleteValue("packCenter");
        }
        if (doSync) {
            sync();
        } else {
            WatchUi.requestUpdate();
        }
    }

    // Read optional Garmin Connect Settings "pack" property (e.g. "TH", "MY", "VN").
    // Returns true if the active pack code changed.
    function applyPackSetting() as Boolean {
        var raw = null;
        try {
            raw = Application.Properties.getValue("pack");
        } catch (ex) {
            return false;
        }
        if (!(raw instanceof String)) { return false; }
        var code = raw.toUpper();
        // Trim whitespace
        var s = 0;
        var e = code.length();
        while (s < e && code.substring(s, s + 1).equals(" ")) { s += 1; }
        while (e > s && code.substring(e - 1, e).equals(" ")) { e -= 1; }
        code = code.substring(s, e);
        if (mUsbSync != null) {
            mUsbSync.settingChanged(code);
            return false;
        }
        if (code.length() < 2 || code.length() > 4 || code.equals(mPackCode)) {
            return false;
        }
        var p = anfFindPack(getPacks(), code);
        if (p != null) {
            selectPack(p, false);
        } else {
            mPackCode = code;
            mPackUrl = null;
            Application.Storage.setValue("packCode", mPackCode);
            Application.Storage.deleteValue("packUrl");
            Application.Storage.deleteValue("packCenter");
        }
        return true;
    }

    function loadStore() {
        var n = Application.Storage.getValue("n");
        mAps = [];
        if (n == null) {
            mStatus = mPackCode + ": hold UP to sync";
            return;
        }
        if (!(n instanceof Number)) { mStatus = "DATA ERR: sync again"; return; }
        try {
            for (var i = 0; i < n; i++) {
                var a = Application.Storage.getValue("a" + i);
                if (a != null) {
                    mAps.add(a);
                }
            }
        } catch (ex) {
            mAps = [];
            mStatus = "DATA ERR: sync again";
        }
        mAs = [];
        var ns = Application.Storage.getValue("ns");
        if (ns != null) {
            for (var k = 0; k < ns; k++) {
                var z = Application.Storage.getValue("s" + k);
                if (z != null) {
                    mAs.add(z);
                }
            }
        }
        mStamp = Application.Storage.getValue("v");
    }

    function fetchPackIndex(thenSync as Boolean) as Void {
        mSyncAfterIndex = thenSync;
        if (!thenSync) {
            mStatus = "PACK LIST...";
            WatchUi.requestUpdate();
        }
        Communications.makeWebRequest(ANF_INDEX_URL, null,
            { :method => Communications.HTTP_REQUEST_METHOD_GET,
              :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
            method(:onPackIndex));
    }

    function onPackIndex(code as Number, data as Dictionary or String or Null) as Void {
        try { applyPackIndex(code, data); }
        catch (ex) {
            mSyncAfterIndex = false;
            mStatus = "PACK LIST ERR";
            if (WatchUi has :showToast) { WatchUi.showToast(mStatus, {}); }
            WatchUi.requestUpdate();
        }
    }

    private function applyPackIndex(code, data) as Void {
        var doSync = mSyncAfterIndex;
        mSyncAfterIndex = false;
        if (code == 200 && data instanceof Dictionary && data["packs"] instanceof Array) {
            var raw = data["packs"] as Array;
            var cleaned = [] as Array<Dictionary>;
            for (var i = 0; i < raw.size(); i++) {
                var item = raw[i];
                if (item instanceof Dictionary && item["code"] instanceof String && item["url"] instanceof String) {
                    if (item["code"].length() < 2 || item["url"].length() == 0) { continue; }
                    var entry = {
                        "code" => (item["code"] as String).toUpper(),
                        "name" => item["name"] instanceof String ? item["name"] : item["code"],
                        "url" => item["url"]
                    } as Dictionary;
                    if (item["lat"] != null && item["lon"] != null) {
                        entry["lat"] = item["lat"].toFloat();
                        entry["lon"] = item["lon"].toFloat();
                    }
                    cleaned.add(entry);
                }
            }
            if (cleaned.size() > 0) {
                Application.Storage.setValue("packList", cleaned);
                mPacks = cleaned;
                var active = anfFindPack(cleaned, mPackCode);
                if (active != null) {
                    mPackUrl = active["url"] as String;
                    Application.Storage.setValue("packUrl", mPackUrl);
                    if (active["lat"] != null && active["lon"] != null) {
                        Application.Storage.setValue("packCenter", [active["lat"].toFloat(), active["lon"].toFloat()]);
                    }
                }
                if (!doSync) {
                    mStatus = cleaned.size().toString() + " PACKS";
                    if (WatchUi has :showToast) { WatchUi.showToast(cleaned.size().toString() + " PACKS", {}); }
                }
            }
        } else if (!doSync) {
            mStatus = "INDEX ERR " + code;
        }
        if (doSync) {
            syncActivePack();
            return;
        }
        WatchUi.requestUpdate();
    }

    function sync() {
        mStatus = "SYNC " + mPackCode + "...";
        WatchUi.requestUpdate();
        if (mPackUrl == null && anfFindPack(getPacks(), mPackCode) == null) {
            fetchPackIndex(true);
            return;
        }
        syncActivePack();
    }

    function syncActivePack() as Void {
        Communications.makeWebRequest(activePackUrl(), null,
            { :method => Communications.HTTP_REQUEST_METHOD_GET,
              :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
            method(:onData));
    }

    function onData(code as Number, data as Dictionary or String or Null) as Void {
        try {
            onDataSafe(code, data);
        } catch (ex) {
            mStatus = "SYNC " + mPackCode + " ERR";
            if (WatchUi has :showToast) { WatchUi.showToast(mStatus, {}); }
            WatchUi.requestUpdate();
        }
    }

    function onDataSafe(code as Number, data as Dictionary or String or Null) as Void {
        if (code == 200 && data instanceof Dictionary && data["ap"] instanceof Array) {
            var oldN = Application.Storage.getValue("n");
            var oldNs = Application.Storage.getValue("ns");
            var list = data["ap"] as Array;
            // one Storage key per airport keeps each value small
            for (var i = 0; i < list.size(); i++) {
                Application.Storage.setValue("a" + i, list[i]);
            }
            if (oldN instanceof Number && oldN > list.size()) {
                for (var i = list.size(); i < oldN; i++) {
                    Application.Storage.deleteValue("a" + i);
                }
            }
            Application.Storage.setValue("n", list.size());
            var asl = data["as"];
            var ns = 0;
            if (asl instanceof Array) {
                for (var k = 0; k < asl.size(); k++) {
                    Application.Storage.setValue("s" + k, asl[k]);
                }
                ns = asl.size();
            }
            if (oldNs instanceof Number && oldNs > ns) {
                for (var k = ns; k < oldNs; k++) {
                    Application.Storage.deleteValue("s" + k);
                }
            }
            Application.Storage.setValue("ns", ns);
            Application.Storage.setValue("v", data["v"]);
            Application.Storage.setValue("packCode", mPackCode);
            loadStore();
            afterPackChange();
        } else {
            mStatus = "SYNC " + mPackCode + " ERR " + code;
            if (WatchUi has :showToast) { WatchUi.showToast(mStatus, {}); }
        }
        WatchUi.requestUpdate();
    }

    function afterPackChange() as Void {
        mPick = null;
        mInfoIcao = null;
        mNear = [];
        mSel = 0;
        mNearFirst = 0.0;
        if (mTrk != null) {
            mTrk.mTrackAirport = null;
            mTrk.mHsiAirport = null;
        }
        mStatus = packLabel();
        if (WatchUi has :showToast) { WatchUi.showToast(mStatus, {}); }
        refreshMapOverlays();
        WatchUi.requestUpdate();
    }

    // ---------- position ----------
    private function validLatLon(lat, lon) as Boolean {
        return lat >= -90.0 && lat <= 90.0 && lon >= -180.0 && lon <= 180.0 &&
               !(lat == 180.0 && lon == 180.0) && !(lat == 0.0 && lon == 0.0);
    }

    private function loadLastPos() as Void {
        try {
            var info = Position.getInfo();
            if (info != null && info.position != null && info.accuracy != null &&
                info.accuracy >= Position.QUALITY_LAST_KNOWN) {
                if (info.accuracy >= Position.QUALITY_POOR) {
                    setPos(info);
                    return;
                }
                var d = info.position.toDegrees();
                if (validLatLon(d[0], d[1])) {
                    mLat = d[0];
                    mLon = d[1];
                    mTrk.mLat = mLat;
                    mTrk.mLon = mLon;
                    mTrk.updateNext(mLat, mLon);
                    return;
                }
            }
        } catch (ex) {
        }
        try {
            var slat = Application.Storage.getValue("lastLat");
            var slon = Application.Storage.getValue("lastLon");
            if ((slat instanceof Double || slat instanceof Float) &&
                (slon instanceof Double || slon instanceof Float)) {
                var lat = slat.toDouble();
                var lon = slon.toDouble();
                if (validLatLon(lat, lon)) {
                    mLat = lat;
                    mLon = lon;
                    mTrk.mLat = mLat;
                    mTrk.mLon = mLon;
                    mTrk.updateNext(mLat, mLon);
                }
            }
        } catch (ex) {
        }
    }

    function saveLastPos() as Void {
        if (!mHadGps || mLat == null || mLon == null) { return; }
        try {
            Application.Storage.setValue("lastLat", mLat.toDouble());
            Application.Storage.setValue("lastLon", mLon.toDouble());
        } catch (ex) {
        }
    }

    function setPos(info as Position.Info) as Void {
        var goodFix = false;
        if (info.position != null && info.accuracy != null && info.accuracy >= Position.QUALITY_POOR) {
            var d = info.position.toDegrees();
            var lat = d[0];
            var lon = d[1];
            if (validLatLon(lat, lon)) {
                goodFix = true;
                var now = System.getTimer();
                var wasLost = !mHadGps || !anfRecentMs(now, mFixMs, 10001);
                mFixMs = now;
                mHadGps = true;
                if (wasLost) { mGpsOkAt = now; }
                mLat = lat;
                mLon = lon;
                if (!mSavedLastPos) {
                    mSavedLastPos = true;
                    saveLastPos();
                }
            }
        } else if (!mHadGps && info.position != null && info.accuracy != null &&
                   info.accuracy == Position.QUALITY_LAST_KNOWN) {
            var d = info.position.toDegrees();
            if (validLatLon(d[0], d[1])) {
                mLat = d[0];
                mLon = d[1];
            }
        }
        if (goodFix && info.speed != null) {
            mGsKt = info.speed * 1.943844;
        } else {
            mGsKt = 0.0;
        }
        if (goodFix && info.heading != null && mGsKt > 5) {
            mHdg = Math.toDegrees(info.heading);
            if (mHdg < 0) { mHdg += 360; }
        } else {
            mHdg = null;
        }
        // Allow slow movement on TOPO without changing the HSI heading threshold.
        mTopoTrack = null;
        if (goodFix && info.speed != null && info.heading != null && mGsKt >= 2.0) {
            mTopoTrack = Math.toDegrees(info.heading);
            if (mTopoTrack < 0) { mTopoTrack += 360; }
            mLastTrack = mTopoTrack;
        }
        mTrk.onPos(info, mLat, mLon, mGsKt, goodFix);
        // MAP/TRACK/HSI already refresh on the 1 Hz onTick timer; avoid doubling redraws to 2 Hz.
        if (mMode != 0 && mMode != 3 && mMode != 4) {
            WatchUi.requestUpdate();
        }
    }

    // [nm, bearing deg true] from (lat1, lon1) to (lat2, lon2)
    function distBrg(lat1, lon1, lat2, lon2) {
        var r = Math.PI / 180.0;
        var p1 = lat1 * r;
        var p2 = lat2 * r;
        var dl = (lon2 - lon1) * r;
        var s1 = Math.sin((p2 - p1) / 2);
        var s2 = Math.sin(dl / 2);
        var a = s1 * s1 + Math.cos(p1) * Math.cos(p2) * s2 * s2;
        var d = 2 * NM_R * Math.asin(Math.sqrt(a > 1.0 ? 1.0 : a));
        var y = Math.sin(dl) * Math.cos(p2);
        var x = Math.cos(p1) * Math.sin(p2) - Math.sin(p1) * Math.cos(p2) * Math.cos(dl);
        var b = Math.toDegrees(Math.atan2(y, x));
        if (b < 0) { b += 360; }
        return [d, b];
    }

    function calcNear() {
        mNear = [];
        if (mLat == null) { return; }
        // Keep at most ten entries even when two countries are active.
        for (var i = 0; i < mAps.size(); i++) {
            var a = mAps[i];
            var db = distBrg(mLat, mLon, a[2], a[3]);
            var pos = mNear.size();
            if (pos == N_NEAR && db[0] >= mNear[pos - 1][1]) { continue; }
            if (pos < N_NEAR) { mNear.add([i, db[0], db[1]]); }
            else { pos--; }
            var entry = mNear[pos];
            while (pos > 0 && mNear[pos - 1][1] > db[0]) {
                mNear[pos] = mNear[pos - 1];
                pos--;
            }
            entry[0] = i;
            entry[1] = db[0];
            entry[2] = db[1];
            mNear[pos] = entry;
        }
    }

    // ---------- buttons ----------
    function activePage() as WatchUi.View {
        if (!BM_ON && mMode == 0 && mIqMap != null) { return mIqMap; }
        return self;
    }

    function changePage(previous as WatchUi.View) as Void {
        if (!BM_ON) {
            if (mMode != 0) {
                mIqQueued = false;
                if (mIqMap != null) {
                    closeIqMap(false);
                }
            } else if (mIqMap == null && !mMapFailed) {
                mIqQueued = true;
                mIqBootAt = System.getTimer();
            }
            WatchUi.requestUpdate();
            return;
        }
        WatchUi.requestUpdate();
    }

    function closeIqMap(failed as Boolean) as Void {
        if (mIqMap == null) { return; }
        var map = mIqMap;
        var top = WatchUi.getCurrentView()[0];
        if (top != map && top != self) {
            mIqClosePending = true;
            mIqCloseFailed = failed;
            return;
        }
        mIqClosePending = false;
        mIqMap = null;
        failIqMap = false;
        mMapFailed = failed;
        mIqQueued = false;
        mNativeBackMs = System.getTimer();
        if (top == map) {
            WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        }
        if (!failed) { anfIqCheckpoint(null); }
        if (failed) {
            mStatus = "MAP RECOVERY: hold UP";
            if (WatchUi has :showToast) { WatchUi.showToast("MAP RECOVERY", {}); }
        }
    }

    private function tickIqMap() as Void {
        // On older API levels keep a working flight view rather than push when
        // it is impossible to verify that a modal/menu has closed.
        if (!(WatchUi has :getCurrentView) || !(WatchUi has :MapView)) { return; }
        var top = WatchUi.getCurrentView()[0];
        if (mIqMap != null && mIqClosePending) {
            closeIqMap(mIqCloseFailed);
            return;
        }
        if (mIqMap != null && top == mIqMap) {
            if (mMode != 0) { closeIqMap(false); }
            else if (failIqMap || mIqMap.timedOut()) { closeIqMap(true); }
            else { mIqMap.refresh(); }
            return;
        }
        if (mIqMap != null || !mIqQueued || !mIqFrame || mMode != 0 || top != self ||
            System.getTimer() - mIqBootAt < 2000) { return; }
        mIqQueued = false;
        try {
            anfIqCheckpoint("INIT");
            var map = new AnfIqMap(self);
            mIqMap = map;
            anfIqCheckpoint("PUSH");
            WatchUi.pushView(map, new AnfDelegate(self), WatchUi.SLIDE_IMMEDIATE);
        } catch (ex) {
            mIqMap = null;
            mMapFailed = true;
            mStatus = "MAP RECOVERY: hold UP";
            System.println(ex.toString());
        }
    }

    function refreshMapOverlays() as Void {
        if (mIqMap != null) { mIqMap.invalidatePins(); }
        WatchUi.requestUpdate();
    }

    function openGarminMap() as Void {
        if (!BM_ON) {
            WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
            if (mIqMap != null) {
                mIqMap.beginBrowse();
            } else {
                mMapFailed = false;
                mIqQueued = true;
                mIqBootAt = System.getTimer();
            }
            return;
        }
        // Return to the flight view first. Do not replace a Menu2 with a native map.
        exitTopoPan();
        if (mUsbQueued || mUsbMap != null) { return; }
        mUsbQueuedAt = System.getTimer();
        mUsbQueued = true;
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
    }

    function closeUsbMap(map) as Void {
        if (mUsbMap != map) { return; }
        mUsbMap = null;
        mNativeBackMs = System.getTimer();
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
    }

    function releaseBase() as Void {
        mBase = null;
    }

    private function pushGarminMap() as Void {
        mBase = null;
        if (!(WatchUi has :MapView)) {
            if (WatchUi has :showToast) { WatchUi.showToast("MAP UNAVAILABLE", {}); }
            return;
        }
        var last = anfLastMapStage();
        var manual = last instanceof String;
        try {
            anfMapStage("INIT");
            // With no GPS fix, use the last TOPO center if available or Thailand.
            var lat = mLat != null ? mLat : 13.75;
            var lon = mLon != null ? mLon : 100.50;
            var nativeMap = new AnfUsbMap(lat, lon, RANGES[mRange], manual);
            mUsbMap = nativeMap;
            anfMapStage("PUSH");
            WatchUi.pushView(nativeMap, new AnfGarminMapDelegate(self, nativeMap), WatchUi.SLIDE_IMMEDIATE);
        } catch (ex) {
            mUsbMap = null;
            mStatus = "MAP ERR";
            if (WatchUi has :showToast) { WatchUi.showToast(anfMapLabel(), {}); }
            System.println(ex.toString());
        }
    }

    function isTopoPanned() as Boolean {
        return mPanLat != 0.0 || mPanLon != 0.0;
    }

    function isTopoPanning() as Boolean {
        return BM_ON && mMode == 0 && mTopoPanMode;
    }

    function enterTopoPan() as Void {
        if (BM_ON && mMode == 0) {
            if (mLat == null) {
                if (WatchUi has :showToast) { WatchUi.showToast("WAIT FOR GPS", {}); }
                return;
            }
            mTopoPanMode = true;
            mTopoPanTool = 0;
            mPick = null;
            WatchUi.requestUpdate();
        }
    }

    function cycleTopoPan() as Void {
        if (!isTopoPanning()) { return; }
        mTopoPanTool = (mTopoPanTool + 1) % 3;
        WatchUi.requestUpdate();
    }

    // BACK in PAN mode: step back L/R -> UP/DN -> ZOOM -> exit PAN
    function backTopoPan() as Boolean {
        if (!isTopoPanning()) { return exitTopoPan(); }
        if (mTopoPanTool > 0) {
            mTopoPanTool -= 1;
            WatchUi.requestUpdate();
            return true;
        }
        return exitTopoPan();
    }

    function panTopo(dx, dy) as Void {
        if (!isTopoPanning() || mLat == null || mProj == null) { return; }
        mPick = null;
        var kx = mProj[2];
        var ky = mProj[3];
        if (kx == 0 || ky == 0) { return; }
        mPanLon += (-dx * gMapCos + dy * gMapSin) / kx;
        mPanLat += (dx * gMapSin + dy * gMapCos) / ky;
        var vLat = mLat + mPanLat;
        if (vLat > 85.0) { mPanLat = 85.0 - mLat; }
        else if (vLat < -85.0) { mPanLat = -85.0 - mLat; }
        var now = System.getTimer();
        if (!mTopoDragging || !anfRecentMs(now, mLastPanDrawMs, 120)) {
            mLastPanDrawMs = now;
            WatchUi.requestUpdate();
        }
    }

    function setTopoDragging(on as Boolean) as Void {
        if (mTopoDragging == on) { return; }
        mTopoDragging = on;
        if (!on) {
            mLastPanDrawMs = null;
            WatchUi.requestUpdate();
        }
    }

    function exitTopoPan() as Boolean {
        if (!mTopoPanMode && !isTopoPanned()) { return false; }
        mTopoPanMode = false;
        mTopoPanTool = 0;
        mTopoDragging = false;
        mPanLat = 0.0;
        mPanLon = 0.0;
        mPick = null;
        WatchUi.requestUpdate();
        return true;
    }

    function movePage(dir) {
        mUsbQueued = false;
        var previous = activePage();
        mPick = null;
        mTopoPanMode = false;
        mPanLat = 0.0;
        mPanLon = 0.0;
        if (mMode == 0) { mMode = dir > 0 ? 3 : 4; }
        else if (mMode == 3) { mMode = dir > 0 ? 4 : 0; }
        else if (mMode == 4) { mMode = dir > 0 ? 0 : 3; }
        changePage(previous);
    }

    function showMap() {
        var previous = activePage();
        mMode = 0;
        changePage(previous);
    }

    function showTrack() {
        var previous = activePage();
        mMode = 3;
        changePage(previous);
    }

    function showNearest() {
        var previous = activePage();
        mTopoPanMode = false;
        mPanLat = 0.0;
        mPanLon = 0.0;
        mNearFrom = mMode;
        mMode = 1;
        mSel = 0;
        mNearFirst = 0.0;
        calcNear();
        changePage(previous);
    }

    function leaveNearest() {
        if (mMode != 1) { return false; }
        var previous = activePage();
        mMode = mNearFrom;
        changePage(previous);
        return true;
    }

    function scrollNearest(rows) {
        var last = mNear.size() - NEAR_VISIBLE;
        if (last < 0) { last = 0; }
        mNearFirst += rows;
        if (mNearFirst < 0) { mNearFirst = 0.0; }
        if (mNearFirst > last) { mNearFirst = last; }
        mSel = mNearFirst.toNumber();
        WatchUi.requestUpdate();
    }

    function scrollInfo(rows) {
        var last = mInfoCount - NEAR_VISIBLE;
        if (last < 0) { last = 0; }
        mScroll += rows;
        if (mScroll < 0) { mScroll = 0.0; }
        if (mScroll > last) { mScroll = last.toFloat(); }
        WatchUi.requestUpdate();
    }

    function openAirport(row) {
        if (mMode != 1 || row < 0 || row >= mNear.size()) { return false; }
        mSel = row;
        if (mNearFrom == 3 && mTrk.mPage == TRACK_AIRPORT) {
            mTrk.mTrackAirport = mAps[mNear[row][0]];
            return leaveNearest();
        }
        if (mNearFrom == 4) {
            mTrk.mHsiAirport = mAps[mNear[row][0]];
            mTrk.mHsiOrigin = [mLat, mLon];
            return leaveNearest();
        }
        mInfoIcao = mAps[mNear[row][0]][0];
        mInfoFromNear = true;
        mScroll = 0.0;
        mInfoCount = 0;
        mMode = 2;
        WatchUi.requestUpdate();
        return true;
    }

    function openAirportByIcao(icao) {
        var previous = activePage();
        mInfoIcao = icao;
        mInfoFromNear = false;
        mScroll = 0.0;
        mInfoCount = 0;
        mMode = 2;
        changePage(previous);
        WatchUi.requestUpdate();
    }

    function closeAirport() {
        if (mMode != 2) { return false; }
        if (!mInfoFromNear) {
            mInfoIcao = null;
            showMap();
            return true;
        }
        for (var i = 0; i < mNear.size(); i++) {
            if (mAps[mNear[i][0]][0].equals(mInfoIcao)) { mSel = i; break; }
        }
        mInfoIcao = null;
        mMode = 1;
        WatchUi.requestUpdate();
        return true;
    }

    function step(dir) {
        if (mMode == 0 && mTopoPanMode && mTopoPanTool == 1) {
            panTopo(0, -dir * 40);
            return;
        }
        if (mMode == 0 && mTopoPanMode && mTopoPanTool == 2) {
            panTopo(-dir * 40, 0);
            return;
        }
        if (mMode == 0) {
            mRange = mRange + dir;
            if (mRange < 0) { mRange = 0; }
            if (mRange >= RANGES.size()) { mRange = RANGES.size() - 1; }
            if (mIqMap != null) { mIqMap.invalidatePins(); }
        } else if (mMode == 1) {
            mSel = mSel + dir;
            if (mSel < 0) { mSel = 0; }
            if (mSel >= mNear.size()) { mSel = mNear.size() > 0 ? mNear.size() - 1 : 0; }
            if (mSel < mNearFirst) { mNearFirst = mSel; }
            if (mSel >= mNearFirst + NEAR_VISIBLE) { mNearFirst = mSel - NEAR_VISIBLE + 1; }
        } else if (mMode == 3) {
            var delta = dir > 0 ? 1 : 2;
            mTrk.mPage = (mTrk.mPage + delta) % 3;
        } else if (mMode == 4) {
            if (mTrk.mHsiAirport == null) { mTrk.stepWpt(dir); }
        } else {
            scrollInfo(dir.toFloat());
            return;
        }
        WatchUi.requestUpdate();
    }

    // ---------- drawing ----------
    function fmtNm(d) {
        return d < 100 ? d.format("%.1f") : d.format("%d");
    }

    function fmtBrg(b) {
        return b.toNumber().format("%03d");
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        gPaper = mMode == 0 && gPaperOn && !gNight;
        dc.setColor(nc(Graphics.COLOR_BLACK), gPaper ? TOPO_CREAM : Graphics.COLOR_BLACK);
        dc.clear();
        if (mMode == 1 || (mMode == 3 && mTrk.mPage == TRACK_AIRPORT && mTrk.mTrackAirport == null)) {
            calcNear();
        }
        if (mMode == 0) {
            drawMap(dc);
        } else if (mMode == 1) {
            drawNear(dc);
        } else if (mMode == 2) {
            drawInfo(dc);
        } else if (mMode == 3) {
            var airport = mTrk.mTrackAirport;
            if (airport == null && mNear.size() > 0) { airport = mAps[mNear[0][0]]; }
            mTrk.draw(dc, airport);
        } else {
            if (mHsiDataPage) { drawHsiData(dc, mTrk, mHdg); }
            else { drawHsi(dc, mTrk, mHdg); }
        }
        if (mMode == 0 || mMode == 3 || mMode == 4) { drawAlerts(dc); }
        gPaper = false; // Black-background views must not inherit the TOPO palette.
        if (!BM_ON && mMode == 0) { mIqFrame = true; }
    }

    function drawNorth(dc, cx, scy) {
        var r = scy;
        var ux = -gMapSin;
        var uy = -gMapCos;
        var px = -uy;
        var py = ux;
        var rTip = r - 6;
        var rNotch = r - 25;
        var rTail = r - 33;
        var hw = 11;
        dc.setColor(nc(Graphics.COLOR_RED), Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([
            [cx + rTip * ux, scy + rTip * uy],
            [cx + rTail * ux - hw * px, scy + rTail * uy - hw * py],
            [cx + rNotch * ux, scy + rNotch * uy],
            [cx + rTail * ux + hw * px, scy + rTail * uy + hw * py]
        ]);
    }

    function topoOrientLabel() {
        if (!mTrackUp) { return "North Up"; }
        if (mLastTrack == null) { return "Track Up / WAIT"; }
        if (mTopoTrack == null) { return "Track Up / HOLD"; }
        return "Track Up";
    }

    function setTopoOrientation(trackUp as Boolean) as Void {
        mTrackUp = trackUp;
        var saved = true;
        try { Application.Storage.setValue("trackUp", trackUp); }
        catch (ex) { saved = false; System.println("Orientation storage: " + ex.toString()); }
        if (WatchUi has :showToast) {
            WatchUi.showToast(saved ? topoOrientLabel() : "ORIENTATION NOT SAVED", {});
        }
        WatchUi.requestUpdate();
    }

    function drawMap(dc) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var cy = (h * MAP_SHIP_Y).toNumber();
        var rng = RANGES[mRange];
        mMapAngle = mTrackUp && mLastTrack != null ? mLastTrack : 0.0;
        var angle = Math.toRadians(mMapAngle);
        gMapCos = Math.cos(angle);
        gMapSin = Math.sin(angle);
        var rad = cx - 8;
        var s = rad.toFloat() / rng;

        if (mLat == null) {
            dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(cx, cy, rad);
            dc.drawCircle(cx, cy, rad / 2);
            dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx + rad / 2 + 2, cy, Graphics.FONT_XTINY, (rng / 2.0).format("%.1f"), Graphics.TEXT_JUSTIFY_LEFT);
            drawNorth(dc, cx, h / 2);
            dc.setColor(nc(Graphics.COLOR_YELLOW), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, cy - 20, Graphics.FONT_SMALL, "WAITING GPS", Graphics.TEXT_JUSTIFY_CENTER);
            drawStatus(dc);
            return;
        }

        var viewLat = mLat + mPanLat;
        var viewLon = mLon + mPanLon;
        var cosLat = Math.cos(Math.toRadians(viewLat));
        if (cosLat < 0.1) { cosLat = 0.1; }
        var kx = cosLat * 60.0 * s;
        var ky = 60.0 * s;
        mProj = [cx, cy, kx, ky];
        var skipBase = mTopoDragging || (mUsbSync != null && mUsbSync.isBusy());
        if (BM_ON && !skipBase && mBase == null) { mBase = new AnfBase(); }
        if (BM_ON && !skipBase && mBase != null) { mBase.beginFrame(mTopoPanMode ? 220 : 320); }
        var screenCy = h / 2;
        var centerLat = viewLat + (cy - screenCy) * gMapCos / ky;
        var centerLon = viewLon + (cy - screenCy) * gMapSin / kx;

        var shipEast = (mLon - viewLon) * kx;
        var shipNorth = (mLat - viewLat) * ky;
        var shipX = cx + shipEast * gMapCos - shipNorth * gMapSin;
        var shipY = cy - (shipEast * gMapSin + shipNorth * gMapCos);

        if (!mTopoDragging) {
            if (BM_ON && !skipBase && mBase != null) { mBase.drawCover(dc, cx, screenCy, kx, ky, centerLat, centerLon, rng); }
            if (gPaper) {
                drawAirspaceFills(dc, cx, cy, s, kx, ky, rng, viewLat, viewLon);
            }
        }
        if (shipX > -rad - 10 && shipX < w + rad + 10 && shipY > -rad - 10 && shipY < h + rad + 10) {
            dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(shipX, shipY, rad);
            dc.drawCircle(shipX, shipY, rad / 2);
            dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
            dc.drawText(shipX + rad / 2 + 2, shipY, Graphics.FONT_XTINY, (rng / 2.0).format("%.1f"), Graphics.TEXT_JUSTIFY_LEFT);
        }

        if (BM_ON && !skipBase && mBase != null) {
            mBase.draw(dc, cx, screenCy, kx, ky, centerLat, centerLon, rng);
        }
        if (!mTopoDragging) {
            drawAirspace(dc, cx, cy, s, kx, ky, rng, viewLat, viewLon);
        }
        mTrk.drawWpts(dc, cx, cy, kx, ky, viewLat, viewLon, shipX, shipY);
        mTrk.drawPath(dc, cx, cy, kx, ky, viewLat, viewLon);

        // airports inside the range (fast flat projection matching airspace/waypoints)
        var maxDeg = (cy + 10.0) / ky;
        var maxLonDeg = maxDeg / (cosLat > 0.1 ? cosLat : 0.1);
        for (var i = 0; i < mAps.size(); i++) {
            var a = mAps[i];
            var dLat = a[2] - viewLat;
            var dLon = a[3] - viewLon;
            if (dLat.abs() > maxDeg || dLon.abs() > maxLonDeg) { continue; }
            var east = dLon * kx;
            var north = dLat * ky;
            var x = cx + east * gMapCos - north * gMapSin;
            var y = cy - (east * gMapSin + north * gMapCos);
            if (x < -12 || x > w + 12 || y < -12 || y > h + 12) { continue; }
            drawAirportSym(dc, x, y);
            dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + 11, y - 10, Graphics.FONT_XTINY, a[0], Graphics.TEXT_JUSTIFY_LEFT);
        }

        // own ship: blinking yellow dot (1 s on / 1 s off), track line when moving
        dc.setColor(nc(Graphics.COLOR_YELLOW), Graphics.COLOR_TRANSPARENT);
        if (mTopoTrack != null) {
            var t = Math.toRadians(mTopoTrack - mMapAngle);
            dc.drawLine(shipX + 8 * Math.sin(t), shipY - 8 * Math.cos(t), shipX + rad * Math.sin(t), shipY - rad * Math.cos(t));
        }
        if (mBlink) {
            dc.fillCircle(shipX, shipY, 6);
        } else {
            dc.drawCircle(shipX, shipY, 6);
        }

        if (mTopoPanMode) {
            dc.setColor(nc(Graphics.COLOR_RED), Graphics.COLOR_TRANSPARENT);
            dc.drawLine(cx - 6, screenCy, cx + 6, screenCy);
            dc.drawLine(cx, screenCy - 6, cx, screenCy + 6);
            drawPanHud(dc, mTopoPanTool);
        }

        drawNorth(dc, cx, screenCy);
        if (mPick != null) { drawPick(dc, w, h); }
    }

    // ---------- tap on MAP: info box in the lower 1/3 ----------
    // returns true when the tap was used (MAP page only)
    function onTapAt(x, y) {
        if (mMode == 1) {
            var height = System.getDeviceSettings().screenHeight;
            var row = (y / height.toFloat() - NEAR_TOP_FRACTION) / NEAR_ROW_FRACTION + mNearFirst;
            if (row >= 0 && row < mNear.size()) { openAirport(row.toNumber()); }
            return true;
        }
        if (mMode != 0) { return false; }
        if (mProj == null || mLat == null) { return true; }
        if (mPick != null) { mPick = null; WatchUi.requestUpdate(); return true; }   // tap again = close
        var best = null;
        var bestD = 22 * 22;   // px^2 touch radius
        for (var i = 0; i < mAps.size(); i++) {
            var d = hitD(x, y, mAps[i][2], mAps[i][3]);
            if (d < bestD) { bestD = d; best = ["AD", i]; }
        }
        for (var j = 0; j < mTrk.mWpts.size(); j++) {
            var d2 = hitD(x, y, mTrk.mWpts[j][1], mTrk.mWpts[j][2]);
            if (d2 < bestD) { bestD = d2; best = ["WPT", j]; }
        }
        for (var k = 0; k < mTrk.mOff.size(); k++) {
            var d3 = hitD(x, y, mTrk.mOff[k][1], mTrk.mOff[k][2]);
            if (d3 < bestD) { bestD = d3; best = ["OFF", k]; }
        }
        mPick = best;
        WatchUi.requestUpdate();
        return true;   // consume every tap on MAP so it never turns the page
    }

    function hitD(x, y, lat, lon) {
        var east = (lon - (mLon + mPanLon)) * mProj[2];
        var north = (lat - (mLat + mPanLat)) * mProj[3];
        var px = mProj[0] + mapRight(east, north);
        var py = mProj[1] - mapUp(east, north);
        return (px - x) * (px - x) + (py - y) * (py - y);
    }

    function closePick() {
        if (mPick == null) { return false; }
        mPick = null;
        WatchUi.requestUpdate();
        return true;
    }

    // radial (deg magnetic) / DME (NM) of point (lat2, lon2) from (lat1, lon1)
    function radDme(lat1, lon1, lat2, lon2) {
        var db = distBrg(lat1, lon1, lat2, lon2);
        var m = db[1] - MAG_VAR;
        if (m < 0) { m += 360; }
        if (m >= 360) { m -= 360; }
        return "R-" + fmtBrg(m) + " / " + db[0].format("%.1f");
    }

    // info box (lower third): name, radial/DME from present position, radial/DME from the nearest airport
    function drawPick(dc, w, h) {
        var cx = w / 2;
        var top = h * 2 / 3;
        var VC = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var kind = mPick[0];
        var source = kind.equals("AD") ? mAps : (kind.equals("WPT") ? mTrk.mWpts : mTrk.mOff);
        if (mPick[1] >= source.size()) { mPick = null; return; }
        var p;
        if (kind.equals("AD")) {
            var a = mAps[mPick[1]];
            p = [a[0], a[2], a[3]];
        } else {
            p = kind.equals("WPT") ? mTrk.mWpts[mPick[1]] : mTrk.mOff[mPick[1]];
        }
        // nearest airport to the point (not the point itself)
        var nb = null;
        var nd = 99999.0;
        for (var i = 0; i < mAps.size(); i++) {
            if (kind.equals("AD") && i == mPick[1]) { continue; }
            var d = distBrg(mAps[i][2], mAps[i][3], p[1], p[2])[0];
            if (d < nd) { nd = d; nb = mAps[i]; }
        }

        dc.setColor(nc(Graphics.COLOR_BLACK), Graphics.COLOR_BLACK);
        dc.fillRectangle(0, top, w, h - top);
        dc.setColor(nc(kind.equals("AD") ? 0x8A2D9E : (kind.equals("OFF") ? Graphics.COLOR_BLUE : Graphics.COLOR_GREEN)), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(0, top, w, top);
        dc.setPenWidth(1);

        dc.setColor(nc(Graphics.COLOR_YELLOW), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, top + 15, Graphics.FONT_TINY, p[0], VC);
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        var lines = ["PPOS " + radDme(mLat, mLon, p[1], p[2])];
        if (nb != null) { lines.add(nb[0] + " " + radDme(nb[2], nb[3], p[1], p[2])); }
        var y = top + 38;
        for (var j = 0; j < lines.size(); j++) {
            var dy = (y - h / 2).abs() + 8;
            var maxW = 2 * Math.sqrt(cx * cx - dy * dy) - 12;
            dc.drawText(cx, y, Graphics.FONT_XTINY, fitText(dc, lines[j], maxW, Graphics.FONT_XTINY), VC);
            y += 20;
        }
    }

    function fitText(dc, t, maxW, font) {
        if (dc.getTextWidthInPixels(t, font) <= maxW) { return t; }
        var n = t.length();
        while (n > 3 && dc.getTextWidthInPixels(t.substring(0, n) + "..", font) > maxW) { n -= 1; }
        return t.substring(0, n) + "..";
    }

    // Airspace outlines (matching web app: P = red, R = orange, D = yellow/amber, C/T = blue CTR/TMA)
    function asColor(t) {
        if (t.equals("P")) { return Graphics.COLOR_RED; }
        if (t.equals("R")) { return Graphics.COLOR_ORANGE; }
        if (t.equals("C")) { return 0x00AAFF; }
        if (t.equals("T")) { return 0x55AAFF; }
        return 0xFFAA00;
    }

    // 64-color MIP pastel fills drawn beneath basemap (roads/rivers/contours stay visible on top)
    // Priority order: D (yellow) -> R (orange) -> P (red-pink); CTR/TMA stays outline-only
    function drawAirspaceFills(dc, cx, cy, s, kx, ky, rng, refLat, refLon) {
        var lim = (rng * 1.4) / 60.0 + 0.45;
        var vis = [];
        for (var i = 0; i < mAs.size(); i++) {
            var z = mAs[i];
            if (z[0].equals("C") || z[0].equals("T")) { continue; }
            var d = z[4];
            if ((d[0] - refLat).abs() > lim || (d[1] - refLon).abs() > lim) { continue; }
            var east = (d[1] - refLon) * kx;
            var north = (d[0] - refLat) * ky;
            vis.add([z, cx + east * gMapCos - north * gMapSin, cy - (east * gMapSin + north * gMapCos)]);
        }
        var order = ["D", "R", "P"];
        var colors = [0xFFFFAA, 0xFFAA55, 0xFFAAAA];
        for (var p = 0; p < 3; p++) {
            var kind = order[p];
            dc.setColor(colors[p], Graphics.COLOR_TRANSPARENT);
            for (var k = 0; k < vis.size(); k++) {
                var item = vis[k];
                var z = item[0];
                if (!z[0].equals(kind)) { continue; }
                drawAirspaceFillShape(dc, z, item[1], item[2], s, kx, ky);
            }
        }
    }

    function drawAirspaceFillShape(dc, z, x, y, s, kx, ky) {
        // WSR6 is a CAAS review sketch, not an authoritative boundary.
        if (z[1].equals("WSR6~")) { return; }
        var d = z[4];
        var shape = z[3];
        if (shape.equals("C")) {
            var rr = d[2] * s;
            if (rr <= 600) { dc.fillCircle(x, y, rr); }
            return;
        }
        // Do not allocate a fill the renderer will discard. Outlines still draw.
        if (shape.equals("P") && d.size() > 128) { return; }
        var points = [] as Array<Graphics.Point2D>;
        if (shape.equals("S")) {
            var sweep = d[4] - d[3];
            if (sweep <= 0) { sweep += 360; }
            var radius = d[2] * s;
            if (radius > 600) { return; }
            points.add([x, y]);
            for (var i = 0; i <= 18; i++) {
                var b = Math.toRadians(d[3] - mMapAngle + sweep * i / 18.0);
                points.add([x + radius * Math.sin(b), y - radius * Math.cos(b)]);
            }
        } else {
            for (var j = 0; j + 1 < d.size(); j += 2) {
                var east = (d[j + 1] - d[1]) * kx;
                var north = (d[j] - d[0]) * ky;
                points.add([x + east * gMapCos - north * gMapSin, y - (east * gMapSin + north * gMapCos)]);
            }
        }
        if (points.size() >= 3 && points.size() <= 64) { dc.fillPolygon(points); }
    }

    function drawAirspace(dc, cx, cy, s, kx, ky, rng, refLat, refLon) {
        var lim = (rng * 1.4) / 60.0 + 0.45;   // degrees: skip shapes far outside the view
        // Pass 0: CTR/TMA (blue) underneath; Pass 1: P/R/D on top so hazard borders stay prominent
        for (var pass = 0; pass < 2; pass++) {
            for (var i = 0; i < mAs.size(); i++) {
                var z = mAs[i];
                var isCt = z[0].equals("C") || z[0].equals("T");
                if ((pass == 0 && !isCt) || (pass == 1 && isCt)) { continue; }
                var d = z[4];
                var zLim = z[3].equals("C") ? lim + d[2] / 60.0 : lim;
                if ((d[0] - refLat).abs() > zLim || (d[1] - refLon).abs() > zLim) { continue; }
                var east = (d[1] - refLon) * kx;
                var north = (d[0] - refLat) * ky;
                var lx = cx + east * gMapCos - north * gMapSin;
                var ly = cy - (east * gMapSin + north * gMapCos);
                dc.setColor(nc(asColor(z[0])), Graphics.COLOR_TRANSPARENT);
                dc.setPenWidth(z[0].equals("T") ? 1 : 2);
                if (z[3].equals("C")) {
                    var cr = d[2] * s;
                    if (cr <= 600) { dc.drawCircle(lx, ly, cr); }
                } else if (z[3].equals("S")) {
                    var rr = d[2] * s;
                    if (rr <= 600) {
                        // drawArc: degrees, 0 = east, counter-clockwise; bearings run clockwise from north
                        dc.drawArc(lx, ly, rr, Graphics.ARC_CLOCKWISE, 90 - d[3] + mMapAngle, 90 - d[4] + mMapAngle);
                        var b1 = Math.toRadians(d[3] - mMapAngle);
                        var b2 = Math.toRadians(d[4] - mMapAngle);
                        dc.drawLine(lx, ly, lx + rr * Math.sin(b1), ly - rr * Math.cos(b1));
                        dc.drawLine(lx, ly, lx + rr * Math.sin(b2), ly - rr * Math.cos(b2));
                    }
                } else {
                    var n = d.size() / 2;
                    var px = lx;
                    var py = ly;
                    for (var j = 1; j <= n; j++) {
                        var q = (j % n) * 2;
                        var nextEast = (d[q + 1] - refLon) * kx;
                        var nextNorth = (d[q] - refLat) * ky;
                        var qx = cx + nextEast * gMapCos - nextNorth * gMapSin;
                        var qy = cy - (nextEast * gMapSin + nextNorth * gMapCos);
                        dc.drawLine(px, py, qx, qy);
                        px = qx;
                        py = qy;
                    }
                }
                var ctr = anfAirspaceCenter(z[3], d);
                var cEast = (ctr[1] - refLon) * kx;
                var cNorth = (ctr[0] - refLat) * ky;
                var tx = cx + cEast * gMapCos - cNorth * gMapSin;
                var ty = cy - (cEast * gMapSin + cNorth * gMapCos);
                dc.drawText(tx, ty, Graphics.FONT_XTINY, z[1], Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            }
        }
        dc.setPenWidth(1);
    }

    // airport symbol like the VFR chart: white disc, purple ring, purple airplane (north up)
    function drawAirportSym(dc, x, y) {
        dc.setColor(gPaper ? Graphics.COLOR_WHITE : nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, 9);
        dc.setColor(nc(0x8A2D9E), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawCircle(x, y, 9);
        dc.setPenWidth(1);
        var u = [[0, -7], [1, -4], [1, -2], [7, 2], [7, 3], [1, 1.5], [1, 5], [3, 7], [3, 8], [0, 7], [-3, 8], [-3, 7], [-1, 5], [-1, 1.5], [-7, 3], [-7, 2], [-1, -2], [-1, -4]];
        var pts = [];
        for (var i = 0; i < u.size(); i++) {
            pts.add([x + u[i][0] * 0.8, y + u[i][1] * 0.8]);
        }
        dc.fillPolygon(pts);
    }

    function drawNear(dc) {
        var w = dc.getWidth();
        var cx = w / 2;
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, dc.getHeight() * (0.055 - mNearFirst * NEAR_ROW_FRACTION), Graphics.FONT_SMALL, "Nearest Airports", Graphics.TEXT_JUSTIFY_CENTER);
        if (mNear.size() == 0) {
            dc.drawText(cx, 100, Graphics.FONT_SMALL, mLat == null ? "WAITING GPS" : "NO DATA", Graphics.TEXT_JUSTIFY_CENTER);
            drawStatus(dc);
            return;
        }
        if (mSel >= mNear.size()) { mSel = mNear.size() - 1; }
        var height = dc.getHeight();
        var rowHeight = height * NEAR_ROW_FRACTION;
        var last = mNear.size() - NEAR_VISIBLE;
        if (last < 0) { last = 0; }
        if (mNearFirst > last) { mNearFirst = last; }
        for (var i = 0; i < mNear.size(); i++) {
            var y = height * NEAR_TOP_FRACTION + rowHeight * (i - mNearFirst);
            if (y + rowHeight <= 0 || y >= height) { continue; }
            var n = mNear[i];
            var ap = mAps[n[0]];
            var value = ap[0] + " " + fmtNm(n[1]) + "nm " + fmtBrg(n[2]) + "°T";
            dc.setColor(nc(i == mSel ? Graphics.COLOR_YELLOW : Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            var font = dc.getTextWidthInPixels(value, Graphics.FONT_MEDIUM) <= w * 0.88 ? Graphics.FONT_MEDIUM : Graphics.FONT_SMALL;
            dc.drawText(cx, y, font, value, Graphics.TEXT_JUSTIFY_CENTER);
            dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y + dc.getFontHeight(font), Graphics.FONT_SMALL, fitText(dc, ap[1], w * 0.84, Graphics.FONT_SMALL), Graphics.TEXT_JUSTIFY_CENTER);
            if (i + 1 < mNear.size()) {
                dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
                dc.drawLine(w * 0.18, y + rowHeight - 2, w * 0.82, y + rowHeight - 2);
            }
        }
    }

    function fitFont(dc, text, maxW, maxH) {
        var fonts = [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY];
        for (var i = 0; i < fonts.size(); i++) {
            if (dc.getTextWidthInPixels(text, fonts[i]) <= maxW && dc.getFontHeight(fonts[i]) <= maxH) {
                return fonts[i];
            }
        }
        return Graphics.FONT_XTINY;
    }

    function splitCsv(text) {
        var out = [];
        var rest = text;
        while (true) {
            var k = rest.find(", ");
            if (k == null) {
                if (rest.length() > 0) { out.add(rest); }
                break;
            }
            if (k > 0) { out.add(rest.substring(0, k)); }
            rest = rest.substring(k + 2, rest.length());
        }
        return out;
    }

    function drawInfo(dc) {
        var w = dc.getWidth();
        var height = dc.getHeight();
        var cx = w / 2;
        var a = null;
        for (var i = 0; i < mAps.size(); i++) {
            if (mAps[i][0].equals(mInfoIcao)) { a = mAps[i]; break; }
        }
        if (a == null) {
            dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, height / 2 - 12, Graphics.FONT_SMALL, "NO AIRPORT", Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }

        // Build 2-line rows: [labelOrSub, value, valueColor, valueFirst]
        var summary = "-- nm ---°T";
        if (mLat != null && mLon != null) {
            var db = distBrg(mLat, mLon, a[2], a[3]);
            summary = fmtNm(db[0]) + "nm " + fmtBrg(db[1]) + "°T";
        }
        var rows = [
            [a[1], summary, Graphics.COLOR_GREEN, true],
            ["ELEV", a[4].toString() + " FT", Graphics.COLOR_GREEN, false]
        ];
        var inf = a[5];
        for (var i = 0; i < inf.size(); i++) {
            var key = inf[i][0];
            var val = inf[i][1];
            if (key.equals("RWY") && val.find(", ") != null) {
                var parts = splitCsv(val);
                for (var p = 0; p < parts.size(); p++) {
                    rows.add([key, parts[p], Graphics.COLOR_WHITE, false]);
                }
            } else {
                rows.add([key, val, Graphics.COLOR_WHITE, false]);
            }
        }
        mInfoCount = rows.size();
        var rowHeight = height * NEAR_ROW_FRACTION;
        var last = rows.size() - NEAR_VISIBLE;
        if (last < 0) { last = 0; }
        if (mScroll > last) { mScroll = last.toFloat(); }

        // Scrolling ICAO header matching Nearest Airports
        dc.setColor(nc(Graphics.COLOR_YELLOW), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, height * (0.055 - mScroll * NEAR_ROW_FRACTION), Graphics.FONT_SMALL, a[0], Graphics.TEXT_JUSTIFY_CENTER);

        var labelFont = Graphics.FONT_XTINY;
        var labelH = dc.getFontHeight(labelFont);
        for (var i = 0; i < rows.size(); i++) {
            var y = height * NEAR_TOP_FRACTION + rowHeight * (i - mScroll);
            if (y + rowHeight <= 0 || y >= height) { continue; }
            var r = rows[i];
            if (r[3]) {
                // Summary row: large distance/bearing on top, airport name below (same as NEAREST)
                var valFont = fitFont(dc, r[1], w * 0.88, rowHeight - dc.getFontHeight(Graphics.FONT_SMALL) - 4);
                dc.setColor(nc(r[2]), Graphics.COLOR_TRANSPARENT);
                dc.drawText(cx, y, valFont, r[1], Graphics.TEXT_JUSTIFY_CENTER);
                dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
                dc.drawText(cx, y + dc.getFontHeight(valFont), Graphics.FONT_SMALL, fitText(dc, r[0], w * 0.84, Graphics.FONT_SMALL), Graphics.TEXT_JUSTIFY_CENTER);
            } else {
                // Detail row: field label on top, large auto-sized value below
                var valFont = fitFont(dc, r[1], w * 0.88, rowHeight - labelH - 6);
                dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
                dc.drawText(cx, y + 2, labelFont, fitText(dc, r[0], w * 0.84, labelFont), Graphics.TEXT_JUSTIFY_CENTER);
                dc.setColor(nc(r[2]), Graphics.COLOR_TRANSPARENT);
                dc.drawText(cx, y + labelH + 2, valFont, fitText(dc, r[1], w * 0.88, valFont), Graphics.TEXT_JUSTIFY_CENTER);
            }
            if (i + 1 < rows.size()) {
                dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
                dc.drawLine(w * 0.18, y + rowHeight - 2, w * 0.82, y + rowHeight - 2);
            }
        }
    }

    function drawStatus(dc) {
        var t = mStatus;
        var old = dataOld();
        if (t.equals("") && mStamp != null) {
            t = old ? (mPackCode + " OLD " + dataAgeDays() + "d: SYNC") : packLabel();
        }
        if (t.equals("")) { return; }
        dc.setColor(nc(old ? Graphics.COLOR_ORANGE : Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() - 30, Graphics.FONT_XTINY, t, Graphics.TEXT_JUSTIFY_CENTER);
    }
}

// Native-style PAN/ZOOM HUD (shared by TOPO MAP and GARMIN MAP):
// Left dark arc at UP/DOWN buttons with +/- (ZOOM), ^/v (UP/DN), </> (L/R);
// 3 small circles at START button (top-right) highlighting the active mode.
function drawPanHud(dc as Graphics.Dc, tool as Number) as Void {
    var w = dc.getWidth();
    var h = dc.getHeight();
    var cx = w / 2;
    var cy = h / 2;
    var bandW = (w * 0.095).toNumber();
    if (bandW < 18) { bandW = 18; }
    var bandR = cx - bandW / 2;

    var fg = gNight ? 0xFF0000 : Graphics.COLOR_WHITE;
    var dim = gNight ? 0x550000 : Graphics.COLOR_DK_GRAY;

    // Left dark curved band at UP/DOWN buttons
    dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
    dc.setPenWidth(bandW);
    dc.drawArc(cx, cy, bandR, Graphics.ARC_COUNTER_CLOCKWISE, 166, 228);

    // White icons at UP (~180 deg) and DOWN (~213 deg)
    var x1 = cx - bandR;
    var y1 = cy;
    var a2 = Math.toRadians(213);
    var x2 = (cx + bandR * Math.cos(a2)).toNumber();
    var y2 = (cy - bandR * Math.sin(a2)).toNumber();
    var s = 5;
    dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
    dc.setPenWidth(2);
    if (tool == 0) {
        dc.drawLine(x1 - s, y1, x1 + s, y1);
        dc.drawLine(x1, y1 - s, x1, y1 + s);
        dc.drawLine(x2 - s, y2, x2 + s, y2);
    } else if (tool == 1) {
        dc.drawLine(x1 - s, y1 + 3, x1, y1 - 3);
        dc.drawLine(x1, y1 - 3, x1 + s, y1 + 3);
        dc.drawLine(x2 - s, y2 - 3, x2, y2 + 3);
        dc.drawLine(x2, y2 + 3, x2 + s, y2 - 3);
    } else {
        dc.drawLine(x1 + 3, y1 - s, x1 - 3, y1);
        dc.drawLine(x1 - 3, y1, x1 + 3, y1 + s);
        dc.drawLine(x2 - 3, y2 - s, x2 + 3, y2);
        dc.drawLine(x2 + 3, y2, x2 - 3, y2 + s);
    }

    // 3 small circles at START button (top-right, ~2 o'clock)
    var dotR = cx - 13;
    var angles = [44, 32, 20];
    for (var i = 0; i < 3; i++) {
        var a = Math.toRadians(angles[i]);
        var dx = (cx + dotR * Math.cos(a)).toNumber();
        var dy = (cy - dotR * Math.sin(a)).toNumber();
        var cr = (i == tool) ? 6 : 5;
        dc.setColor(i == tool ? fg : dim, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(dx, dy, cr);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawCircle(dx, dy, cr);
    }
    dc.setPenWidth(1);
}

// RESUME FLIGHT? YES = restore the saved flight, NO = start fresh (snapshot deleted)
class AnfResumeDelegate extends WatchUi.ConfirmationDelegate {
    var mV;
    var mR;
    function initialize(v, r) { ConfirmationDelegate.initialize(); mV = v; mR = r; }
    function onResponse(response) {
        if (response == WatchUi.CONFIRM_YES) { mV.mTrk.applyResume(mR); }
        else { mV.mTrk.clearResume(); }
        WatchUi.requestUpdate();
        return true;
    }
}
