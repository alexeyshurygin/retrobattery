using Toybox.Graphics as G;
import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

class BatteryView extends WatchUi.View {
    const WHITE = 0xffffff;
    const MUTED = 0xaaaaaa;
    const GRID = 0x555555;
    const SKY = 0x00aaff;
    const MINT = 0x00ffaa;
    const AMBER = 0xffaa00;
    const CENTER = G.TEXT_JUSTIFY_CENTER | G.TEXT_JUSTIFY_VCENTER;
    var interactive = false;
    var page = 0;
    private var _w = 240;
    private var _now = 0;
    private var _timer as Timer.Timer?;

    function initialize(details, initial) {
        View.initialize();
        interactive = details;
        page = initial;
    }

    function move(delta) as Boolean {
        if (!interactive) { return false; }
        page = (page + delta + 4) % 4;
        WatchUi.requestUpdate();
        return true;
    }

    function onShow() as Void {
        var app = batteryApp();
        if (app.log != null && !app.log.demo && Time.now().value()-app.now >= 60) { app.updateLog(); }
        if (app.log != null && !app.log.demo && _timer == null) {
            _timer = new Timer.Timer();
            _timer.start(method(:refresh), 60000, true);
        }
    }

    function onHide() as Void {
        if (_timer != null) { _timer.stop(); _timer = null; }
    }

    function refresh() as Void {
        batteryApp().updateLog();
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as G.Dc) as Void {
        var app = batteryApp();
        render(dc, app.log, app.now, app.scheduled);
    }

    private function u(n) { return n * _w / 240; }

    private function ink(dc, color) { dc.setColor(color, G.COLOR_TRANSPARENT); }

    function text(dc, x, y, font, label, color, maxWidth) {
        if (dc.getTextWidthInPixels(label, font) > u(maxWidth)) { font = G.FONT_XTINY; }
        ink(dc, color);
        dc.drawText(u(x), u(y), font, label, CENTER);
    }

    function title(dc, label) { text(dc,120,26,G.FONT_SMALL,label,WHITE,138); }

    private function bolt(dc, x, y, color) {
        ink(dc, color);
        dc.fillPolygon([[x+u(6),y-u(16)],[x-u(10),y+u(2)],[x-u(1),y+u(2)],
                        [x-u(6),y+u(16)],[x+u(10),y-u(3)],[x+u(1),y-u(3)]]);
    }

    private function age(log as EnergyLog) {
        var mins = (_now-log.stamp)/60;
        if (mins < 1) { return "Now"; }
        return mins < 60 ? mins.toString()+"m ago" : (mins/60).toString()+"h ago";
    }

    private function source(log as EnergyLog) {
        if (log.demo) { return log.nativeScore ? "Demo" : "Demo estimate"; }
        return log.nativeScore ? "Garmin" : "Estimate";
    }

    function beginFrame(dc, now) {
        _w = dc.getWidth();
        _now = now;
        dc.setColor(WHITE, G.COLOR_BLACK);
        dc.clear();
        if (dc has :setAntiAlias) { dc.setAntiAlias(true); }
    }

    function render(dc, log as EnergyLog, now, scheduled) {
        beginFrame(dc,now);
        if (page == 3) { details(dc, log, scheduled); }
        else if (!log.ready() || _now-log.stamp >= 21600) { waiting(dc, log); }
        else if (page == 1) { today(dc, log); }
        else if (page == 2) { combined(dc, log); }
        else { overview(dc, log); }
    }

    private function overview(dc, log as EnergyLog) {
        title(dc, log.nativeScore ? "Body Battery" : "RetroBattery");
        var value = ((log.score(log.last)+50)/100).toString();
        var font = _w > 300 ? G.FONT_NUMBER_MEDIUM : G.FONT_NUMBER_HOT;
        var width = dc.getTextWidthInPixels(value, font);
        var old = _now-log.stamp >= 1800;
        bolt(dc, (_w-width)/2-u(5), u(68), old ? AMBER : MINT);
        text(dc,134,68,font,value,WHITE,120);
        var caption = source(log);
        if (log.needsUpgrade()) { caption = log.issue == null ? "Recalculating" : "Reopen to update"; }
        else if (old) { caption = (log.nativeScore ? "" : "Est.  ") + age(log); }
        else if (!log.demo && !log.nativeScore && log.observed < 48) { caption = "Est.  Learning"; }
        text(dc,120,104,G.FONT_XTINY,caption,old ? AMBER : MUTED,186);
        var end = _now/Energy.PERIOD;
        graph(dc,log,end-Energy.FOUR_HOURS+1,end,126,181,false);
        text(dc,120,205,G.FONT_XTINY,"Last 4 hours",WHITE,155);
    }

