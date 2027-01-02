import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

(:test)
function testNativeHistoryRequestSize(logger) {
    Test.assertEqual(32,History.requestPeriod(true,1));
    Test.assertEqual(408,History.requestPeriod(true,Energy.FOUR_HOURS));
    var first = History.requestPeriod(true,Energy.DAY);
    Test.assert(first instanceof Time.Duration);
    Test.assertEqual(86400,first.value());
    // Pulse sampling rates differ from the native score. Leave the
    // existing 935 and 965 estimate requests unchanged.
    Test.assertEqual(2328,History.requestPeriod(false,Energy.DAY));
    return true;
}

(:test)
class EstimateFixture {
    // Synthetic day, sampled at five-minute midpoints, ending at 07:00.
    // Average load is 10% overnight and 15% by day.
    function overnight(count, nightBpm) as EnergyLog {
        var log = new EnergyLog(false);
        var end = 3*Energy.DAY+7*12;
        for (var slot = end-count; slot < end; ++slot) {
            var local = (slot%Energy.DAY)*300+150;
            var bpm = Energy.inWindow(local,log.bed,log.wake) ? nightBpm : 78;
            log.estimate(slot,bpm,local,0,slot*300);
        }
        return log;
    }

    function anchored(level) as EnergyLog {
        var log = new EnergyLog(false);
        for (var s = 600; s <= 602; ++s) { log.estimate(s,65,43200,0,s*300); }
        Test.assert(log.anchor(level,log.stamp));
        return log;
    }

    function append(log as EnergyLog, count, night) {
        for (var i = 0; i < count; ++i) {
            log.estimate(log.last+1,night ? 66 : 88,night ? 7200 : 43200,0,log.stamp+300);
        }
    }

    function packedV1(log as EnergyLog) {
        return [1,log.last,log.stamp,log.observed,log.steps,log.stepsAt,log.lastPulse,log.bins];
    }
}

(:test)
function testInitialAtLocalTime(logger) {
    var bed = 23*3600;
    var wake = 7*3600;
    Test.assertEqual(3000,Energy.initial(bed+150,bed,wake));
    Test.assertEqual(8500,Energy.initial(wake+150,bed,wake));
    Test.assertEqual(5750,Energy.initial(3*3600+150,bed,wake));
    Test.assertEqual(5750,Energy.initial(15*3600+150,bed,wake));
    Test.assertEqual(5000,Energy.initial(43200,0,0));
    // Daytime sleep window.
    Test.assertEqual(8500,Energy.initial(16*3600+150,8*3600,16*3600));
    Test.assertEqual(86300,Energy.midpoint(500,500*300+250,0));
    return true;
}

(:test)
function testDifferentHistoryLengths(logger) {
    var fixture = new EstimateFixture();
    var full = fixture.overnight(288,72);
    var score = full.score(full.last);
    Test.assert(score > 6500 && score < 9500);
    var lengths = [48,69,70,71,72,240];
    for (var i = 0; i < lengths.size(); ++i) {
        var log = fixture.overnight(lengths[i],72);
        Test.assertEqual(lengths[i],log.totals(log.last-287,log.last)[2]);
        Test.assert((log.score(log.last)-score).abs() < 800);
    }
    var quiet = fixture.overnight(96,64);
    var active = fixture.overnight(96,105);
    Test.assert(quiet.score(quiet.last) > score);
    Test.assert(active.score(active.last) < 3000);
    return true;
}

(:test)
function testReferenceDayBalance(logger) {
    // Start at the configured wake prior, run the same reference day that
    // defines it, and check that nothing ratchets down on quiet days.
    var wake = Energy.initial(7*3600+150,23*3600,7*3600);
    var log = new EstimateFixture().overnight(Energy.DAY,72);
    Test.assert((log.score(log.last)-wake).abs() < 200);
    // An active day and a quiet day must still be distinguishable.
    var tired = 1000;
    var normal = 3000;
    for (var i = 0; i < 96; ++i) {
        tired = Energy.advance(tired,10,true);
        normal = Energy.advance(normal,10,true);
    }
    Test.assert(tired > 7200 && normal-tired >= 350);
    Test.assert(Energy.advance(1500,20,true) < 1500);
    Test.assert(Energy.advance(1500,10,false) < 1500);
    return true;
}

