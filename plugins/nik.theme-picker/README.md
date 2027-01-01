# Wallpaper picker (`nik.theme-picker`)

A swatch-deck wallpaper picker for [Omarchy](https://omarchy.org). Browse your
wallpapers as paint-chip cards; choosing one sets it and recolours the desktop
from its palette.

Bundled with the Dynamic Island repo and bound to `SUPER + P`. It reads the
`~/Wallpapers` folder by default; the deploy script creates that folder and
seeds it with 5 starter wallpapers when it is missing.

## Open it

`SUPER + P`, or:

```sh
omarchy-shell shell toggle nik.theme-picker '{}'
```

## Using it

| Key | What it does |
| --- | --- |
| `←` `→`, wheel, drag | Browse the deck |
| `Home` `End`, `PgUp` `PgDn` | Jump |
| `Enter`, click the front card | Set that wallpaper |
| `F` | Favourite it |
| `S` | Sort: name, colour, newest |
| `R` | A random card |
| `Space` | Peek: hide the deck to see the wallpaper |
| `V` | Live preview for videos and animated pictures |
| `Tab` | Next source: Local, Favourites, Wallhaven |
| `/` | Search Wallhaven |
| `Esc` | Close |

- **Local** lists `~/Wallpapers`, sorted by name, colour or newest first.
- **Favourites** are kept in `~/.cache/quickshell/`.
- **Wallhaven** searches [wallhaven.cc](https://wallhaven.cc) and downloads a
  chosen wallpaper into your folder. An API key in the gear settings raises the
  rate limit.

Images, animated GIF/WebP and videos (mp4, webm, mkv, mov) work. A video card
shows a frame grabbed with `ffmpeg`.

## Settings

The gear at the top right sets:

- **Wallpaper folder** — defaults to `~/Wallpapers`.
- **Wallpaper command** — `omarchy-wallpaper-set {}` by default. `{}` stands
  for the wallpaper's path. Clearing it makes the picker draw the wallpaper
  itself; another tool (`swww img {}`, `swaybg -m fill -i {}`, …) can be used
  instead.
- **Animate the chosen card** — on by default.

Settings live in `~/.local/state/omarchy/nik.theme-picker/settings.json`. The
theme step logs to `~/.local/state/omarchy/wallpaper-set.log`.

## How the theme is derived

```
omarchy-wallpaper-set FILE
  └─ aether --generate FILE
```

On Omarchy the picker hands the wallpaper to **Aether**, which extracts the
palette and applies the native theme, so the bar, panels, terminals, borders
and browser accents all match. Systems without Aether fall back to
`omarchy theme bg set` plus the bundled `omarchy-wallpaper-theme` script (needs
`matugen`, `jq`, `imagemagick`, and `omarchy-theme-refresh`).

## Requirements

- Omarchy with `omarchy-shell`
- `aether` (recommended; bundled fallback uses `matugen`, `jq`, `imagemagick`)
- `ffmpeg` for video wallpapers' stills and `python3`
- The Material Symbols Rounded font for the picker icons

## Credits and license

Forked from [omak4rd](https://github.com/ikk1g/omak4rd), itself from
[kwepaperpicker](https://github.com/theblack-don/kwepaperpicker), taken out of
[dhrruvsharma/shell](https://github.com/dhrruvsharma/shell). Aether integration,
palette cards and plugin packaging are from this fork.

GPL-3.0-or-later — see [LICENSE](LICENSE).