    private function today(dc, log as EnergyLog) {
        title(dc, "Today");
        var first = (_now-History.localSeconds(_now))/Energy.PERIOD;
        var end = _now/Energy.PERIOD;
        var stats = log.totals(first, end);
        text(dc,71,53,G.FONT_XTINY,"Charged",MINT,92);
        text(dc,169,53,G.FONT_XTINY,"Drained",AMBER,92);
        var font = _w > 300 ? G.FONT_MEDIUM : G.FONT_NUMBER_MILD;
        var enough = stats[3] > 0;
        if (!enough) { font = G.FONT_MEDIUM; }
        text(dc,71,80,font,enough ? stats[0].toString() : "--",WHITE,85);
        text(dc,169,80,font,enough ? stats[1].toString() : "--",WHITE,85);
        ink(dc, GRID);
        dc.drawLine(u(120),u(47),u(120),u(92));
        graph(dc,log,first,end,109,169,false);
        text(dc,120,188,G.FONT_XTINY,"Since midnight",WHITE,165);
        text(dc,120,211,G.FONT_XTINY,source(log),MUTED,142);
    }

    private function combined(dc, log as EnergyLog) {
        title(dc, log.nativeScore ? "Stress" : "HR load");
        ink(dc, SKY);
        dc.fillCircle(u(48),u(55),u(4));
        ink(dc, AMBER);
        dc.fillCircle(u(129),u(55),u(4));
        text(dc,81,55,G.FONT_XTINY,"Rest",WHITE,65);
        text(dc,164,55,G.FONT_XTINY,log.nativeScore ? "Stress" : "Load",WHITE,69);
        var end = _now/Energy.PERIOD;
        graph(dc,log,end-Energy.FOUR_HOURS+1,end,82,168,true);
        text(dc,120,189,G.FONT_XTINY,"Last 4 hours",WHITE,160);
        text(dc,120,212,G.FONT_XTINY,source(log),MUTED,145);
    }

    function grid(dc, top, bottom) {
        var left = u(23);
        var right = u(187);
        var y0 = u(bottom);
        var height = y0 - u(top);
        for (var k = 0; k <= 2; ++k) {
            var y = y0 - k*height/2;
            ink(dc, GRID);
            dc.drawLine(left,y,right,y);
            if (k > 0) {
                text(dc,206,bottom-(bottom-top)*k/2,G.FONT_XTINY,(k*50).toString(),MUTED,38);
            }
        }
    }

    private function graph(dc, log as EnergyLog, first, end, top, bottom, bars) {
        grid(dc,top,bottom);
        if (bars) {
            var left = u(23);
            var right = u(187);
            var y0 = u(bottom);
            var height = y0 - u(top);
            var range = end-first;
            var step = (right-left)/range;
            for (var b = first; b <= end; ++b) {
                var load = log.loadAt(b);
                if (load == null) { continue; }
                var bar = 1 + load*(height-1)/100;
                ink(dc, load < (log.nativeScore ? 26 : 10) ? SKY : AMBER);
                dc.fillRectangle(left+(b-first)*(right-left)/range, y0-bar, step-1, bar);
            }
        }
        if (!trace(dc,log,first,end,top,bottom,bars ? WHITE : SKY,WHITE)) {
            text(dc,105,(top+bottom)/2,G.FONT_XTINY,"No samples",MUTED,145);
        }
    }

