import Toybox.Test;
import Toybox.WatchUi;

(:test)
class PickerHarness extends PickerDelegate {
    var picker;
    function initialize(view) {
        PickerDelegate.initialize(view);
        picker = view;
    }
    function down(key) { return picker.press(direction(key)); }
    function up(key) { return picker.release(direction(key)); }
    function ticks(count) {
        for (var i = 0; i < count; ++i) { picker.repeatTick(); }
    }
}

(:test)
function testTapAndRelease(logger) {
    var log = new EnergyLog(false);
    log.put(17,5000,12,5100);
    var edit = new NumberPicker(log,true);
    var control = new PickerHarness(edit);
    var up = WatchUi.KEY_UP;
    var down = WatchUi.KEY_DOWN;
    Test.assert(control.down(up));
    control.ticks(5);
    Test.assertEqual(51,edit.value);
    Test.assert(control.up(up));
    // A page callback for the same press must not add a second point.
    control.onPreviousPage();
    control.ticks(20);
    Test.assertEqual(51,edit.value);
    control.down(up);
    control.up(up);
    Test.assertEqual(52,edit.value);
    control.down(down);
    control.onNextPage();
    control.up(down);
    Test.assertEqual(51,edit.value);
    Test.assertEqual(5000,log.score(17));
    Test.assert(!control.down(WatchUi.KEY_ENTER));
    var rest = new NumberPicker(log,false);
    var other = new PickerHarness(rest);
    Test.assert(!other.down(up));
    other.onPreviousPage();
    other.onMenu();
    Test.assertEqual(0,rest.value);
    return true;
}

(:test)
function testHeldKeysAccelerate(logger) {
    var log = new EnergyLog(false);
    log.put(17,5000,12,5100);
    var edit = new NumberPicker(log,true);
    var control = new PickerHarness(edit);
    var up = WatchUi.KEY_UP;
    var down = WatchUi.KEY_DOWN;
    var menu = WatchUi.KEY_MENU;
    control.down(up);
    control.ticks(6);
    Test.assertEqual(52,edit.value);
    control.onMenu();
    control.down(menu);
    control.down(up);
    Test.assertEqual(52,edit.value);
    control.ticks(12);
    var after18 = edit.value;
    control.ticks(12);
    var after30 = edit.value;
    Test.assert(after30-after18 > after18-52);
    control.ticks(12);
    Test.assert(edit.value-after30 > after30-after18);
    control.up(menu);
    var stopped = edit.value;
    control.ticks(20);
    Test.assertEqual(stopped,edit.value);
    control.down(up);
    control.ticks(80);
    Test.assertEqual(100,edit.value);
    control.down(down);
    // The previous key's late release does not stop the new direction.
    control.up(up);
    control.ticks(90);
    Test.assertEqual(0,edit.value);
    control.up(down);
    control.down(up);
    control.ticks(12);
    edit.onHide();
    stopped = edit.value;
    control.ticks(20);
    Test.assertEqual(stopped,edit.value);
    control.down(down);
    control.onBack();
    control.ticks(20);
    Test.assertEqual(stopped-1,edit.value);
    Test.assertEqual(5000,log.score(17));
    return true;
}
