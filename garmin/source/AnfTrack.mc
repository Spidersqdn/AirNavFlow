// Page 4 TRACK (like AirNavFlow NAVIGATION TRACKING): DISTANCE / GROUND SPEED / ALTITUDE / FLIGHT TIME.
// UP = TRACK start/pause, DOWN = ROUTE (flown track on MAP) on/off, hold UP = menu: EXPORT (save activity
// to Garmin Connect, export GPX there) / RESET / SYNC DATA.
import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

const MAX_PATH = 600;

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

    // 3 rows, small labels + big numbers: GS (KT) / DIST (NM) | ALT (FT) / FLT TIME
    function draw(dc) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var VC = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var t = seconds();
        var tt = (t / 3600).format("%02d") + ":" + ((t / 60) % 60).format("%02d") + ":" + (t % 60).format("%02d");

        // status
        dc.setColor(mOn ? Graphics.COLOR_RED : Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.07, Graphics.FONT_XTINY, mOn ? "REC" : (mRoute ? "TRACK OFF  ROUTE ON" : "TRACK OFF  ROUTE OFF"), VC);

        // separators
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(w * 0.06, h * 0.40, w * 0.94, h * 0.40);
        dc.drawLine(w * 0.06, h * 0.67, w * 0.94, h * 0.67);
        dc.drawLine(cx, h * 0.42, cx, h * 0.65);

        // labels
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.15, Graphics.FONT_XTINY, "GS (KT)", VC);
        dc.drawText(cx - w / 4, h * 0.45, Graphics.FONT_XTINY, "DIST (NM)", VC);
        dc.drawText(cx + w / 4, h * 0.45, Graphics.FONT_XTINY, "ALT (FT)", VC);
        dc.drawText(cx, h * 0.71, Graphics.FONT_XTINY, "FLT TIME", VC);

        // numbers
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.29, Graphics.FONT_NUMBER_MEDIUM, mGs == null ? "---" : mGs.toNumber().toString(), VC);
        dc.drawText(cx - w / 4, h * 0.57, Graphics.FONT_NUMBER_MILD, mDist.format("%.1f"), VC);
        dc.drawText(cx + w / 4, h * 0.57, Graphics.FONT_NUMBER_MILD, mAltFt == null ? "---" : mAltFt.toNumber().toString(), VC);
        dc.drawText(cx, h * 0.82, Graphics.FONT_NUMBER_MILD, tt, VC);

        if (!mMsg.equals("") && !mMsg.equals("REC")) {
            dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.93, Graphics.FONT_XTINY, mMsg, VC);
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
