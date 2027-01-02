using Toybox.Graphics as G;
import Toybox.Lang;
import Toybox.WatchUi;

// Both inputs come from this watch. A manual adjustment is not an
// independent prediction, so leave that interval out of the comparison.
module Comparison {
    function gap(garmin as EnergyLog, model as EnergyLog, end) as Lang.Array {
        var count = 0;
        var total = 0;
        if (garmin.ready() && model.ready() && !model.needsUpgrade()) {
            for (var slot = end-Energy.FOUR_HOURS+1; slot <= end; ++slot) {
                var a = garmin.score(slot);
                var b = model.score(slot);
                if (a == null || b == null || model.isAnchor(slot)) { continue; }
                total += a >= b ? a-b : b-a;
                ++count;
            }
        }
        return [count, count == 0 ? null : (total+50*count)/(100*count)];
    }

    function latest(log as EnergyLog, now) {
        if (!log.ready() || log.needsUpgrade() || now < log.stamp || now-log.stamp >= 1800) { return "--"; }
        return ((log.score(log.last)+50)/100).toString();
    }

    function clock(seconds) {
        return (seconds/3600).format("%02d") + ":" + (seconds%3600/60).format("%02d");
    }
}

// Use the latest scheduled sleep window, including a night still in progress.
// Both columns use the same two completed five-minute intervals. The two
// independent scores stay untouched, even if their starting levels differ.
class SleepComparison {
    var first = -1;
    var last = -1;
    var pairs = 0;
    var possible = 0;
    var edited = false;

    function initialize(garmin as EnergyLog, model as EnergyLog, now, seconds) {
        var bed = now - (seconds-model.bed+86400)%86400;
        var wake = bed + (model.wake-model.bed+86400)%86400;
        var start = (bed+Energy.PERIOD-1)/Energy.PERIOD;
        var end = (wake < now ? wake : now)/Energy.PERIOD;
        possible = end > start ? end-start : 0;
        if (!garmin.ready() || !model.ready() || model.needsUpgrade()) { return; }
        for (var slot = start; slot < end; ++slot) {
            if (model.isAnchor(slot)) {
                // Do not present a manual jump as overnight recovery.
                edited = true;
                first = -1;
                last = -1;
                pairs = 0;
                continue;
            }
            if (garmin.score(slot) == null || model.score(slot) == null) { continue; }
            if (first < 0) { first = slot; }
            last = slot;
            ++pairs;
        }
    }

    function column(log as EnergyLog) as Lang.Array {
        if (pairs == 0) { return ["--","--","--"]; }
        var a = (log.score(first)+50)/100;
        var b = (log.score(last)+50)/100;
        var change = pairs < 2 ? "--" : (b > a ? "+" : "") + (b-a).toString();
        return [a.toString(), b.toString(), change];
    }
}

class ComparisonView extends BatteryView {
    private var _other as EnergyLog?;
    private var _at = 0;
    var sleep = false;

    function initialize() { BatteryView.initialize(false,0); }

    function onUpdate(dc as G.Dc) as Void {
        var app = batteryApp();
        var active = app.log;
        if (active.demo) {
            render(dc,active,app.now,app.scheduled);
            return;
        }
        if (_other == null || _at != app.now || _other.nativeScore == active.nativeScore) {
            _other = History.update(app.now,!active.nativeScore,null,true);
            app.upgradeEstimate(_other);
            _at = app.now;
        }
        drawComparison(dc,active.nativeScore ? active : _other,
                         active.nativeScore ? _other : active,app.now);
    }

    function drawComparison(dc, garmin as EnergyLog, model as EnergyLog, now) {
        beginFrame(dc,now);
        if (model.needsUpgrade()) {
            title(dc,"Compare");
            text(dc,120,112,G.FONT_SMALL,"Updating estimate",WHITE,214);
            text(dc,120,151,G.FONT_XTINY,model.issue == null ? "Recalculating" : "Reopen to retry",MUTED,193);
            return;
        }
        if (sleep) {
            drawSleep(dc,garmin,model,now,History.localSeconds(now));
            return;
        }
        title(dc,"Compare");
        text(dc,71,53,G.FONT_XTINY,"Garmin",WHITE,91);
        text(dc,169,53,G.FONT_XTINY,"Estimate",SKY,91);
        text(dc,71,80,G.FONT_MEDIUM,Comparison.latest(garmin,now),WHITE,85);
        text(dc,169,80,G.FONT_MEDIUM,Comparison.latest(model,now),SKY,85);
        var end = now / Energy.PERIOD;
        var first = end-Energy.FOUR_HOURS+1;
        grid(dc,109,166);
        if (model.ready()) { trace(dc,model,first,end,109,166,SKY,SKY); }
        if (garmin.ready()) { trace(dc,garmin,first,end,109,166,WHITE,WHITE); }
        var stats = Comparison.gap(garmin,model,end);
        var label = stats[0] == 0 ? "No overlap yet" : "4h avg gap  " + stats[1].toString();
        text(dc,120,187,G.FONT_XTINY,label,WHITE,174);
        var pairs = stats[0] == 1 ? "1 pair" : stats[0].toString()+" pairs";
        text(dc,120,206,G.FONT_XTINY,pairs+"   Sleep >",MUTED,144);
    }

    function drawSleep(dc, garmin as EnergyLog, model as EnergyLog, now, seconds) {
        var summary = new SleepComparison(garmin,model,now,seconds);
        title(dc,"Sleep window");
        var window = Comparison.clock(model.bed)+" - "+Comparison.clock(model.wake);
        text(dc,120,49,G.FONT_XTINY,window,MUTED,155);
        text(dc,106,74,G.FONT_XTINY,"Garmin",WHITE,70);
        text(dc,178,74,G.FONT_XTINY,"Estimate",SKY,72);
        var labels = ["First","Last","Change"];
        var measured = summary.column(garmin);
        var estimated = summary.column(model);
        for (var i = 0; i < 3; ++i) {
            var y = 100 + i*28;
            text(dc,45,y,G.FONT_XTINY,labels[i],MUTED,68);
            text(dc,106,y,G.FONT_SMALL,measured[i],WHITE,60);
            text(dc,178,y,G.FONT_SMALL,estimated[i],SKY,65);
        }
        var coverage = summary.pairs + "/" + summary.possible + " pairs";
        if (summary.pairs == 0) { coverage = "No overlap yet"; }
        if (summary.edited) { coverage = summary.pairs + " since edit"; }
        text(dc,120,184,G.FONT_XTINY,coverage,WHITE,177);
        text(dc,120,207,G.FONT_XTINY,"Tap for 4 hours",MUTED,144);
    }
}

class ComparisonDelegate extends WatchUi.BehaviorDelegate {
    private var _view as ComparisonView;
    function initialize(view as ComparisonView) {
        BehaviorDelegate.initialize();
        _view = view;
    }
    function onSelect() as Boolean {
        _view.sleep = !_view.sleep;
        WatchUi.requestUpdate();
        return true;
    }
    function onTap(event as WatchUi.ClickEvent) as Boolean { return onSelect(); }
}
