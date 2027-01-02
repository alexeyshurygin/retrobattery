import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

(:background)
class RetroBatteryApp extends Application.AppBase {
    var log as EnergyLog?;
    var now = 0;
    var scheduled = true;
    private var _upgrade as EstimateUpgrade?;

    function initialize() { AppBase.initialize(); }

    function getServiceDelegate() {
        return [new EnergyService()];
    }

    (:amoled, :glance)
    function getGlanceView() { return [new BatteryGlance()]; }

    function getInitialView() {
        reload();
        var view = new BatteryView(System.getDeviceSettings().screenWidth >= 400, 0);
        return [view, new BatteryDelegate(view)];
    }

    function reload() {
        scheduled = History.schedule();
        updateLog();
    }

    function updateLog() {
        stopUpgrade();
        if (Application.Properties.getValue("demo") == true) {
            now = Time.today().value() + 15*3600 + 30*60;
            log = Preview.create(now, History.useNative());
        } else {
            now = Time.now().value();
            log = History.refresh(now);
            upgradeEstimate(log);
        }
    }

    function upgradeEstimate(model as EnergyLog) {
        if (!model.needsUpgrade()) { return; }
        stopUpgrade();
        _upgrade = new EstimateUpgrade(model,now,History.localSeconds(now));
        try { _upgrade.start(); }
        catch (ex) {
            _upgrade = null;
            model.issue = "Reopen to update";
        }
    }

    function stopUpgrade() {
        if (_upgrade != null) { _upgrade.stop(); _upgrade = null; }
    }

    function onStop(state) as Void { stopUpgrade(); }

    function onSettingsChanged() as Void {
        if (log != null) { reload(); WatchUi.requestUpdate(); }
    }

    function onBackgroundData(data) as Void {
        var changed = data == true;
        if (data instanceof Lang.Array) {
            changed = History.acceptPending(data, Time.now().value());
        }
        if (log != null && changed) { updateLog(); WatchUi.requestUpdate(); }
    }
}

function batteryApp() as RetroBatteryApp {
    return Application.getApp() as RetroBatteryApp;
}

// Explicit preview only. Demo data never overwrites a live reading.
module Preview {
    function create(now, measured) {
        var log = new EnergyLog(measured);
        log.demo = true;
        log.rest = 54;
        log.lastPulse = 68;
        var curve = [38,34,30,27,24,21,19,18,26,37,47,59,71,81,90,94,90,87,84,82,77,61,64,71,68];
        var end = now/Energy.PERIOD;
        for (var n = 1; n <= Energy.DAY; ++n) {
            var hour = (n-1)/12;
            var delta = curve[hour+1]-curve[hour];
            var level = curve[hour]*100 + delta*100*((n-1)%12+1)/12;
            var load = delta >= 0 ? 2 : (delta < -10 ? 58 : 12);
            load += (n * 13 % 11) + (n % 7 == 2 ? 9 : 0);
            var slot = end-Energy.DAY+n;
            log.put(slot, level, load, slot*Energy.PERIOD);
        }
        return log;
    }
}
