import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;
import Toybox.System;

(:test)
function testSleepWindow(logger) {
    Test.assert(Energy.inWindow(23*3600,23*3600,7*3600));
    Test.assert(Energy.inWindow(0,23*3600,7*3600));
    Test.assert(!Energy.inWindow(7*3600,23*3600,7*3600));
    Test.assert(!Energy.inWindow(22*3600,23*3600,7*3600));
    Test.assert(Energy.inWindow(10*3600,8*3600,15*3600));
    Test.assert(!Energy.inWindow(1,0,0));
    return true;
}

(:test)
function testBalanceAndLimits(logger) {
    Test.assert(Energy.advance(5000,0,true) > Energy.advance(5000,0,false));
    Test.assert(Energy.advance(5000,0,false) > 5000);
    Test.assert(Energy.advance(5000,25,true) < 5000);
    Test.assert(Energy.advance(5000,70,false) < Energy.advance(5000,25,false));
    Test.assertEqual(0, Energy.advance(1,100,false));
    Test.assertEqual(10000, Energy.advance(9999,0,true));
    for (var load = 0; load <= 100; ++load) {
        var day = Energy.advance(5000,load,false);
        var night = Energy.advance(5000,load,true);
        Test.assert(day <= night);
        if (load > 0) {
            Test.assert(day <= Energy.advance(5000,load-1,false));
            Test.assert(night <= Energy.advance(5000,load-1,true));
        }
    }
    return true;
}

(:test)
function testNoSamplesAndWarmup(logger) {
    var log = new EnergyLog(false);
    Test.assert(!log.ready());
    Test.assert(log.score(-1) == null);
    log.estimate(100,0,0,0,30020);
    log.estimate(101,null,0,0,30302);
    log.estimate(102,255,0,0,30604);
    Test.assertEqual(-1,log.last);
    log.estimate(103,60,3600,0,30940);
    log.estimate(104,60,3900,0,31240);
    Test.assert(!log.ready());
    log.estimate(105,60,4200,0,31540);
    Test.assert(log.ready());
    Test.assert(log.score(105) > log.score(103));
    var saved = log.score(105);
    log.estimate(105,185,4200,0,31560);
    log.estimate(100,185,2400,0,30000);
    Test.assertEqual(saved, log.score(105));
    Test.assertEqual(3,log.observed);
    return true;
}

(:test)
function testGapsAndRestart(logger) {
    var log = new EnergyLog(false);
    log.estimate(10,154,15*3600,0,3100);
    log.estimate(13,154,15*3600,0,4000);
    Test.assert(log.score(11) == null);
    Test.assert(log.score(12) == null);
    Test.assertEqual(0, log.totals(10,13)[1]);
    log.estimate(100,60,3600,0,30000);
    Test.assertEqual(1, log.observed);
    var start = Energy.initial(3600,log.bed,log.wake);
    Test.assertEqual(Energy.advance(start,0,true),log.score(100));
    log.estimate(800,60,3600,0,240100);
    Test.assert(log.score(100) == null);
    Test.assert(log.score(800-Energy.DAY+1) == null);
    return true;
}

(:test)
function testNativeAndStress(logger) {
    var log = new EnergyLog(true);
    log.measured(51,255,40,15302);
    log.measured(51,-1,40,15303);
    Test.assert(!log.ready());
    log.measured(51,0,-1,15306);
    Test.assert(log.ready());
    Test.assertEqual(0,log.score(51));
    Test.assert(log.loadAt(51)==null);
    log.measured(51,81,0,15320);
    log.measured(51,7,10,15309);
    Test.assertEqual(8100,log.score(51));
    Test.assertEqual(0,log.loadAt(51));
    log.measured(52,100,100,15610);
    log.measured(53,75,40,15900);
    Test.assertEqual(10000,log.score(52));
    Test.assertEqual(100,log.loadAt(52));
    var sums = log.totals(52,53);
    Test.assertEqual(19,sums[0]);
    Test.assertEqual(25,sums[1]);
    Test.assertEqual(2,sums[2]);
    return true;
}

(:test)
function testWrapAndStorage(logger) {
    var log = new EnergyLog(true);
    for (var slot = 10; slot < 370; ++slot) {
        log.measured(slot,slot%101,0,slot*300);
    }
    var now = 369*300+60;
    Test.assertEqual(288,log.totals(1,369)[2]);
    Test.assert(log.score(81) == null);
    Test.assertEqual(8200,log.score(82));
    Application.Storage.setValue("testRing", log.packed());
    var restored = new EnergyLog(true);
    Test.assert(restored.restore(Application.Storage.getValue("testRing"),now));
    Test.assertEqual(log.score(369), restored.score(369));
    Test.assertEqual(288, restored.totals(1,369)[2]);
    Test.assert(!restored.restore(log.packed(),now-86400));
    Test.assert(!restored.restore(log.packed(),now+86400));
    Test.assert(!restored.restore(["bad"],now));
    var broken = log.packed() as Lang.Array;
    broken[7] = [255];
    Test.assert(!restored.restore(broken,now));
    Application.Storage.deleteValue("testRing");
    return true;
}

