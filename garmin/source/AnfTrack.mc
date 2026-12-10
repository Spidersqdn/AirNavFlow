// Page 4 TRACK, laid out like the D2 flight page (SPD 2026-12-10): heading tape + HDG °M, GS | BARO ALT, UTC | VSI, TIMER.
// DISTANCE is still counted (kept for EXPORT/ROUTE) but not shown.
// UP = TRACK start/pause, DOWN = ROUTE (flown track on MAP) on/off, hold UP = menu: EXPORT (save activity
// to Garmin Connect, export GPX there) / RESET / SYNC DATA.
import Toybox.Activity;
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
const MAG_VAR = -0.6;   // deg, + = East. Central Thailand ~0.6 W [Unverified: check current AIP/WMM]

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

    function initialize() {
    }

    function onPos(info as Position.Info, lat, lon, gsKt) {
        mGs = gsKt;
        if (info.altitude != null) {
            mAltFt = info.altitude * 3.28084;
        }
        if (!mOn || lat == null) { return; }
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
            mOn = true;
            mT0 = System.getTimer();
            mPrev = null;
            if (mSession == null) {
                mSession = ActivityRecording.createSession({ :name => "AirNavFlow", :sport => Activity.SPORT_GENERIC });
            }
            mSession.start();
            mMsg = "REC";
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
        mMsg = "SAVED > GARMIN CONNECT";
    }

    function reset() {
        if (mSession != null) {
            if (mSession.isRecording()) { mSession.stop(); }
            mSession.discard();
            mSession = null;
        }
        mOn = false;
        mDist = 0.0;
        mSec = 0;
        mPrev = null;
        mPath = [];
        mMsg = "RESET";
    }

    // flown track on MAP (same flat projection as airspace)
    function drawPath(dc, cx, cy, kx, ky, lat0, lon0) {
        if (!mRoute || mPath.size() < 2) { return; }
        dc.setColor(Graphics.COLOR_PINK, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        var p = mPath[0];
        var px = cx + (p[1] - lon0) * kx;
        var py = cy - (p[0] - lat0) * ky;
        for (var i = 1; i < mPath.size(); i++) {
            p = mPath[i];
            var qx = cx + (p[1] - lon0) * kx;
            var qy = cy - (p[0] - lat0) * ky;
            dc.drawLine(px, py, qx, qy);
            px = qx;
            py = qy;
        }
        dc.setPenWidth(1);
    }

    // every second from the view: baro altitude, VSI, heading
    function tick() {
        var ai = Activity.getActivityInfo();
        if (ai == null) { return; }
        if (ai.altitude != null) {
            mBaroFt = ai.altitude * 3.28084;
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
    function drawTape(dc, cx, cy, r) {
        var VC = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var hd = mHdgM == null ? 0 : mHdgM;
        var base = (hd / 5).toNumber() * 5;
        for (var b = base - 70; b <= base + 70; b += 5) {
            var off = b - hd;
            if (off < -70 || off > 70) { continue; }
            var a = Math.toRadians(off);
            var sx = Math.sin(a);
            var cy0 = Math.cos(a);
            var deg = ((b % 360) + 360) % 360;
            var len = deg % 10 == 0 ? 12 : 6;
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(cx + r * sx, cy - r * cy0, cx + (r - len) * sx, cy - (r - len) * cy0);
            if (deg % 30 == 0 && (off > 10 || off < -10)) {   // keep the pointer clear
                var lbl = deg == 0 ? "N" : (deg == 90 ? "E" : (deg == 180 ? "S" : (deg == 270 ? "W" : (deg / 10).toString())));
                dc.setColor(lbl.length() == 1 && deg % 90 == 0 ? Graphics.COLOR_BLUE : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(cx + (r - 26) * sx, cy - (r - 26) * cy0, Graphics.FONT_XTINY, lbl, VC);
            }
        }
        // pointer
        dc.setColor(Graphics.COLOR_BLUE, Graphics.COLOR_TRANSPARENT);
        var py = cy - r + 14;
        dc.fillPolygon([[cx, py], [cx - 7, py + 18], [cx + 7, py + 18]]);
    }

    function drawArrow(dc, x, y, up) {
        if (up) {
            dc.fillPolygon([[x, y - 9], [x - 5, y - 1], [x + 5, y - 1]]);
            dc.fillRectangle(x - 1, y - 2, 3, 10);
        } else {
            dc.fillPolygon([[x, y + 9], [x - 5, y + 1], [x + 5, y + 1]]);
            dc.fillRectangle(x - 1, y - 8, 3, 10);
        }
    }

    // D2-style page: HDG / GS | BARO ALT / UTC | VSI / TIMER; small grey labels, big yellow numbers
    function draw(dc) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var VC = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var NF = Graphics.FONT_NUMBER_MILD;
        var t = seconds();
        var tt = (t / 3600).toString() + ":" + ((t / 60) % 60).format("%02d") + ":" + (t % 60).format("%02d");
        var u = Gregorian.utcInfo(Time.now(), Time.FORMAT_SHORT);
        var utc = u.hour.format("%02d") + ":" + u.min.format("%02d");
        var lx = cx - w * 0.2;
        var rx = cx + w * 0.2;

        drawTape(dc, cx, h / 2, cx - 4);

        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.29, Graphics.FONT_LARGE, mHdgM == null ? "---°M" : mHdgM.toNumber().format("%03d") + "°M", VC);

        // grid
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(w * 0.14, h * 0.55, w * 0.86, h * 0.55);
        dc.drawLine(cx, h * 0.39, cx, h * 0.52);
        dc.drawLine(cx, h * 0.57, cx, h * 0.69);

        // labels
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(lx, h * 0.40, Graphics.FONT_XTINY, "GS", VC);
        dc.drawText(rx, h * 0.40, Graphics.FONT_XTINY, "BARO ALT", VC);
        dc.drawText(lx, h * 0.59, Graphics.FONT_XTINY, "UTC", VC);
        dc.drawText(rx, h * 0.59, Graphics.FONT_XTINY, "VSI", VC);
        dc.drawText(cx, h * 0.73, Graphics.FONT_XTINY, "TIMER", VC);

        // numbers
        var alt = mBaroFt != null ? mBaroFt : mAltFt;
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(lx, h * 0.48, NF, mGs == null ? "---" : mGs.toNumber().toString(), VC);
        dc.drawText(rx, h * 0.48, NF, alt == null ? "---" : alt.toNumber().toString(), VC);
        dc.drawText(lx, h * 0.665, NF, utc, VC);
        if (mVsi == null) {
            dc.drawText(rx, h * 0.665, NF, "---", VC);
        } else {
            var v = mVsi < 0 ? -mVsi : mVsi;
            dc.drawText(rx - 6, h * 0.665, NF, v.toString(), VC);
            if (mVsi != 0) {
                var tw = dc.getTextWidthInPixels(v.toString(), NF);
                drawArrow(dc, rx - 6 + tw / 2 + 9, h * 0.665, mVsi > 0);
            }
        }
        dc.drawText(cx, h * 0.815, NF, tt, VC);

        // status
        if (mOn) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.92, Graphics.FONT_XTINY, "REC", VC);
        } else if (!mMsg.equals("")) {
            dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.92, Graphics.FONT_XTINY, mMsg, VC);
        }
    }
}

// hold UP on the TRACK page
class AnfTrackMenuDelegate extends WatchUi.Menu2InputDelegate {
    var mV;

    function initialize(v) {
        Menu2InputDelegate.initialize();
        mV = v;
    }

    function onSelect(item) {
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == :export) {
            mV.mTrk.save();
        } else if (id == :reset) {
            mV.mTrk.reset();
        } else if (id == :sync) {
            mV.sync();
        }
        WatchUi.requestUpdate();
    }
}

function anfTrackMenu(v) {
    var m = new WatchUi.Menu2({ :title => "TRACK" });
    m.addItem(new WatchUi.MenuItem("EXPORT", "save to Garmin Connect", :export, {}));
    m.addItem(new WatchUi.MenuItem("RESET", "clear track", :reset, {}));
    m.addItem(new WatchUi.MenuItem("SYNC DATA", "airports + airspace", :sync, {}));
    WatchUi.pushView(m, new AnfTrackMenuDelegate(v), WatchUi.SLIDE_UP);
}
