import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;

(:background)
module History {
    enum { PULSE, BATTERY, STRESS }
    const UPDATE_SECONDS = 1800;

    function capable() {
        return SensorHistory has :getBodyBatteryHistory;
    }

    function useNative() {
        return capable() && Application.Properties.getValue("estimate") != true;
    }

    function key(nativeScore) {
        return nativeScore ? "garmin.1" : "estimate.1";
    }

    function localSeconds(now) {
        var local = Gregorian.info(new Time.Moment(now), Time.FORMAT_SHORT);
        return local.hour * 3600 + local.min * 60 + local.sec;
    }

    function configure(log as EnergyLog) {
        try {
            var p = UserProfile.getProfile();
            var hr = p.restingHeartRate;
            if ((hr == null || hr < 30 || hr > 110) && (p has :averageRestingHeartRate)) {
                hr = p.averageRestingHeartRate;
            }
            if (hr != null && hr >= 30 && hr <= 110) { log.rest = hr; }
            if (p.sleepTime != null && p.wakeTime != null) {
                var start = p.sleepTime.value() % 86400;
                var end = p.wakeTime.value() % 86400;
                var span = (end-start+86400) % 86400;
                if (span >= 7200 && span <= 50400) { log.bed = start; log.wake = end; }
            }
            var zones = UserProfile.getHeartRateZones(UserProfile.HR_ZONE_SPORT_GENERIC);
            if (zones != null && zones.size() > 0) {
                var highest = zones[zones.size()-1];
                if (highest != null && highest >= 120 && highest <= 230) { log.ceiling = highest; }
            }
        } catch (ex) {}
        var manual = Application.Properties.getValue("rest");
        if (manual instanceof Lang.Number && manual >= 30 && manual <= 110) { log.rest = manual; }
        if (log.ceiling < log.rest+40) { log.ceiling = 180; }
    }

    // The iterator is newest first. Use the newest score in each time bin
    // and the arithmetic mean of all valid pulse samples in that bin.
    function collect(iterator, kind, first, count, now) as Lang.Array {
        var values = new [count];
        var samples = kind == PULSE ? new [count] : null;
        var newest = 0;
        var limit = count * 8 + 24;
        while (iterator != null && limit > 0) {
            --limit;
            var sample = iterator.next();
            if (sample == null) { break; }
            if (sample.when == null) { continue; }
            var t = sample.when.value();
            if (t > now || t < 0) { continue; }
            var i = t / Energy.PERIOD - first;
            if (i < 0) { break; }
            if (i >= count) { continue; }
            var value = sample.data;
            if (!(value instanceof Lang.Number || value instanceof Lang.Float)) { continue; }
            if (kind == PULSE) {
                if (!(value >= 30 && value <= 230)) { continue; }
                if (samples[i] == null) { samples[i] = 0; values[i] = 0; }
                values[i] += value;
                samples[i] += 1;
            } else {
                if (!(value >= 0 && value <= 100) || values[i] != null) { continue; }
                values[i] = Energy.rounded(value);
            }
            if (t > newest) { newest = t; }
        }
        if (kind == PULSE) {
            for (var j = 0; j < count; ++j) {
                if (samples[j] != null) { values[j] = Energy.rounded(values[j].toFloat()/samples[j]); }
            }
        }
        return [values, newest];
    }

    // Only use recent step deltas. Ignore daily counter resets, long breaks
    // and phone sync jumps. Motion can rule out apparent rest, never add it.
    function motionFloor(log as EnergyLog, steps, now, seconds) {
        var span = now - log.stepsAt;
        if (steps == null || steps < 0 || log.steps < 0 || steps <= log.steps ||
            span < 60 || span > 3600 || span > seconds) { return 0; }
        var cadence = (steps-log.steps) * 60 / span;
        if (cadence < 10 || cadence > 230) { return 0; }
        return Energy.clamp(cadence / 3, 0, 35);
    }

    function ingest(log as EnergyLog, primary as Lang.Array, stress as Lang.Array?, first, count, now, seconds, steps) {
        var values = primary[0] as Lang.Array;
        var newest = primary[1];
        if (newest == 0) { return; }
        var motion = motionFloor(log, steps, now, seconds);
        for (var i = 0; i < count; ++i) {
            if (values[i] == null) { continue; }
            var slot = first+i;
            var start = slot * Energy.PERIOD;
            var stamp = slot == newest/Energy.PERIOD ? newest : start+Energy.PERIOD-1;
            if (log.nativeScore) {
                log.measured(slot, values[i], stress == null ? null : stress[i], stamp);
            } else {
                var local = Energy.midpoint(slot, now, seconds);
                var floor = start + Energy.PERIOD > log.stepsAt ? motion : 0;
                log.estimate(slot, values[i], local, floor, stamp);
            }
        }
        if (!log.nativeScore && steps != null && now - log.stepsAt >= Energy.PERIOD) {
            log.steps = steps;
            log.stepsAt = now;
        }
    }

