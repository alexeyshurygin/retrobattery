import Toybox.Lang;
import Toybox.Test;

(:test)
function testAlignedComparison(logger) {
    var garmin = new EnergyLog(true);
    var model = new EnergyLog(false);
    Test.assert(Comparison.latest(model,30000).equals("--"));
    Test.assert(Comparison.gap(garmin,model,100)[1] == null);
    for (var i = 52; i <= 100; ++i) {
        if (i == 52) {
            garmin.measured(i,100,50,i*300);
            model.put(i,1000,25,i*300);
        } else if (i != 99 && i != 100) {
            garmin.measured(i,70,0,i*300);
        }
    }
    model.put(96,7360,5,28800);
    model.put(97,6100,22,29100);
    model.put(98,4000,35,29400);
    Test.assert(model.anchor(22,29400));
    model.put(99,1200,55,29700);
    // Only slots 96 and 97 qualify. Slot 52 is outside the window,
    // slot 98 is an adjustment, and slot 99 has no matching Garmin sample.
    var result = Comparison.gap(garmin,model,100);
    Test.assertEqual(2,result[0]);
    Test.assertEqual(6,result[1]);
    Test.assert(Comparison.latest(model,30000).equals("12"));
    Test.assert(Comparison.latest(garmin,30000).equals("70"));
    Test.assert(Comparison.latest(model,31500).equals("--"));
    Test.assert(Comparison.latest(model,29699).equals("--"));
    Test.assert(Comparison.gap(garmin,model,147)[1] == null);
    return true;
}

(:test)
function testSameReadingAndWarmup(logger) {
    var garmin = new EnergyLog(true);
    var model = new EnergyLog(false);
    for (var i = 101; i < 104; ++i) {
        model.put(i,0,0,i*300);
        garmin.measured(i,0,0,i*300);
        var gap = Comparison.gap(garmin,model,i);
        if (i < 103) {
            Test.assert(gap[1] == null);
            Test.assert(Comparison.latest(model,i*300).equals("--"));
        } else {
            Test.assertEqual(3,gap[0]);
            Test.assertEqual(0,gap[1]);
            Test.assert(Comparison.latest(model,i*300).equals("0"));
        }
    }
    return true;
}
