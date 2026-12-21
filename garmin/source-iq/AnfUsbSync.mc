import Toybox.Lang;

// The Store build leaves AnfView.mUsbSync null and uses selectPack()/sync().
// Monkey C resolves method names in shared code even behind BM_ON or null
// checks. Declare the USB-only interface without loading the USB store.
class AnfUsbSync {
    function code(slot) as String { return ""; }
    function primaryCode() as String { return ""; }
    function label(slot) as String { return ""; }
    function counts(slot) as String { return ""; }
    function settingChanged(selection) as Void {}
    function start(slot, selection) as Void {}
    function removePack(slot, expected) as Void {}
}
