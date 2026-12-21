// Two independent USB slots. Each descriptor contains the storage prefix,
// country code, issue date, airport count and airspace count. A spare prefix
// holds the incoming pack until its single manifest update succeeds.
import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.WatchUi;

function anfInitPacks(v) as Void {
    v.mUsbSync = new AnfUsbSync(v);
    v.mUsbSync.restore();
}

class AnfUsbSync {
    private var mV;
    private var mSlot = "";
    private var mBusy = false;
    private var mIndex = 0;
    private var mSlots = [null, null];
    private var mRows = [null, null];
    private var mCountry = "";
    private var mSetting = "";

    function initialize(v) {
        mV = v;
    }

    private function phoneSetting() {
        var s = Application.Properties.getValue("pack");
        return s instanceof String ? s.toUpper() : "";
    }

    function code(i) as String {
        return mSlots[i] == null ? "" : mSlots[i][1];
    }

    function primaryCode() as String {
        return mSlots[0] != null ? code(0) : code(1);
    }

    function counts(i) as String {
        return mSlots[i][3].toString() + " AP · " + mSlots[i][4].toString() + " AS";
    }

    function label(i) as String {
        return mSlots[i] == null ? "EMPTY" : code(i) + " · " + mSlots[i][3].toString() + " AP";
    }

    function restore() as Void {
        var saved = Application.Storage.getValue("usbSlots");
        mSetting = phoneSetting();
        if (saved instanceof Array && saved.size() == 3) {
            mSetting = saved[2];
            var damaged = false;
            for (var i = 0; i < 2; i++) {
                if (saved[i] == null) { continue; }
                var rows = readRows(saved[i]);
                if (rows == null) { damaged = true; continue; }
                mSlots[i] = saved[i];
                mRows[i] = rows;
            }
            combine(mSlots, mRows, false);
            if (damaged) { mV.mStatus = "DATA ERR: sync again"; }
            return;
        }
        // Keep a pre-slot installation as slot 1 without copying its rows.
        var old = Application.Storage.getValue("usbActive");
        if (old instanceof Array && old.size() == 4) {
            var prefix = old[0];
            var slot = [prefix, old[1], old[2], Application.Storage.getValue(prefix + "n"),
                Application.Storage.getValue(prefix + "ns")];
            var legacy = readRows(slot);
            if (legacy != null) {
                mSlots[0] = slot;
                mRows[0] = legacy;
                mSetting = old[3];
                combine(mSlots, mRows, false);
            } else { mV.mStatus = "DATA ERR: sync again"; }
            return;
        }
        mV.loadStore();
        if (mV.mAps.size() > 0) {
            mSlots[0] = ["", mV.mPackCode, mV.mStamp, mV.mAps.size(), mV.mAs.size()];
            mRows[0] = [mV.mAps, mV.mAs];
        }
    }

    // Route updates can resend the phone's default pack. Only handle changes.
    function settingChanged(selection) as Void {
        if (selection.equals(mSetting) || selection.length() < 2 || selection.length() > 4) { return; }
        if (selection.equals(code(0)) || selection.equals(code(1))) { mSetting = selection; return; }
        start(0, selection);
    }

    private function notifyUser(msg) as Void {
        mV.mStatus = msg;
        if (WatchUi has :showToast) { WatchUi.showToast(msg, {}); }
        WatchUi.requestUpdate();
    }

    function start(index, selection) as Void {
        if (mBusy) { notifyUser("SYNC IN PROGRESS"); return; }
        if (selection.equals(code(1 - index))) { notifyUser("ALREADY LOADED"); return; }
        mBusy = true;
        mIndex = index;
        mCountry = selection;
        for (var i = 1; i <= 3; i++) {
            var candidate = "u" + i;
            if ((mSlots[0] == null || !candidate.equals(mSlots[0][0])) &&
                (mSlots[1] == null || !candidate.equals(mSlots[1][0]))) {
                mSlot = candidate;
                break;
            }
        }
        try {
            clearSlot(mSlot);
            requestCountry();
        } catch (ex) {
            failSync("START ERR");
        }
    }

