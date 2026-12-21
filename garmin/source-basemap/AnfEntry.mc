import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// USB builds use the device's standard button/touch picker and accept/cancel flow.
const ICAO_CHARS = "ZYXWVUTSRQPONMLKJIHGFEDCBA";

class AnfDigitFactory extends WatchUi.PickerFactory {
    function initialize() {
        PickerFactory.initialize();
    }

    function getSize() as Number {
        return 10;
    }

    function getValue(index as Number) as Object or Null {
        return index;
    }

    function getDrawable(index as Number, selected as Boolean) as WatchUi.Drawable or Null {
        return new WatchUi.Text({
            :text => index.toString(),
            :color => Graphics.COLOR_WHITE,
            :font => Graphics.FONT_NUMBER_MEDIUM,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
    }
}

function anfCodePicker(v) as Void {
    var f = new AnfDigitFactory();
    var last = Application.Storage.getValue("routeCode");
    var defs = [0, 0, 0, 0];
    if (last instanceof String && last.length() == 4) {
        for (var i = 0; i < 4; i++) {
            var d = last.substring(i, i + 1).toNumber();
            defs[i] = d == null ? 0 : d;
        }
    }
    var p = new WatchUi.Picker({
        :title => new WatchUi.Text({ :text => "ROUTE CODE", :color => Graphics.COLOR_WHITE,
                                     :locX => WatchUi.LAYOUT_HALIGN_CENTER, :locY => WatchUi.LAYOUT_VALIGN_BOTTOM }),
        :pattern => [f, f, f, f],
        :defaults => defs
    });
    WatchUi.pushView(p, new AnfCodeDelegate(v), WatchUi.SLIDE_UP);
}

class AnfCodeDelegate extends WatchUi.PickerDelegate {
    var mV;

    function initialize(v) {
        PickerDelegate.initialize();
        mV = v;
    }

    function onAccept(values as Array) as Boolean {
        var code = "";
        for (var i = 0; i < values.size(); i++) { code += values[i].toString(); }
        if (code.length() != 4) { return true; }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        Application.Storage.setValue("routeCode", code);
        new AnfCodeFetch(mV).start(code);
        return true;
    }

    function onCancel() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }
}

class AnfLetterFactory extends WatchUi.PickerFactory {
    function initialize() {
        PickerFactory.initialize();
    }

    function getSize() as Number {
        return 26;
    }

    function getValue(index as Number) as Object or Null {
        return ICAO_CHARS.substring(index, index + 1);
    }

    function getDrawable(index as Number, selected as Boolean) as WatchUi.Drawable or Null {
        return new WatchUi.Text({
            :text => ICAO_CHARS.substring(index, index + 1),
            :color => Graphics.COLOR_WHITE,
            :font => Graphics.FONT_MEDIUM,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
    }
}

class AnfPrefixFactory extends WatchUi.PickerFactory {
    var mPrefixes as Array<String>;

    function initialize(prefixes as Array<String>) {
        PickerFactory.initialize();
        mPrefixes = prefixes;
    }

    function getSize() as Number {
        return mPrefixes.size();
    }

    function getValue(index as Number) as Object or Null {
        return mPrefixes[index];
    }

    function getDrawable(index as Number, selected as Boolean) as WatchUi.Drawable or Null {
        return new WatchUi.Text({
            :text => mPrefixes[index],
            :color => Graphics.COLOR_WHITE,
            :font => Graphics.FONT_MEDIUM,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
    }
}

function anfDirectIcaoPicker(v, forInfo as Boolean) as Void {
    var f = new AnfLetterFactory();
    var prefixes = anfIcaoPrefixes(v);
    var fixedPrefix = prefixes.size() == 1 ? prefixes[0] : null;
    var firstWheel;
    if (fixedPrefix != null) {
        firstWheel = new WatchUi.Text({
            :text => fixedPrefix,
            :color => Graphics.COLOR_WHITE,
            :font => Graphics.FONT_MEDIUM,
            :locX => WatchUi.LAYOUT_HALIGN_CENTER,
            :locY => WatchUi.LAYOUT_VALIGN_CENTER
        });
    } else {
        firstWheel = new AnfPrefixFactory(prefixes);
    }
    var last = Application.Storage.getValue("directIcao");
    var defs = [0, ICAO_CHARS.find("B"), ICAO_CHARS.find("D")];
    if (v.mAps.size() > 0) {
        var first = v.mAps[0][0] as String;
        if (first.length() == 4) {
            var p0 = prefixes.indexOf(first.substring(0, 2));
            var c1 = ICAO_CHARS.find(first.substring(2, 3));
            var c2 = ICAO_CHARS.find(first.substring(3, 4));
            if (p0 >= 0) { defs[0] = p0; }
            if (c1 != null) { defs[1] = c1; }
            if (c2 != null) { defs[2] = c2; }
        }
    }
    if (last instanceof String && last.length() == 4) {
        var lp = prefixes.indexOf(last.substring(0, 2));
        if (lp >= 0) {
            defs[0] = lp;
            var i1 = ICAO_CHARS.find(last.substring(2, 3));
            var i2 = ICAO_CHARS.find(last.substring(3, 4));
            if (i1 != null) { defs[1] = i1; }
            if (i2 != null) { defs[2] = i2; }
        }
    }
    var p = new WatchUi.Picker({
        :title => new WatchUi.Text({ :text => "AIRPORT ICAO", :color => Graphics.COLOR_WHITE,
                                     :locX => WatchUi.LAYOUT_HALIGN_CENTER, :locY => WatchUi.LAYOUT_VALIGN_BOTTOM }),
        :pattern => [firstWheel, f, f],
        :defaults => defs
    });
    WatchUi.pushView(p, new AnfIcaoDelegate(v, forInfo, fixedPrefix), WatchUi.SLIDE_UP);
}

class AnfIcaoDelegate extends WatchUi.PickerDelegate {
    var mV;
    var mForInfo as Boolean;
    var mFixedPrefix as String or Null;

    function initialize(v, forInfo as Boolean, fixedPrefix as String or Null) {
        PickerDelegate.initialize();
        mV = v;
        mForInfo = forInfo;
        mFixedPrefix = fixedPrefix;
    }

    function onAccept(values as Array) as Boolean {
        // Firmware may return a placeholder for the fixed prefix. Read
        // only the two editable suffix values when the prefix is fixed.
        var icao = mFixedPrefix != null ? mFixedPrefix : "";
        var start = mFixedPrefix != null && values.size() > 2 ? 1 : 0;
        for (var i = start; i < values.size(); i++) {
            if (values[i] != null) { icao += values[i].toString(); }
        }
        var found = null;
        for (var i = 0; i < mV.mAps.size(); i++) {
            if (mV.mAps[i][0].equals(icao)) {
                found = mV.mAps[i];
                break;
            }
        }
        if (found == null) {
            if (WatchUi has :showToast) { WatchUi.showToast(icao + " NOT FOUND", {}); }
            return true;
        }
        Application.Storage.setValue("directIcao", icao);
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (mForInfo) {
            mV.openAirportByIcao(icao);
            return true;
        }
        anfApplyDirect(mV, found, null);
        if (WatchUi has :showToast) { WatchUi.showToast("DIRECT " + icao, {}); }
        return true;
    }

    function onCancel() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }
}
