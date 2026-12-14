// Page 5 HSI (SPD 2026-12-10, like the D2 HSI page): heading-up compass card, magenta course arrow + CDI bar
// on the active leg, heading box, GS, next Wpt + NM, and TTG (min:sec), with Black Hawk in the centre.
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
    if (trk.mLat == null) { return null; }
    var a;
    var b;
    if (trk.mHsiAirport != null) {
        var ap = trk.mHsiAirport;
        a = ["", trk.mHsiOrigin[0], trk.mHsiOrigin[1]];
        b = [ap[0], ap[2], ap[3]];
    } else {
        var n = trk.mNext;
        if (n >= trk.mWpts.size()) { return null; }
        b = trk.mWpts[n];
        if (n == 0) { return [trk.mNextBrg, 0.0]; }
        a = trk.mWpts[n - 1];
    }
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
var gCardinalFont = null;
var gCardFont = null;   // vector font for card labels turned toward the centre (null = plain text)

function hsiCardFont(cardinal) {
    if (Graphics has :getVectorFont) {
        var faces = ["RobotoCondensedBold", "RobotoRegular", "BionicBold"];
        if (cardinal && gCardinalFont == null) {
            gCardinalFont = Graphics.getVectorFont({ :face => faces, :size => 28 });
        } else if (!cardinal && gCardFont == null) {
            gCardFont = Graphics.getVectorFont({ :face => faces, :size => 20 });
        }
    }
    return cardinal ? gCardinalFont : gCardFont;
}

function hsiHeli(dc, x, y) {
    if (gHeliBmp == null) {
        gHeliBmp = WatchUi.loadResource(Rez.Drawables.Heli);
        gHeliRed = WatchUi.loadResource(Rez.Drawables.HeliRed);
    }
    var bm = gNight ? gHeliRed : gHeliBmp;
    dc.drawBitmap(x - bm.getWidth() / 2, y - bm.getHeight() / 2, bm);
}

function hsiTarget(trk) {
    var airport = trk.mHsiAirport;
    if (airport != null) {
        var distance = trk.mLat == null ? null : trk.nm(trk.mLat, trk.mLon, airport[2], airport[3]);
        return [airport[0], distance];
    }
    return trk.mNext < trk.mWpts.size() ? [trk.mWpts[trk.mNext][0], trk.mNextNm] : ["NO ROUTE", null];
}

function hsiDuration(seconds) {
    return (seconds / 60).toString() + ":" + (seconds % 60).format("%02d");
}

function hsiField(dc, x, y, width, label, value, color) {
    var vc = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
    dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
    dc.drawText(x, y, Graphics.FONT_XTINY, label, vc);
    var font = Graphics.FONT_LARGE;
    if (dc.getTextWidthInPixels(value, font) > width) { font = Graphics.FONT_MEDIUM; }
    if (dc.getTextWidthInPixels(value, font) > width) { font = Graphics.FONT_SMALL; }
    dc.setColor(nc(color), Graphics.COLOR_TRANSPARENT);
    dc.drawText(x, y + dc.getHeight() * 0.101, font, value, vc);
}

function drawHsiData(dc, trk, groundTrackTrue) {
    var w = dc.getWidth();
    var h = dc.getHeight();
    var cx = w / 2;
    var target = hsiTarget(trk);
    var distance = target[1];
    var leg = hsiLeg(trk);
    var valid = leg != null && leg[0] != null;
    var dtk = valid ? hsiNorm(leg[0] - MAG_VAR).toNumber().format("%03d") : "---";
    var track = groundTrackTrue == null ? "---" : hsiNorm(groundTrackTrue - MAG_VAR).toNumber().format("%03d");
    var ete = "--:--";
    if (distance != null && trk.mGs != null && trk.mGs > 5) {
        ete = hsiDuration((distance / trk.mGs * 3600).toNumber());
    }
    var vc = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
    dc.setColor(nc(HSI_MAG), Graphics.COLOR_TRANSPARENT);
    dc.drawText(cx, h * 0.135, Graphics.FONT_SMALL, target[0], vc);
    dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
    dc.drawLine(w * 0.20, h * 0.21, w * 0.80, h * 0.21);
    dc.drawLine(w * 0.04, h * 0.43, w * 0.96, h * 0.43);
    dc.drawLine(w * 0.07, h * 0.65, w * 0.93, h * 0.65);
    dc.drawLine(cx, h * 0.21, cx, h * 0.65);
    hsiField(dc, w * 0.29, h * 0.25, w * 0.39, "DTK", dtk, Graphics.COLOR_WHITE);
    hsiField(dc, w * 0.71, h * 0.25, w * 0.39, "DIST", distance == null ? "---" : distance.format("%.1f"), HSI_MAG);
    hsiField(dc, w * 0.29, h * 0.47, w * 0.39, "TRK", track, HSI_MAG);
    hsiField(dc, w * 0.71, h * 0.47, w * 0.39, "ETE", ete, HSI_MAG);
    var y = h * 0.709;
    var spacing = w * 0.118;
    dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
    for (var k = -2; k <= 2; k++) {
        dc.drawCircle(cx + spacing * k, y, w * 0.018);
    }
    if (valid) {
        var dots = -leg[1] / CDI_NM_PER_DOT;
        if (dots > 2) { dots = 2; }
        if (dots < -2) { dots = -2; }
        var x = cx + dots * spacing;
        dc.setColor(nc(HSI_MAG), Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[x, y - h * 0.034], [x - w * 0.031, y + h * 0.024], [x + w * 0.031, y + h * 0.024]]);
    }
    dc.setColor(nc(Graphics.COLOR_DK_GRAY), Graphics.COLOR_TRANSPARENT);
    dc.drawLine(w * 0.17, h * 0.768, w * 0.83, h * 0.768);
    hsiField(dc, cx, h * 0.808, w * 0.53, "TIMER", hsiDuration(trk.seconds()), Graphics.COLOR_WHITE);
}

