// Country pack catalogue and selector (Hold UP > PACK) for multi-country Garmin builds.
// USB and Store share the same two-slot implementation.
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

const ANF_INDEX_URL = "https://spidersqdn.github.io/AirNavFlow/data/garmin/index.json";
const ANF_TH_URL = "https://spidersqdn.github.io/AirNavFlow/data/garmin/TH.json";
const ANF_MS_URL = "https://spidersqdn.github.io/AirNavFlow/data/garmin/MS.json";
const ANF_SG_URL = "https://spidersqdn.github.io/AirNavFlow/data/garmin/SG.json";
const ANF_DB_PACKS_BASE = "https://spidersqdn.github.io/DataBase/AirNavFlow/packs/";

function anfDefaultPacks() as Array<Dictionary> {
    return [
        {
            "code" => "TH",
            "name" => "Thailand",
            "url" => ANF_TH_URL,
            "lat" => 13.75,
            "lon" => 100.50
        },
        {
            "code" => "MY",
            "name" => "Malaysia",
            "url" => ANF_DB_PACKS_BASE + "MY/garmin.json",
            "lat" => 3.14,
            "lon" => 101.69
        },
        {
            "code" => "MS",
            "name" => "Malaysia & Singapore",
            "url" => ANF_MS_URL,
            "lat" => 3.14,
            "lon" => 101.69
        },
        {
            "code" => "SG",
            "name" => "Singapore",
            "url" => ANF_SG_URL,
            "lat" => 1.35,
            "lon" => 103.82
        }
    ];
}

function anfLoadPacks() as Array<Dictionary> {
    try {
        var stored = Application.Storage.getValue("packList");
        if (stored instanceof Array && stored.size() > 0) {
            for (var i = 0; i < stored.size(); i++) {
                var item = stored[i];
                if (!(item instanceof Dictionary) || !(item["code"] instanceof String) ||
                    !(item["url"] instanceof String) || item["code"].length() < 2 ||
                    item["url"].length() == 0) { return anfDefaultPacks(); }
            }
            return stored as Array<Dictionary>;
        }
    } catch (ex) { return anfDefaultPacks(); }
    return anfDefaultPacks();
}

function anfFindPack(packs as Array, code as String) as Dictionary or Null {
    for (var i = 0; i < packs.size(); i++) {
        var p = packs[i];
        if (p instanceof Dictionary && p["code"] instanceof String && (p["code"] as String).equals(code)) {
            return p;
        }
    }
    return null;
}

function anfPackUrlForCode(packs as Array, code as String) as String {
    var p = anfFindPack(packs, code);
    if (p != null && p["url"] instanceof String && (p["url"] as String).length() > 0) {
        return p["url"] as String;
    }
    if (code.equals("TH")) { return ANF_TH_URL; }
    if (code.equals("SG")) { return ANF_SG_URL; }
    if (code.equals("MS")) { return ANF_MS_URL; }
    return ANF_DB_PACKS_BASE + code + "/garmin.json";
}

// Older watches may still have the previous Singapore title in packList.
function anfPackName(pack as Dictionary, code as String) as String {
    if (code.equals("SG")) { return "Singapore"; }
    return pack["name"] instanceof String ? (pack["name"] as String) : code;
}

function anfPackMenu(v as AnfView, slot as Number) as Void {
    var packs = v.getPacks();
    var title = "SYNC DATA " + (slot + 1).toString();
    var active = v.mUsbSync.code(slot);
    var other = v.mUsbSync.code(1 - slot);
    var m = new WatchUi.Menu2({ :title => title });
    for (var i = 0; i < packs.size(); i++) {
        var p = packs[i];
        var code = p["code"] as String;
        var name = anfPackName(p, code);
        if (code.equals(other)) { continue; }
        if (other.equals("MS") && (code.equals("MY") || code.equals("SG"))) { continue; }
        var sub = code.equals(active) ? (code + " · ACTIVE") : code;
        m.addItem(new WatchUi.MenuItem(name, sub, i, {}));
    }
    if (active.length() > 0 && other.length() > 0) {
        m.addItem(new WatchUi.MenuItem("REMOVE PACK", active, :removePack, {}));
    }
    m.addItem(new WatchUi.MenuItem("REFRESH LIST", "fetch index.json", :refreshPacks, {}));
    WatchUi.pushView(m, new AnfPackMenuDelegate(v, slot), WatchUi.SLIDE_UP);
}

class AnfPackMenuDelegate extends WatchUi.Menu2InputDelegate {
    var mV as AnfView;
    private var mCatalogue;
    private var mSlot as Number;

