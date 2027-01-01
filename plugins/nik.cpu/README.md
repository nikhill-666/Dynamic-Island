# CPU Traces (`nik.cpu`)

A bar gauge that fills with the average CPU load, and a panel behind it showing
one large animated spark line for the whole package beside a compact RAM gauge,
a cooling card with fans and thermals, and a trace for every logical core
beneath.

```
bar:   ▮  a vertical fill gauge, coloured by load band — no glyph, no number
panel: the average trace + live percentage | RAM gauge, cooling, one trace per core, power profile
```

Same visual language as `nik.ping`: age-derived scrolling traces, an eased
leading edge, theme green / amber / red bands, and a panel that does all the
sampling for the chip.

## Design

**The bar is a gauge, not a label.** It carries no glyph and no number. Its
height is the current average load and its colour is the load band; the exact
percentage is in the tooltip and the panel. Clicking anywhere on it opens the
panel.

**The panel can be pinned.** The pin button in the header keeps it on screen
while you work elsewhere: the layer surface's input region shrinks to the card,
so clicks outside reach the applications behind it instead of dismissing the
panel. Closing the panel clears the pin, and opening another shell popout still
takes the bar's single popout slot.

**Fans get their own card.** The fan glyph spins in three stages — slow, medium
and fast — chosen from the RPM, so it reflects what the firmware is doing rather
than just that a fan is on. The spin period eases between stages rather than
snapping, so crossing a threshold speeds up or slows down the glyph smoothly. A
stopped fan does not spin. The panel discovers the fan hwmon device once at
startup instead of hardcoding `hwmon5`, because hwmon numbering changes between
boots; the `acpi_fan` node is skipped because on this ThinkPad it reports a
placeholder 0 RPM while the real fans live under the `thinkpad` node. Both fans
are shown side by side when both exist.

**Temperatures share the cooling row.** The fan card sits under the CPU card
and the thermal card under the RAM card, so the two rows use the same 75 / 25
split. CPU package (`coretemp`), NVMe composite and the Wi-Fi radio are stacked
in the narrower right-hand card. They use the same green / amber / red bands as
everything else, with thresholds separate from the CPU and RAM ones. The
per-core `coretemp` sensors are deliberately not shown: there are fewer labelled
cores than logical CPUs on this hybrid package, so they cannot be mapped 1:1 to
the core grid.

**The bottom of the panel carries the power profile.** Three buttons read and
write the same profile the first-party power panel does, through
`omarchy-powerprofiles-list` and `omarchy-powerprofiles-set autodetect`. The
list is re-read when the panel opens, and after a successful change, so the
active button stays honest.

**The panel is the only sampler.** `BarWidget.qml` never reads `/proc/stat`; the
gauge reads its percentage and band from the panel. There is exactly one code
path deciding what "14% busy" means. Sampling continues while the panel is
closed (unless `pollWhenClosed` is off), so opening it usually shows a warm
history.

**The average trace and RAM share the top row, 75 / 25.** Each sits in its own
faint rounded frame, so the two readouts separate without a heavy rule. CPU gets
the waveform; RAM gets a vertical gauge. Memory is a level rather than a
waveform — a trace mostly shows the same line drifting — so the gauge answers
"how much headroom is left" at a glance. It shows used / total, the percentage,
and the swap figure only while swap is actually in use. `used` is total minus
`MemAvailable`, so reclaimable cache is not counted as pressure.

**CPU usage is a counter delta, not a gauge read.** `/proc/stat` reports time
consumed since boot. Each read is kept until the next one; the difference is the
usage across that interval. `idle` includes `iowait`, and `guest`/`guest_nice`
are excluded from the total because the kernel already counts them in
`user`/`nice`.

**The axis is fixed at 0-100%, unlike the ping traces.** Cores are only
comparable on the same scale, and a per-trace auto axis would make an idle core
look as busy as a pinned one. The trade-off is that a quiet machine draws its
traces low on the canvas; the threshold guides and band colours carry the
meaning that a rescaled axis would otherwise add.

**History is not seeded.** The ping traces pad a new window with the first
reading so they look full immediately. CPU readings are bursty, and doing that
here would draw a flat plateau that never happened. A fresh shell starts with a
single point and the trace grows in from the left; within one `spanSeconds` it
is full.

**Position comes from timestamps, not sample index.** Every point slides
rightward by one slot per interval and falls off the right edge. The newest
point is eased into each new value across one interval. A closed panel costs one
`cat /proc/stat /proc/meminfo` per interval and no drawing at all; with it open,
the canvases repaint at 30fps.

