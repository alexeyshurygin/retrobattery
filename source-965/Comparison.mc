using Toybox.Graphics as G;
import Toybox.Lang;

// Both inputs come from this watch. A manual adjustment is not an
// independent prediction, so leave that interval out of the comparison.
module Comparison {
    function gap(garmin as EnergyLog, model as EnergyLog, end) as Lang.Array {
        var count = 0;
        var total = 0;
        if (garmin.ready() && model.ready()) {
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
        if (!log.ready() || now < log.stamp || now-log.stamp >= 1800) { return "--"; }
        return ((log.score(log.last)+50)/100).toString();
    }
}

class ComparisonView extends BatteryView {
    private var _other as EnergyLog?;
    private var _at = 0;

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
        text(dc,120,210,G.FONT_XTINY,stats[0] == 0 ? "Last 4 hours" : pairs,MUTED,144);
    }
}
