import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class BatteryDelegate extends WatchUi.BehaviorDelegate {
    private var _view as BatteryView;

    function initialize(view as BatteryView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onNextPage() as Boolean { return _view.move(1); }
    function onPreviousPage() as Boolean { return _view.move(-1); }

    function onSelect() as Boolean {
        if (!_view.interactive) {
            var details = new BatteryView(true, 1);
            WatchUi.pushView(details, new BatteryDelegate(details), WatchUi.SLIDE_UP);
            return true;
        }
        if (_view.page == 0) { return _view.move(1); }
        return onMenu();
    }

    function onTap(event as WatchUi.ClickEvent) as Boolean { return onSelect(); }

    function onMenu() as Boolean {
        var log = batteryApp().log;
        var menu = new WatchUi.Menu();
        menu.setTitle("RetroBattery");
        if (!log.demo) { menu.addItem("Refresh", :refresh); }
        if (History.capable()) {
            if (!log.demo) { menu.addItem("Compare", :compare); }
            menu.addItem(log.nativeScore ? "Use estimate" : "Use Garmin", :mode);
        }
        if (log.canAnchor(Toybox.Time.now().value())) { menu.addItem("Set estimate", :anchor); }
        if (!log.nativeScore && !log.demo) { menu.addItem("Resting HR", :rest); }
        menu.addItem(log.demo ? "Exit preview" : "Preview", :demo);
        if (!log.demo) {
            var updates = Application.Properties.getValue("updates") == true;
            menu.addItem(updates ? "Pause updates" : "Auto updates", :updates);
        }
        WatchUi.pushView(menu, new BatteryMenu(), WatchUi.SLIDE_UP);
        return true;
    }
}

class BatteryMenu extends WatchUi.MenuInputDelegate {
    function initialize() { MenuInputDelegate.initialize(); }

    (:amoled)
    function compare() {
        var view = new ComparisonView();
        WatchUi.pushView(view, new ComparisonDelegate(view), WatchUi.SLIDE_UP);
    }

    (:mip)
    function compare() {}

    function onMenuItem(item as Lang.Symbol) as Void {
        var app = batteryApp();
        if (item == :compare) { compare(); return; }
        if (item == :rest || item == :anchor) {
            var edit = new NumberPicker(app.log, item == :anchor);
            WatchUi.pushView(edit, new PickerDelegate(edit), WatchUi.SLIDE_UP);
            return;
        }
        if (item == :mode) { Application.Properties.setValue("estimate", app.log.nativeScore); }
        if (item == :demo) { Application.Properties.setValue("demo", !app.log.demo); }
        if (item == :updates) {
            Application.Properties.setValue("updates", Application.Properties.getValue("updates") != true);
        }
        app.reload();
        WatchUi.requestUpdate();
    }
}