function drawHsi(dc, trk, trkT) {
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
            var cardinal = b % 90 == 0;
            var vf = hsiCardFont(cardinal);
            if (vf != null && (dc has :drawAngledText)) {
                dc.drawAngledText(lxp, lyp, vf, lbl, VC, -(b - hd));
            } else {
                dc.drawText(lxp, lyp, cardinal ? Graphics.FONT_SMALL : Graphics.FONT_XTINY, lbl, VC);
            }
        }
    }
    var ri = (r * 0.55).toNumber(); // course arrow gap and CDI scale geometry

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
        // Two ticks each side of center: 1 NM per tick, ±2 NM full scale.
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        for (var k = -2; k <= 2; k++) {
            if (k != 0) {
                dc.drawCircle(cx + k * dot * px, cy + k * dot * py, 3);
            }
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

    // GPS ground track (SPD 14 DEC): cyan diamond on the card + TRK value top-right (only when moving)
    var trkM = trkT == null ? null : hsiNorm(trkT - MAG_VAR);
    if (trkM != null) {
        var at = Math.toRadians(trkM - hd);
        var tsx = Math.sin(at);
        var tcs = Math.cos(at);
        var tr = r - 4;
        var tx = cx + tr * tsx;
        var ty = cy - tr * tcs;
        var ix = cx + (tr - 16) * tsx;
        var iy = cy - (tr - 16) * tcs;
        var mx = (tx + ix) / 2;
        var my = (ty + iy) / 2;
        dc.setColor(nc(Graphics.COLOR_BLACK), Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[tx, ty], [mx + 7 * tcs, my + 7 * tsx], [ix, iy], [mx - 7 * tcs, my - 7 * tsx]]);
        dc.setColor(nc(0x00FFFF), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(tx, ty, mx + 6 * tcs, my + 6 * tsx);
        dc.drawLine(mx + 6 * tcs, my + 6 * tsx, ix, iy);
        dc.drawLine(ix, iy, mx - 6 * tcs, my - 6 * tsx);
        dc.drawLine(mx - 6 * tcs, my - 6 * tsx, tx, ty);
        dc.setPenWidth(1);
    }

    // centre: Black Hawk, nose up (heading-up display)
    hsiHeli(dc, cx, cy);

    if (leg != null && leg[0] != null) {
        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_BLACK);
        dc.drawText(cx, h * 0.79, Graphics.FONT_XTINY, "CDI ±2 NM", VC);
    }

    // corner data
    var lx = w * 0.28;
    var rx = w * 0.72;
    // top-left (SPD): GS instead of the GPS label
    dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
    dc.drawText(lx, h * 0.33, Graphics.FONT_XTINY, "GS", VC);
    dc.setColor(nc(HSI_MAG), Graphics.COLOR_TRANSPARENT);
    dc.drawText(lx, h * 0.39, Graphics.FONT_XTINY, trk.mGs == null ? "---" : trk.mGs.toNumber().toString() + "KT", VC);
    dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
    dc.drawText(rx, h * 0.33, Graphics.FONT_XTINY, "TRK", VC);
    dc.setColor(nc(HSI_MAG), Graphics.COLOR_TRANSPARENT);
    dc.drawText(rx, h * 0.39, Graphics.FONT_XTINY, trkM == null ? "---" : trkM.toNumber().format("%03d") + "°", VC);
    var target = hsiTarget(trk);
    var name = target[0];
    var nm = target[1];
    if (nm != null) {
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.drawText(rx, h * 0.62, Graphics.FONT_XTINY, "TTG", VC);
        dc.drawText(lx, h * 0.62, Graphics.FONT_XTINY, name, VC);
        dc.setColor(nc(HSI_MAG), Graphics.COLOR_TRANSPARENT);   // DIST, TTG values purple (SPD 14 DEC)
        dc.drawText(lx, h * 0.68, Graphics.FONT_XTINY, nm.format("%.1f") + "NM", VC);
        // TTG = time to go to the next Wpt, minutes:seconds (minutes may pass 60)
        var ttg = "--:--";
        if (trk.mGs != null && trk.mGs > 5) {
            var sec = (nm / trk.mGs * 3600).toNumber();
            ttg = (sec / 60).toString() + ":" + (sec % 60).format("%02d");
        }
        dc.drawText(rx, h * 0.68, Graphics.FONT_XTINY, ttg, VC);
    } else {
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.drawText(lx, h * 0.62, Graphics.FONT_XTINY, name, VC);
        if (!name.equals("NO ROUTE")) {
            dc.drawText(lx, h * 0.68, Graphics.FONT_XTINY, "---NM", VC);
        }
    }
}
