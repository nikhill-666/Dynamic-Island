# Dynamic Island

A clean, agentic, extensible shell interface for [Omarchy](https://omarchy.org) (Hyprland + Quickshell): a Dynamic Island-style top pill, bottom dock, hover sidebars and a full-screen MU/TH/UR app launcher, with first-class OpenCode integration and a theme-matched wallpaper picker and lock screen.

It deploys onto a base Omarchy install, keeps your existing configuration backed up, and can be removed cleanly back to the stock Omarchy bar, lock screen and keybindings.

## Highlights

- **Clean daily interface** — one top pill for time, calendar, weather, system status, media, notifications, timers and quick panels; a bundled full-screen Almanac calendar app; a bottom dock with workspace, system, weather, dust and audio visualizer modules; and configurable left/right hover sidebars.
- **Agentic** — live OpenCode pill animation and spoken attention cues, an `OC` stats panel for the free Big Pickle models, a first-run OpenCode setup check, and a bundled OpenCode skill that teaches agents how to inspect and customise the environment.
- **Extensible** — every piece is a normal Omarchy plugin under `~/.config/omarchy/plugins/`. Add a bar chip, overlay, quick-view panel or right-sidebar option without touching the core; the MU/TH/UR launcher also auto-discovers local apps you publish under `~/.local/share/applications`.
- **Themed end to end** — wallpaper picker and live colour-palette chooser powered by Aether, theme-aware pill/panels/dock, GlitchFrame/RGB ghost effects, and a bundled Dust Motes lock screen.

## Screenshots

**Top pill** — time, date and the compressed status row; click the pill to expand into chips, indicators, notifications, timer, OpenCode and settings.

![Dynamic Island top pill](docs/screenshots/top-pill.png)

**Media popout** — spinning vinyl artwork, track metadata, transport controls and stereo cava bars extending from the right sidebar.

![Media popout with spinning vinyl and cava bars](docs/screenshots/media-popout.png)

**Bottom dock** — workspaces, temperature, battery/RAM, click-cycling center modules, network sparkline/LAN, and lock button.

![Dynamic Island bottom dock](docs/screenshots/bottom-dock.png)

**MU/TH/UR app launcher** — circular wireframe launch matrix (`SUPER + ALT + M`) with Applications and Quick View channels, side telemetry terminals and archived/live previews.

![MU/TH/UR app launcher](docs/screenshots/muthur-launcher.png)

## Requirements

A base Omarchy install is all you need — Hyprland, Quickshell, PipeWire, NetworkManager, BlueZ, the `omarchy` CLI, stock bar widgets, fonts, Aether and the system utilities used by the panels are already part of Omarchy.

- **`cava`** — the only extra package. Deploy installs it automatically if missing (`omarchy pkg add cava`) and re-checks Aether in case an image omitted it.
- **Almanac build tools** — `base-devel`, `qt6-base`, `qt6-declarative` and `qt6-wayland`; these ship with base Omarchy. Deploy uses them to build the bundled calendar app and keeps the calendar panel working even if the build cannot run.

Optional extras:

- **OpenCode v2** for the agentic panel, stats, attention cues and skill integration (free models, no account or subscription required):

  ```bash
  curl -fsSL https://opencode.ai/v2/install | bash
  ```

- **`yay`** if you want AUR packages listed alongside Arch repository updates in the `nik.updates` panel.
- **`fprintd`** with an enrolled reader for fingerprint unlock; password unlock always works without it.

All text uses your configured Omarchy/theme font. Set a preferred font from the island Settings panel (`fontFamily`); no special font is required.

## Install

### On this machine

```bash
./scripts/deploy.sh --local
```

### On another Omarchy machine over SSH

```bash
./scripts/deploy.sh user@host
```

`scripts/deploy.sh` copies the repo to the target and runs `scripts/install.py`. Add `--force-config` to overwrite an existing `~/.config/omarchy/dynamic-island.json`; by default it is preserved. Existing `shell.json`, `bindings.lua` and `dynamic-island.json` are backed up with timestamps, and one-time snapshots of the original stock shell/bindings are kept for uninstall.

The deploy script:

1. Copies all bundled plugins into `~/.config/omarchy/plugins/`
2. Writes `~/.config/omarchy/dynamic-island.json` if absent
3. Patches `~/.config/omarchy/shell.json` to select `nik.dynamic-island` as the bar, enable companion overlay/service plugins and wire the bar widgets into `bar.layout`
4. Adds keybindings to `~/.config/hypr/bindings.lua` (if present): `SUPER + ALT + I` (pill/stock bar toggle), `SUPER + U` (available updates), `SUPER + P` (wallpaper picker) and `SUPER + ALT + M` (MU/TH/UR launcher)
5. Installs the `dynamic-island` OpenCode skill to `~/.config/opencode/skills/dynamic-island/`
6. Installs the `agent-sounds` OpenCode plugin and 51 spoken cues to `~/.config/opencode/`, registers it in `opencode.json` and sets `attention.notifications`/`attention.sound` off in `cli.json`
7. Seeds missing starter wallpapers into `~/Wallpapers` and configures the Dust Motes lock screen/idle timer
8. Installs the Equaliser tiled app to `~/.config/quickshell/equaliser/` and adds its desktop entry
9. Builds the bundled Almanac calendar app to `~/.local/bin/almanac`, adds its desktop entry and icon, installs the calendar setup guide and seeds a local calendar when no calendar config exists
10. Installs `cava` (and ensures Aether is present) if missing and configures password PAM for the lock screen if needed
11. Installs the uninstaller and restarts the Omarchy shell

## What you get

### Top pill (`nik.dynamic-island`)

- Time + date with calendar panel, plus world time
- Weather, CPU, battery, Bluetooth, audio, network/VPN and media widgets
- Notifications, reminders and timer panels
- Available updates quickview (`SUPER + U`)
- Wallpaper picker (`SUPER + P`)
- Colour palette chooser button (inline live Aether palette cards)
- MU/TH/UR app launcher (`SUPER + ALT + M`)
- MU/TH/UR about sequence: click the `MU/TH/UR INTERFACE 801` glitch title in the expanded pill
- OpenCode `OC` stats panel and `nik.agent` animation
- Settings panel with **PILL**, **DOCK**, **SIDEBAR**, **TELETYPE** and **SHELL** tabs (pill border/shadow/dividers, sidebar toggles, flashing VPN warning, font picker, display text size and scale, teletype on/off, event categories, font size, shadow strength and typing sound, OpenCode re-check, dock groups, right sidebar choices, uninstall)

### Bottom dock and sidebars (`nik.bottom-bar`)

- Workspace strip, temperature, battery/RAM and clock
- Click-cycling center modules: **Stocks**, **Sys Info**, **Media Info** (current track over stereo cava), **Weather Info**, **Dust Motes** and **Cava**; optional 30-second auto-cycle
- Media popout with spinning vinyl art, transport controls and click-to-switch stereo cava bars/waveform visualisation
- Left toggle rail for quick shell toggles (with timer bump and active timer details)
- **Configurable right sidebar panels** (Settings → **SIDEBAR**), chosen independently for upper and lower third of the right edge:

| Choice | What it shows |
| --- | --- |
| `disabled` | No hit strip or popout on that third of the edge |
| `fastfetch` | Animated teletype fastfetch system profile, refreshed while open |
| `led` | Segmented LED upload/download meters from `/proc/net/dev` with peak hold and auto-ranging |
| `git` | Dynamic-Island repo status (branch, clean/dirty, ahead/behind, changed files) with **PULL + DEPLOY** (`git fetch` + `git merge --ff-only`, then `scripts/deploy.sh --local`) |

Defaults are upper `fastfetch` and lower `led`. Hover the right edge to reveal a panel; click the pin to keep it open. While the repo is behind upstream, a pulsing update notch with the commit count inside the circular arrow peeks high on the right edge (above the left-hand notification rail) — hover or click it to expand the Git panel.

The Git panel auto-detects `~/Dynamic-Island`, `~/Work/dynamic-island`, `~/dynamic-island` and other common locations; set `gitRepo` in `dynamic-island.json` to override.

### Colour palette chooser

Click the palette icon in the expanded pill (between the OpenCode button and Settings) to open an inline colour-scheme picker for the current wallpaper. It shows a 6 x 2 grid of live swatch cards:

- **EXTRACTED** — the normal Aether palette for the wallpaper
- **COMPLEMENTARY**, **SPLIT**, **DUOTONE**, **VIBRANT**, **BRIGHT**, **PASTEL**, **SUBTLE** — Aether extraction modes
- **ROBIN**, **EXHAUST**, **BUFFALO** and **HUNTER** — fixed palettes shipped as `plugins/nik.dynamic-island/palettes/*.toml`

Each card previews real swatches from `aether --extract-palette --extract-mode <mode>`. Choosing one applies it immediately with `aether --generate` (or `aether --import-colors-toml` for the fixed palettes), recolouring every themed element. Results are cached per wallpaper in `~/.cache/nik.dynamic-island/palettes.json`; the active choice is tracked in `~/.local/state/omarchy/nik.dynamic-island/palette-mode.json`. Also available from a terminal:

```bash
omarchy-shell nik.dynamic-island panel palette
```

### MU/TH/UR app launcher (`SUPER + ALT + M`)

`nik.muthur` is a circular MU/TH/UR wireframe launcher over a theme-tinted glass veil. It shows one channel at a time with an animated channel swap:

- **01 · Applications** — Terminal, Browser, Files and Editor, plus local apps auto-discovered from `~/.local/share/applications` (visible entries whose `Exec` resolves under `~/.local/bin`, `~/Work`, `~/.config/quickshell` or `~/.config/omarchy/plugins`, or that set `X-Muthur-App=true`)
- **02 · Quick View** — Timer, Theme Picker, Available Updates and Bar Colour panels bundled with Dynamic Island

Type to search across both channels, use `↑`/`↓`/mouse wheel to rotate the wheel, `Tab` to swap channels, `Enter`/click to launch, and `Esc` to close. A settings gear opens launcher settings (effects/glitch, side terminals, thumbnail feed, panel opacity, scanlines, dot matrix), saved in `~/.config/omarchy/nik.muthur.json`. Local app metadata can be customised with `X-Muthur-Name`, `X-Muthur-Code`, `X-Muthur-Description`, `X-Muthur-Keywords`, `X-Muthur-Source` and `X-Muthur-Ignore` desktop keys.

Terminal access:

```bash
omarchy-shell shell toggle nik.muthur '{}'
omarchy-shell shell toggle nik.muthur '{"id":"updates"}'
omarchy-shell shell toggle nik.muthur '{"query":"timer"}'
omarchy-shell nik.muthur snapshot
```

### OpenCode agent integration

Dynamic Island treats OpenCode as a first-class shell companion, using OpenCode v2's free models — `opencode/big-pickle` by default — with **no subscription, API key or Go plan**.

- **First-run check:** on the first pill expansion after install, the environment checks whether OpenCode is installed, current, and configured for a free default model. If not, it sends a desktop notification and opens the **OPENCODE · BIG PICKLE** panel with exact fix commands. Re-check anytime from Settings (**RE-CHECK OPENCODE SETUP**) or the panel's **RECHECK** button.
- **Stats panel:** the `OC` button opens today + 7-day tokens, prompts, steps, active days and model breakdown from `opencode stats --json`, free-model quick switching, and a launch button.
- **Pill animation (`nik.agent`):** an infinity-trace comet while OpenCode works, a pulsing `?`/`!` ring when it waits for input/permission, and hidden when idle. Click to focus the console; right-click to manage voice cues.
- **Collapsed pill dock:** while Omarchy's Quake console workspace (`special:qconsole`) is open, the collapsed pill slides into the left margin so the console tab strip is not hidden by the centered pill; hover is paused while docked and the pill returns to center when the console closes.
- **Spoken attention cues:** the bundled `agent-sounds` OpenCode plugin writes `~/.local/state/opencode/agent-state.json`, plays 51 spoken clips (done, question, permission, error) from `~/.config/opencode/sounds/` and sends a desktop toast. Right-click the pill indicator to test/toggle cues.
- **Agent skill:** `~/.config/opencode/skills/dynamic-island/SKILL.md` documents the layout, commands, state files and customisation points so an OpenCode agent can work on the environment directly.

Set the free default manually:

```bash
python3 ~/.config/omarchy/plugins/nik.dynamic-island/opencode-ctl.py fix
```

### Wallpaper picker and theming (`SUPER + P`)

`SUPER + P` toggles the bundled `nik.theme-picker` swatch-deck picker pointed at `~/Wallpapers` (change the folder in the picker's gear settings). Every wallpaper appears as a card in the colour scheme it would give your desktop; choosing one sets the wallpaper and recolours the whole desktop from its palette through **Aether**, Omarchy's native wallpaper-to-theme app. Sources include Local, Favourites and Wallhaven.

The deploy script seeds 11 bundled starter images into `~/Wallpapers` (existing custom files are kept): `2974417.png`, `wallhaven-9dw2wk.jpg`, `wallhaven-kx8967.jpg`, `wallhaven-po89l9.jpg`, `wallhaven-vp2w7m.png`, `wallhaven-x62ovv.jpg`, `wallhaven-x6pd8z.jpg`, `wallhaven-xekydd.jpg`, `wallhaven-yq5dmg.jpg`, `wallhaven-yq9o8l.jpg` and `wallhaven-zy5d8o.jpg`. Video wallpapers are supported for stills/previews via `ffmpeg`, but Aether cannot derive a palette from video files, so the starter set is image-only. Picker state lives in `~/.local/state/omarchy/nik.theme-picker/`.

### Equaliser tiled app

The repo ships a standalone stereo L/R CAVA equaliser designed as a normal Hyprland tiled window (tile, resize, move and close like any other app). Deploy installs it to `~/.config/quickshell/equaliser/` and registers a desktop entry, so it also appears automatically in the MU/TH/UR launcher (Applications channel) and desktop app menus.

- **Launch:** pick **Equaliser (Tiled)** in the MU/TH/UR launcher, or run `~/.config/quickshell/equaliser/launch-equaliser.sh` (launch-or-focus).
- **Display modes:** BARS, SCOPE, MIXED, MIRROR, FILLED, RADIAL and PEAK; click the mode chip or use right-click settings.
- **Customisation:** right-click the equaliser for mode, colour (live theme palette), playback/mic input, bar opacity and card opacity controls.
- **Responsive:** band count scales with window width, and the canvas follows the active Omarchy theme live.
- **State:** `~/.local/state/omarchy/equaliser.log` for the launch log and `/tmp/cava-eq-window-state.conf` for display settings.
- **Dependency:** `cava` (already installed for the dock/media popout); no additional packages are required.

### Almanac calendar app

The repo bundles a sanitized copy of **Almanac**, a full-screen Qt Quick calendar app that shares the `nik.calendar` backend and event store with the pill and bar popup. Source lives in `apps/almanac/`; deploy builds it to `~/.local/bin/almanac` and installs its desktop entry and icon, so it also appears in the MU/TH/UR launcher and desktop menus.

- **Launch:** click **ALMANAC** in the pill's calendar panel, use the monitor button in the bar clock popup, pick **Almanac** in the MU/TH/UR launcher, or run `almanac`.
- **Calendars:** two-way sync with Google Calendar (your own OAuth app), Apple iCloud / Nextcloud / other CalDAV, Fastmail / JMAP, and `.ics` / `webcal` feeds; or use the offline **Local** calendar with no account at all.
- **Set up calendars:** open **Settings (`s`) → Calendars** in the app, or run the guided setup: `python3 ~/.config/omarchy/plugins/nik.calendar/setup.py` (`local`, `icloud`, `google`, `jmap`, `caldav`, `ics`). It checks the connection, lets you choose calendars and writes `~/.config/omarchy/calendars.json`. Secrets go to the desktop keyring when available; otherwise the file is mode `0600`.
- **Local agenda:** on a fresh deploy with no `calendars.json`, the installer seeds a local **Local** calendar so you can add events immediately with **New event (`n`)**. Local events live in `~/.local/state/omarchy/local-events.json`; the synced event cache both UIs read is `~/.local/state/omarchy/calendar-events.json`.
- **Shared settings:** week start, 12/24-hour time, sync cadence, reminders and meeting links are stored in the `nik.calendar` entry in `~/.config/omarchy/shell.json`; changes in either Almanac or the bar update both.
- **Controls:** month grid with event dots/counts, agenda rail, quick add (`Lunch tomorrow 1pm`), event create/edit/delete, calendar filters and colours, Markdown month copy, and live Omarchy theme colours. Keyboard: `n` new, `s` settings, `r` sync, `t` today, `y` copy month, arrows move, `PgUp`/`PgDn` change month, `Esc` close.
- **Dependency:** `base-devel`, `qt6-base`, `qt6-declarative` and `qt6-wayland` (part of base Omarchy). Deploy rebuilds the binary when `apps/almanac` sources are newer; the calendar plugin keeps working if the app build is unavailable.
- **App docs and source:** `apps/almanac/README.md`, `apps/almanac/docs/configuration.md`, `apps/almanac/docs/architecture.md`.

### Lock screen and idle (Dust Motes)

The deploy script bundles and activates `nik.lock-designs`, a clone of Omarchy's `omarchy.lock` service, and disables the stock lock so only one lock service runs. It syncs the bundled designs into `~/.config/omarchy/lock-designs/` and selects **Dust Motes** (`my-dustmotes`) with the theme font in `~/.config/omarchy/lock-designs/settings.json`.

How it is wired:

- Omarchy's idle service runs `omarchy-system-lock` after the idle timeout. Deploy disables the stock ttfx text screensaver (`screensaver-off` toggle, `idle.screensaver = 0`) and reuses its timeout for `idle.lock` (fresh default 150s; existing settings keep the shorter timeout), so Dust Motes appears as the idle screensaver/lock screen.
- `omarchy-system-lock` calls `omarchy-shell lock lock`, which `nik.lock-designs` answers.
- Password authentication uses `/etc/pam.d/omarchy-lock-password`. Fingerprint unlock only activates when `/etc/pam.d/omarchy-lock-fingerprint` exists **and** `fprintd-list` shows an enrolled print; on machines without a fingerprint reader, Dust Motes shows the password field directly. Deploy checks the password PAM file and runs `omarchy-apply-lock` if it is missing.
- Pick or inspect designs with `omarchy-shell lock explore`, `omarchy-shell lock designs`, `omarchy-shell lock status` and `omarchy-shell lock setDesign my-dustmotes`.

### Updates (`SUPER + U`) and remote update notice

The `nik.updates` panel lists Arch repository updates (`checkupdates`) and AUR updates (`yay -Qua`, optional). It is read-only on open; **Update all** runs `omarchy-update -y` with fingerprint or an in-panel password prompt, logging progress to `~/.local/state/nik.updates/update.log`. The updates badge on the left toggle rail opens the same panel.

The shell also polls this GitHub repo in the background (10 seconds after startup, then every 15 minutes). When your local checkout is behind `origin/main`, a centered **MU/TH/UR // UPGRADE AVAILABLE** panel appears — even while the pill is collapsed — with RGB-split title ghosting, glitch bursts, scanlines, teletype commit details and sounds. **UPDATE NOW** runs the same safe `git fetch` + `git merge --ff-only` + `scripts/deploy.sh --local` path as the Git sidebar; **LATER** (or Esc/clicking outside) snoozes until the remote repo changes again. State lives in `~/.local/state/omarchy/dynamic-island/update-notice.json`.

### MU/TH/UR about screen and sounds

Click the `MU/TH/UR INTERFACE 801` glitch title in the expanded pill to open the boot/teletext/fastfetch about sequence, complete with AVP/MU/TH/UR WAVs from `plugins/nik.dynamic-island/sounds/` played through `pw-play`. Sound is enabled by default in `AboutPanel.qml` (`soundEnabled: true`); replace the WAVs or set it to `false` to mute. The same MU/TH/UR sound palette is used by the update notice and dock alerts.

### Status, network and media

- CPU load and temperature, battery/power, network/VPN, Bluetooth, audio and media controls
- **WireGuard** support via NetworkManager or `/etc/wireguard`: the pill's VPN indicator and `remco.wireguard` read network state; import a profile with `nmcli connection import type wireguard file /path/to/tunnel.conf`
- Wi-Fi/internet latency panel in `NetworkView.qml` (probes `1.1.1.1` by default)
- Flashing VPN warning in the collapsed pill can be toggled from Settings (**FLASHING VPN WARNING**, stored as `vpnWarning` in `dynamic-island.json`); the expanded status strip keeps the VPN toggle
- Switch between the Dynamic Island pill and the stock Omarchy bar anytime with `SUPER + ALT + I` or:

```bash
~/.config/omarchy/plugins/nik.dynamic-island/bar-toggle.sh toggle
```

While the stock bar is active, click the **MU/TH/UR** chip on its left side to return to Dynamic Island.

## Keybindings

Deploy adds these only if not already present; existing bindings are backed up and left intact.

| Keybinding | Action |
| --- | --- |
| `SUPER + ALT + I` | Toggle Dynamic Island pill / stock Omarchy bar |
| `SUPER + U` | Available updates quickview |
| `SUPER + P` | Wallpaper picker |
| `SUPER + ALT + M` | MU/TH/UR app launcher |

## Bundled plugins

`plugins/` contains everything the environment needs on base Omarchy:

| Plugin | Purpose |
| --- | --- |
| `nik.dynamic-island` | Top pill bar, inline panels, settings, OpenCode stats and about screen |
| `nik.bottom-bar` | Bottom dock, media popout, left toggle rail and configurable right sidebars |
| `nik.notifications` | Notification service/history used by the pill |
| `nik.osd` | Volume/brightness OSD compatible with the pill |
| `nik.bar-colors` | Theme-derived bar text colour helper |
| `nik.timer` | Countdown timer overlay used by the pill, launcher and left bump |
| `nik.calendar` | Clock/calendar bar widget (default clock), shared backend and setup for the Almanac app |
| `nik.cpu` | CPU bar chip |
| `nik.power` | Battery/power bar chip |
| `nik.network` | Network/Wi-Fi bar chip |
| `io.github.gedankenn.omaweather` | Weather bar chip (MIT, by Gedankenn) |
| `nik.updates` | Available updates quickview panel (`SUPER + U`) + updates badge |
| `nik.agent` | Animated OpenCode agent state shown beside the clock |
| `nik.theme-picker` | Wallpaper swatch-deck selector (`SUPER + P`); GPL-3.0-or-later fork of omak4rd |
| `nik.muthur` | MU/TH/UR circular app + quick-view launcher (`SUPER + ALT + M`) |
| `nik.lock-designs` | Lock screen service + design picker (MIT, by Jean Alvarado); Dust Motes selected by default |
| `nik.island-switch` | MU/TH/UR chip on the stock Omarchy bar that switches back to Dynamic Island |
| `remco.wireguard` | WireGuard status widget (MIT, by Remco) |

## Configuration and extensibility

- **Island config** (hot-reloads on save): `~/.config/omarchy/dynamic-island.json` — template in `config/dynamic-island.example.json`. Controls `chips`/`inline` widgets, `indicators`, dock modules (`dockStocks`, `dockSys`, `dockMedia`, `dockWeather`, `dockDust`, `dockCava`, `dockAutoCycle`), `sidebarToggles`, `glitchEffects`, `vpnWarning`, `rightUpper`/`rightLower`, `gitRepo`, `opencodeFirstRunCheck`, `fontFamily`, `topOffset` and teletype options (`teletypeEnabled`, `teletypeNotifications`, `teletypeGreetings`, `teletypeWeather`, `teletypePower`, `teletypeMedia`, `teletypeTorrents`, `teletypeSound`, `teletypeFontSize`, `teletypeShadowStrength`).
- **Bar layout and plugins:** `~/.config/omarchy/shell.json`
- **Keybindings:** `~/.config/hypr/bindings.lua`
- **Launcher settings:** `~/.config/omarchy/nik.muthur.json`
- **Lock screen settings:** `~/.config/omarchy/lock-designs/settings.json`
- **State directories:** `~/.local/state/omarchy/dynamic-island/` (update notice, git/right-panel state, snapshots), `~/.local/state/nik.updates/`, `~/.local/state/omarchy/nik.theme-picker/`, `~/.local/state/opencode/agent-state.json`
- **Add-ons:** drop a new plugin folder under `~/.config/omarchy/plugins/<id>/` with a `manifest.json` and entry point, then enable it in `shell.json` or via Settings. Overlays/panels, bar widgets and services all follow Omarchy's standard plugin model.
- **Equaliser app source:** editable in `apps/equaliser/`; re-deploy copies it to `~/.config/quickshell/equaliser/` and refreshes its desktop entry.
- **Almanac app source:** editable in `apps/almanac/`; re-deploy rebuilds `~/.local/bin/almanac` when sources are newer and refreshes its desktop entry/icon. Calendar accounts live in `~/.config/omarchy/calendars.json`, events in `~/.local/state/omarchy/calendar-events.json` and `~/.local/state/omarchy/local-events.json`, and the offline setup guide in `~/.local/share/nik.calendar/setup-guide.html`.
- **Palette cache/state:** `~/.cache/nik.dynamic-island/palettes.json` and `~/.local/state/omarchy/nik.dynamic-island/palette-mode.json`.
- **Local apps:** publish a `.desktop` file under `~/.local/share/applications` pointing at an executable in `~/.local/bin`, `~/Work`, `~/.config/quickshell` or `~/.config/omarchy/plugins` (or set `X-Muthur-App=true`); the MU/TH/UR launcher picks it up automatically.
- **Agent docs:** `skills/dynamic-island/SKILL.md` (installed to `~/.config/opencode/skills/dynamic-island/`) documents commands, state files, panels and common tasks.

## Uninstall

Open the pill **Settings → SHELL** tab and click **UNINSTALL COMPLETELY** (click again to confirm), or run:

```bash
./scripts/uninstall.sh          # asks for confirmation
./scripts/uninstall.sh --yes    # non-interactive
```

The uninstaller removes all bundled Omarchy plugins (including `nik.lock-designs`, `nik.theme-picker` and `nik.muthur`), the Equaliser app (`~/.config/quickshell/equaliser/`) and its desktop entry, the Almanac app (`~/.local/bin/almanac`, its desktop entry/icon and bundled backend fallback) and calendar setup guide, restores the stock Omarchy bar layout (clock/network/power widgets and OSD/notifications), re-enables the stock `omarchy.lock`, restores the original idle timers and stock screensaver toggle, strips the Dynamic Island keybindings, removes `dynamic-island.json`, `nik.muthur.json`, palette state/cache, lock-designs and other state, removes the OpenCode skill plus the agent-sounds plugin/clips and their OpenCode wiring, and deletes the starter wallpapers copied into `~/Wallpapers` (custom wallpapers you added are kept). Calendar accounts, event caches, local events and keyring entries are user data and are left in place. The downloaded repo folder itself is left for you to delete.

## Troubleshooting

- **Shell changes not appearing:** run `omarchy-restart-shell` (the installer normally does this).
- **Pill missing:** verify `shell.json` has `"bar": {"id": "nik.dynamic-island"}` and the bundled plugins are not in `disabledPlugins`.
- **OpenCode panel shows SETUP NEEDED:** read the command in the panel, or run `python3 ~/.config/omarchy/plugins/nik.dynamic-island/opencode-ctl.py fix` to set `opencode/big-pickle`; install OpenCode v2 if it is missing.
- **Stats blank:** run OpenCode once so local stats exist, then click **RECHECK** in the `OC` panel.
- **QML edits not reflected:** restart the shell and check your edited file with `qmllint`.
