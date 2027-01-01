# nik.bar-colors

A keyboard-summoned panel for overriding the Omarchy bar's text colour from
the active theme's own palette.

- **Open:** `SUPER + ALT + B` (defined in `~/.config/hypr/bindings.lua`)
- Shows the theme's 16 ANSI colours, read live from
  `~/.local/state/omarchy/current/theme/colors.toml`
- Clicking a swatch writes `[bar] text = "#rrggbb"` to the machine-level
  `~/.config/omarchy/shell.toml`. The shell watches that file, so the bar
  updates immediately and the choice survives theme switches.
- **Theme default** removes the `text` key again.
- `Esc` or a click on the dimmed desktop closes the panel.

## Why the override exists

With a transparent bar (`omarchy bar background none`), the bar samples the
current background image with `omarchy-bar-text-color` and picks either the
theme foreground or the theme background for legibility. A live wallpaper
(Strange Attractors) draws its own dark ground over that image, so the sample
can disagree with what is actually behind the bar. Setting `[bar] text`
changes the theme foreground the sampler prefers; over the dark ground it is
the swatch you picked.

## IPC

```sh
omarchy-shell nik.bar-colors toggle
omarchy-shell nik.bar-colors pick "#ffbf89"
omarchy-shell nik.bar-colors reset
omarchy-shell nik.bar-colors status
```

The plugin is an `overlay` kind, so nothing needs to sit on the bar.