(:test)
function testDayAndActivity(logger) {
    var log = new EnergyLog(false);
    log.rest = 53;
    for (var i = 0; i < 96; ++i) {
        log.estimate(1000+i,57,(23*3600+i*300)%86400,0,(1000+i)*300);
    }
    var rested = log.score(1095);
    Test.assert(rested > 8500 && rested <= 10000);
    for (var j = 0; j < 12; ++j) {
        log.estimate(1096+j,158,8*3600+j*300,0,(1096+j)*300);
    }
    Test.assert(log.score(1107) < rested-2500);
    var saved = log.score(1107);
    log.estimate(1108,54,9*3600,20,1108*300);
    Test.assert(log.score(1108) < saved);
    Test.assertEqual(20,log.loadAt(1108));
    return true;
}

(:test)
function testMotionFilter(logger) {
    var log = new EnergyLog(false);
    log.stepsAt = 200000;
    log.steps = 1000;
    Test.assertEqual(20,History.motionFloor(log,2800,201800,8100));
    Test.assertEqual(0,History.motionFloor(log,2800,201800,1200));
    Test.assertEqual(0,History.motionFloor(log,5,201800,8100));
    Test.assertEqual(0,History.motionFloor(log,30000,201800,8100));
    Test.assertEqual(0,History.motionFloor(log,5000,208000,9000));
    return true;
}

(:test)
class SampleRow {
    var data;
    var when;
    function initialize(t,value) { when = new Time.Moment(t); data = value; }
}

(:test)
class SampleFeed {
    var rows as Lang.Array;
    var i = 0;
    function initialize(input as Lang.Array) { rows = input; }
    function next() {
        if (i >= rows.size()) { return null; }
        var row = rows[i] as Lang.Array;
        ++i;
        return new SampleRow(row[0],row[1]);
    }
}

(:test)
function testBinsSkipInvalidAndFuture(logger) {
    var it = new SampleFeed([[31210,60],[30920,69],[30890,255],[30850,null],
        [30800,70],[30740,62],[30620,60],[30400,0],[30001,84],[29800,56]]);
    var samples = History.collect(it,History.PULSE,100,3,30900);
    var bins = samples[0] as Lang.Array;
    Test.assertEqual(30800,samples[1]);
    Test.assertEqual(84,bins[0]);
    Test.assert(bins[1] == null);
    Test.assertEqual(64,bins[2]);
    var log = new EnergyLog(false);
    History.ingest(log,samples,null,100,3,30900,1200,300);
    Test.assertEqual(102,log.last);
    Test.assertEqual(30800,log.stamp);
    Test.assertEqual(64,log.lastPulse);
    Test.assert(log.score(101) == null);
    return true;
}

(:test)
function testGarminFeed(logger) {
    var it = new SampleFeed([[30800,71],[30710,75],[30580,101],[30120,82]]);
    var scores = History.collect(it,History.BATTERY,100,3,30840);
    var stress = History.collect(new SampleFeed([[30700,0],[30000,-2]]),History.STRESS,100,3,30840);
    var log = new EnergyLog(true);
    History.ingest(log,scores,stress[0],100,3,30840,4000,null);
    Test.assertEqual(7100,log.score(102));
    Test.assertEqual(0,log.loadAt(102));
    Test.assert(log.score(101)==null && log.loadAt(100)==null);
    Test.assertEqual(8200,log.score(100));
    Test.assertEqual(0,log.totals(100,102)[1]);
    return true;
}

(:test)
function testDemoAndMenu(logger) {
    var example = Preview.create(172800,true);
    Test.assert(example.demo);
    Test.assertEqual(6800,example.score(example.last));
    Test.assert(!History.key(true).equals(History.key(false)));
    var root = new BatteryView(false,0);
    Test.assert(!root.move(1) && !root.move(-1));
    var pages = new BatteryView(true,0);
    var delegate = new BatteryDelegate(pages);
    Test.assert(delegate.onSelect());
    Test.assertEqual(1, pages.page);
    Test.assert(delegate.onNextPage());
    Test.assertEqual(2, pages.page);
    Test.assert(delegate.onNextPage());
    Test.assertEqual(3, pages.page);
    Test.assert(delegate.onNextPage());
    Test.assertEqual(0, pages.page);
    Test.assert(delegate.onPreviousPage());
    Test.assertEqual(3, pages.page);
    return true;
}

