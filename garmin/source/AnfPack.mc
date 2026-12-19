// Country pack catalogue and selector (Hold UP > PACK) for multi-country Garmin builds.
// Keeps one active pack in Application.Storage at a time to stay within Connect IQ RAM/Storage limits.
import Toybox.Application;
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
    var m = new WatchUi.Menu2({ :title => "COUNTRY PACK" });
    for (var i = 0; i < packs.size(); i++) {
        var p = packs[i];
        var code = p["code"] as String;
        var name = p["name"] instanceof String ? (p["name"] as String) : code;
        var sub = code.equals(v.mPackCode) ? (name + " (ACTIVE)") : name;
        m.addItem(new WatchUi.MenuItem(code, sub, i, {}));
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
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == :refreshPacks) {
            mV.fetchPackIndex(false);
            return;
        }
        var packs = mV.getPacks();
        if (id instanceof Number && id >= 0 && id < packs.size()) {
            mV.selectPack(packs[id], true);
        }
    }
}
