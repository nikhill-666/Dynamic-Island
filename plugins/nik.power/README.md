# Power Insights (`nik.power`)

The built-in `omarchy.power` panel, extended with battery history and battery
health. It keeps the stock panel's hero (battery icon, status phrase,
percentage), its progress bar, its Stats section and its power-profile picker,
and adds the charts from
[`aabulkhairov/omarchy-battery-insights`](https://github.com/aabulkhairov/omarchy-battery-insights)
below them:

- **Battery history** — level, usage and health for the last 24 hours, 7 days
  or 30 days.
  - **Battery level**: the charge line for the range. Charging is drawn in the
    theme's green, and dotted stretches are time spent asleep.
  - **Usage**: battery used per hour (24h) or per day (7d/30d), split into
    awake use and drain while asleep. Hover any bar or point for details.
  - **Range stats**: time on battery, battery used, average drain (W and %/h),
    how long a full charge lasts at that drain, sleep drain, and when you last
    charged.
  - **Battery health**: maximum capacity against design capacity, cycle count,
    battery age, capacity lost per 100 cycles and per year, the trend measured
    on this machine, and when capacity is projected to reach 80% (the usual
    "service recommended" line).

This is a local fork: the shell substitutes it for `omarchy.power` via
`"omarchy": { "clonedFrom": "omarchy.power" }` in the manifest, so the original
is disabled while this one holds the bar slot.

## Use

| Input | Action |
| --- | --- |
| Left click | open or close the panel |
| Right click | show or hide the battery percentage in the bar |
| `1` `2` `3` | switch the history range (24 hours / 7 days / 30 days) |
| `r` | refresh the panel and reload the logs |
| click a range chip | same as `1`/`2`/`3` |
| wheel / trackpad | scroll the longer chart section |
| `Esc` | close |

`h` `l` `j` `k` and the arrow keys keep their built-in job: they move the
power-profile cursor. Range switching uses the digits instead so the stock
picker is not disturbed.

Available over IPC, e.g. from `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + CTRL + SHIFT + B", "Power insights", "omarchy-shell nik.power range 7d")
```

`omarchy-shell nik.power <open|close|toggle|togglePercentage|range <24h|7d|30d>>`.

## How it works

`Service.qml` runs `bin/battery-insights sample` once a minute (and on every
plug or unplug). It reads the battery through UPower, so any laptop battery
works. On its first run it also imports UPower's recent history, so the charts
are not empty on day one and a shell restart leaves no hole. Logs live in
`${XDG_STATE_HOME:-~/.local/state}/battery-insights/`:

| File | Row | Kept |
| --- | --- | --- |
| `samples.csv` | `epoch,percent,energy_wh,full_wh,rate_w,state` | 31 days |
| `health.csv` | `date,full_wh,design_wh,cycles`, one per day | forever |

`state` is `C` charging, `D` discharging, `F` full, `P` plugged in but
holding (charge limit), `U` unknown. Run `bin/battery-insights info` to see
what the helper knows about your battery.

### Dependencies

Nothing to install on a stock Omarchy system. The logger uses `upower` and
`gdbus` (UPower and GLib), `flock` (util-linux), GNU `awk` and coreutils. No
sudo, no system services, no network access.

## Files

| File | Role |
| --- | --- |
| `Panel.qml` | bar button + panel: stock power UI plus the chart section |
| `PowerModel.js` | the built-in power model (renamed; power-only helpers) |
| `Model.js` | the Battery Insights model (parsing, buckets, health, formatting) |
| `Service.qml` | headless per-minute logger |
| `bin/battery-insights` | the logger/helper itself (upower + gdbus) |
| `LevelChart.qml` `UsageChart.qml` `HealthChart.qml` `AxisLabels.qml` | charts |
| `test/` | node tests for both models |
| `tests/` | `run.sh` (all suites) and `lint.sh` (qmllint) |

`Model.js` is the Battery Insights model on purpose: the chart components
`import "Model.js" as Model`, so it has to own that path. The built-in power
model moved to `PowerModel.js` and `Panel.qml` imports it as `PowerModel`.

## Develop

The model (`Model.js`, `PowerModel.js`) is plain JavaScript with no QML in it
and has tests:

```bash
node --test test/
```

Everything (lint + tests):

```bash
tests/run.sh
```

Saving any file under the plugin directory reloads it in the running shell.
Errors show up in `journalctl --user` or `quickshell log -p $OMARCHY_PATH/shell`.

## Credits

- Charts, logger and `Model.js` from
  [`aabulkhairov/omarchy-battery-insights`](https://github.com/aabulkhairov/omarchy-battery-insights) (MIT).
- Hero, stats and power-profile picker from Omarchy's built-in `omarchy.power`.
