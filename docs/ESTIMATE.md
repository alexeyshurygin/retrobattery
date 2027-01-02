# How RetroBattery estimates energy

This is a transparent, independent scoring rule for the Forerunner 935. The default coefficients are design choices. They have not been validated against physical recovery. The model never reads a Garmin score to set or train an estimate. The algorithm generates a personal trend. It cannot reproduce Garmin's HRV-based calculation. The 965 defaults to its own [recorded Body Battery history](https://developer.garmin.com/connect-iq/api-docs/Toybox/SensorHistory.html#getBodyBatteryHistory-instance_function) and can switch to this estimate for comparison.

## Inputs

1. Average valid watch heart-rate samples from 30 to 230 bpm in each completed five-minute interval. Ignore missing values, out-of-range readings and future timestamps. A new visit to the same interval never charges or drains the estimate again.
2. Use the manually configured resting heart rate or the [watch profile](https://developer.garmin.com/connect-iq/api-docs/Toybox/UserProfile/Profile.html) resting heart rate. If the profile value is unavailable, try the seven-day average on watches that provide it, then fall back to 60 bpm. A setting outside 30–110 bpm uses the profile. The upper limit comes from the top of the generic heart-rate zones and falls back to 180 bpm.
3. Calculate relative load as the percentage of the span between resting and maximum heart rate, rounded and limited to 0–100. A recent step-count change can raise this floor to about one third of average steps per minute, capped at 35. The floor applies only to overlapping new intervals. Counter resets, a change of date and gaps longer than an hour disable it.
4. Use the watch's scheduled sleep and wake times. If these are missing or implausible, use 23:00–07:00 local time. This models the usual rest window only. Stillness, illness, caffeine and irregular schedules can all affect the estimate.

## Starting level

A watch might supply only the most recent hours. Starting at the same value in the morning and at bedtime makes the estimate depend heavily on how many hours were available.

At the beginning of the first observed interval, the default starting level is 30 at the usual bedtime and 85 at wake time. It rises linearly between those times and falls linearly over the rest of the day. These values are assumptions. The time-of-day baseline applies once at startup or after an interruption of more than six hours. It does not add samples, automatically refill energy each morning or reset a continuous recording at midnight.

The widget needs three observed intervals before it shows an estimate. Missing intervals stay empty and changes across a gap are excluded from the daily totals.

## Change per interval

Let `r` be relative load as a fraction from 0 to 1 and `s` the preceding score from 0 to 100. The rate is in points per hour. The recovery and drain multipliers start at 1.00.

```text
base = -1.75 - 9r - 36r²
during scheduled sleep
    credit = clamp(4 + (100 - s)/4, 4, 20)
    rate = min(11, base + credit × clamp((0.24 - r)/0.18, 0, 1))
during the rest of the day
    rate = base + 3.4 × clamp(1 - r/0.10, 0, 1)
    if rate > 0, multiply by (1 - 0.45 × s/100)
if rate > 0, multiply by the recovery multiplier
otherwise, multiply by min(1, 0.5 + 0.75 × s/100) × clamp(s/20, 0.1, 1) × drain multiplier
next = clamp(s + rate/12, 0, 100)
```

The widget rounds each five-minute change to hundredths of a point. A quiet interval during scheduled sleep earns full rest credit up to 6% of heart-rate reserve. Credit falls to zero at 24%. An initially low score can recover faster overnight. The credit falls as the reserve fills. Below 20 points, drain slows further so longer efforts are less likely to erase all differences by bedtime.

## Manual corrections

**Set estimate** updates the latest reading on this watch. It keeps the original load, breaks the chart line and excludes the adjustment itself from gains and losses. A first correction establishes a new starting point.

The next correction can adjust one multiplier if the previous correction is still in the rolling history and all of the following hold.

- At least 12 consecutive five-minute steps connect the two corrections, with no missing readings.
- The series, including the reference values, stayed above 0 and below 100.
- At least four points were gained or lost in the dominant direction. Movement in that direction was at least three times the opposite movement.
- The correction was at least one point away from the prediction.

The widget applies half of the relative error to the dominant rate. For example, if the estimate dropped by 10 points and the corrected drop is 8, the drain multiplier falls from 1.00 to 0.90. Each adjustment is limited to 0.15 in either direction and each multiplier stays between 0.65 and 1.40. The new rates apply only to future intervals. Corrections do not transfer between devices.

## Upgrading from 0.1 or 0.2

When an older estimate opens in the foreground, the widget recalculates its existing load samples in batches of up to 36. It keeps both rate multipliers, the most recent manually adjusted reading and earlier scores intact. If that reading has rolled out of the history, recalculation starts from the earliest remaining score. The old series stays visible until all batches are ready. Closing the widget early leaves the saved series available for a later attempt. Native Body Battery history is stored separately and is never recalculated.

## Simulator checks

The following checks use synthetic input and the same model code on both watches. They test consistency when the history length changes. They do not measure agreement with a person's Body Battery.

The reference day uses a resting rate of 60, an upper rate of 180, 78 bpm by day and 72 bpm from 23:00 to 07:00. Every run ends at 07:00. The exercise case replaces 17:00–18:00 with 164 bpm. Each watch profile produced the same results.

| Available input | 0.1 score | 0.2 score | 0.3 score |
| --- | ---: | ---: | ---: |
| Last 4 hours | 58.74 | 79.31 | 80.86 |
| Last 5 hours 45 minutes | 62.52 | 78.12 | 82.66 |
| Last 6 hours | 63.06 | 78.00 | 82.98 |
| Last 20 hours | 20.99 | 77.77 | 85.53 |
| Full day | 20.99 | 76.64 | 85.09 |
| Full day with exercise | 20.99 | 60.73 | 79.23 |
| Seven repeated reference days | 20.99 | 68.36 | 85.10 |
| Seven repeated exercise days | — | 54.95 | 78.51 |

With 90 and 120 minutes of exercise, both 0.2 scores were 54.95. Version 0.3 produced 77.63 and 76.57. The model still depends strongly on the overnight heart rate. After the one-hour exercise period, changing the sleep input from 72 bpm to 74 bpm reduced the next morning’s score from 79.23 to 71.94.

A separate test restored the saved log between 40 half-hour updates. All 240 readings remained available and the last score matched a single run over the same 20 hours. See [the model tests](../tests/ModelTest.mc) for the history-length, correction and upgrade checks.

## Sampling and data retention

The watch can expose a shorter sensor history than the 24 hours plotted here. The widget requests recent samples, keeps at most 288 five-minute entries per mode and computes changes only between adjacent recorded entries. Charged and drained totals accumulate positive and negative changes separately, from local midnight. Values for days with incomplete coverage are partial.

**Details → 24h data** is the fraction of those 288 intervals with at least one usable reading, rounded down to a whole percent. For example, 20 hours of continuous samples fill 240 intervals and display 83%. Wearing the watch before the widget first runs only contributes the history the watch still exposes. With automatic updates enabled, successive background runs can keep earlier samples as the watch's sensor history rolls forward.

The combined chart shows the energy line in white. In estimate mode the bars show relative heart-rate load, blue below 10% and orange otherwise. Native mode uses Garmin stress, blue through 25 and orange above. Missing values leave holes. A score of zero is valid.

On the 965, **Compare** shows each latest reading if it is less than 30 minutes old. The native series can extend into the current five-minute interval. The estimate uses completed intervals only. The comparison averages absolute point differences over intersecting intervals in the four-hour window, then rounds to the nearest point. A manual adjustment affects later estimates even though the adjustment interval itself is skipped. No comparison is shown until the estimate is ready and both series have at least one matching reading. This measures agreement on one watch. It cannot establish accuracy on different hardware.

Tap **Compare** or press **START** on that screen to see **Sleep window**. The columns use the same first and last matching completed intervals from the most recent scheduled night, including a night in progress. Change needs at least two pairs. A correction resets the comparison to intervals after that edit. The pair count helps distinguish a persistent starting gap from different overnight changes. Neither screen adjusts the estimate.

The 935 runs Connect IQ 3.1.6. Its background worker passes the rolling log between events using [Background.getBackgroundData and Background.exit](https://developer.garmin.com/connect-iq/api-docs/Toybox/Background.html#getBackgroundData-instance_function). On delivery the foreground widget commits the log to local storage. The 965 can [save from the background](https://developer.garmin.com/connect-iq/api-docs/Toybox/Application/Storage.html#setValue-instance_function) directly. The 965 glance reads recent Garmin data or a cached estimate and suppresses stale values.

For gaps longer than four hours, the 965 requests the last day of native Body Battery and stress history [by duration](https://developer.garmin.com/connect-iq/api-docs/Toybox/SensorHistory.html#getBodyBatteryHistory-instance_function). This avoids a large allocation when a background run starts with no saved history. Short native updates continue to request a sample count. The same five-minute time boundaries apply to both paths. The heart-rate requests for the independent estimate are unchanged.
