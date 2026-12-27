// Page 4 TRACK, laid out like the D2 flight page (SPD 2026-12-10): heading tape + HDG °M, GS | BARO ALT, UTC | VSI, TIMER.
// DISTANCE is still counted (kept for EXPORT/ROUTE) but not shown.
// UP = TRACK start/pause, DOWN = ROUTE (flown track on MAP) on/off, hold UP = menu: EXPORT (save activity
// to Garmin Connect, export GPX there) / RESET / SYNC DATA.
import Toybox.Activity;
import Toybox.Application;
import Toybox.ActivityRecording;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

const MAX_PATH = 600;
const RESUME_EVERY_MS = 30000;   // snapshot every 30 s with a GPS fix
const RESUME_MAX_S = 21600;      // offer RESUME FLIGHT for 6 h
const RESUME_PATH = 150;         // flown-path points kept in the snapshot
const MAG_VAR = -0.6;   // deg, + = East. Central Thailand ~0.6 W [Unverified: check current AIP/WMM]

const TRACK_PARAMETERS = 0;
const TRACK_WAYPOINT = 1;
const TRACK_AIRPORT = 2;

class AnfTrack {
    var mOn = false;        // TRACK running
    var mRoute = true;      // draw flown track on MAP
    var mDist = 0.0;        // NM
    var mSec = 0;           // finished seconds
    var mT0 = 0;            // System.getTimer() when TRACK started
    var mAltFt = null;
    var mGs = null;
    var mPrev = null;       // [lat, lon] last counted point
    var mPath = [];         // [[lat, lon], ...] for ROUTE
    var mSession = null;
    var mMsg = "";
    var mBaroFt = null;     // Activity altitude (barometric, auto-calibrated)
    var mVsi = null;        // ft/min
    var mHist = [];         // [[ms, ft], ...] last ~6 s for VSI
    var mHdgM = null;       // heading, degrees magnetic
    var mWpts = [];         // route from Settings: [[name, lat, lon], ...]
    var mOff = [];          // off-route Wpts (after '|'): [[name, lat, lon], ...]
    var mPage = TRACK_PARAMETERS;
    var mTrackAirport = null;
    var mHsiAirport = null; // selected airport [ICAO, name, lat, lon, ...]
    var mHsiOrigin = null;  // direct-to leg origin
    var mHsiRouteIdx = null; // DIRECT TO a route Wpt: its index (cleared when the route moves past it)
    var mNext = 0;          // index of the next waypoint
    var mNextNm = null;
    var mLat = null;        // last position
    var mLon = null;
    var mNextBrg = null;    // degrees true

    var mBack = false;      // route flown in reverse (BACK TRACK)
    var mSaveMs = null;     // System.getTimer() of the last "resume" snapshot

    function initialize() {
        loadRoute();
    }

    // BACK TRACK like the web app: reverse the route in place (destination becomes departure); press again = forward
    function backTrack() {
        if (mWpts.size() < 2) {
            if (WatchUi has :showToast) { WatchUi.showToast("NO ROUTE", {}); }
            return;
        }
        mBack = !mBack;
        if (mBack) {
            Application.Storage.setValue("backTrack", Application.Properties.getValue("route"));
        } else {
            Application.Storage.deleteValue("backTrack");
        }
        mWpts = mWpts.reverse();
        mNext = 0;
        mHsiAirport = null;
        mHsiOrigin = null;
        mHsiRouteIdx = null;
        updateNext(mLat, mLon);
        if (WatchUi has :showToast) { WatchUi.showToast(mBack ? "BACK TRACK" : "ROUTE FORWARD", {}); }
    }

    // Settings from EXPORT GARMIN or a GPX converted to the sideload .SET file.
    function loadRoute() as Boolean {
        var txt = Application.Properties.getValue("route");
        var route = [];
        var off = [];
        if (txt instanceof String && txt.length() > 0) {
            var sep = txt.find("|");
            var routeText = sep == null ? txt : txt.substring(0, sep);
            if (!parseInto(routeText, route) || route.size() == 0) { return false; }
            if (sep != null && !parseInto(txt.substring(sep + 1, txt.length()), off)) { return false; }
        }
        // Strip any off-route waypoint that duplicates a route waypoint (by name or location)
        if (route.size() > 0 && off.size() > 0) {
            var cleanOff = [];
            for (var i = 0; i < off.size(); i++) {
                var o = off[i];
                var dup = false;
                for (var j = 0; j < route.size(); j++) {
                    var w = route[j];
                    if (o[0].equals(w[0]) || ((o[1] - w[1]).abs() < 0.001 && (o[2] - w[2]).abs() < 0.001)) {
                        dup = true;
                        break;
                    }
                }
                if (!dup) { cleanOff.add(o); }
            }
            off = cleanOff;
        }
        // BACK TRACK (SPD 14 DEC) is kept for the same route text only; a new route starts forward
        var bt = Application.Storage.getValue("backTrack");
        mBack = bt != null && txt instanceof String && bt.equals(txt);
        if (mBack) { route = route.reverse(); }
        mWpts = route;
        mOff = off;
        mNext = 0;
        mNextNm = null;
        mNextBrg = null;
        if (route.size() > 0) {
            mHsiAirport = null;
            mHsiOrigin = null;
            mHsiRouteIdx = null;
            if (mLat != null && mLon != null) {
                updateNext(mLat, mLon);
            }
        }
        return route.size() > 0;
    }

