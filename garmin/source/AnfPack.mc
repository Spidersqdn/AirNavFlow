// Country pack catalogue and selector (Hold UP > PACK) for multi-country Garmin builds.
// The USB build can also install TH and MY together.
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

const ANF_INDEX_URL = "https://spidersqdn.github.io/AirNavFlow/data/garmin/index.json";
const ANF_TH_URL = "https://spidersqdn.github.io/AirNavFlow/data/garmin/TH.json";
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
        }
    ];
}

function anfLoadPacks() as Array<Dictionary> {
    var stored = Application.Storage.getValue("packList");
    if (stored instanceof Array && stored.size() > 0) {
        return stored as Array<Dictionary>;
    }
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
    return ANF_DB_PACKS_BASE + code + "/garmin.json";
}

function anfPackMenu(v as AnfView) as Void {
    var packs = v.getPacks();
    var m = new WatchUi.Menu2({ :title => "SYNC DATA" });
    for (var i = 0; i < packs.size(); i++) {
        var p = packs[i];
        var code = p["code"] as String;
        var name = p["name"] instanceof String ? (p["name"] as String) : code;
        var sub = code.equals(v.mPackCode) ? (code + " · ACTIVE") : code;
        m.addItem(new WatchUi.MenuItem(name, sub, i, {}));
    }
    if (BM_ON && anfFindPack(packs, "TH") != null && anfFindPack(packs, "MY") != null) {
        var subPair = v.mPackCode.equals("TH+MY") ? "2 countries · ACTIVE" : "Thailand + Malaysia";
        m.addItem(new WatchUi.MenuItem("TH + MY", subPair, :pair, {}));
    }
    m.addItem(new WatchUi.MenuItem("REFRESH LIST", "fetch index.json", :refreshPacks, {}));
    WatchUi.pushView(m, new AnfPackMenuDelegate(v), WatchUi.SLIDE_UP);
}

class AnfPackMenuDelegate extends WatchUi.Menu2InputDelegate {
    var mV as AnfView;

    function initialize(v as AnfView) {
        Menu2InputDelegate.initialize();
        mV = v;
    }

    function onSelect(item) {
        var id = item.getId();
        if (id == :refreshPacks) {
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            mV.fetchPackIndex(false);
            return;
        }
        var packs = mV.getPacks();
        var pack = null;
        if (BM_ON && id == :pair) {
            pack = { "code" => "TH+MY", "name" => "TH + MY" };
        } else if (id instanceof Number && id >= 0 && id < packs.size()) {
            pack = packs[id];
        }
        if (pack != null) {
            var view = new AnfPackDetailView(mV, pack);
            WatchUi.pushView(view, new AnfPackDetailDelegate(mV, pack, view), WatchUi.SLIDE_LEFT);
        }
    }
}

class AnfPackDetailView extends WatchUi.View {
    private var mV as AnfView;
    private var mPack as Dictionary;
    var mH as Number = 260;

    function initialize(v as AnfView, pack as Dictionary) {
        View.initialize();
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
        var name = mPack["name"] instanceof String ? (mPack["name"] as String) : code;
        var isActive = code.equals(mV.mPackCode);

        name = name.toUpper();
        if (code.equals("TH")) { name = "THAILAND"; }
        if (code.equals("MY")) { name = "MALAYSIA"; }
        // Same font as CONFIRM, inside the safe area of a round display.
        dc.setColor(nc(Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 21 / 100, Graphics.FONT_TINY, name,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        // Pack code & status details
        var statusLine;
        if (isActive && mV.mAps.size() > 0) {
            statusLine = "ACTIVE · " + mV.mAps.size().toString() + " AP · " + mV.mAs.size().toString() + " AS";
        } else if (isActive) {
            statusLine = "ACTIVE · NO DATA";
        } else {
            statusLine = "NOT LOADED";
        }
        dc.setColor(nc(isActive ? 0x55FF55 : 0xFFAA00), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 36 / 100, Graphics.FONT_XTINY, "CODE: " + code,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(nc(Graphics.COLOR_LT_GRAY), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 47 / 100, Graphics.FONT_XTINY, statusLine,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        var noteLine = isActive ? "Update airports + airspace" : ("Replaces " + mV.mPackCode + " data");
        if (code.equals("TH+MY")) { noteLine = "Thailand + Malaysia"; }
        dc.drawText(cx, mH * 57 / 100, Graphics.FONT_XTINY, noteLine,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(nc(0x888888), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, mH * 66 / 100, Graphics.FONT_XTINY, "Requires phone BT",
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
        if (mV.mUsbSync != null) {
            mV.mUsbSync.start(mPack["code"]);
        } else {
            mV.selectPack(mPack, true);
        }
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
