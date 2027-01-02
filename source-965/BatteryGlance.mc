import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.Time;
import Toybox.WatchUi;

(:glance)
class BatteryGlance extends WatchUi.GlanceView {
    function initialize() { GlanceView.initialize(); }

    function onUpdate(dc as Graphics.Dc) as Void {
        var now = Time.now().value();
        var score = null;
        var label = "RetroBattery";
        var demo = Application.Properties.getValue("demo") == true;
        var nativeMode = Application.Properties.getValue("estimate") != true;
        if (demo) {
            label = "Demo";
            score = 68;
        } else if (nativeMode && (SensorHistory has :getBodyBatteryHistory)) {
            try {
                var it = SensorHistory.getBodyBatteryHistory({:period=>4, :order=>SensorHistory.ORDER_NEWEST_FIRST});
                var sample = it.next();
                while (sample != null) {
                    var age = now - sample.when.value();
                    if (age >= 0 && age < 1800 && sample.data != null && sample.data >= 0 && sample.data <= 100) {
                        score = sample.data.toNumber();
                        label = "Body Battery";
                        break;
                    }
                    sample = it.next();
                }
            } catch (ex) {}
        } else {
            var data = Application.Storage.getValue("estimate.1");
            if (data instanceof Lang.Array &&
                ((data.size() == 8 && data[0] == 1) ||
                 (data.size() == 11 && (data[0] == 2 || data[0] == 3))) &&
                data[1] instanceof Lang.Number && data[1] >= 0 && data[2] instanceof Lang.Number &&
                now >= data[2] && now-data[2] < 3600 && data[3] instanceof Lang.Number && data[3] >= 3 &&
                data[7] instanceof Lang.Array && data[7].size() == 288) {
                var ring = data[7] as Lang.Array;
                var cell = ring[data[1] % 288];
                if (cell instanceof Lang.Number && cell >= 0 && cell / 256 <= 10000) {
                    score = (cell / 256 + 50)/100;
                    label = "Estimate";
                }
            }
        }
        var x = dc.getWidth()/2;
        var h = dc.getHeight();
        var align = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(0x00ccff, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, h/4, Graphics.FONT_XTINY, label, align);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, h*2/3, score == null ? Graphics.FONT_XTINY : Graphics.FONT_LARGE,
                    score == null ? "Open to update" : score.toString(), align);
    }
}