    function parseInto(str, out) as Boolean {
        var parts = split(str, ";");
        for (var i = 0; i < parts.size(); i++) {
            var f = split(parts[i], " ");
            if (f.size() != 3 || f[0].find("|") != null) { return false; }
            var lat = f[1].toDouble();
            var lon = f[2].toDouble();
            if (lat == null || lon == null || lat < -90 || lat > 90 || lon < -180 || lon > 180) { return false; }
            out.add([f[0], lat, lon]);
        }
        return true;
    }

    function split(str, sep) {
        var out = [];
        var rest = str;
        while (true) {
            var k = rest.find(sep);
            if (k == null) {
                if (rest.length() > 0) { out.add(rest); }
                break;
            }
            if (k > 0) { out.add(rest.substring(0, k)); }
            rest = rest.substring(k + sep.length(), rest.length());
        }
        return out;
    }

    // next waypoint: passed when inside 0.5 NM, or when the following one is closer than this one is to it
    function updateNext(lat, lon) {
        if (lat == null || mNext >= mWpts.size()) { mNextNm = null; mNextBrg = null; return; }
        var w = mWpts[mNext];
        var d = nm(lat, lon, w[1], w[2]);
        if (d < 0.5 && mNext < mWpts.size() - 1) {
            mNext += 1;
            w = mWpts[mNext];
            d = nm(lat, lon, w[1], w[2]);
        }
        if (mHsiRouteIdx != null && mNext != mHsiRouteIdx) {
            mHsiAirport = null;
            mHsiOrigin = null;
            mHsiRouteIdx = null;
        }
        mNextNm = d;
        mNextBrg = brg(lat, lon, w[1], w[2]);
    }

    // initial great-circle bearing, degrees true
    function brg(a1, o1, a2, o2) {
        var r = Math.PI / 180.0;
        var dl = (o2 - o1) * r;
        var y = Math.sin(dl) * Math.cos(a2 * r);
        var x = Math.cos(a1 * r) * Math.sin(a2 * r) - Math.sin(a1 * r) * Math.cos(a2 * r) * Math.cos(dl);
        var b = Math.toDegrees(Math.atan2(y, x));
        return b < 0 ? b + 360 : b;
    }

    // HSI page UP/DOWN: previous / next waypoint
    function stepWpt(dir) {
        if (mWpts.size() == 0) { return; }
        mNext += dir;
        if (mNext < 0) { mNext = 0; }
        if (mNext >= mWpts.size()) { mNext = mWpts.size() - 1; }
        updateNext(mLat, mLon);
    }

    function onPos(info as Position.Info, lat, lon, gsKt, isLive) {
        mGs = gsKt;
        if (lat != null) { mLat = lat; mLon = lon; }
        if (info.altitude != null) {
            mAltFt = info.altitude * 3.28084;
        }
        updateNext(lat, lon);
        if (isLive && lat != null) {
            var now = System.getTimer();
            if (hasFlight() && (mSaveMs == null || now - mSaveMs > RESUME_EVERY_MS)) { saveResume(); }
        }
        if (!mOn || !isLive || lat == null) { return; }
        if (mPrev == null) {
            mPrev = [lat, lon];
            mPath.add([lat, lon]);
            return;
        }
        // count only when moving (> 3 kt) to skip GPS jitter on the ground
        var d = nm(mPrev[0], mPrev[1], lat, lon);
        if (gsKt > 3 && d > 0.01) {
            mDist += d;
            mPrev = [lat, lon];
            if (d > 0.1 || mPath.size() < 2) {
                mPath.add([lat, lon]);
            } else {
                var last = mPath[mPath.size() - 1];
                if (nm(last[0], last[1], lat, lon) > 0.1) { mPath.add([lat, lon]); }
            }
            if (mPath.size() > MAX_PATH) {
                // thin out: keep every 2nd point
                var p = [];
                for (var i = 0; i < mPath.size(); i += 2) { p.add(mPath[i]); }
                mPath = p;
            }
        }
    }

