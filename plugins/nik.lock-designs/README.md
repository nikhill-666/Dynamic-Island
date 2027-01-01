# Lock Designs

A lock screen for Omarchy with 67 designs and a picker: theme-following
originals (including **Dust Motes**), QML ports of qylock themes and
wallsflow video wallpapers.

This bundled copy replaces the stock `omarchy.lock` service as its clone, so
the session lock, PAM password and optional fingerprint flows, display
blanking and stranded-lock recovery are the stock ones. Only what is drawn on
the lock surface changes.

The Dynamic Island deploy script enables `nik.lock-designs`, disables
`omarchy.lock`, syncs the shipped designs into
`~/.config/omarchy/lock-designs/` and selects **Dust Motes**
(`my-dustmotes`) by default with the active theme font.

## Dust Motes

Fine dust drifts through a shaft of theme light over a softly blurred
wallpaper, with a clock, date and password field (or fingerprint prompt when
a reader is configured). Colours follow the active Omarchy theme; motion stops
while the display is blanked. On machines without a fingerprint reader, the
design shows the password field and uses the stock `omarchy-lock-password` PAM
flow.

## Using it

- Lock now: `omarchy system lock` or `omarchy-shell lock lock`
- Open the design picker: `omarchy-shell lock explore` (`SUPER+P` is the
  wallpaper picker; bind `explore` yourself if you want a key for this)
- `omarchy-shell lock designs` lists designs with ids and readiness
- `omarchy-shell lock setDesign my-dustmotes` selects Dust Motes
- `omarchy-shell lock setFont ""` follows the theme font
- `omarchy-shell lock status` shows lock/PAM/design state

Settings live in `~/.config/omarchy/lock-designs/settings.json`:

| Key | Meaning |
| --- | --- |
| `design` | Design id (`my-dustmotes` for Dust Motes) |
| `twelveHour` | Use 12-hour clocks |
| `font` | Font for the originals; empty follows the theme font |
| `unlockTransition` | `fade` or `none` |
| `unlockDurationMs` | Fade duration, 0–500 ms |

## Credits and license

From [SmoothPixels/lock-designs](https://github.com/SmoothPixels/lock-designs)
by Jean Alvarado. QML written from scratch; third-party video/font assets are
fetched on demand and verified against pinned digests. MIT — see
[LICENSE](LICENSE) and [NOTICE.md](NOTICE.md).