(:test)
function testUpgradeUsesActualEditedSlot(logger) {
    // An edit normally happens after the most recent *completed* slot.
    // The edit timestamp is not the slot that contains the correction.
    var old = new EnergyLog(false);
    for (var i = 600; i <= 602; ++i) { old.put(i,4300,7,i*300+250); }
    var corrected = 603*300+80;
    Test.assert(old.anchor(70,corrected));
    old.put(603,2000,8,603*300+240);
    old.put(604,1000,22,604*300+240);
    var saved = [2,old.last,old.stamp,old.observed,-1,0,65,old.bins,115,85,corrected];
    var log = new EnergyLog(false);
    var now = 605*300;
    Test.assert(log.restore(saved,now));
    Test.assert(log.needsUpgrade());
    var upgrade = new EstimateUpgrade(log,now,2*3600);
    Test.assert(upgrade.batch() && upgrade.finish());
    Test.assertEqual(4300,log.score(601));
    Test.assertEqual(7000,log.score(602));
    Test.assert(log.isAnchor(602));
    var next = Energy.advanceScaled(7000,8,true,115,85);
    Test.assertEqual(next,log.score(603));
    Test.assertEqual(Energy.advanceScaled(next,22,true,115,85),log.score(604));
    Test.assertEqual(corrected,log.correctedAt);
    Test.assertEqual(115,log.chargePct);
    Test.assertEqual(85,log.drainPct);
    var again = new EnergyLog(false);
    Test.assert(again.restore(log.packed(),now));
    Test.assert(!again.needsUpgrade() && !new EstimateUpgrade(again,now,7200).finish());
    Test.assertEqual(log.score(604),again.score(604));
    return true;
}

(:test)
function testTwentyHoursInHalfHourUpdates(logger) {
    // The 935 can return a short history. Each subsequent worker should
    // retain earlier samples even when it only receives the last half hour.
    var end = 3*Energy.DAY+7*12;
    var pending = null;
    var log = new EnergyLog(false);
    for (var first = end-240; first < end; first += 6) {
        var now = (first+6)*Energy.PERIOD;
        if (pending != null) {
            log = new EnergyLog(false);
            Test.assert(log.restore(pending,now));
        }
        var pulses = new [6];
        for (var j = 0; j < 6; ++j) {
            var local = ((first+j)%Energy.DAY)*Energy.PERIOD + Energy.PERIOD/2;
            pulses[j] = Energy.inWindow(local,log.bed,log.wake) ? 72 : 78;
        }
        History.ingest(log,[pulses,now-1],null,first,6,now,now%86400,null);
        pending = log.packed();
    }
    var complete = new EstimateFixture().overnight(240,72);
    Test.assertEqual(240,log.totals(end-Energy.DAY,end-1)[2]);
    Test.assertEqual(complete.score(end-1),log.score(end-1));
    return true;
}

(:test)
function testLearnFromCorrections(logger) {
    var fixture = new EstimateFixture();
    var loss = fixture.anchored(80);
    Test.assertEqual(100,loss.chargePct);
    Test.assertEqual(100,loss.drainPct);
    fixture.append(loss,24,false);
    var before = loss.score(loss.last-1);
    Test.assert(loss.score(loss.last) < 7400);
    Test.assert(loss.anchor(77,loss.stamp+40));
    Test.assertEqual(85,loss.drainPct);
    Test.assertEqual(100,loss.chargePct);
    Test.assertEqual(before,loss.score(loss.last-1));
    Test.assertEqual(0,loss.totals(loss.last,loss.last)[3]);
    Test.assert(loss.anchor(78,loss.stamp+80));
    Test.assertEqual(85,loss.drainPct);
    var restored = new EnergyLog(false);
    Test.assert(restored.restore(loss.packed(),loss.stamp+90));
    Test.assertEqual(loss.correctedAt,restored.correctedAt);
    Test.assertEqual(85,restored.drainPct);
    var plain = fixture.anchored(78);
    fixture.append(plain,12,false);
    fixture.append(restored,12,false);
    Test.assert(restored.score(restored.last) > plain.score(plain.last));
    var gain = fixture.anchored(30);
    fixture.append(gain,24,true);
    Test.assert(gain.anchor(60,gain.stamp));
    Test.assertEqual(115,gain.chargePct);
    Test.assertEqual(100,gain.drainPct);
    var small = fixture.anchored(30);
    fixture.append(small,24,true);
    Test.assert(small.anchor(40,small.stamp));
    Test.assert(small.chargePct < 100);
    var large = fixture.anchored(80);
    fixture.append(large,24,false);
    Test.assert(large.anchor(60,large.stamp));
    Test.assert(large.drainPct > 100);
    return true;
}

