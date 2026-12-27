// Two independent slots shared by the USB and Store builds. Each descriptor contains the storage prefix,
// country code, issue date, airport count and airspace count. A spare prefix
// holds the incoming pack until its single manifest update succeeds.
import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

function anfInitPacks(v) as Void {
    v.mUsbSync = new AnfUsbSync(v);
    v.mUsbSync.restore();
}

class AnfUsbSync {
    private var mV;
    private var mSlot = "";
    private var mBusy = false;
    private var mBusyAt = null;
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

    function isBusy() as Boolean {
        return mBusy;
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

    private function discardLegacy() as Void {
        mV.mAps = [];
        mV.mAs = [];
        mV.mStatus = "DATA ERR: sync again";
    }

    function restore() as Void {
        try { restoreSafe(); }
        catch (ex) { discardLegacy(); }
    }

    private function restoreSafe() as Void {
        var saved = Application.Storage.getValue("usbSlots");
        mSetting = phoneSetting();
        if (saved instanceof Array && saved.size() == 3) {
            // The third entry is a phone setting, independent of the two slot arrays.
            var setting = saved[2];
            if (setting instanceof String) { mSetting = setting; }
            var damaged = false;
            for (var i = 0; i < 2; i++) {
                var meta = saved[i];
                if (meta == null) { continue; }
                if (!(meta instanceof Array)) { damaged = true; continue; }
                var rows = null;
                try { rows = readRows(meta); } catch (ex) { damaged = true; }
                if (i == 1 && rows != null && mSlots[0] != null &&
                    (meta[0].equals(mSlots[0][0]) || meta[1].equals(code(0)))) {
                    rows = null;
                }
                if (rows == null) { damaged = true; continue; }
                mSlots[i] = meta;
                mRows[i] = rows;
            }
            combine(mSlots, mRows, false);
            if (damaged) { mV.mStatus = "DATA ERR: sync again"; }
            return;
        }
        // Keep a pre-slot installation as slot 1 without copying its rows.
        var old = Application.Storage.getValue("usbActive");
        if (old instanceof Array && old.size() == 4 && old[0] instanceof String) {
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
        if (mV.mAps.size() == 0) { mV.mAs = []; return; }
        // Older builds could overwrite the label with the phone default.
        // Only repair a TH/MY label when every ICAO prefix agrees.
        var thai = true;
        var malaysia = true;
        for (var j = 0; j < mV.mAps.size(); j++) {
            var a = mV.mAps[j];
            if (!validAirport(a)) { discardLegacy(); return; }
            var p = a[0].substring(0, 2);
            if (!p.equals("VT")) { thai = false; }
            if (!p.equals("WM") && !p.equals("WB")) { malaysia = false; }
        }
        for (var k = 0; k < mV.mAs.size(); k++) {
            if (!validZone(mV.mAs[k])) { discardLegacy(); return; }
        }
        if (thai && mV.mPackCode.equals("MY")) { mV.mPackCode = "TH"; }
        if (malaysia && mV.mPackCode.equals("TH")) { mV.mPackCode = "MY"; }
        mSlots[0] = ["", mV.mPackCode, mV.mStamp, mV.mAps.size(), mV.mAs.size()];
        mRows[0] = [mV.mAps, mV.mAs];
    }

    // Route updates can resend the phone's default pack. Only handle changes.
    function settingChanged(selection) as Void {
        if (selection.equals(mSetting) || selection.length() < 2 || selection.length() > 4) { return; }
        if (selection.equals("MY") || selection.equals("SG")) { selection = "MS"; }
        if (selection.equals(code(0)) || selection.equals(code(1))) { mSetting = selection; return; }
        start(0, selection);
    }

    private function notifyUser(msg) as Void {
        mV.mStatus = msg;
        if (WatchUi has :showToast) { WatchUi.showToast(msg, {}); }
        WatchUi.requestUpdate();
    }

    function start(index, selection) as Void {
        var now = System.getTimer();
        if (mBusy && anfRecentMs(now, mBusyAt, 90000)) { notifyUser("SYNC IN PROGRESS"); return; }
        if (selection.equals(code(1 - index))) { notifyUser("ALREADY LOADED"); return; }
        if (selection.equals("MY") || selection.equals("SG")) { selection = "MS"; }
        if (selection.equals(code(1 - index))) { notifyUser("ALREADY LOADED"); return; }
        mBusy = true;
        mBusyAt = now;
        mIndex = index;
        mCountry = selection;
        mV.releaseBase();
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
        mBusyAt = null;
        try { clearSlot(mSlot); } catch (ignored) {}
        notifyUser(mCountry + " " + reason);
    }

    private function dateKey(stamp) {
        if (!(stamp instanceof String) || stamp.length() < 10 ||
            !stamp.substring(4, 5).equals("-") || !stamp.substring(7, 8).equals("-")) { return null; }
        return (stamp.substring(0, 4) + stamp.substring(5, 7) + stamp.substring(8, 10)).toNumber();
    }

    // Both the network response and cached rows feed drawing and INFO.
    private function numeric(x) as Boolean {
        return x instanceof Number || x instanceof Float || x instanceof Double || x instanceof Long;
    }

    private function point(lat, lon) as Boolean {
        return numeric(lat) && numeric(lon) && lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180;
    }

    private function validAirport(a) as Boolean {
        if (!(a instanceof Array) || a.size() < 6 || !(a[0] instanceof String) ||
            a[0].length() != 4 || !(a[1] instanceof String) || !point(a[2], a[3]) ||
            !numeric(a[4]) || !(a[5] instanceof Array)) { return false; }
        var info = a[5];
        for (var i = 0; i < info.size(); i++) {
            var row = info[i];
            if (!(row instanceof Array) || row.size() < 2 || !(row[0] instanceof String) ||
                !(row[1] instanceof String)) { return false; }
        }
        return true;
    }

    private function validZone(z) as Boolean {
        if (!(z instanceof Array) || z.size() < 5 || !(z[0] instanceof String) ||
            !(z[1] instanceof String) || !(z[2] instanceof String) ||
            !(z[3] instanceof String) || !(z[4] instanceof Array)) { return false; }
        var d = z[4];
        if (z[3].equals("P")) {
            if (d.size() < 6 || d.size() % 2 != 0) { return false; }
            for (var i = 0; i < d.size(); i += 2) {
                if (!point(d[i], d[i + 1])) { return false; }
            }
            return true;
        }
        if (d.size() < 3 || !point(d[0], d[1]) || !numeric(d[2]) || d[2] <= 0) { return false; }
        if (z[3].equals("C")) { return d.size() == 3; }
        return z[3].equals("S") && d.size() == 5 && numeric(d[3]) && numeric(d[4]) &&
            d[3] >= 0 && d[3] <= 360 && d[4] >= 0 && d[4] <= 360;
    }

    private function stage(data) as Boolean {
        var aps = data["ap"];
        var zones = data["as"];
        if (!(aps instanceof Array) || aps.size() == 0 || !(zones instanceof Array) ||
            dateKey(data["v"]) == null) { return false; }
        for (var i = 0; i < aps.size(); i++) {
            if (!validAirport(aps[i])) { return false; }
        }
        for (var j = 0; j < zones.size(); j++) {
            if (!validZone(zones[j])) { return false; }
        }
        Application.Storage.setValue(mSlot + "n", aps.size());
        Application.Storage.setValue(mSlot + "ns", zones.size());
        for (var i = 0; i < aps.size(); i++) {
            Application.Storage.setValue(mSlot + "a" + i, aps[i]);
        }
        for (var j = 0; j < zones.size(); j++) {
            Application.Storage.setValue(mSlot + "s" + j, zones[j]);
        }
        return true;
    }

    private function readRows(meta) {
        var aps = [];
        var zones = [];
        if (!(meta instanceof Array) || meta.size() != 5 || !(meta[0] instanceof String) ||
            !(meta[1] instanceof String) || meta[1].length() < 2 ||
            !(meta[3] instanceof Number) || !(meta[4] instanceof Number) ||
            meta[3] < 1 || meta[4] < 0) { return null; }
        var prefix = meta[0];
        if (!prefix.equals("") && !prefix.equals("u1") && !prefix.equals("u2") && !prefix.equals("u3")) {
            return null;
        }
        for (var i = 0; i < meta[3]; i++) {
            var ap = Application.Storage.getValue(meta[0] + "a" + i);
            if (!validAirport(ap)) { return null; }
            aps.add(ap);
        }
        for (var k = 0; k < meta[4]; k++) {
            var zone = Application.Storage.getValue(meta[0] + "s" + k);
            if (!validZone(zone)) { return null; }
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
        var retired = null;
        if (meta != null && meta[1].equals("MS") && slots[1 - index] != null &&
            (slots[1 - index][1].equals("MY") || slots[1 - index][1].equals("SG"))) {
            retired = slots[1 - index];
            slots[1 - index] = null;
            rows[1 - index] = null;
        }
        combine(slots, rows, true);
        if (retired != null) {
            try { clearSlot(retired[0]); } catch (ignored) {}
        }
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
        mBusyAt = null;
        mV.afterPackChange();
    }
}
