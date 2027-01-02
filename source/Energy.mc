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
    const MIN_SCALE = 65;
    const MAX_SCALE = 140;
    const MODEL_VERSION = 3;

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

    function midpoint(slot, now, seconds) {
        return (seconds - (now-slot*PERIOD) + 172800 + PERIOD/2) % 86400;
    }

    // A short sensor history can begin at any time of day. Use a prior at
    // the start of the first observed bin, without inventing missing samples.
    function initial(localSecond, bed, wake) {
        var sleep = (wake-bed+86400) % 86400;
        if (sleep < 7200 || sleep > 50400) { return 5000; }
        var elapsed = (localSecond-PERIOD/2-bed+172800) % 86400;
        if (elapsed < sleep) { return 3000 + 5500*elapsed/sleep; }
        return 8500 - 5500*(elapsed-sleep)/(86400-sleep);
    }

    // Recover faster from a depleted start, tapering as the reserve fills.
    // A quiet reference day should end near its starting level even when
    // repeated. Effort still costs energy during scheduled sleep.
    function advanceScaled(level, load, night, charge, drain) {
        var effort = load / 100.0;
        var rate = -1.75 - 9.0*effort - 36.0*effort*effort;
        if (night) {
            var credit = clamp(4.0 + (10000-level)/400.0,4.0,20.0);
            rate += credit * clamp((24-load)/18.0,0.0,1.0);
            if (rate > 11.0) { rate = 11.0; }
        } else {
            rate += 3.4*clamp(1.0-load/10.0,0.0,1.0);
            if (rate > 0) { rate *= 1.0 - 0.45*level/10000.0; }
        }
        // Scale is a percentage. Multiplication by 100 at the default
        // scale converts the hourly rate to hundredths before division.
        if (rate > 0) {
            rate *= charge;
        } else {
            rate *= clamp(0.5 + 0.75*level/10000.0,0.5,1.0) * drain;
            // Preserve the effect of longer efforts on the next morning.
            // Two hard runs can otherwise both flatten at zero by bedtime.
            if (level < 2000) { rate *= clamp(level/2000.0,0.1,1.0); }
        }
        return clamp(level + rounded(rate/12.0), 0, 10000);
    }

    function advance(level, load, night) {
        return advanceScaled(level,load,night,100,100);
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
    var chargePct = 100;
    var drainPct = 100;
    var correctedAt = 0;
    var version = Energy.MODEL_VERSION;

    function initialize(isNative) {
        nativeScore = isNative;
        if (isNative) { version = 1; }
    }

    function needsUpgrade() {
        return !nativeScore && version < Energy.MODEL_VERSION;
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
        return !demo && !nativeScore && !needsUpgrade() && ready() && now >= stamp && now-stamp < 1800;
    }

    // A manual starting point only affects the estimate from here forward.
    // Do not count the adjustment as a physiological gain or loss.
    function anchor(value, now) {
        if (!canAnchor(now) || value < 0 || value > 100) { return false; }
        learn(value);
        bins[last % Energy.DAY] = value * 100 * 256 + 128 + at(last) % 128;
        correctedAt = now;
        return true;
    }

    // A single correction says nothing about the rate. Between two manual
    // readings, learn only from continuous, mostly one-way movement. Never
    // attribute a missing bin, saturation or a prior correction to effort.
    private function learn(value) {
        if (correctedAt == 0 || isAnchor(last) || value == 0 || value == 100) { return; }
        var next = score(last);
        var error = value*100 - next;
        if (error.abs() < 100) { return; }
        var up = 0;
        var down = 0;
        for (var i = 1; i < Energy.DAY; ++i) {
            var previous = score(last-i);
            if (previous == null || next == 0 || next == 10000) { return; }
            if (next > previous) { up += next-previous; }
            else { down += previous-next; }
            if (isAnchor(last-i)) {
                if (i < 12 || previous == 0 || previous == 10000) { return; }
                if (up >= 400 && up >= down*3) {
                    chargePct = adjust(chargePct,error,up);
                } else if (down >= 400 && down >= up*3) {
                    drainPct = adjust(drainPct,-error,down);
                }
                return;
            }
            next = previous;
        }
    }

    private function adjust(scale, error, movement) {
        var change = Energy.rounded(scale*error/(2.0*movement));
        return Energy.clamp(scale+Energy.clamp(change,-15,15),Energy.MIN_SCALE,Energy.MAX_SCALE);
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
        var effort = Energy.rounded((bpm - rest) * 100.0 / (ceiling - rest));
        var load = Energy.clamp(effort, motion, 100);
        var next = project(last,slot,load,localSecond);
        put(slot, next, load, when);
        lastPulse = bpm;
    }

    private function project(previous, slot, load, localSecond) {
        var prior = (previous < 0 || slot-previous > Energy.RESET_GAP)
            ? Energy.initial(localSecond,bed,wake) : score(previous);
        return Energy.advanceScaled(prior,load,Energy.inWindow(localSecond,bed,wake),chargePct,drainPct);
    }

    function measured(slot, percent, stress, when) {
        if (!nativeScore || percent == null || percent < 0 || percent > 100) { return; }
        if (stress != null && (stress < 0 || stress > 100)) { stress = null; }
        put(slot, percent * 100, stress, when);
    }

    function packed() {
        if (version == 1) {
            return [1, last, stamp, observed, steps, stepsAt, lastPulse, bins];
        }
        return [version, last, stamp, observed, steps, stepsAt, lastPulse, bins,
                chargePct, drainPct, correctedAt];
    }

    function restore(data, now) {
        if (!(data instanceof Lang.Array) || data.size() == 0 ||
            !(data[0] instanceof Lang.Number)) { return false; }
        var v1 = data.size() == 8 && data[0] == 1;
        if (!v1) {
            if (nativeScore || data.size() != 11 || (data[0] != 2 && data[0] != Energy.MODEL_VERSION) ||
                !(data[10] instanceof Lang.Number) || data[10] < 0 || data[10] > now) { return false; }
            for (var k = 8; k <= 9; ++k) {
                if (!(data[k] instanceof Lang.Number) || data[k] < Energy.MIN_SCALE ||
                    data[k] > Energy.MAX_SCALE) { return false; }
            }
        }
        if (!(data[7] instanceof Lang.Array) || data[7].size() != Energy.DAY) { return false; }
        for (var i = 1; i <= 5; ++i) {
            if (!(data[i] instanceof Lang.Number)) { return false; }
        }
        if (data[1] < 0 || data[2] > now || data[2] <= now - 86400 ||
            data[2] / Energy.PERIOD != data[1] || data[3] < 1 || data[3] > Energy.DAY ||
            (data[6] != null && !(data[6] instanceof Lang.Number))) { return false; }
        var ring = data[7] as Lang.Array;
        if (ring[data[1] % Energy.DAY] == null) { return false; }
        var anchorTime = 0;
        for (var j = 0; j < ring.size(); ++j) {
            var v = ring[j];
            if (v != null && (!(v instanceof Lang.Number) || v < 0 || v / 256 > 10000 ||
                v % 128 > 101 || (nativeScore && v % 256 >= 128))) { return false; }
            if (v1 && v != null && v % 256 >= 128) {
                var slot = data[1] - (data[1]+Energy.DAY-j) % Energy.DAY;
                if (slot*Energy.PERIOD > anchorTime) { anchorTime = slot*Energy.PERIOD; }
            }
        }
        last = data[1];
        stamp = data[2];
        observed = data[3];
        steps = data[4];
        stepsAt = data[5];
        lastPulse = data[6];
        bins = ring;
        version = data[0];
        chargePct = v1 ? 100 : data[8];
        drainPct = v1 ? 100 : data[9];
        correctedAt = v1 ? anchorTime : data[10];
        return true;
    }

    function supersedes(saved as EnergyLog) {
        return stamp > saved.stamp && correctedAt >= saved.correctedAt &&
            (saved.last < 0 || version >= saved.version);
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