    function nm(a1, o1, a2, o2) {
        var r = Math.PI / 180.0;
        var s1 = Math.sin((a2 - a1) * r / 2);
        var s2 = Math.sin((o2 - o1) * r / 2);
        var a = s1 * s1 + Math.cos(a1 * r) * Math.cos(a2 * r) * s2 * s2;
        return 2 * 3440.065 * Math.asin(Math.sqrt(a));
    }

    function seconds() {
        return mOn ? mSec + (System.getTimer() - mT0) / 1000 : mSec;
    }

    function toggle() {
        if (mOn) {
            mSec = seconds();
            mOn = false;
            if (mSession != null && mSession.isRecording()) { mSession.stop(); }
            mMsg = "PAUSED";
        } else {
            try {
                if (mSession == null) {
                    var sport = (Activity has :SPORT_GENERIC) ? Activity.SPORT_GENERIC : ActivityRecording.SPORT_GENERIC;
                    mSession = ActivityRecording.createSession({ :name => "AirNavFlow", :sport => sport });
                }
                if (mSession != null && mSession.start()) {
                    mOn = true;
                    mT0 = System.getTimer();
                    mPrev = null;
                    mMsg = "REC";
                } else {
                    mMsg = "REC ERR";
                }
            } catch (ex) {
                mSession = null;
                mOn = false;
                mMsg = "REC ERR";
            }
        }
    }

    function toggleRoute() {
        mRoute = !mRoute;
    }

    function save() {
        if (mSession == null) { mMsg = "NO TRACK"; return; }
        if (mSession.isRecording()) { mSec = seconds(); mOn = false; mSession.stop(); }
        mSession.save();
        mSession = null;
        clearResume();
        mMsg = "SAVED > GARMIN CONNECT";
    }

    // ---------- RESUME FLIGHT (SPD 14 DEC): small snapshot in Storage "resume" ----------
    // [epoch s, lat, lon, target airport, origin, route idx, next, back, seconds, dist NM, recording, path tail]
    function saveResume() {
        mSaveMs = System.getTimer();
        try {
            var tail = mPath.size() > RESUME_PATH ? mPath.slice(mPath.size() - RESUME_PATH, null) : mPath;
            Application.Storage.setValue("resume", [Time.now().value(), mLat, mLon,
                mHsiAirport, mHsiOrigin, mHsiRouteIdx, mNext, mBack, seconds(), mDist, mOn, tail]);
        } catch (ex) { }
    }

    // something worth resuming: REC running / paused session, a target, or a route already started
    function hasFlight() {
        return mSession != null || mHsiAirport != null || mNext > 0;
    }

    // valid snapshot younger than RESUME_MAX_S, else null (bad data is deleted, never throws)
    function readResume() {
        try {
            var r = Application.Storage.getValue("resume");
            if (r instanceof Array && r.size() == 12 && r[0] instanceof Number
                && Time.now().value() - r[0] < RESUME_MAX_S) { return r; }
        } catch (ex) { }
        clearResume();
        return null;
    }

    function clearResume() {
        try { Application.Storage.deleteValue("resume"); } catch (ex) { }
    }

    // put the saved flight back: target, route position, timer, distance, flown path; REC restarts as a new session
    function applyResume(r) {
        try {
            if (r[3] instanceof Array) { mHsiAirport = r[3]; mHsiOrigin = r[4]; }
            if (r[5] instanceof Number && r[5] < mWpts.size()) { mHsiRouteIdx = r[5]; }
            if (r[6] instanceof Number && r[6] < mWpts.size()) { mNext = r[6]; }
            if (r[8] instanceof Number) { mSec = r[8]; }
            if (r[9] instanceof Float || r[9] instanceof Number) { mDist = r[9].toFloat(); }
            if (r[11] instanceof Array) { mPath = r[11]; }
            if (r[10] == true && !mOn) { toggle(); }
            updateNext(mLat, mLon);
            mMsg = "RESUMED";
        } catch (ex) {
            mMsg = "RESUME ERR";
        }
    }

    // app closing: stop + save the FIT session (never throws)
    function finish() {
        if (hasFlight()) { saveResume(); }
        if (mSession == null) { return; }
        try {
            if (mSession.isRecording()) { mSec = seconds(); mOn = false; mSession.stop(); }
            mSession.save();
        } catch (ex) { }
        mSession = null;
    }

