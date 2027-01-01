# MU/TH/UR Launcher (`nik.muthur`)

A circular MU/TH/UR-wireframe launcher for Omarchy applications and the
quick-view panels bundled with Dynamic Island. It fades in over a
theme-tinted glass veil and shows one channel at a time:

- **01 · Applications** — base Omarchy apps (Terminal, Browser, Files, Editor)
  plus local apps auto-discovered from `~/.local/share/applications`.
- **02 · Quick View** — Timer, Theme Picker, Available Updates and Bar Colour
  panels bundled with Dynamic Island.

The centre title carries persistent red/green/blue ghosting with periodic
glitch bursts; selecting an entry decrypts the title over 360 ms. The dial is
drawn as a tilted 3D disc with depth-scaled labels.

## Open it

- Keybind: `SUPER + ALT + M` (installed into `~/.config/hypr/bindings.lua` by
  deploy).
- Or from a terminal:

  ```bash
  omarchy-shell shell toggle nik.muthur '{}'
  ```

Payloads for previews and scripting:

```bash
omarchy-shell shell toggle nik.muthur '{"id":"updates"}'
omarchy-shell shell toggle nik.muthur '{"query":"timer"}'
omarchy-shell nik.muthur snapshot
```

## Controls

| Key | Action |
| --- | --- |
| `↑ ↓ ← →` / mouse wheel | Rotate the wheel through the visible entries |
| `Tab` | Switch between Applications and Quick View |
| Type letters / digits / spaces | Search every entry across both channels |
| `Enter` / click | Launch the selected application or summon the selected panel |
| `Esc` | Close the launcher |
| Gear button | Open `MU/TH/UR // LAUNCHER SETTINGS` |

Choosing a quick-view panel closes the launcher and runs
`omarchy-shell shell toggle <panel> <payload>`.

## Settings

Settings persist in `~/.config/omarchy/nik.muthur.json`:

| Setting | Default | Effect |
| --- | --- | --- |
| `effects` | `true` | RGB ghosting, ambient glitch bursts, title tear layers, terminal ghost/interference layers |
| `leftTerminal` | `true` | Left `ATMOS // SECTOR 07` terminal |
| `rightTerminal` | `true` | Right `MU/TH/UR // BOOT LOG` terminal |
| `thumbnail` | `true` | Archived quick-view previews plus live capture of matching running applications |
| `panelOpacity` | `50` | Backdrop veil opacity 0–100% (0 transparent, 50 original veil, 100 opaque) |
| `scanlines` | `true` | Full-screen scanline grating + scan beam |
| `dotMatrix` | `true` | Faint full-screen LCD pixel matrix |

## Auto-discovered local apps

`discover-apps.sh` snapshots `~/.local/share/applications`; `AppDiscovery.js`
merges visible `.desktop` applications whose `Exec` resolves under
`~/.local/bin`, `~/Work`, `~/.config/quickshell` or
`~/.config/omarchy/plugins`, or that set `X-Muthur-App=true`.

Optional metadata keys in a `.desktop` file:

- `X-Muthur-App=true` — include even without a local `Exec` path
- `X-Muthur-Ignore=true` — never list this entry
- `X-Muthur-Id=`, `X-Muthur-Name=`, `X-Muthur-Code=`, `X-Muthur-Description=`,
  `X-Muthur-Keywords=`, `X-Muthur-Source=`

A `thumbs/<id>.png` alongside the plugin is picked up automatically for
discovered apps. Curated entries in `Catalog.js` always win.

## Files

| File | Role |
| --- | --- |
| `manifest.json` | Omarchy overlay plugin manifest (`keepLoaded: true`) |
| `Catalog.js` | Curated entries, ranked search, channel slots and arcs |
| `Dial.qml` | Wireframe dial, orbit, ticks, nodes and sweep painting |
| `MuthurPanel.qml` | Full-screen overlay launcher, settings, IPC and theme styling |
| `TechWindow.qml` | Side terminal windows |
| `TerminalFeeds.js` | Deterministic atmospheric telemetry and boot log feeds |
| `ThumbnailPreview.qml` | Archived/live preview card |
| `LauncherSettings.qml` | Settings card |
| `AppDiscovery.js`, `discover-apps.sh` | Local XDG desktop-entry discovery |
| `thumbs/` | Bundled previews for the curated quick-view panels |
