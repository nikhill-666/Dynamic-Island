# Equaliser (Tiled)

A standalone stereo L/R CAVA audio equaliser built as a tiled Quickshell widget
(`TiledWindow` / Hyprland `FloatingWindow`). Deploy installs it to
`~/.config/quickshell/equaliser/` and registers
`~/.local/share/applications/cava-eq-window.desktop`, so it is also picked up
by the MU/TH/UR app launcher.

## Launch

- Pick **Equaliser (Tiled)** in the MU/TH/UR launcher (`SUPER + ALT + M`)
- Or run `~/.config/quickshell/equaliser/launch-equaliser.sh` (launch-or-focus)

## Controls

- Left/right panes show stereo cava bands at up to 512 bands per channel
  (scaled to window width)
- Hover: title, hostname, current mode chip and settings gear
- Right-click: mode, bar colour (live theme palette), playback/mic input,
  bar opacity, card opacity
- Modes: `BARS`, `SCOPE`, `MIXED`, `MIRROR`, `FILLED`, `RADIAL`, `PEAK`
- `Esc` closes the settings overlay; the window closes like any Hyprland
  toplevel

State is stored in `/tmp/cava-eq-window-state.conf`; the launch log is
`~/.local/state/omarchy/equaliser.log`. The widget requires `cava` and follows
the active Omarchy theme through `Theme.qml`.
