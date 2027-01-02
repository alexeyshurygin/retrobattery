import Toybox.Application;
import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

// Replay existing loads only in the foreground. A full day of history can
// exceed the 935's per-callback instruction limit. Build a separate ring in
// short batches and publish it only after every existing sample is ready.
class EstimateUpgrade {
    private var _log as EnergyLog;
    private var _bins as Lang.Array;
    private var _timer as Timer.Timer?;
    private var _now;
    private var _seconds;
    private var _next;
    private var _prior = -1;
    private var _level;

    function initialize(log as EnergyLog, now, seconds) {
        _log = log;
        _now = now;
        _seconds = seconds;
        _bins = log.bins.slice(0,Energy.DAY);
        _next = log.last-Energy.DAY+1;
        if (log.correctedAt > 0) {
            // The edited reading belongs to the most recent completed bin.
            // correctedAt is the time of the button press, possibly several
            // bins later. Trust the actual marker and keep all older scores.
            for (var slot = log.last; slot >= _next; --slot) {
                if (log.isAnchor(slot)) {
                    _prior = slot;
                    _next = slot+1;
                    _level = log.score(slot);
                    break;
                }
            }
        }
    }

    function start() {
        _timer = new Timer.Timer();
        _timer.start(method(:tick),60,true);
    }

    function stop() {
        if (_timer != null) { _timer.stop(); _timer = null; }
    }

    function batch() {
        var left = 36;
        while (_next <= _log.last && left > 0) {
            var slot = _next;
            ++_next;
            var load = _log.loadAt(slot);
            if (load == null) { continue; }
            --left;
            var local = Energy.midpoint(slot,_now,_seconds);
            if (_prior < 0 && _log.correctedAt > 0) {
                // The edit has rolled out of the log. Retain its effect
                // through the earliest score still available.
                _level = _log.score(slot);
            } else {
                if (_prior < 0 || slot-_prior > Energy.RESET_GAP) {
                    _level = Energy.initial(local,_log.bed,_log.wake);
                }
                _level = Energy.advanceScaled(_level,load,Energy.inWindow(local,_log.bed,_log.wake),
                                              _log.chargePct,_log.drainPct);
                _bins[slot % Energy.DAY] = _level*256 + load+1;
            }
            _prior = slot;
        }
        return _next > _log.last;
    }

    function finish() {
        if (!_log.needsUpgrade() || _next <= _log.last) { return false; }
        _log.bins = _bins;
        _log.version = Energy.MODEL_VERSION;
        return true;
    }

    function tick() as Void {
        if (_timer == null || !batch()) { return; }
        stop();
        var key = History.key(false);
        try {
            var saved = Application.Storage.getValue(key);
            // A newer foreground or background update takes precedence.
            if (saved instanceof Lang.Array && saved.size() == (_log.version == 1 ? 8 : 11) &&
                saved[0] == _log.version && saved[2] == _log.stamp &&
                (_log.version == 1 || saved[10] == _log.correctedAt) && finish()) {
                Application.Storage.setValue(key,_log.packed());
            }
        } catch (ex) { _log.issue = "History not saved"; }
        WatchUi.requestUpdate();
    }
}
