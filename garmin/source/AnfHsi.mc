// Page 5 HSI (SPD 2026-12-10, like the D2 HSI page): heading-up compass card, magenta course arrow + CDI bar
// on the active leg, heading box, GS / nearest off-route Wpt + NM / next Wpt + NM / TTG (min:sec), Black Hawk in the centre.
// UP / DOWN = previous / next waypoint.
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.WatchUi;

const HSI_MAG = 0xFF00FF;
const CDI_NM_PER_DOT = 1.0;   // 2 dots each side = 2 NM full scale

function hsiNorm(a) {
    while (a < 0) { a += 360; }
    while (a >= 360) { a -= 360; }
    return a;
}

// [dtk deg true, xte NM (+ = right of course)] for the active leg
function hsiLeg(trk) {
    var n = trk.mNext;
    if (trk.mLat == null || n >= trk.mWpts.size()) { return null; }
    var b = trk.mWpts[n];
    if (n == 0) {
        return [trk.mNextBrg, 0.0];   // no previous point: direct to the first Wpt
    }
    var a = trk.mWpts[n - 1];
    var r = Math.PI / 180.0;
    var dtk = trk.brg(a[1], a[2], b[1], b[2]);
    var d13 = trk.nm(a[1], a[2], trk.mLat, trk.mLon) / 3440.065;
    var t13 = trk.brg(a[1], a[2], trk.mLat, trk.mLon);
    var xte = Math.asin(Math.sin(d13) * Math.sin((t13 - dtk) * r)) * 3440.065;
    return [dtk, xte];
}

// Black Hawk top view (white silhouette from SPD's picture, resources/drawables/heli.png 26x39), nose up
var gHeliBmp = null;
var gHeliRed = null;
var gCardFont = null;   // vector font for card labels turned toward the centre (null = plain text)

function hsiCardFont() {
    if (gCardFont == null && (Graphics has :getVectorFont)) {
        gCardFont = Graphics.getVectorFont({ :face => ["RobotoCondensedBold", "RobotoRegular", "BionicBold"], :size => 20 });
    }
    return gCardFont;
}

function hsiHeli(dc, x, y) {
    if (gHeliBmp == null) {
        gHeliBmp = WatchUi.loadResource(Rez.Drawables.Heli);
        gHeliRed = WatchUi.loadResource(Rez.Drawables.HeliRed);
    }
    var bm = gNight ? gHeliRed : gHeliBmp;
    dc.drawBitmap(x - bm.getWidth() / 2, y - bm.getHeight() / 2, bm);
}

