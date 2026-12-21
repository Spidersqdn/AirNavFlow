// USB watch builds only. One active manifest points to a complete data set.
// Store rows individually, as in the original single-country storage layout.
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
    private var mSelection = "";
    private var mCountry = "";
    private var mSetting = "";
    private var mN = 0;
    private var mNs = 0;
    private var mStamp = null;
    private var mDateKey = 0;
    private var mSeen = {};

    function initialize(v) {
        mV = v;
    }

    private function phoneSetting() {
        var s = Application.Properties.getValue("pack");
        return s instanceof String ? s.toUpper() : "";
    }

    function restore() as Void {
        var meta = Application.Storage.getValue("usbActive");
        if (meta instanceof Array && meta.size() == 4) {
            mSetting = meta[3];
            if (!readSlot(meta)) { mV.mStatus = "DATA ERR: sync again"; }
        } else {
            // Existing installs keep their original a0... / s0... rows until
            // the first successful sync. Do not relabel them on startup.
            mV.loadStore();
            mSetting = phoneSetting();
            if (mV.mAps.size() == 0 && mSetting.length() >= 2 && mSetting.length() <= 4) {
                mV.mPackCode = mSetting;
            }
        }
    }

    // A route-only .SET update can resend the default TH property.
    function settingChanged(code) as Void {
        if (code.equals(mSetting) || code.length() < 2 || code.length() > 4) { return; }
        if (code.equals(mV.mPackCode)) { mSetting = code; return; }
        start(code);
    }

    private function notifyUser(msg) as Void {
        mV.mStatus = msg;
        if (WatchUi has :showToast) { WatchUi.showToast(msg, {}); }
        WatchUi.requestUpdate();
    }

    function start(selection) as Void {
        if (mBusy) { notifyUser("SYNC IN PROGRESS"); return; }
        mBusy = true;
        mSelection = selection;
        mCountry = selection.equals("TH+MY") ? "TH" : selection;
        mN = 0;
        mNs = 0;
        mSeen = {};
        mStamp = null;
        var active = Application.Storage.getValue("usbActive");
        mSlot = active instanceof Array && active[0].equals("u1") ? "u2" : "u1";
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
        mSeen = {};
        try { clearSlot(mSlot); } catch (ignored) {}
        notifyUser(mCountry + " " + reason);
    }

    private function stage(data) as Boolean {
        var aps = data["ap"];
        var zones = data["as"];
        var stamp = data["v"];
        if (!(aps instanceof Array) || aps.size() == 0 || !(zones instanceof Array) ||
            !(stamp instanceof String) || stamp.length() < 10) { return false; }
        // Compare YYYYMMDD as a number on devices below CIQ 5.
        var key = (stamp.substring(0, 4) + stamp.substring(5, 7) + stamp.substring(8, 10)).toNumber();
        if (key == null || !stamp.substring(4, 5).equals("-") || !stamp.substring(7, 8).equals("-")) { return false; }
        if (mStamp == null || key < mDateKey) { mStamp = stamp; mDateKey = key; }
        // Record the upper bounds before writing, for cleanup after interruption.
        Application.Storage.setValue(mSlot + "n", mN + aps.size());
        Application.Storage.setValue(mSlot + "ns", mNs + zones.size());
        var previousN = mN;
        for (var i = 0; i < aps.size(); i++) {
            var a = aps[i];
            if (!(a instanceof Array) || a.size() < 6 || !(a[0] instanceof String) ||
                a[0].length() == 0 || !(a[5] instanceof Array) ||
                a[2] == null || a[3] == null || a[2].abs() > 90 || a[3].abs() > 180) { return false; }
            if (mSeen[a[0]] != null) { continue; }
            mSeen[a[0]] = true;
            Application.Storage.setValue(mSlot + "a" + mN, a);
            mN++;
        }
        if (mN == previousN) { return false; }
        for (var j = 0; j < zones.size(); j++) {
            var z = zones[j];
            if (!(z instanceof Array) || z.size() < 5 || !(z[3] instanceof String) ||
                !(z[4] instanceof Array)) { return false; }
            var n = z[4].size();
            if (!((z[3].equals("C") && n >= 3) || (z[3].equals("S") && n >= 5) ||
                (z[3].equals("P") && n >= 6 && n % 2 == 0))) { return false; }
            Application.Storage.setValue(mSlot + "s" + mNs, z);
            mNs++;
        }
        Application.Storage.setValue(mSlot + "n", mN);
        return true;
    }

    private function readSlot(meta) as Boolean {
        var slot = meta[0];
        var n = Application.Storage.getValue(slot + "n");
        var ns = Application.Storage.getValue(slot + "ns");
        if (!(n instanceof Number) || n < 1 || !(ns instanceof Number)) { return false; }
        var aps = [];
        var zones = [];
        for (var i = 0; i < n; i++) {
            var a = Application.Storage.getValue(slot + "a" + i);
            if (!(a instanceof Array)) { return false; }
            aps.add(a);
        }
        for (var k = 0; k < ns; k++) {
            var z = Application.Storage.getValue(slot + "s" + k);
            if (!(z instanceof Array)) { return false; }
            zones.add(z);
        }
        if (mBusy) { Application.Storage.setValue("usbActive", meta); }
        mV.mAps = aps;
        mV.mAs = zones;
        mV.mPackCode = meta[1];
        mV.mStamp = meta[2];
        mSetting = meta[3];
        return true;
    }

    function onCountry(status as Number, data as Dictionary or String or Null) as Void {
        if (!mBusy) { return; }
        if (status != 200 || !(data instanceof Dictionary)) {
            failSync("SYNC ERR " + status);
            return;
        }
        var old = Application.Storage.getValue("usbActive");
        try {
            if (!stage(data)) { failSync("BAD PACK"); return; }
            if (mSelection.equals("TH+MY") && mCountry.equals("TH")) {
                mCountry = "MY";
                requestCountry();
                return;
            }
            mSeen = {};
            // Drop the decoded response before reading the combined rows.
            data.remove("ap");
            data.remove("as");
            var meta = [mSlot, mSelection, mStamp, phoneSetting()];
            if (!readSlot(meta)) { failSync("READ ERR"); return; }
        } catch (ex) {
            failSync("SYNC ERR");
            return;
        }
        mBusy = false;
        // The new pointer is durable. Cleanup failures must never delete it.
        try {
            if (old instanceof Array) { clearSlot(old[0]); }
            else { clearSlot(""); }
        } catch (ignored) {}
        mV.afterPackChange();
    }
}