    function reset() {
        if (mSession != null) {
            if (mSession.isRecording()) { mSession.stop(); }
            mSession.discard();
            mSession = null;
        }
        clearResume();
        mOn = false;
        mDist = 0.0;
        mSec = 0;
        mPrev = null;
        mPath = [];
        mMsg = "RESET";
    }

    // planned route on MAP: purple line + purple labels for all route waypoints (SPD 14 DEC)
    function drawWpts(dc, cx, cy, kx, ky, lat0, lon0, shipX, shipY) {
        var sw = dc.getWidth();
        var sh = dc.getHeight();
        // off-route Wpts: blue triangles
        for (var k = 0; k < mOff.size(); k++) {
            var o = mOff[k];
            var east = (o[2] - lon0) * kx;
            var north = (o[1] - lat0) * ky;
            var ox = cx + mapRight(east, north);
            var oy = cy - mapUp(east, north);
            if (ox < -8 || ox > sw + 8 || oy < -8 || oy > sh + 8) { continue; }
            dc.setColor(nc(gPaper ? Graphics.COLOR_DK_BLUE : 0x5555FF), Graphics.COLOR_TRANSPARENT);   // SPD 14 DEC: off-route blue
            dc.fillPolygon([[ox, oy - 8], [ox - 7, oy + 5], [ox + 7, oy + 5]]);
            dc.drawText(ox + 9, oy - 10, Graphics.FONT_XTINY, o[0], Graphics.TEXT_JUSTIFY_LEFT);
        }
        if (mWpts.size() == 0) { return; }
        var px = null;
        var py = null;
        for (var i = 0; i < mWpts.size(); i++) {
            var w = mWpts[i];
            var nextEast = (w[2] - lon0) * kx;
            var nextNorth = (w[1] - lat0) * ky;
            var qx = cx + mapRight(nextEast, nextNorth);
            var qy = cy - mapUp(nextEast, nextNorth);
            if (px != null) {
                dc.setPenWidth(5);
                dc.setColor(nc(Graphics.COLOR_PURPLE), Graphics.COLOR_TRANSPARENT);
                dc.drawLine(px, py, qx, qy);
            }
            var onScreen = qx >= -12 && qx <= sw + 12 && qy >= -12 && qy <= sh + 12;
            dc.setColor(nc(Graphics.COLOR_PURPLE), Graphics.COLOR_TRANSPARENT);
            if (onScreen) {
                dc.setPenWidth(2);
                dc.drawRectangle(qx - 4, qy - 4, 9, 9);
                dc.drawText(qx + 7, qy - 10, Graphics.FONT_XTINY, w[0], Graphics.TEXT_JUSTIFY_LEFT);
            }
            px = qx;
            py = qy;
        }
        dc.setPenWidth(1);
    }

    // flown track on MAP (same flat projection as airspace)
    function drawPath(dc, cx, cy, kx, ky, lat0, lon0) {
        if (!mRoute || mPath.size() < 2) { return; }
        var sw = dc.getWidth();
        var sh = dc.getHeight();
        dc.setColor(nc(Graphics.COLOR_GREEN), Graphics.COLOR_TRANSPARENT);   // flown path (SPD 14 DEC: green)
        dc.setPenWidth(5);
        var p = mPath[0];
        var east = (p[1] - lon0) * kx;
        var north = (p[0] - lat0) * ky;
        var px = cx + mapRight(east, north);
        var py = cy - mapUp(east, north);
        for (var i = 1; i < mPath.size(); i++) {
            p = mPath[i];
            var nextEast = (p[1] - lon0) * kx;
            var nextNorth = (p[0] - lat0) * ky;
            var qx = cx + mapRight(nextEast, nextNorth);
            var qy = cy - mapUp(nextEast, nextNorth);
            if (!((px < -10 && qx < -10) || (px > sw + 10 && qx > sw + 10) ||
                  (py < -10 && qy < -10) || (py > sh + 10 && qy > sh + 10))) {
                dc.drawLine(px, py, qx, qy);
            }
            px = qx;
            py = qy;
        }
        dc.setPenWidth(1);
    }

    // every second from the view: baro altitude, VSI, heading
    function tick() {
        var ai = Activity.getActivityInfo();
        if (ai == null) { return; }
        var pa = ai.ambientPressure;
        var qAlt = qnhAltFt(pa);
        if (qAlt != null || ai.altitude != null) {
            mBaroFt = qAlt != null ? qAlt : ai.altitude * 3.28084;
            var now = System.getTimer();
            mHist.add([now, mBaroFt]);
            while (mHist.size() > 7) { mHist = mHist.slice(1, null); }
            var dt = (now - mHist[0][0]) / 60000.0;   // minutes
            if (dt > 0.05) {
                mVsi = ((mBaroFt - mHist[0][1]) / dt / 10.0).toNumber() * 10;
            }
        }
        if (ai.currentHeading != null) {
            var hd = Math.toDegrees(ai.currentHeading) - MAG_VAR;
            while (hd < 0) { hd += 360; }
            while (hd >= 360) { hd -= 360; }
            mHdgM = hd;
        }
    }