function drawHsi(dc, trk) {
    var w = dc.getWidth();
    var h = dc.getHeight();
    var cx = w / 2;
    var cy = h / 2;
    var r = cx - 6;
    var VC = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
    var hd = trk.mHdgM == null ? 0.0 : trk.mHdgM;

    // compass card, heading up: bearing b (M) is drawn at screen angle b - hd
    for (var b = 0; b < 360; b += 5) {
        var a = Math.toRadians(b - hd);
        var sx = Math.sin(a);
        var cs = Math.cos(a);
        var len = b % 10 == 0 ? 12 : 6;
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(b % 10 == 0 ? 2 : 1);
        dc.drawLine(cx + r * sx, cy - r * cs, cx + (r - len) * sx, cy - (r - len) * cs);
        dc.setPenWidth(1);
        if (b % 30 == 0) {
            // like the D2 card: white, bold, each label turned so its foot points to the centre
            var lbl = b == 0 ? "N" : (b == 90 ? "E" : (b == 180 ? "S" : (b == 270 ? "W" : (b / 10).toString())));
            var lxp = cx + (r - 30) * sx;
            var lyp = cy - (r - 30) * cs;
            var vf = hsiCardFont();
            if (vf != null && (dc has :drawAngledText)) {
                dc.drawAngledText(lxp, lyp, vf, lbl, VC, -(b - hd));
            } else {
                dc.drawText(lxp, lyp, Graphics.FONT_XTINY, lbl, VC);
            }
        }
    }
    // inner ring
    var ri = (r * 0.55).toNumber();
    dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
    dc.drawCircle(cx, cy, ri);

    // heading box + lubber line
    var hb = hsiNorm(hd).toNumber().format("%03d") + "°";
    var bw = dc.getTextWidthInPixels(hb, Graphics.FONT_TINY) + 10;
    // like the D2: white pointer at the bezel, box below it with a small ^ notch in the bottom edge
    var by0 = 14;
    var bh = 26;
    dc.setColor(nc(Graphics.COLOR_BLACK), Graphics.COLOR_BLACK);
    dc.fillRectangle(cx - bw / 2, by0, bw, bh);
    dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
    dc.fillPolygon([[cx - 6, 2], [cx + 6, 2], [cx, 11]]);
    dc.setPenWidth(2);
    dc.drawLine(cx - bw / 2, by0, cx + bw / 2, by0);
    dc.drawLine(cx - bw / 2, by0, cx - bw / 2, by0 + bh);
    dc.drawLine(cx + bw / 2, by0, cx + bw / 2, by0 + bh);
    dc.drawLine(cx - bw / 2, by0 + bh, cx - 5, by0 + bh);
    dc.drawLine(cx + 5, by0 + bh, cx + bw / 2, by0 + bh);
    dc.drawLine(cx - 5, by0 + bh, cx, by0 + bh - 5);   // notch points up into the box
    dc.drawLine(cx, by0 + bh - 5, cx + 5, by0 + bh);
    dc.setPenWidth(1);
    dc.drawText(cx, by0 + bh / 2, Graphics.FONT_TINY, hb, VC);

    // course arrow + CDI
    var leg = hsiLeg(trk);
    if (leg != null && leg[0] != null) {
        var crsM = hsiNorm(leg[0] - MAG_VAR);
        var a2 = Math.toRadians(crsM - hd);
        var ux = Math.sin(a2);
        var uy = -Math.cos(a2);
        var px = -uy;   // right of course on screen
        var py = ux;
        var dot = ri / 3.0;
        // CDI dots
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        for (var k = -2; k <= 2; k++) {
            if (k != 0) { dc.drawCircle(cx + k * dot * px, cy + k * dot * py, 3); }
        }
        dc.setColor(nc(HSI_MAG), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(4);
        // head (with arrowhead) and tail
        dc.drawLine(cx + ri * 1.05 * ux, cy + ri * 1.05 * uy, cx + (r - 16) * ux, cy + (r - 16) * uy);
        dc.drawLine(cx - ri * 1.05 * ux, cy - ri * 1.05 * uy, cx - (r - 6) * ux, cy - (r - 6) * uy);
        var tx = cx + (r - 4) * ux;
        var ty = cy + (r - 4) * uy;
        dc.fillPolygon([[tx, ty], [tx - 18 * ux + 8 * px, ty - 18 * uy + 8 * py], [tx - 18 * ux - 8 * px, ty - 18 * uy - 8 * py]]);
        // deviation bar: aircraft right of course -> bar shows left
        var x = leg[1];
        if (x > 2 * CDI_NM_PER_DOT) { x = 2 * CDI_NM_PER_DOT; }
        if (x < -2 * CDI_NM_PER_DOT) { x = -2 * CDI_NM_PER_DOT; }
        var off = -x / CDI_NM_PER_DOT * dot;
        var ox = cx + off * px;
        var oy = cy + off * py;
        dc.drawLine(ox - ri * 0.95 * ux, oy - ri * 0.95 * uy, ox + ri * 0.95 * ux, oy + ri * 0.95 * uy);
        dc.setPenWidth(1);
    }

    // centre: Black Hawk, nose up (heading-up display)
    hsiHeli(dc, cx, cy);

    // corner data
    var lx = w * 0.28;
    var rx = w * 0.72;
    // top-left (SPD): GS instead of the GPS label
    dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
    dc.drawText(lx, h * 0.33, Graphics.FONT_XTINY, "GS", VC);
    dc.setColor(nc(HSI_MAG), Graphics.COLOR_TRANSPARENT);
    dc.drawText(lx, h * 0.39, Graphics.FONT_XTINY, trk.mGs == null ? "---" : trk.mGs.toNumber().toString() + "KT", VC);
    // top-right (SPD): nearest off-route Wpt from the EXPORT GARMIN list, name + NM + arrow toward it (heading-up)
    dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
    dc.drawText(rx, h * 0.62, Graphics.FONT_XTINY, "TTG", VC);
    var ob = null;
    var od = 99999.0;
    if (trk.mLat != null) {
        for (var k = 0; k < trk.mOff.size(); k++) {
            var o = trk.mOff[k];
            var d = trk.nm(trk.mLat, trk.mLon, o[1], o[2]);
            if (d < od) { od = d; ob = o; }
        }
    }
    if (ob == null) {
        dc.drawText(rx, h * 0.33, Graphics.FONT_XTINY, "OFF WPT", VC);
        dc.setColor(nc(HSI_MAG), Graphics.COLOR_TRANSPARENT);
        dc.drawText(rx, h * 0.39, Graphics.FONT_XTINY, "---", VC);
    } else {
        dc.drawText(rx, h * 0.33, Graphics.FONT_XTINY, ob[0], VC);
        dc.setColor(nc(HSI_MAG), Graphics.COLOR_TRANSPARENT);
        var ot = (od < 100 ? od.format("%.1f") : od.format("%d")) + "NM";
        dc.drawText(rx + 6, h * 0.39, Graphics.FONT_XTINY, ot, VC);
        // small arrow left of the distance, turned toward the point relative to the heading
        var rel = Math.toRadians(trk.brg(trk.mLat, trk.mLon, ob[1], ob[2]) - MAG_VAR - (trk.mHdgM == null ? 0.0 : trk.mHdgM));
        var ax = rx + 6 - dc.getTextWidthInPixels(ot, Graphics.FONT_XTINY) / 2 - 10;
        var ay = h * 0.39;
        var sx = Math.sin(rel);
        var cy0 = Math.cos(rel);
        dc.fillPolygon([[ax + 7 * sx, ay - 7 * cy0], [ax - 5 * cy0 - 4 * sx, ay - 5 * sx + 4 * cy0], [ax + 5 * cy0 - 4 * sx, ay + 5 * sx + 4 * cy0]]);
    }
    if (trk.mNextNm != null) {
        dc.drawText(lx, h * 0.62, Graphics.FONT_XTINY, trk.mWpts[trk.mNext][0], VC);
        dc.drawText(lx, h * 0.68, Graphics.FONT_XTINY, trk.mNextNm.format("%.1f") + "NM", VC);
        // TTG = time to go to the next Wpt, minutes:seconds (minutes may pass 60)
        var ttg = "--:--";
        if (trk.mGs != null && trk.mGs > 5) {
            var sec = (trk.mNextNm / trk.mGs * 3600).toNumber();
            ttg = (sec / 60).toString() + ":" + (sec % 60).format("%02d");
        }
        dc.drawText(rx, h * 0.68, Graphics.FONT_XTINY, ttg, VC);
    } else {
        dc.drawText(lx, h * 0.62, Graphics.FONT_XTINY, "NO ROUTE", VC);
    }
}