(:test)
function testUnreliableCorrectionsDoNotTrain(logger) {
    var fixture = new EstimateFixture();
    for (var i = 0; i < 5; ++i) {
        var log = fixture.anchored(i == 2 ? 5 : 70);
        if (i == 0) { log.estimate(log.last+2,80,45000,0,log.stamp+600); }
        fixture.append(log,i == 1 ? 10 : 24,false);
        if (i == 3) { fixture.append(log,18,true); }
        Test.assert(log.anchor(i == 4 ? 100 : 84,log.stamp));
        Test.assertEqual(100,log.chargePct);
        Test.assertEqual(100,log.drainPct);
    }
    return true;
}

(:test)
function testRecalculateOldEstimateOnce(logger) {
    var fixture = new EstimateFixture();
    var expected = fixture.overnight(288,72);
    var old = new EnergyLog(false);
    for (var j = expected.last-287; j <= expected.last; ++j) {
        old.put(j,4200,expected.loadAt(j),j*300);
    }
    var now = (old.last+1)*300;
    var log = new EnergyLog(false);
    Test.assert(log.restore(fixture.packedV1(old),now));
    Test.assert(log.needsUpgrade());
    var upgrade = new EstimateUpgrade(log,now,7*3600);
    Test.assert(!upgrade.batch());
    Test.assert(!upgrade.finish());
    Test.assertEqual(4200,log.score(log.last));
    for (var n = 0; n < 7; ++n) { upgrade.batch(); }
    Test.assert(upgrade.finish());
    Test.assert(!log.needsUpgrade());
    Test.assertEqual(expected.score(expected.last),log.score(log.last));
    Test.assertEqual(expected.stamp,log.stamp);
    Test.assertEqual(288,log.observed);
    Test.assertEqual(3,(log.packed() as Lang.Array)[0]);
    Test.assert(!upgrade.finish());
    Test.assertEqual(expected.score(expected.last),log.score(log.last));
    var bad = log.packed() as Lang.Array;
    bad[8] = 200;
    Test.assert(!log.restore(bad,now));
    var measured = new EnergyLog(true);
    Test.assert(!measured.restore(log.packed(),now));
    return true;
}

(:test)
function testKeepManualAndNativeOnUpgrade(logger) {
    var fixture = new EstimateFixture();
    var old = fixture.anchored(65);
    old.put(605,5000,6,605*300);
    var now = 606*300;
    var log = new EnergyLog(false);
    var earlier = old.score(601);
    Test.assert(log.restore(fixture.packedV1(old),now));
    var upgrade = new EstimateUpgrade(log,now,7200);
    Test.assert(upgrade.batch());
    Test.assert(upgrade.finish());
    Test.assertEqual(earlier,log.score(601));
    Test.assertEqual(6500,log.score(602));
    Test.assert(log.isAnchor(602));
    Test.assert(log.score(603) == null && log.score(604) == null);
    Test.assertEqual(Energy.advance(6500,6,true),log.score(605));
    Test.assertEqual(0,log.totals(602,605)[3]);
    var raw = new EnergyLog(true);
    raw.measured(605,83,25,605*300);
    var measured = new EnergyLog(true);
    Test.assert(measured.restore(raw.packed(),now));
    Test.assert(!measured.needsUpgrade());
    Test.assert(!new EstimateUpgrade(measured,now,7200).finish());
    Test.assertEqual(8300,measured.score(605));
    Test.assertEqual(25,measured.loadAt(605));
    Test.assertEqual(1,(measured.packed() as Lang.Array)[0]);
    return true;
}