    function initialize(v as AnfView, slot as Number) {
        Menu2InputDelegate.initialize();
        mSlot = slot;
        mV = v;
        mCatalogue = v.getPacks();
    }

    function onSelect(item) {
        var id = item.getId();
        if (id == :refreshPacks) {
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            mV.fetchPackIndex(false);
            return;
        }
        if (id == :removePack) {
            var code = mV.mUsbSync.code(mSlot);
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            WatchUi.pushView(new WatchUi.Confirmation("REMOVE " + code + "?"),
                new AnfRemovePackDelegate(mV, mSlot, code), WatchUi.SLIDE_IMMEDIATE);
            return;
        }
        var packs = mV.getPacks();
        if (packs != mCatalogue) {
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            if (WatchUi has :showToast) { WatchUi.showToast("REOPEN SYNC DATA", {}); }
            return;
        }
        if (id instanceof Number && id >= 0 && id < packs.size()) {
            var pack = packs[id];
            var view = new AnfPackDetailView(mV, pack, mSlot);
            WatchUi.pushView(view, new AnfPackDetailDelegate(mV, pack, view), WatchUi.SLIDE_LEFT);
        }
    }
}

class AnfRemovePackDelegate extends WatchUi.ConfirmationDelegate {
    private var mV;
    private var mSlot;
    private var mCode;

    function initialize(v, slot, code) {
        ConfirmationDelegate.initialize();
        mV = v;
        mSlot = slot;
        mCode = code;
    }

    function onResponse(response) {
        if (response == WatchUi.CONFIRM_YES) { mV.mUsbSync.removePack(mSlot, mCode); }
        return true;
    }
}

class AnfPackDetailView extends WatchUi.View {
    var mSlot as Number;
    private var mV as AnfView;
    private var mPack as Dictionary;
    var mH as Number = 260;

    function initialize(v as AnfView, pack as Dictionary, slot as Number) {
        View.initialize();
        mSlot = slot;
        mV = v;
        mPack = pack;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        mH = dc.getHeight();
        var cx = w / 2;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        var code = (mPack["code"] as String).toUpper();
        var name = anfPackName(mPack, code);
        var current = mV.mUsbSync.code(mSlot);
        var isActive = code.equals(current);

        name = name.toUpper();
        if (code.equals("TH")) { name = "THAILAND"; }
        if (code.equals("MY")) { name = "MALAYSIA"; }
        if (code.equals("MS")) { name = "MALAYSIA + SG"; }
        // Same font as CONFIRM, inside the safe area of a round display.
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 21 / 100, Graphics.FONT_TINY, name,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Pack code & status details
        var statusLine = isActive ? "ACTIVE · " + mV.mUsbSync.counts(mSlot) : "NOT LOADED";
        dc.setColor(nc(isActive ? 0x55FF55 : 0xFFAA00), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 36 / 100, Graphics.FONT_XTINY, "CODE: " + code,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 47 / 100, Graphics.FONT_XTINY, statusLine,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        var noteLine = "Slot " + (mSlot + 1).toString() + (isActive ? " · Update" :
            (current.length() == 0 ? " · Install" : " · Replaces " + current));
        dc.drawText(cx, mH * 57 / 100, Graphics.FONT_XTINY, noteLine,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(nc(0x888888), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 66 / 100, Graphics.FONT_XTINY, code.equals("SG") ? "NOT FOR NAVIGATION" : "Requires phone BT",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Bottom CONFIRM button pill
        var btnW = w * 50 / 100;
        var btnH = mH * 15 / 100;
        var btnY = mH * 82 / 100;
        dc.setColor(nc(0x224466), Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(cx - btnW / 2, btnY - btnH / 2, btnW, btnH, 10);
        dc.setColor(nc(0x55AAFF), Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawRoundedRectangle(cx - btnW / 2, btnY - btnH / 2, btnW, btnH, 10);
        dc.setPenWidth(1);
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, btnY, Graphics.FONT_TINY, "CONFIRM",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

class AnfPackDetailDelegate extends WatchUi.BehaviorDelegate {
    private var mV as AnfView;
    private var mPack as Dictionary;
    private var mView as AnfPackDetailView;

    function initialize(v as AnfView, pack as Dictionary, view as AnfPackDetailView) {
        BehaviorDelegate.initialize();
        mV = v;
        mPack = pack;
        mView = view;
    }

    private function confirmSync() as Void {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        mV.mUsbSync.start(mView.mSlot, mPack["code"]);
    }

    function onSelect() as Boolean {
        confirmSync();
        return true;
    }

    function onTap(evt) as Boolean {
        var c = evt.getCoordinates();
        if (c[1] >= mView.mH / 2) {
            confirmSync();
        }
        return true;
    }

    function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