    function trace(dc, log as EnergyLog, first, end, top, bottom, line, dot) {
        var left = u(23);
        var right = u(187);
        var y0 = u(bottom);
        var height = y0 - u(top);
        var range = end-first;
        if (range < 1) { range = 1; }
        var previousX = null;
        var previousY = null;
        var lastX = null;
        var lastY = null;
        dc.setPenWidth(u(2));
        ink(dc, line);
        for (var i = first; i <= end; ++i) {
            var cell = log.at(i);
            if (cell == null) { previousX = null; continue; }
            var px = left + (i-first)*(right-left)/range;
            var py = y0 - (cell/256)*height/10000;
            if (cell % 256 >= 128) {
                ink(dc, MINT);
                dc.fillCircle(px,py,u(3));
                ink(dc, line);
            } else if (previousX != null) {
                if (px != previousX || py != previousY) { dc.drawLine(previousX,previousY,px,py); }
            }
            else { dc.fillCircle(px,py,u(1)); }
            previousX = px;
            previousY = py;
            lastX = px;
            lastY = py;
        }
        dc.setPenWidth(1);
        if (lastX != null) {
            ink(dc, dot);
            dc.fillCircle(lastX,lastY,u(3));
        }
        return lastX != null;
    }

    private function row(dc, y, label, value, color) {
        text(dc,76,y,G.FONT_XTINY,label,MUTED,106);
        text(dc,170,y,G.FONT_XTINY,value,color,92);
    }

    private function details(dc, log as EnergyLog, scheduled) {
        title(dc, "Details");
        text(dc,120,51,G.FONT_XTINY,source(log),SKY,172);
        var end = _now / Energy.PERIOD;
        var stats = log.totals(end-Energy.DAY+1,end);
        if (log.nativeScore) {
            var stress = log.loadAt(log.last);
            row(dc,84,"Stress",stress == null ? "--" : stress.toString(),WHITE);
            row(dc,112,"24h gain",stats[3] == 0 ? "--" : stats[0].toString(),MINT);
        } else {
            row(dc,84,"Rest HR",log.rest.toString(),WHITE);
            row(dc,112,"Last HR",log.lastPulse == null ? "--" : log.lastPulse.toString(),WHITE);
        }
        row(dc,140,"24h data",(stats[2]*100/Energy.DAY).toString()+"%",WHITE);
        row(dc,168,"Updated",log.stamp == 0 ? "--" : age(log),WHITE);
        var label = Application.Properties.getValue("updates") == true ? "Auto on" : "Auto off";
        if (log.demo) { label = "Preview"; }
        if (!scheduled) { label = "Auto paused"; }
        if (log.issue != null) { label = log.issue; }
        text(dc,120,201,G.FONT_XTINY,label,scheduled && log.issue == null ? MUTED : AMBER,171);
    }

    private function waiting(dc, log as EnergyLog) {
        title(dc, "RetroBattery");
        bolt(dc,u(120),u(68),SKY);
        var status = log.nativeScore ? "No reading" : "Learning";
        var info = log.nativeScore ? "Check Body Battery" : "Wear your watch";
        var hint = log.nativeScore ? "Sync and retry" : "Need 15 min of HR";
        if (log.last >= 0 && _now-log.stamp >= 21600) {
            status = "No recent data";
            info = "Last  " + age(log);
            hint = "Wear the watch";
        }
        if (log.issue != null) { info = log.issue; }
        text(dc,120,109,G.FONT_MEDIUM,status,WHITE,222);
        text(dc,120,143,G.FONT_XTINY,info,MUTED,210);
        text(dc,120,168,G.FONT_XTINY,hint,MUTED,197);
        text(dc,120,201,G.FONT_XTINY,"MENU for demo",SKY,160);
    }
}

class NumberPicker extends WatchUi.View {
    var value = 0;
    var setLevel = false;
    private var _suggested = 60;
    private var _repeat as Timer.Timer?;
    private var _held = 0;
    private var _ticks = 0;
    private var _released = 0;
    private var _releasedAt = 0;
    function initialize(log as EnergyLog, level) {
        View.initialize();
        setLevel = level;
        if (level) {
            value = (log.score(log.last)+50)/100;
        } else {
            _suggested = log.rest;
            value = Application.Properties.getValue("rest");
            if (!(value instanceof Lang.Number) || value < 30 || value > 110) { value = 0; }
        }
    }
    function change(delta) as Boolean {
        if (setLevel) { value = Energy.clamp(value+delta,0,100); }
        else { value = value == 0 ? _suggested : Energy.clamp(value+delta,30,110); }
        WatchUi.requestUpdate();
        return true;
    }