    private function requestCountry() as Void {
        notifyUser("SYNC " + mCountry + "...");
        Communications.makeWebRequest(anfPackUrlForCode(mV.getPacks(), mCountry), null,
            { :method => Communications.HTTP_REQUEST_METHOD_GET,
              :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
            method(:onCountry));
    }

    private function clearSlot(slot) as Void {
        var n = Application.Storage.getValue(slot + "n");
        var ns = Application.Storage.getValue(slot + "ns");
        if (n instanceof Number) {
            for (var i = 0; i < n; i++) { Application.Storage.deleteValue(slot + "a" + i); }
        }
        if (ns instanceof Number) {
            for (var k = 0; k < ns; k++) { Application.Storage.deleteValue(slot + "s" + k); }
        }
        Application.Storage.deleteValue(slot + "n");
        Application.Storage.deleteValue(slot + "ns");
    }

    private function failSync(reason) as Void {
        mBusy = false;
        try { clearSlot(mSlot); } catch (ignored) {}
        notifyUser(mCountry + " " + reason);
    }

    private function dateKey(stamp) {
        if (!(stamp instanceof String) || stamp.length() < 10 ||
            !stamp.substring(4, 5).equals("-") || !stamp.substring(7, 8).equals("-")) { return null; }
        return (stamp.substring(0, 4) + stamp.substring(5, 7) + stamp.substring(8, 10)).toNumber();
    }

    private function stage(data) as Boolean {
        var aps = data["ap"];
        var zones = data["as"];
        if (!(aps instanceof Array) || aps.size() == 0 || !(zones instanceof Array) ||
            dateKey(data["v"]) == null) { return false; }
        Application.Storage.setValue(mSlot + "n", aps.size());
        Application.Storage.setValue(mSlot + "ns", zones.size());
        for (var i = 0; i < aps.size(); i++) {
            var a = aps[i];
            if (!(a instanceof Array) || a.size() < 6 || !(a[0] instanceof String) ||
                a[0].length() == 0 || !(a[5] instanceof Array) ||
                a[2] == null || a[3] == null || a[2].abs() > 90 || a[3].abs() > 180) { return false; }
            Application.Storage.setValue(mSlot + "a" + i, a);
        }
        for (var j = 0; j < zones.size(); j++) {
            var z = zones[j];
            if (!(z instanceof Array) || z.size() < 5 || !(z[3] instanceof String) ||
                !(z[4] instanceof Array)) { return false; }
            var n = z[4].size();
            if (!((z[3].equals("C") && n >= 3) || (z[3].equals("S") && n >= 5) ||
                (z[3].equals("P") && n >= 6 && n % 2 == 0))) { return false; }
            Application.Storage.setValue(mSlot + "s" + j, z);
        }
        return true;
    }

    private function readRows(meta) {
        var aps = [];
        var zones = [];
        if (!(meta[3] instanceof Number) || !(meta[4] instanceof Number) || meta[3] < 1) { return null; }
        for (var i = 0; i < meta[3]; i++) {
            var ap = Application.Storage.getValue(meta[0] + "a" + i);
            if (!(ap instanceof Array)) { return null; }
            aps.add(ap);
        }
        for (var k = 0; k < meta[4]; k++) {
            var zone = Application.Storage.getValue(meta[0] + "s" + k);
            if (!(zone instanceof Array)) { return null; }
            zones.add(zone);
        }
        return [aps, zones];
    }

    // Share the underlying records with the combined map and ICAO lists.
    private function combine(slots, rows, save) as Void {
        var aps = [];
        var zones = [];
        var seen = {};
        var stamp = null;
        var oldest = null;
        var codes = "";
        for (var i = 0; i < 2; i++) {
            if (slots[i] == null) { continue; }
            if (codes.length() > 0) { codes += "+"; }
            codes += slots[i][1];
            var key = dateKey(slots[i][2]);
            if (key != null && (oldest == null || key < oldest)) {
                oldest = key;
                stamp = slots[i][2];
            }
            var airports = rows[i][0];
            for (var j = 0; j < airports.size(); j++) {
                var a = airports[j];
                if (seen[a[0]] != null) { continue; }
                seen[a[0]] = true;
                aps.add(a);
            }
            var airspaces = rows[i][1];
            for (var k = 0; k < airspaces.size(); k++) { zones.add(airspaces[k]); }
        }
        if (save) {
            var setting = phoneSetting();
            Application.Storage.setValue("usbSlots", [slots[0], slots[1], setting]);
            mSetting = setting;
        }
        mSlots = slots;
        mRows = rows;
        mV.mAps = aps;
        mV.mAs = zones;
        mV.mPackCode = codes;
        mV.mStamp = stamp;
    }

    private function replaceSlot(index, meta, data) as Void {
        var old = mSlots[index];
        var slots = [mSlots[0], mSlots[1]];
        var rows = [mRows[0], mRows[1]];
        slots[index] = meta;
        rows[index] = data;
        combine(slots, rows, true);
        // An interrupted cleanup must never remove the newly active pack.
        if (old != null) {
            try { clearSlot(old[0]); } catch (ignored) {}
        }
    }

    function removePack(index, expected) as Void {
        if (mBusy || mSlots[1 - index] == null || !code(index).equals(expected)) { return; }
        try { replaceSlot(index, null, null); }
        catch (ex) { notifyUser("REMOVE ERR"); return; }
        mV.afterPackChange();
    }

    function onCountry(status as Number, data as Dictionary or String or Null) as Void {
        if (!mBusy) { return; }
        if (status != 200 || !(data instanceof Dictionary)) {
            failSync("SYNC ERR " + status);
            return;
        }
        try {
            if (!stage(data)) { failSync("BAD PACK"); return; }
            var meta = [mSlot, mCountry, data["v"], data["ap"].size(), data["as"].size()];
            replaceSlot(mIndex, meta, [data["ap"], data["as"]]);
        } catch (ex) {
            failSync("SYNC ERR");
            return;
        }
        mBusy = false;
        mV.afterPackChange();
    }
}
