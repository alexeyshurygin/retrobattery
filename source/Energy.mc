import Toybox.Lang;
import Toybox.Math;

// The estimate is a local model. Only a watch-supplied reading is Body Battery.
(:background)
module Energy {
    const PERIOD = 300;   // five minutes
    const DAY = 288;
    const FOUR_HOURS = 48;
    const RESET_GAP = 72;
    const WARMUP = 3;

    function clamp(value, lo, hi) {
        return value < lo ? lo : (value > hi ? hi : value);
    }

    function rounded(n) {
        return Math.round(n).toNumber();
    }

    function inWindow(seconds, bed, wake) {
        if (bed < wake) { return seconds >= bed && seconds < wake; }
        return bed > wake && (seconds >= bed || seconds < wake);
    }

    // Hundredths of a point per five-minute interval. HR reserve normalizes
    // effort for the wearer's resting and maximum heart rates. A quiet interval
    // in the usual sleep window is evidence of rest, not a sleep-stage reading.
    function advance(level, load, night) {
        var effort = load / 100.0;
        var rate = -2.6 - 11.0 * effort - 32.0 * effort * effort;
        if (night) {
            rate += 13.5 * clamp(1.0 - effort / 0.20, 0.0, 1.0);
        } else {
            rate += 4.8 * clamp(1.0 - effort / 0.06, 0.0, 1.0);
        }
        // Replenishment slows as the reserve fills.
        if (rate > 0) { rate *= 1.0 - 0.36 * level / 10000.0; }
        return clamp(level + rounded(rate * 100.0 / 12.0), 0, 10000);
    }
}

// One circular array fits in a single object-store entry on the FR935.
// Upper bits store hundredths of a point. The low byte contains a manual
// starting-point flag (128) and load + 1, preserving a genuine zero.
(:background)
class EnergyLog {
    var bins as Lang.Array = new [Energy.DAY];
    var nativeScore = false;
    var last = -1;
    var stamp = 0;
    var observed = 0;
    var steps = -1;
    var stepsAt = 0;
    var rest = 60;
    var ceiling = 180;
    var bed = 82800;
    var wake = 25200;
    var lastPulse = null;
    var demo = false;
    var issue = null;

    function initialize(isNative) {
        nativeScore = isNative;
    }

    function at(slot) {
        if (slot < 0 || slot > last || slot <= last - Energy.DAY) { return null; }
        return bins[slot % Energy.DAY];
    }

    function score(slot) {
        var cell = at(slot);
        return cell == null ? null : cell / 256;
    }

    function loadAt(slot) {
        var cell = at(slot);
        if (cell == null || cell % 128 == 0) { return null; }
        return cell % 128 - 1;
    }

    function isAnchor(slot) {
        var cell = at(slot);
        return cell != null && cell % 256 >= 128;
    }

    function canAnchor(now) {
        return !demo && !nativeScore && ready() && now >= stamp && now-stamp < 1800;
    }

    // A manual starting point only affects the estimate from here forward.
    // Do not count the adjustment as a physiological gain or loss.
    function anchor(value, now) {
        if (!canAnchor(now) || value < 0 || value > 100) { return false; }
        bins[last % Energy.DAY] = value * 100 * 256 + 128 + at(last) % 128;
        return true;
    }

    function ready() {
        return last >= 0 && (nativeScore || observed >= Energy.WARMUP);
    }

    function put(slot, value, load, when) {
        if (slot < 0 || slot < last || (slot == last && when <= stamp)) { return; }
        if (slot > last) {
            if (last < 0 || slot - last > Energy.RESET_GAP) { observed = 0; }
            if (last >= 0) {
                // No interpolation: missing weeks and short sensor dropouts
                // both produce real holes in the plotted history.
                var start = last + 1;
                if (slot - start > Energy.DAY) { start = slot - Energy.DAY; }
                for (var i = start; i < slot; ++i) { bins[i % Energy.DAY] = null; }
            }
            if (observed < Energy.DAY) { ++observed; }
        }
        bins[slot % Energy.DAY] = value * 256 + (load == null ? 0 : load + 1);
        last = slot;
        stamp = when;
    }

    // A bin is committed only once, after its close. Looking at the widget
    // more often must never increase the number of points charged or drained.
    function estimate(slot, bpm, localSecond, motion, when) {
        if (nativeScore || slot <= last || bpm == null || bpm < 30 || bpm > 230) { return; }
        var prior = (last < 0 || slot - last > Energy.RESET_GAP) ? 5000 : score(last);
        var effort = Energy.rounded((bpm - rest) * 100.0 / (ceiling - rest));
        var load = Energy.clamp(effort, motion, 100);
        var night = Energy.inWindow(localSecond, bed, wake);
        var next = Energy.advance(prior, load, night);
        put(slot, next, load, when);
        lastPulse = bpm;
    }

    function measured(slot, percent, stress, when) {
        if (!nativeScore || percent == null || percent < 0 || percent > 100) { return; }
        if (stress != null && (stress < 0 || stress > 100)) { stress = null; }
        put(slot, percent * 100, stress, when);
    }

    function packed() {
        return [1, last, stamp, observed, steps, stepsAt, lastPulse, bins];
    }

    function restore(data, now) {
        if (!(data instanceof Lang.Array) || data.size() != 8 || data[0] != 1 ||
            !(data[7] instanceof Lang.Array) || data[7].size() != Energy.DAY) { return false; }
        for (var i = 1; i <= 5; ++i) {
            if (!(data[i] instanceof Lang.Number)) { return false; }
        }
        if (data[1] < 0 || data[2] > now || data[2] <= now - 86400 ||
            data[2] / Energy.PERIOD != data[1] || data[3] < 1 || data[3] > Energy.DAY ||
            (data[6] != null && !(data[6] instanceof Lang.Number))) { return false; }
        var ring = data[7] as Lang.Array;
        if (ring[data[1] % Energy.DAY] == null) { return false; }
        for (var j = 0; j < ring.size(); ++j) {
            var v = ring[j];
            if (v != null && (!(v instanceof Lang.Number) || v < 0 || v / 256 > 10000 ||
                v % 128 > 101 || (nativeScore && v % 256 >= 128))) { return false; }
        }
        last = data[1];
        stamp = data[2];
        observed = data[3];
        steps = data[4];
        stepsAt = data[5];
        lastPulse = data[6];
        bins = ring;
        return true;
    }

    // [charged, drained, observations, valid changes]. Sum adjacent
    // differences only, so a gap or a new baseline cannot become a gain.
    function totals(first, end) as Lang.Array {
        var charged = 0;
        var drained = 0;
        var seen = 0;
        var changes = 0;
        var prior = score(first-1);
        for (var pos = first; pos <= end; ++pos) {
            var cell = at(pos);
            if (cell == null) { prior = null; continue; }
            var value = cell / 256;
            ++seen;
            if (prior != null && cell % 256 < 128) {
                ++changes;
                if (value > prior) { charged += value-prior; }
                else { drained += prior-value; }
            }
            prior = value;
        }
        return [(charged+50)/100, (drained+50)/100, seen, changes];
    }
}
