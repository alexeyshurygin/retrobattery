# How RetroBattery estimates energy

This is a transparent, independent scoring rule for the Forerunner 935. The coefficients are design choices. They have not been fitted to Garmin data or validated against physical recovery. The algorithm generates a personal trend. It cannot reproduce Garmin's HRV-based calculation. The 965 defaults to its own [recorded Body Battery history](https://developer.garmin.com/connect-iq/api-docs/Toybox/SensorHistory.html#getBodyBatteryHistory-instance_function) and can switch to this estimate for comparison.

## Inputs

1. Average valid watch heart-rate samples from 30 to 230 bpm in each completed five-minute interval. Ignore missing values, out-of-range readings and future timestamps. A new visit to the same interval never charges or drains the estimate again.
2. Use the manually configured resting heart rate or the [watch profile](https://developer.garmin.com/connect-iq/api-docs/Toybox/UserProfile/Profile.html) resting heart rate, with a 60 bpm fallback. A setting outside 30–110 bpm uses the profile. The upper limit comes from the top of the generic heart-rate zones and falls back to 180 bpm.
3. Calculate relative load as the percentage of the span between resting and maximum heart rate, rounded and limited to 0–100. A recent step-count change can raise this floor to about one third of average steps per minute, capped at 35. The floor applies only to overlapping new intervals. Counter resets, a change of date and gaps longer than an hour disable it.
4. Use the watch's scheduled sleep and wake times. If these are missing or implausible, use 23:00–07:00 local time. This models the usual rest window only. Stillness, illness, caffeine and irregular schedules can all affect the estimate.

## Change per interval

Let `r` be the relative load divided by 100 and `s` the preceding 0–100 score. The model uses the following rates in points per hour.

```text
base = -2.6 - 11r - 32r²
rest during scheduled sleep = 13.5 × max(0, 1 - r/0.20)
rest at other times        =  4.8 × max(0, 1 - r/0.06)
rate = base + applicable rest
if rate > 0, multiply it by (1 - 0.36 × s/100)
next = clamp(s + rate/12, 0, 100)
```

The widget stores hundredths of a point. Quiet periods replenish energy, particularly during scheduled sleep. Higher heart rates increase the drain. Replenishment slows near the top of the scale. The initial reserve is 50 before processing available history. A gap over six hours starts a fresh estimate, with three observed intervals required before displaying it. Gaps are never filled by drawing a continuous line or assuming rest.

A manual starting point changes the latest recent live estimate, retains its load and breaks the chart line at that interval. The next reading uses that starting point. Subsequent adjustments do not train the model or change Garmin records.

## Sampling and data retention

The watch can expose a shorter sensor history than the 24 hours plotted here. The widget requests recent samples, keeps at most 288 five-minute entries per mode and computes changes only between adjacent recorded entries. Charged and drained totals accumulate positive and negative changes separately, from local midnight. Values for days with incomplete coverage are partial.

The combined chart shows the energy line in white. In estimate mode the bars show relative heart-rate load, blue below 10% and orange otherwise. Native mode uses Garmin stress, blue through 25 and orange above. Missing values leave holes. A score of zero is valid.

On the 965, **Compare** shows each latest reading if it is less than 30 minutes old. The native series can extend into the current five-minute interval. The estimate uses completed intervals only. The comparison averages absolute point differences over intersecting intervals in the four-hour window, then rounds to the nearest point. A manual adjustment affects later estimates even though the adjustment interval itself is skipped. No comparison is shown until the estimate is ready and both series have at least one matching reading. This measures agreement on one watch. It cannot establish accuracy on different hardware.

The 935 runs Connect IQ 3.1.6. Its background worker passes the rolling log between events using [Background.getBackgroundData and Background.exit](https://developer.garmin.com/connect-iq/api-docs/Toybox/Background.html#getBackgroundData-instance_function). On delivery the foreground widget commits the log to local storage. The 965 can [save from the background](https://developer.garmin.com/connect-iq/api-docs/Toybox/Application/Storage.html#setValue-instance_function) directly. The 965 glance reads recent Garmin data or a cached estimate and suppresses stale values.