    // Native iterators reserve memory for the requested number of entries.
    // Asking for 2,328 can exhaust the 965 worker before the first sample.
    // For a long native read, request the rolling day by time and let
    // collect() enforce the narrower slot bounds. Keep short reads numeric
    // since the native API can abort on a very short Duration on reopen.
    function requestPeriod(nativeScore, count) {
        if (nativeScore && count > Energy.FOUR_HOURS) {
            return new Time.Duration(Energy.DAY * Energy.PERIOD);
        }
        return count*8+24;
    }

    function read(log as EnergyLog, now) {
        // In native mode a new Garmin sample can replace the latest slot.
        // In estimate mode consume only complete intervals, exactly once.
        var end = now / Energy.PERIOD - (log.nativeScore ? 0 : 1);
        var first = end - Energy.DAY + 1;
        if (log.last >= first) { first = log.last + (log.nativeScore ? 0 : 1); }
        if (first > end) { return; }
        var count = end - first + 1;
        var options = {
            :period => requestPeriod(log.nativeScore, count),
            :order => SensorHistory.ORDER_NEWEST_FIRST
        };
        var primary = null;
        var stress = null;
        var steps = null;
        if (log.nativeScore && (SensorHistory has :getBodyBatteryHistory)) {
            primary = collect(SensorHistory.getBodyBatteryHistory(options), BATTERY, first, count, now);
            if (SensorHistory has :getStressHistory) {
                try {
                    stress = collect(SensorHistory.getStressHistory(options), STRESS, first, count, now)[0];
                } catch (ex) {}
            }
        } else {
            primary = collect(SensorHistory.getHeartRateHistory(options), PULSE, first, count, now);
            try { steps = ActivityMonitor.getInfo().steps; } catch (ex) {}
        }
        ingest(log, primary, stress, first, count, now, localSeconds(now), steps);
    }

    function refresh(now) {
        return update(now, useNative(), null, true);
    }

    function update(now, measured, pending, save) {
        var log = new EnergyLog(measured);
        var cacheKey = key(log.nativeScore);
        try { log.restore(Application.Storage.getValue(cacheKey), now); } catch (ex) {}
        // A background event started before an edit can finish afterwards.
        // Even a newer pulse sample cannot roll that edit back.
        if (!measured && pending != null) {
            var incoming = new EnergyLog(false);
            if (incoming.restore(pending,now) && incoming.supersedes(log)) { log = incoming; }
        }
        var before = log.stamp;
        if (!log.nativeScore) { configure(log); }
        try { read(log, now); } catch (ex) { log.issue = "Sensor unavailable"; }
        if (save && log.stamp > before) {
            try { Application.Storage.setValue(cacheKey, log.packed()); }
            catch (ex) { log.issue = "History not saved"; }
        }
        return log;
    }

    // CIQ 3.1 on the 935 can read the object store but cannot write it
    // in a background process. Carry a compact pending log between events.
    function backgroundUpdate(now, pending) {
        if (capable()) {
            var current = refresh(now);
            // Keep paired samples without scheduling a second wake-up.
            update(now,!current.nativeScore,null,true);
            return current.issue == null;
        }
        var log = update(now,false,pending,false);
        return log.last < 0 ? null : log.packed();
    }

    function acceptPending(data, now) {
        var incoming = new EnergyLog(false);
        if (!incoming.restore(data, now)) { return false; }
        var cacheKey = key(false);
        try {
            var previous = new EnergyLog(false);
            if (previous.restore(Application.Storage.getValue(cacheKey), now) &&
                !incoming.supersedes(previous)) { return false; }
            Application.Storage.setValue(cacheKey, data);
            return true;
        } catch (ex) { return false; }
    }

    function setAnchor(log as EnergyLog, value, now) {
        var previous = log.at(log.last);
        var charge = log.chargePct;
        var drain = log.drainPct;
        var corrected = log.correctedAt;
        if (!log.anchor(value, now)) { return false; }
        try {
            Application.Storage.setValue(key(false), log.packed());
            return true;
        } catch (ex) {
            log.bins[log.last % Energy.DAY] = previous;
            log.chargePct = charge;
            log.drainPct = drain;
            log.correctedAt = corrected;
            return false;
        }
    }

    function schedule() {
        var enabled = Application.Properties.getValue("updates") == true &&
                      Application.Properties.getValue("demo") != true;
        try {
            var current = Background.getTemporalEventRegisteredTime();
            if (!enabled && current != null) { Background.deleteTemporalEvent(); }
            if (enabled && (!(current instanceof Time.Duration) || current.value() != UPDATE_SECONDS)) {
                Background.registerForTemporalEvent(new Time.Duration(UPDATE_SECONDS));
            }
            return true;
        } catch (ex) { return false; }
    }
}

(:background)
class EnergyService extends System.ServiceDelegate {
    function initialize() { ServiceDelegate.initialize(); }

    function onTemporalEvent() as Void {
        var payload = null;
        try {
            if (Application.Properties.getValue("demo") != true &&
                Application.Properties.getValue("updates") == true) {
                payload = History.backgroundUpdate(Time.now().value(), Background.getBackgroundData());
            }
        } catch (ex) {}
        try { Background.exit(payload); }
        catch (ex) { Background.exit(null); }
    }
}