(:test)
function testLateWorkerCannotUndoEdit(logger) {
    var fixture = new EstimateFixture();
    var key = History.key(false);
    var saved = Application.Storage.getValue(key);
    var fresh = fixture.anchored(68);
    var stale = fixture.anchored(58);
    fixture.append(stale,1,false);
    Test.assert(History.setAnchor(fresh,72,fresh.stamp+30));
    var now = stale.stamp+30;
    Test.assert(!History.acceptPending(stale.packed(),now));
    var merged = History.update(now,false,stale.packed(),false);
    Test.assertEqual(7200,merged.score(fresh.last));
    fixture.append(fresh,1,false);
    Test.assert(History.acceptPending(fresh.packed(),now));
    if (saved == null) { Application.Storage.deleteValue(key); }
    else { Application.Storage.setValue(key,saved); }
    return true;
}

(:test)
function testRunThenQuietNight(logger) {
    var model = new EnergyLog(false);
    var start = 3*Energy.DAY+7*12;
    for (var i = start; i < start+Energy.DAY; ++i) {
        var local = (i%Energy.DAY)*Energy.PERIOD+150;
        var bpm = Energy.inWindow(local,model.bed,model.wake) ? 72 : 78;
        if (local >= 17*3600 && local < 18*3600) { bpm = 164; }
        model.estimate(i,bpm,local,0,i*300);
    }
    var bed = model.score(model.last-96);
    var wake = model.score(model.last);
    Test.assert(bed > 0 && bed < 2000);
    Test.assert(wake > 7200 && wake < 8300);
    // Old points in the log must not turn into an explicit manual reset.
    Test.assertEqual(0,model.correctedAt);
    return true;
}

(:test)
function testLowReservePreservesEffort(logger) {
    var levels = [8500,8500,8500];
    for (var step = 0; step < Energy.DAY; ++step) {
        for (var run = 0; run < levels.size(); ++run) {
            var night = step >= 16*12;
            var effort = step >= 10*12-run*6 && step < 11*12;
            levels[run] = Energy.advance(levels[run],night ? 10 : (effort ? 87 : 15),night);
        }
        if (step == 16*12-1) {
            Test.assert(levels[0] > levels[1] && levels[1] > levels[2] && levels[2] > 0);
        }
    }
    Test.assert(levels[0] > levels[1] && levels[1] > levels[2]);
    return true;
}

(:test)
function testVersionedEstimateAndExpiredCorrection(logger) {
    var fixture = new EstimateFixture();
    var old = fixture.anchored(42);
    fixture.append(old,Energy.DAY,true);
    var saved = old.packed() as Lang.Array;
    saved[0] = 2;
    var model = new EnergyLog(false);
    var now = old.stamp+300;
    Test.assert(model.restore(saved,now));
    Test.assert(model.needsUpgrade() && !model.canAnchor(now));
    var first = model.last-Energy.DAY+1;
    var score = model.score(first);
    var upgrade = new EstimateUpgrade(model,now,7*3600);
    for (var n = 0; n < 8; ++n) { upgrade.batch(); }
    Test.assert(upgrade.finish());
    Test.assert(!model.needsUpgrade());
    Test.assertEqual(score,model.score(first));
    Test.assertEqual(old.correctedAt,model.correctedAt);
    Test.assertEqual(Energy.MODEL_VERSION,(model.packed() as Lang.Array)[0]);
    old.version = 2;
    fixture.append(old,1,false);
    Test.assert(!old.supersedes(model));
    saved[0] = 42;
    Test.assert(!model.restore(saved,now));
    saved[0] = "3";
    Test.assert(!model.restore(saved,now));
    Test.assert(!model.restore([],now));
    return true;
}