**Core tiles wrap.** Two columns for up to four cores, three up to twelve, four
above that. They are modelled by count rather than by the history array, so
replacing the history every interval does not destroy and rebuild every tile.
Each core's trace and percentage use a continuous heat ramp — green below the
good threshold, blending through amber at the fair threshold and into red at
100% — so a busier core warms up gradually instead of snapping between bands.
The average trace keeps the discrete bands because its colour is also the
panel header and bar gauge's severity signal.

## Configuration

Settings live flat in the `nik.cpu` bar layout entry in
`~/.config/omarchy/shell.json` — every key except `id` is a setting:

```json
{
  "id": "nik.cpu",
  "intervalSeconds": 1,
  "spanSeconds": 60,
  "goodPercent": 50,
  "fairPercent": 80,
  "ramGoodPercent": 70,
  "ramFairPercent": 90,
  "fanSlowRpm": 3500,
  "fanFastRpm": 6000,
  "tempGoodC": 75,
  "tempFairC": 90
}
```

| Key | Default | Meaning |
| --- | --- | --- |
| `intervalSeconds` | `1` | How often `/proc/stat` is read; also the resolution of every point. |
| `spanSeconds` | `60` | Trace window, and the exact span the min/avg/max figures describe. |
| `goodPercent` | `50` | CPU green below this. |
| `fairPercent` | `80` | CPU amber below this. At or above: red. |
| `ramGoodPercent` | `70` | RAM green below this. Higher than CPU because half-full memory is ordinary. |
| `ramFairPercent` | `90` | RAM amber below this. At or above: red. |
| `fanSlowRpm` | `3500` | Below this the fan glyph spins slowly. |
| `fanFastRpm` | `6000` | At or above this it spins fast; between the two, medium. |
| `tempGoodC` | `75` | Temperatures below this are green. |
| `tempFairC` | `90` | Temperatures below this are amber; at or above: red. |
| `showCores` | `true` | Draw the per-core grid. Turn off on very high core counts. |
| `pollWhenClosed` | `true` | Keep sampling while the panel is closed. |

If `fairPercent` or `ramFairPercent` is set below its good threshold, the pair is
reordered, so a typo turns into a wider band rather than turning everything
green or red.

## Controls

| Action | Result |
| --- | --- |
| Click the bar gauge | Toggle the panel |
| Hover the bar gauge | Tooltip with the exact average |
| Middle-click the bar gauge | Sample now |
| `Escape` | Close the panel |
| Click the pin button | Keep the panel open (or unpin it) |
| Click a power-profile button | Switch the system power profile |
| Click the panel's refresh button | Sample now |
| `omarchy-shell nik.cpu toggle` | Toggle from a keybind |
| `omarchy-shell nik.cpu refresh` | Sample now |
| `omarchy-shell nik.cpu pin` | Toggle pinned from a keybind |
| `omarchy-shell nik.cpu profile balanced` | Switch power profile from a keybind |

## Cost

- **Closed panel:** one `cat /proc/stat /proc/meminfo` per `intervalSeconds`
  (default 1s), plus a handful of tiny sysfs fan and temperature reads.
- **Open panel:** the same sampling, plus 30fps Canvas repaints for the average
  and each core tile. Twelve 20px canvases are cheap; `showCores: false` halves
  the paint work if it ever matters.
- No shell subprocess, no `top`/`btop` polling, no per-core process.

## Tests

```bash
node tests/model.test.mjs
```

The test strips the QML `.pragma library` line and checks the `/proc/stat`
parser, counter deltas, bad-counter handling, bands, easing, `/proc/meminfo`
parsing and byte formatting against known values. No Qt installation is needed.

## Notes for editing

- Nerd Font codepoints above U+FFFF need brace syntax, `"\u{F035B}"`. `"\uF035B"`
  is parsed as U+F035 followed by a literal "B" and silently paints the wrong
  glyph.
- Rotating a bare `Text` glyph spins its advance box, not its ink, so it appears
  to wobble. Wrap it in `OpticalGlyph`, which centres the painted ink, and
  rotate that.
- `IpcHandler` comes from `Quickshell.Io`, not `Quickshell`.
- In Quickshell 0.3.x `StdioCollector.text` is a **property**, not a method.
- `Process` must be a sibling of the `KeyboardPanel`, not a child; its
  `contentItem` only accepts `Item`s.
- A layout change (adding or removing the `nik.cpu` entry) needs
  `omarchy restart shell`; inline setting edits reload live. If an edited
  component appears stale, restart the shell rather than trusting the plugin
  rescan.
