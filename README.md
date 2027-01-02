# RetroBattery

An offline energy widget for Garmin Forerunner 935 and 965. The 935 estimates an energy reserve on a 0–100 scale. On the 965 the widget displays Garmin's Body Battery reading by default.

![Forerunner 935 sample energy, today's balance, heart-rate load and details](docs/fr935.png)

![Forerunner 965 sample Body Battery, today's balance, stress and details](docs/fr965.png)

These previews use demo data, drawing commands recorded in the Connect IQ simulator and Garmin font measurements. Both watch profiles have been tested in the simulator. Physical battery use, accuracy and long-term data coverage still need testing on a watch.

## Using the widget

Open RetroBattery once after installation to start history updates. Keep wrist heart rate enabled. A 935 needs at least three five-minute intervals with valid heart-rate data to show a score. It can use recent history already on the watch.

| Action | Result |
| --- | --- |
| Open the widget | View the current score and last four hours. An amber bolt marks data at least 30 minutes old. |
| Press START or tap the overview | View the energy gained and spent since local midnight. |
| Press DOWN or swipe up | See the energy line over color-coded heart-rate load on the 935 or Garmin stress on the 965. Blue shows lower readings and orange shows higher readings. |
| Press DOWN again | Check coverage, the last update and automatic updates. |
| Hold MENU, or press START on a detail page | Refresh, preview sample data, adjust estimates or toggle automatic updates. |
| Press BACK | Leave a detail view or cancel an edit. |

On the 935, UP and DOWN on the initial widget stay in the system widget loop. Press START first to navigate within RetroBattery. On the 965, add the glance and open it for the full widget.

### Aligning the 935 with a second watch

1. Wear both watches and check the 965's current Body Battery.
2. On the 935 open **MENU → Set estimate**. Tap UP or DOWN for one point. Hold either button to speed up, release to stop, then press START to save or BACK to cancel. The option is available with a recent live estimate. The adjustment is excluded from charged and drained totals.
3. Compare again after a few hours or after a night of wear. If needed, correct the estimate again. The first correction sets the level. Later corrections can tune the rate of recovery or drain when the data covers at least one continuous hour with a clear trend. Each watch learns separately.

On the 965, choose **MENU → Use estimate** to adjust its estimate in the same way. Choose **Use Garmin** to return to the watch's own score. Editing an estimate never changes Garmin data.

**MENU → Resting HR** adjusts the personal baseline used for future readings. Press MENU in the editor and then START to restore automatic selection. Check your usual sleep and wake times in your Garmin profile. They affect when the model gives more credit for quiet heart rate.

### Comparing both scores on the 965

[See the comparison screen with synthetic readings](docs/compare.png)

Open **MENU → Compare** in live mode. White shows Garmin Body Battery. Blue shows the 935 model using heart rate, steps and the profile from this 965. The graph spans four hours. The average gap is the mean absolute difference in points for matching five-minute intervals. A pair requires both readings, and the interval of a manual adjustment is excluded. If only a few pairs are available, check again after wearing the watch for longer.

Tap the comparison graph or press **START** to see **Sleep window**. Compare the first and last matching scores and the change overnight. The count shows how much of the scheduled sleep window was recorded. Tap again to return. Opening Compare never sets the estimate or trains its rates.

**Use estimate** switches the main 965 display to the estimate. **Use Garmin** switches back to recorded Garmin scores. The two histories are separate. Preview mode is visibly labeled and never overwrites either history.

## What the numbers mean

The 935 lacks the [Connect IQ Body Battery and stress history methods](https://developer.garmin.com/connect-iq/api-docs/Toybox/SensorHistory.html#getBodyBatteryHistory-instance_function). Garmin [describes its inputs](https://www8.garmin.com/manuals/webhelp/forerunner945/EN-US/GUID-87E1392B-2C55-40B7-A1FF-3AB9252DA0A0.html). RetroBattery uses an independent, unvalidated heuristic on this watch. It has no beat-to-beat HRV history, actual sleep staging or Garmin stress scores. The result can diverge considerably from Body Battery. Use it for personal trend comparisons only.

- The estimate starts with a time-of-day baseline at the earliest available reading. The first four hours of observations are marked as learning. [How the model works](docs/ESTIMATE.md) explains the assumptions and how corrections affect future readings.
- A 965 in native mode displays the latest available Garmin score. If that data is missing, RetroBattery waits for a reading. In both modes the widget calculates its graphs and totals from available five-minute samples, so totals can differ from Garmin Connect.
- Graphs leave gaps when samples are missing. **Details → 24h data** counts five-minute intervals with a reading in the selected mode. A watch can have been worn longer than the available history. After six hours without a reading the widget hides the old score.

When upgrading from 0.1 or 0.2, open the widget and leave it on screen briefly. On the 965 open **Compare** or **Use estimate** to load the estimate. The first open recalculates the stored estimates after the most recent manual starting point. The widget preserves manual corrections and rate adjustments. No reinstall is needed.

## Install

Use a signed build for your exact watch. The base application ID and the private beta ID are distinct.

| Use | File produced locally |
| --- | --- |
| USB install, Forerunner 935 | `build/fr935/RBATTERY.PRG` |
| USB install, Forerunner 965 | `build/fr965/RBATTERY.PRG` |
| [Private Connect IQ beta](https://apps-developer.garmin.com/en-US/developer/upload) | `build/beta/RetroBatteryBeta.iq` |
| [Public Connect IQ submission](https://developer.garmin.com/connect-iq/submit-an-app/) | `build/store/RetroBattery.iq` |

For USB installation copy the model-specific `RBATTERY.PRG` into `GARMIN/APPS` on the watch, eject safely and disconnect. The scripts only create local files.

For wireless testing, open the [Connect IQ Developer Dashboard](https://apps-developer.garmin.com/en-US/developer/dashboard). Choose **Upload an App** and select **Beta App** for the first upload. For updates, open the **RetroBattery** listing marked **BETA** and choose **Upload New Version**. Upload `RetroBatteryBeta.iq` once for both watches.

Use the same Garmin account in Connect IQ Store on your phone. If the link opens the developer site on iPhone, [change the host to `apps.garmin.com`](https://forums.garmin.com/developer/connect-iq/f/connect-iq-web-store/427584/developer-dashboard-link/1996315?pifragment-1298=2), keep the same `/apps/…` path and tap the link in Notes or Mail. Install or update the widget, sync in Garmin Connect, then repeat for the second watch.

Use the [listing text](listing/description.txt), [cover](listing/cover.png) and separate PNGs for the [935](listing/screens-935) or [965](listing/screens-965) in Garmin's upload form.

## Build and test

Install the [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/), Java, the fr935 and fr965 device profiles and Python 3.9+. The Python build helper uses only the standard library. Activate your existing virtual environment. Set `CIQ_HOME` if the SDK is outside the SDK Manager default, and set `CIQ_DEVELOPER_KEY` to your private developer signing key. Local alternatives are `.local/sdk` and `.local/developer_key.der`. Keep the same key and app IDs for updates.

```sh
python3 scripts/build.py fr935
python3 scripts/build.py fr965
python3 scripts/build.py fr935 --demo
python3 scripts/build.py fr935 --test
python3 scripts/build.py fr965 --test
python3 scripts/build.py --beta
python3 scripts/build.py --store
```

Tests need a graphical session. Run one simulator test at a time. Demo and test programs go under `build/demo` and `build/test` respectively. Release packages exclude test functions.

## Privacy and power use

RetroBattery uses sensor history, the watch profile and background processing. All calculations run on the watch. The widget requests no location, phone communications or network permissions. It does not record an activity or start a continuous heart-rate stream. See the [privacy notice](docs/PRIVACY.md).

The widget checks for new history when opened, every minute while visible and roughly every 30 minutes in the background. The operating system can delay or skip background events. **Pause updates** stops the scheduled task. Older data may drop out of the watch's own history between visits.