    // heading tape on the top of the bezel, rotates with heading; pointer at 12 o'clock
    function drawTape(dc, cx, cy, r, targetBrg) {
        var VC = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var hd = mHdgM == null ? 0 : mHdgM;
        var base = (hd / 5).toNumber() * 5;

        // 1) ticks
        for (var b = base - 70; b <= base + 70; b += 5) {
            var off = b - hd;
            if (off < -70 || off > 70) { continue; }
            var a = Math.toRadians(off);
            var deg = ((b % 360) + 360) % 360;
            var len = deg % 10 == 0 ? 12 : 6;
            dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
            dc.drawLine(cx + r * Math.sin(a), cy - r * Math.cos(a), cx + (r - len) * Math.sin(a), cy - (r - len) * Math.cos(a));
        }

        // 2) arrows at the bezel edge (original size/position): own heading pointer (blue) at 12 o'clock
        dc.setColor(nc(Graphics.COLOR_BLUE), Graphics.COLOR_TRANSPARENT);
        var py = cy - r + 14;
        dc.fillPolygon([[cx, py], [cx - 7, py + 18], [cx + 7, py + 18]]);

        //    next waypoint arrow (green, orange when beyond +-70 deg and clamped to the tape edge)
        if (targetBrg != null && mHdgM != null) {
            var rel = targetBrg - (mHdgM + MAG_VAR);
            while (rel > 180) { rel -= 360; }
            while (rel < -180) { rel += 360; }
            var edge = rel > 70 || rel < -70;
            if (mPage != TRACK_AIRPORT && rel > 70) { rel = 70; }
            if (mPage != TRACK_AIRPORT && rel < -70) { rel = -70; }
            var ar = Math.toRadians(rel);
            var sx2 = Math.sin(ar);
            var cy2 = Math.cos(ar);
            var tx = cx + (r - 4) * sx2;
            var ty = cy - (r - 4) * cy2;
            var bx = cx + (r - 30) * sx2;
            var by = cy - (r - 30) * cy2;
            if (mPage == TRACK_AIRPORT && edge) {
                var limit = Math.toRadians(rel < 0 ? -70 : 70);
                var ax = cx + (r - 18) * Math.sin(limit);
                var ay = cy - (r - 18) * Math.cos(limit);
                tx = ax + 12 * sx2;
                ty = ay - 12 * cy2;
                bx = ax - 12 * sx2;
                by = ay + 12 * cy2;
            }
            dc.setColor(nc(edge && mPage != TRACK_AIRPORT ? Graphics.COLOR_ORANGE : Graphics.COLOR_GREEN), Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[tx, ty], [bx + 9 * cy2, by + 9 * sx2], [bx - 9 * cy2, by - 9 * sx2]]);
        }