    // One immediate step. An UP hold can also produce MENU on these watches.
    // Only the estimate editor owns the hold, leaving Resting HR's Auto intact.
    function press(direction) as Boolean {
        if (!setLevel || direction == 0) { return false; }
        if (_held == direction) { return true; }
        stopRepeat();
        _held = direction;
        _ticks = 0;
        _released = 0;
        change(direction);
        if (value > 0 && value < 100) {
            try {
                _repeat = new Timer.Timer();
                _repeat.start(method(:repeatTick),60,true);
            } catch (ex) {
                // A busy timer pool must still allow single-step editing.
                _repeat = null;
            }
        }
        return true;
    }

    function repeatTick() as Void {
        if (_held == 0 || _repeat == null) { return; }
        ++_ticks;
        // Wait 360 ms, then shorten the step from 180 to 120 to 60 ms.
        if (_ticks < 6 || (_ticks < 12 && _ticks % 3 != 0) ||
            (_ticks >= 12 && _ticks < 20 && _ticks % 2 != 0)) { return; }
        change(_ticks < 32 ? _held : 2*_held);
        if (value == 0 || value == 100) { stopTimer(); }
    }

    private function stopTimer() {
        if (_repeat != null) { _repeat.stop(); _repeat = null; }
    }

    function stopRepeat() {
        stopTimer();
        if (_held != 0) {
            _released = _held;
            _releasedAt = System.getTimer();
            _held = 0;
        }
    }

    function release(direction) as Boolean {
        if (!setLevel || direction == 0) { return false; }
        if (_held == direction) { stopRepeat(); }
        return true;
    }

    function pageStep(direction) as Boolean {
        // Some devices report both the physical key and a page action.
        // A fresh physical press is always counted, even on a rapid double tap.
        if (_held != 0) { return true; }
        if (_released == direction && System.getTimer()-_releasedAt < 150) {
            _released = 0;
            return true;
        }
        return change(direction);
    }

    function onHide() as Void { stopRepeat(); }

    function onUpdate(dc as G.Dc) as Void {
        var w = dc.getWidth();
        var align = G.TEXT_JUSTIFY_CENTER | G.TEXT_JUSTIFY_VCENTER;
        dc.setColor(G.COLOR_WHITE, G.COLOR_BLACK);
        dc.clear();
        dc.drawText(w/2,w/5,G.FONT_SMALL,setLevel ? "Set estimate" : "Resting HR",align);
        dc.setColor(0x00aaff,G.COLOR_TRANSPARENT);
        var autoRest = !setLevel && value == 0;
        dc.drawText(w/2,w*2/5,autoRest ? G.FONT_LARGE : G.FONT_NUMBER_MEDIUM,
            autoRest ? "Auto" : value.toString(),align);
        dc.setColor(G.COLOR_WHITE,G.COLOR_TRANSPARENT);
        dc.drawText(w/2,w*3/5,G.FONT_XTINY,"UP / DOWN to edit",align);
        dc.drawText(w/2,w*7/10,G.FONT_XTINY,setLevel ? "Hold to speed up" : "MENU for auto",align);
        dc.drawText(w/2,w*4/5,G.FONT_XTINY,"START to save",align);
    }
}

class PickerDelegate extends WatchUi.BehaviorDelegate {
    private var edit as NumberPicker;
    function initialize(view as NumberPicker) { BehaviorDelegate.initialize(); edit = view; }
    function direction(key) {
        if (key == WatchUi.KEY_UP || key == WatchUi.KEY_MENU) { return 1; }
        return key == WatchUi.KEY_DOWN ? -1 : 0;
    }
    function onKeyPressed(event as WatchUi.KeyEvent) as Boolean {
        return edit.press(direction(event.getKey()));
    }
    function onKeyReleased(event as WatchUi.KeyEvent) as Boolean {
        return edit.release(direction(event.getKey()));
    }
    function onNextPage() as Boolean { return edit.pageStep(-1); }
    function onPreviousPage() as Boolean { return edit.pageStep(1); }
    function onBack() as Boolean {
        edit.stopRepeat();
        return false;
    }
    function onMenu() as Boolean {
        if (!edit.setLevel) { edit.value = 0; WatchUi.requestUpdate(); }
        return true;
    }
    function onSelect() as Boolean {
        edit.stopRepeat();
        var app = batteryApp();
        var saved = true;
        if (edit.setLevel) {
            saved = History.setAnchor(app.log,edit.value,Time.now().value());
        } else {
            Application.Properties.setValue("rest",edit.value);
        }
        app.reload();
        if (!saved) { app.log.issue = "Adjust failed"; }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }
}