(:test)
function testDeviceApi(logger) {
    var amoled = System.getDeviceSettings().screenWidth >= 400;
    Test.assertEqual(amoled,History.capable());
    var log = History.refresh(Time.now().value());
    Test.assertEqual(amoled,log.nativeScore);
    Test.assert(log.issue == null);
    return true;
}

(:test)
function testStartingPoint(logger) {
    var now = 172850;
    var log = new EnergyLog(false);
    Test.assert(!log.anchor(80,now));
    for (var i = 573; i <= 576; ++i) {
        log.estimate(i,65,3600,0,i*300);
    }
    var load = log.loadAt(576);
    Test.assert(!log.anchor(101,now));
    Test.assert(!log.anchor(83,now+3600));
    Test.assert(log.anchor(83,now));
    Test.assertEqual(8300,log.score(576));
    Test.assertEqual(load,log.loadAt(576));
    Test.assert(log.isAnchor(576));
    Test.assertEqual(0,log.totals(576,576)[3]);
    var restored = new EnergyLog(false);
    Test.assert(restored.restore(log.packed(),now));
    Test.assert(restored.isAnchor(576));
    restored.estimate(577,160,3600,0,173100);
    Test.assert(restored.score(577) < 8300);
    Test.assertEqual(0,restored.totals(576,577)[0]);
    Test.assertEqual(1,restored.totals(576,577)[3]);
    var nativeLog = new EnergyLog(true);
    nativeLog.measured(576,88,31,172800);
    Test.assert(!nativeLog.anchor(50,now));
    Test.assert(!Preview.create(now,false).anchor(42,now));
    return true;
}

(:test)
function testBackgroundDataHandoff(logger) {
    var key = History.key(false);
    var saved = Application.Storage.getValue(key);
    Application.Storage.deleteValue(key);
    var now = 172850;
    var log = new EnergyLog(false);
    for (var i = 289; i <= 576; ++i) {
        log.estimate(i,68,55000,0,i*300);
    }
    Test.assert(History.acceptPending(log.packed(),now));
    Test.assert(History.setAnchor(log,92,now));
    var stale = new EnergyLog(false);
    stale.estimate(575,76,32000,0,575*300);
    Test.assert(!History.acceptPending(stale.packed(),now));
    Test.assert(!History.acceptPending(["broken"],now));
    var fresh = new EnergyLog(false);
    Test.assert(fresh.restore(Application.Storage.getValue(key),now));
    Test.assertEqual(9200,fresh.score(576));
    Test.assertEqual(288,fresh.totals(289,576)[2]);
    if (saved == null) { Application.Storage.deleteValue(key); }
    else { Application.Storage.setValue(key,saved); }
    return true;
}

(:test)
function testLiveMenuAndProfile(logger) {
    var app = batteryApp();
    var menu = new BatteryMenu();
    var isNative = History.capable();
    app.reload();
    Test.assert(!app.log.demo && app.log.nativeScore == isNative);
    menu.onMenuItem(:demo);
    Test.assert(app.log.demo);
    Test.assert(Toybox.Background.getTemporalEventRegisteredTime() == null);
    menu.onMenuItem(:demo);
    Test.assert(!app.log.demo);
    var interval = Toybox.Background.getTemporalEventRegisteredTime();
    Test.assert(interval instanceof Time.Duration);
    Test.assertEqual(History.UPDATE_SECONDS,interval.value());
    menu.onMenuItem(:updates);
    Test.assert(Toybox.Background.getTemporalEventRegisteredTime() == null);
    if (isNative) { menu.onMenuItem(:mode); }
    Test.assert(!app.log.nativeScore);
    Application.Properties.setValue("rest",53);
    menu.onMenuItem(:refresh);
    Test.assertEqual(53,app.log.rest);
    var edit = new NumberPicker(app.log,false);
    Test.assertEqual(53,edit.value);
    edit.change(100);
    Test.assertEqual(110,edit.value);
    edit.change(-100);
    Test.assertEqual(30,edit.value);
    var controls = new PickerDelegate(edit);
    controls.onMenu();
    Test.assertEqual(0,edit.value);
    Application.Properties.setValue("rest",0);
    if (isNative) { menu.onMenuItem(:mode); }
    Test.assertEqual(isNative,app.log.nativeScore);
    menu.onMenuItem(:updates);
    Test.assert(app.scheduled && !app.log.demo);
    return true;
}