        // 3) numbers last, on top of the arrows (SPD)
        for (var b2 = base - 70; b2 <= base + 70; b2 += 5) {
            var off2 = b2 - hd;
            if (off2 < -55 || off2 > 55) { continue; }
            var deg2 = ((b2 % 360) + 360) % 360;
            if (deg2 % 30 == 0) {
                var a2 = Math.toRadians(off2);
                var lbl = deg2 == 0 ? "N" : (deg2 == 90 ? "E" : (deg2 == 180 ? "S" : (deg2 == 270 ? "W" : (deg2 / 10).toString())));
                var cardinal = deg2 % 90 == 0;
                dc.setColor(nc(cardinal ? Graphics.COLOR_RED : Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
                if (cardinal) {
                    // N E S W same size as the HSI card (SPD 14 DEC)
                    var vf = hsiCardFont(true);
                    var lx2 = cx + (r - 30) * Math.sin(a2);
                    var ly2 = cy - (r - 30) * Math.cos(a2);
                    if (vf != null && (dc has :drawAngledText)) {
                        dc.drawAngledText(lx2, ly2, vf, lbl, VC, 0);
                    } else {
                        dc.drawText(lx2, ly2, Graphics.FONT_SMALL, lbl, VC);
                    }
                } else {
                    dc.drawText(cx + (r - 22) * Math.sin(a2), cy - (r - 22) * Math.cos(a2), Graphics.FONT_XTINY, lbl, VC);
                }
            }
        }
    }

    // Measure each field against the space available below its label: biggest font that fits.
    // Number fonts (digits, ':' and '-' only) have empty padding in their line height,
    // so ~75 % of it must fit, and the value is centred in its area.
    function drawMetric(dc, x, top, width, height, label, value) {
        var labelFont = Graphics.FONT_XTINY;
        var labelHeight = label == null ? 0 : dc.getFontHeight(labelFont);
        var valueTop = top + labelHeight;
        var valueHeight = height - labelHeight;
        var numeric = value.find("+") == null;
        var fonts = numeric
            ? [Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD,
               Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY]
            : [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY];
        var font = labelFont;
        for (var i = 0; i < fonts.size(); i++) {
            if (dc.getFontHeight(fonts[i]) * 0.75 <= valueHeight && dc.getTextWidthInPixels(value, fonts[i]) <= width) {
                font = fonts[i];
                break;
            }
        }
        if (label != null) {
            dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, top, labelFont, label, Graphics.TEXT_JUSTIFY_CENTER);
        }
        dc.setColor(nc(Graphics.COLOR_YELLOW), Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, valueTop + valueHeight / 2, font, value, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function draw(dc, airport) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var VC = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var t = seconds();
        var tt = (t / 3600).toString() + ":" + ((t / 60) % 60).format("%02d") + ":" + (t % 60).format("%02d");
        var u = Gregorian.utcInfo(Time.now(), Time.FORMAT_SHORT);
        var utc = u.hour.format("%02d") + ":" + u.min.format("%02d");
        var lx = cx - w * 0.20;
        var rx = cx + w * 0.20;
        var cellWidth = w * 0.36;
        var cy = h / 2;
        var gridCy = h * 0.485;
        var rowHeight = h * 0.19;
        var rowInset = h * 0.008;
        var top = gridCy - rowHeight;
        var bottom = gridCy + rowHeight;
        var footer = h * 0.94;
        var metricHeight = rowHeight - 2 * rowInset;
        var utcTop = bottom + rowInset;
        var utcBottom = footer - dc.getFontHeight(Graphics.FONT_XTINY) / 2 - rowInset;
        var utcHeight = metricHeight;
        if (utcTop + utcHeight > utcBottom) { utcHeight = utcBottom - utcTop; }
        var alt = mBaroFt != null ? mBaroFt : mAltFt;
        var vsi = mVsi == null ? "---" : (mVsi > 0 ? "+" : "") + mVsi.toString();

        var targetNm = mNextNm;
        var targetBrg = mNextBrg;
        var target = mNext < mWpts.size() ? mWpts[mNext] : null;
        var title = mHdgM == null ? "---°" : mHdgM.toNumber().format("%03d") + "°";
        if (mPage == TRACK_AIRPORT) {
            target = airport == null ? null : [airport[0], airport[2], airport[3]];
            title = target == null ? "NO AIRPORT" : target[0];
            targetNm = null;
            targetBrg = null;
            if (target != null && mLat != null && mLon != null) {
                targetNm = nm(mLat, mLon, target[1], target[2]);
                targetBrg = brg(mLat, mLon, target[1], target[2]);
            }
        } else if (mPage == TRACK_WAYPOINT) {
            title = target == null ? "NO ROUTE" : target[0];
        }
        drawTape(dc, cx, cy, cx - 4, targetBrg);
        dc.setColor(nc(Graphics.COLOR_YELLOW), Graphics.COLOR_BLACK);
        dc.drawText(cx, h * 0.225, mPage == TRACK_PARAMETERS ? Graphics.FONT_MEDIUM : Graphics.FONT_SMALL, title, VC);

        dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawLine(w * 0.16, gridCy, w * 0.84, gridCy);
        dc.drawLine(w * 0.22, bottom, w * 0.78, bottom);
        dc.drawLine(cx, top, cx, bottom);
        if (mPage != TRACK_PARAMETERS) {
            var bearing = "---";
            var distance = "---";
            var ttg = "--:--";
            var eta = "--:--";
            if (targetNm != null && mLat != null && target != null) {
                bearing = brg(target[1], target[2], mLat, mLon).toNumber().format("%03d");
                distance = targetNm.format("%.1f");
                if (mGs != null && mGs > 5) {
                    var sec = (targetNm / mGs * 3600).toNumber();
                    ttg = (sec / 60).toString() + ":" + (sec % 60).format("%02d");
                    var arrival = (u.hour * 3600 + u.min * 60 + u.sec + sec) % 86400;
                    eta = (arrival / 3600).format("%02d") + ":" + ((arrival / 60) % 60).format("%02d");
                }
            }
            drawMetric(dc, lx, top + rowInset, cellWidth, metricHeight, "BRG", bearing);
            drawMetric(dc, rx, top + rowInset, cellWidth, metricHeight, "TTG", ttg);
            drawMetric(dc, lx, gridCy + rowInset, cellWidth, metricHeight, "NM", distance);
            drawMetric(dc, rx, gridCy + rowInset, cellWidth, metricHeight, "ETA", eta);
            drawMetric(dc, cx, utcTop, w * 0.56, metricHeight, "UTC", utc);
            return;
        }
        drawMetric(dc, lx, top + rowInset, cellWidth, metricHeight, "GS KT", mGs == null ? "---" : mGs.toNumber().toString());
        drawMetric(dc, rx, top + rowInset, cellWidth, metricHeight, gQnh == null ? "BARO ALT FT" : "ALT Q" + gQnh, alt == null ? "---" : alt.toNumber().toString());
        drawMetric(dc, lx, gridCy + rowInset, cellWidth, metricHeight, "TIMER", tt);
        drawMetric(dc, rx, gridCy + rowInset, cellWidth, metricHeight, "VSI FPM", vsi);
        // SPD 14 DEC: next Wpt name + NM in place of the UTC label (UTC time stays as the value)
        var nt = null;
        if (mNextNm != null) {
            nt = mWpts[mNext][0] + " " + (mNextNm < 100 ? mNextNm.format("%.1f") : mNextNm.format("%d")) + "NM";
        }
        drawMetric(dc, cx, utcTop, w * 0.56, utcHeight, nt == null ? "UTC" : "", utc);
        if (nt != null) {
            dc.setColor(nc(Graphics.COLOR_GREEN), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, utcTop, Graphics.FONT_XTINY, nt, Graphics.TEXT_JUSTIFY_CENTER);
            // the word UTC moves below the time (SPD 14 DEC), REC dot beside it
            var ft = mMsg.equals("") ? "UTC" : mMsg;   // a short message (e.g. saved) still shows here
            dc.setColor(nc(mMsg.equals("") ? Graphics.COLOR_LT_GRAY : Graphics.COLOR_GREEN), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, footer, Graphics.FONT_XTINY, ft, VC);
            if (mOn) {
                dc.setColor(nc(Graphics.COLOR_RED), Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(cx - dc.getTextWidthInPixels(ft, Graphics.FONT_XTINY) / 2 - 8, footer, 4);
            }
            return;
        }

        // REC / message footer
        if (mOn) {
            dc.setColor(nc(Graphics.COLOR_RED), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, footer, Graphics.FONT_XTINY, "REC", VC);
        } else if (!mMsg.equals("")) {
            dc.setColor(nc(Graphics.COLOR_GREEN), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, footer, Graphics.FONT_XTINY, mMsg, VC);
        }
    }
}

// hold UP menu (all pages)
class AnfTrackMenuDelegate extends WatchUi.Menu2InputDelegate {
    var mV;

    function initialize(v) {
        Menu2InputDelegate.initialize();
        mV = v;
    }

    function onSelect(item) {
        var id = item.getId();
        if (id == :garminMap) {
            // Replace just this menu. Keep the flight view underneath it.
            mV.openGarminMap();
            return;
        }
        var previous = mV.activePage();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == :orientation) {
            anfOrientationMenu(mV);
            return;
        } else if (id == :northUp || id == :trackUp) {
            mV.setTopoOrientation(id == :trackUp);
        } else if (id == :night) {
            setNight(!gNight);
        } else if (id == :bright) {
            anfBrightMenu();
            return;
        } else if (id == :cover) {
            gCover = !gCover;
            Application.Storage.setValue("cover", gCover);
        } else if (id == :nextWpt) {
            mV.mTrk.mHsiAirport = null;
            mV.mTrk.mHsiOrigin = null;
            mV.mTrk.mHsiRouteIdx = null;
        } else if (id == :airportData) {
            anfAirportDataMenu(mV);
            return;
        } else if (id == :nearest) {
            mV.showNearest();
            return;
        } else if (id == :backTrack) {
            mV.mTrk.backTrack();
        } else if (id == :directTo) {
            anfDirectMenu(mV);
            return;
        } else if (id == :qnh) {
            anfAltimeterMenu();
        } else if (id == :importCode) {
            anfCodePicker(mV);
            return;
        } else if (id == :panTopo) {
            mV.enterTopoPan();
        } else if (id == :exitTopoPan) {
            mV.exitTopoPan();
        } else if (id == :toggleRec) {
            mV.mTrk.toggle();
        } else if (id == :toggleRoute) {
            mV.mTrk.toggleRoute();
        } else if (id == :toggleHsiView) {
            mV.mHsiDataPage = !mV.mHsiDataPage;
        } else if (id == :export) {
            mV.mTrk.save();
        } else if (id == :reset) {
            mV.mTrk.reset();
        } else if (id == :pack || id == :sync || id == :sync2) {
            anfPackMenu(mV, id == :sync2 ? 1 : 0);
            return;
        }
        mV.changePage(previous);
    }
}

function anfOrientationMenu(v) {
    var m = new WatchUi.Menu2({ :title => "TOPO ORIENTATION" });
    m.addItem(new WatchUi.MenuItem("NORTH UP", v.mTrackUp ? "True north" : "ACTIVE", :northUp, {}));
    m.addItem(new WatchUi.MenuItem("TRACK UP", v.mTrackUp ? v.topoOrientLabel() : "GPS ground track", :trackUp, {}));
    WatchUi.pushView(m, new AnfTrackMenuDelegate(v), WatchUi.SLIDE_UP);
}

function anfMenu(v) {
    var m = new WatchUi.Menu2({ :title => "AirNavFlow" });
    // SPD 14 DEC: NIGHT MODE first on every page
    m.addItem(new WatchUi.ToggleMenuItem("NIGHT MODE", "red, dim", :night, gNight, {}));
    if (v.mMode == 0) {
        m.addItem(new WatchUi.MenuItem("BRIGHTNESS", brightLabel(), :bright, {}));
        m.addItem(new WatchUi.MenuItem(BM_ON || v.mIqMap == null ? "GARMIN MAP" : "PAN / ZOOM", BM_ON ? anfMapLabel() : (v.mMapFailed ? "Retry map" : "Garmin Map"), :garminMap, {}));
        if (BM_ON) {
            if (v.isTopoPanning()) {
                m.addItem(new WatchUi.MenuItem("EXIT PAN", "back to GPS", :exitTopoPan, {}));
            } else {
                m.addItem(new WatchUi.MenuItem("PAN MAP", "BACK to exit", :panTopo, {}));
            }
            m.addItem(new WatchUi.MenuItem("ORIENTATION", "TOPO: " + v.topoOrientLabel(), :orientation, {}));
            if (LC_ON) {
                m.addItem(new WatchUi.ToggleMenuItem("FOREST / WATER", "green + blue fill", :cover, gCover, {}));
            }
            m.addItem(new WatchUi.ToggleMenuItem("FLOWN TRACK", "show on MAP", :toggleRoute, v.mTrk.mRoute, {}));
        }
    }
    if (v.mMode == 3) {
        m.addItem(new WatchUi.MenuItem(v.mTrk.mOn ? "PAUSE REC" : "START REC", "track log", :toggleRec, {}));
        m.addItem(new WatchUi.MenuItem("BAROMETER SET", gQnh == null ? "AUTO" : "QNH " + gQnh, :qnh, {}));
    }
    if (v.mMode == 4) {
        m.addItem(new WatchUi.MenuItem("HSI VIEW", v.mHsiDataPage ? "NAV DATA" : "Compass", :toggleHsiView, {}));
        m.addItem(new WatchUi.MenuItem("FLIGHT PLAN", null, :nextWpt, {}));
    }
    if (v.mMode == 3 || v.mMode == 4) {
        m.addItem(new WatchUi.ToggleMenuItem("BACK TRACK", "reverse route", :backTrack, v.mTrk.mBack, {}));
        m.addItem(new WatchUi.MenuItem("DIRECT TO", "NEAREST / WPT / ICAO", :directTo, {}));
    } else if (v.mMode == 0) {
        m.addItem(new WatchUi.MenuItem("AIRPORT DATA", "NEAREST / ICAO", :airportData, {}));
    }
    var navPage = v.mMode == 3 || v.mMode == 4;   // SPD 14 DEC: no IMPORT ROUTE / SYNC DATA on TRACK and HSI
    if (!navPage) {
        m.addItem(new WatchUi.MenuItem("IMPORT ROUTE", "code from phone", :importCode, {}));
    }
    if (v.mMode == 3) {
        m.addItem(new WatchUi.MenuItem("EXPORT", "save to Garmin Connect", :export, {}));
        m.addItem(new WatchUi.MenuItem("RESET", "clear track", :reset, {}));
    }
    if (!navPage) {
        m.addItem(new WatchUi.MenuItem("SYNC DATA 1", v.mUsbSync.label(0), :sync, {}));
        m.addItem(new WatchUi.MenuItem("SYNC DATA 2", v.mUsbSync.label(1), :sync2, {}));
    }
    WatchUi.pushView(m, new AnfTrackMenuDelegate(v), WatchUi.SLIDE_UP);
}
