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

(:test)
function testSleepPairsAcrossMidnight(logger) {
    var model = new EnergyLog(false);
    var garmin = new EnergyLog(true);
    var midnight = 4*Energy.DAY;
    var start = midnight-12;
    var end = midnight+84;
    for (var i = start-3; i <= end+3; ++i) {
        // A missing first or last sample moves BOTH readings inward.
        if (i != start) { garmin.measured(i, i-start+1, 5, i*300); }
        if (i != end-1) { model.put(i,(100-(i-start))*100,5,i*300); }
    }
    var overnight = new SleepComparison(garmin,model,(end+4)*300,7*3600+1200);
    Test.assertEqual(96,overnight.possible);
    Test.assertEqual(94,overnight.pairs);
    Test.assertEqual(start+1,overnight.first);
    Test.assertEqual(end-2,overnight.last);
    Test.assertEqual("+93",overnight.column(garmin)[2]);
    Test.assertEqual("-93",overnight.column(model)[2]);
    var partial = new SleepComparison(garmin,model,midnight*300+30,30);
    Test.assertEqual(12,partial.possible);
    Test.assertEqual(11,partial.pairs);
    Test.assertEqual(midnight-1,partial.last);
    Test.assertEqual("23:00",Comparison.clock(model.bed));
    Test.assertEqual("07:00",Comparison.clock(model.wake));
    Test.assertEqual(0,model.correctedAt);
    model.version = 2;
    Test.assertEqual(0,new SleepComparison(garmin,model,end*300,7*3600).pairs);
    Test.assertEqual(0,Comparison.gap(garmin,model,end)[0]);
    Test.assertEqual("--",Comparison.latest(model,(end+4)*300));
    return true;
}

(:test)
function testSleepSkipsManualJump(logger) {
    var model = new EnergyLog(false);
    var garmin = new EnergyLog(true);
    var start = 3*Energy.DAY+96;
    model.bed = 8*3600;
    model.wake = 16*3600;
    for (var i = start; i < start+12; ++i) {
        garmin.measured(i,65,2,i*300);
        model.put(i,3500,2,i*300);
        if (i == start+8) { Test.assert(model.anchor(80,i*300)); }
    }
    var view = new ComparisonView();
    var buttons = new ComparisonDelegate(view);
    Test.assert(!view.sleep && buttons.onSelect() && view.sleep);
    var summary = new SleepComparison(garmin,model,(start+12)*300,9*3600);
    Test.assert(summary.edited);
    Test.assertEqual(3,summary.pairs);
    Test.assertEqual("0",summary.column(model)[2]);
    var single = new SleepComparison(garmin,model,(start+10)*300,8*3600+3000);
    Test.assertEqual(1,single.pairs);
    Test.assertEqual("--",single.column(garmin)[2]);
    Test.assert(buttons.onSelect() && !view.sleep);
    Test.assertEqual((start+8)*300,model.correctedAt);
    return true;
}
