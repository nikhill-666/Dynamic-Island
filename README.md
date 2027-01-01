# Dynamic Island

A blank-canvas Dynamic Island-style top bar, bottom dock and hover sidebars for [Omarchy](https://omarchy.org) (Hyprland + Quickshell). Designed to deploy onto a **base Omarchy install** with no homelab, NAS, ARR stack, or VPN-provider account required.

## What's included

### Pill / top bar (`nik.dynamic-island`)
- Time + date and a basic calendar panel
- World time
- MU/TH/UR interface (boot/teletext/about screen; click the MU/TH/UR glitch title in the expanded pill for the full-screen about sequence with terminal sounds)
- Timer
- Reminders
- Weather
- CPU
- Battery
- Bluetooth
- Audio
- Notifications
- **Available updates quickview** (`nik.updates`, `SUPER + U`): read-only Arch repo + AUR update list, with optional Update all through `omarchy-update`
- **Wallpaper picker** (`nik.theme-picker`, `SUPER + P`): swatch-deck selector reading `~/Wallpapers` (deploy seeds missing starter wallpapers)
- **MU/TH/UR app launcher** (`nik.muthur`, `SUPER + ALT + M`): circular wireframe launcher for Omarchy apps, bundled quick views and auto-discovered local apps
- **Dust Motes lock screen** (`nik.lock-designs`): full-motion lock screen over blurred wallpaper, active by default with password/PAM support (fingerprint optional)
- Settings panel (pill + dock options, font, screen scale, flashing VPN warning toggle)
- **OpenCode / Big Pickle stats panel** (`OC` button): today + 7-day token/step/activity/model stats from `opencode stats --json`, free model quick-switch, launch button, and a setup check with fix commands
- First-install OpenCode check on first pill expansion (desktop notification + dismissible in-pill alert; re-checkable from Settings)
- **OpenCode pill animation** (`nik.agent`): comet tracing an infinity symbol while OpenCode thinks, pulsing `?`/`!` ring when it waits for you; plus spoken attention cues from the bundled `agent-sounds` OpenCode plugin

### Bottom dock + sidebars (`nik.bottom-bar`)
- Workspace strip, temperature, battery/RAM, clock
- Click-cycling center modules (sys, weather, dust motes, cava visualizer)
- Media widget/popout (kept)
- Left sidebar toggle popout and timer bump
- **Configurable right sidebar popouts** (Settings → **SIDEBAR**): choose **Disabled**, **Fastfetch** (animated teletype system profile), **LED Meters** (animated segmented upload/download meters), or **Git Status** (Dynamic Island repo status with **PULL + DEPLOY**) for the upper and lower panels independently

### Bundled plugins
`plugins/` contains everything the island needs on base Omarchy:

| Plugin | Purpose |
| --- | --- |
| `nik.dynamic-island` | The pill bar + panels |
| `nik.bottom-bar` | Bottom dock + sidebars |
| `nik.notifications` | Notification service/history used by the pill |
| `nik.osd` | Volume/brightness OSD compatible with the pill |
| `nik.bar-colors` | Theme-derived bar text colour helper |
| `nik.timer` | Countdown timer overlay used by the pill + left bump |
| `nik.calendar` | Clock/calendar bar widget (default clock) |
| `nik.cpu` | CPU bar chip |
| `nik.power` | Battery/power bar chip |
| `nik.network` | Network/Wi-Fi bar chip |
| `nik.weather-alerts` | *(not included)* weather alerts are optional/unavailable by default |
| `io.github.gedankenn.omaweather` | Weather bar chip (MIT, by Gedankenn) |
| `nik.updates` | Available updates quickview panel (`SUPER + U`) + updates badge count |
| `nik.agent` | Animated OpenCode agent state shown beside the clock in the pill |
| `nik.theme-picker` | Wallpaper swatch-deck selector (`SUPER + P`); GPL-3.0-or-later fork of omak4rd |
| `nik.muthur` | MU/TH/UR circular app + quick-view launcher (`SUPER + ALT + M`) |
| `nik.lock-designs` | Lock screen service + design picker (MIT, by Jean Alvarado); Dust Motes selected by default |
| `nik.island-switch` | MU/TH/UR chip on the stock Omarchy bar that switches back to Dynamic Island |
| `remco.wireguard` | WireGuard status widget (MIT, by Remco) |

## Intentionally left out
- No homelab server latency probes, sparklines, or DNS/Pi-hole/fail2ban panels
- No NAS mounts or NAS-dependent UI
- No ARR stack / qBittorrent download panels (left notification panels removed)
- No VPN-provider account integration; **WireGuard via NetworkManager** is supported for the remote-assistance tunnel into your LAN

## Requirements (base Omarchy)

Base Omarchy already provides Hyprland, Quickshell, the `omarchy` CLI, PipeWire, NetworkManager, BlueZ and the stock bar widgets. Install/verify these packages so every chip and panel works:

```bash
sudo pacman -S --needed \
  wireguard-tools wg-quick \
  cava \
  playerctl \
  lm_sensors \
  upower \
  brightnessctl \
  bluez bluez-utils \
  python3 \
  jq \
  curl \
  rsync \
  openssh \
  ffmpeg \
  pacman-contrib \
  fastfetch
```

`yay` is optional and only needed to include AUR packages in the updates panel.

For the **OpenCode / Big Pickle** panel, install [OpenCode v2](https://opencode.ai) (free models, no account or subscription):
```bash
curl -fsSL https://opencode.ai/v2/install | bash
```

| Dependency | Used by |
| --- | --- |
| `wireguard-tools` (`wg`, `wg-quick`), NetworkManager (`nmcli`) | WireGuard remote-assistance tunnel; VPN toggle in the pill/left rail; `remco.wireguard` |
| `cava` | Audio visualizer in the dock and media popout; deploy installs it if missing (`omarchy pkg add cava`) |
| `playerctl` | Media controls/metadata |
| `lm_sensors` (`sensors`) | Temperature in the dock |
| `upower` | Battery details (laptops) |
| `brightnessctl` | Brightness OSD |
| `bluez` / `bluetoothctl` | Bluetooth panel |
| `pw-play` (PipeWire) | MU/TH/UR about-screen sounds and dock alert sound |
| `pacman-contrib` (`checkupdates`) | Repository updates listed by `nik.updates` |
| `yay` (optional) | AUR updates listed by `nik.updates` |
| `fastfetch` | System profile shown on the MU/TH/UR about screen and Fastfetch right panel |
| `aether` (`omarchy/aether`) | Wallpaper picker theme derivation. Deploy installs it automatically when missing (`omarchy pkg add aether`). |
| `hyprctl` (Hyprland) | OpenCode agent focus detection for attention cues |
| `git` | Git Status right panel (pull/deploy) |
| `qt6-multimedia`, `qt6-declarative` | Lock design service (already in base Omarchy) |
| `fprintd` (optional) | Fingerprint unlock when a reader is enrolled; password unlock works without it |
| `python3`, `jq`, `curl` | Weather/calendar helpers and `bar-toggle.sh` |
| `rsync`, `openssh` | Deploying over SSH |
| `opencode` (v2) | Free Big Pickle model, local stats panel and setup check |
| `notify-send` (`libnotify`) | First-install OpenCode setup alert and update panel notifications |
| Nerd Font | Icons in the pill and dock (e.g. `JetBrains Mono Nerd Font`) |

The MU/TH/UR display uses your configured Omarchy font (`Style.font.family`); no special font is required. Set your preferred font in the island Settings panel.

## Install

### On this machine
```bash
./scripts/deploy.sh --local
```

### On another Omarchy machine over SSH
```bash
./scripts/deploy.sh user@host
```

Add `--force-config` to overwrite an existing `~/.config/omarchy/dynamic-island.json`; by default it is preserved. Existing `shell.json`, `bindings.lua` and `dynamic-island.json` are backed up with timestamps before changes. Deploy creates `~/Wallpapers` if missing and copies any missing bundled starter wallpapers from `wallpapers/` (existing custom files are kept).

The deploy script:
1. Copies all plugins into `~/.config/omarchy/plugins/`
2. Writes `~/.config/omarchy/dynamic-island.json` if absent
3. Patches `~/.config/omarchy/shell.json` to select `nik.dynamic-island` as `bar.id`, enable the companion plugins, and wire the bar widgets into `bar.layout`
4. Adds `SUPER + ALT + I` (pill/stock bar toggle), `SUPER + U` (available updates panel), `SUPER + P` (wallpaper picker) and `SUPER + ALT + M` (MU/TH/UR launcher) to `~/.config/hypr/bindings.lua` (if present)
5. Installs the `dynamic-island` skill into `~/.config/opencode/skills/dynamic-island/`
6. Installs the `agent-sounds` OpenCode plugin to `~/.config/opencode/plugins/agent-sounds/`, its TTS clips to `~/.config/opencode/sounds/`, registers it in `opencode.json`, and sets `attention.notifications/sound` off in `cli.json`
7. Restarts the Omarchy shell

The installed plugin tree also includes `nik.dynamic-island/uninstall.py` for the Settings → UNINSTALL COMPLETELY action.

## OpenCode (free Big Pickle) setup

OpenCode v2 includes free models — `opencode/big-pickle` by default — with **no subscription, API key or Go plan**. On the first pill expansion after install, the pill checks your OpenCode setup once: if OpenCode is missing, out of date, or configured with a model that might need a paid plan, it sends a desktop notification and opens the `OPENCODE · BIG PICKLE` panel with the exact commands to fix it. Dismiss the alert with **DISMISS**, or re-run the check anytime from Settings (**RE-CHECK OPENCODE SETUP**).

To set the free default manually:
```bash
python3 ~/.config/omarchy/plugins/nik.dynamic-island/opencode-ctl.py fix
```

The `OC` button in the expanded pill opens local stats (today + 7-day tokens, prompts, steps, active days, model breakdown), free-model quick switching and a launch button. See `skills/dynamic-island/SKILL.md` for the full reference.

### OpenCode pill animation and attention cues

`nik.agent` is added to the default `indicators` list and wired into the bar layout so the pill shows a live OpenCode mark beside the clock when an agent run is active: an infinity-trace comet while working, a pulsing red ring with `?` or `!` when waiting for an answer/permission, and hidden when idle. The bundled `agent-sounds` OpenCode plugin writes `~/.local/state/opencode/agent-state.json`, suppresses OpenCode's own duplicate attention sounds/notifications, and plays bundled spoken clips (51 WAVs across `done`, `question`, `permission`, `error`) plus desktop toasts. Right-click the pill indicator to toggle voice cues or test them.

## Wallpaper picker (`SUPER + P`)

`SUPER + P` toggles the bundled `nik.theme-picker` swatch-deck picker pointed at `~/Wallpapers` (change it in the picker's gear settings). Deploy seeds any missing starter wallpapers from `~/Pictures/Assets/` into `~/Wallpapers`: `2974417.png`, `wallhaven-9dw2wk.jpg`, `wallhaven-kx8967.jpg`, `wallhaven-po89l9.jpg`, `wallhaven-vp2w7m.png`, `wallhaven-x62ovv.jpg`, `wallhaven-x6pd8z.jpg`, `wallhaven-xekydd.jpg`, `wallhaven-yq5dmg.jpg`, `wallhaven-yq9o8l.jpg`, `wallhaven-zy5d8o.jpg`.

Choosing a card sets the wallpaper and recolours the desktop from its palette through **Aether**, Omarchy's native wallpaper-to-theme app. The deploy script installs Aether (`omarchy pkg add aether`) if it is missing. It also includes Local, Favourites and Wallhaven sources.

## MU/TH/UR app launcher (`SUPER + ALT + M`)

`SUPER + ALT + M` toggles the bundled `nik.muthur` launcher, a circular MU/TH/UR wireframe wheel with two animated channels: **Applications** and **Quick View**. Curated entries include the base Omarchy apps (Terminal, Browser, Files, Editor) and the bundled quick-view panels (Timer, Theme Picker, Available Updates, Bar Colour); local apps published under `~/.local/share/applications` with an `Exec` under `~/.local/bin`, `~/Work`, `~/.config/quickshell` or `~/.config/omarchy/plugins` (or `X-Muthur-App=true`) are auto-discovered every few seconds. Type to search, Tab switches channels, Enter/click launches, Esc closes. Settings live in `~/.config/omarchy/nik.muthur.json`; also available from a terminal:

```bash
omarchy-shell shell toggle nik.muthur '{}'
omarchy-shell nik.muthur snapshot
```

## Lock screen (Dust Motes)

The deploy script bundles and activates `nik.lock-designs`, a clone of Omarchy's `omarchy.lock` service, and disables the stock lock so only one lock service runs. It syncs the bundled designs into `~/.config/omarchy/lock-designs/` and selects **Dust Motes** (`my-dustmotes`) with the theme font in `~/.config/omarchy/lock-designs/settings.json`.

How it is wired:
- Omarchy's idle service runs `omarchy-system-lock` after the idle timeout. Deploy **disables the stock ttfx text screensaver** (`screensaver-off` toggle, `idle.screensaver = 0`) and reuses the old screensaver timeout for `idle.lock` (fresh default 150s; existing settings keep the shorter timeout), so Dust Motes appears as the idle screensaver/lock screen.
- `omarchy-system-lock` calls `omarchy-shell lock lock`, which `nik.lock-designs` answers.
- Password authentication uses `/etc/pam.d/omarchy-lock-password`. Fingerprint unlock only activates when `/etc/pam.d/omarchy-lock-fingerprint` exists **and** `fprintd-list` shows an enrolled print; on machines with no fingerprint reader, Dust Motes shows the password field directly. Deploy checks the password PAM file and runs `omarchy-apply-lock` if it is missing.
- Open the design picker with `omarchy-shell lock explore`; switch designs/status with `omarchy-shell lock designs`, `omarchy-shell lock setDesign my-dustmotes`, `omarchy-shell lock status`.

## Right sidebar panels (Settings → SIDEBAR)

Settings has a **SIDEBAR** tab with **UPPER POPOUT** and **LOWER POPOUT** choices, stored as `rightUpper` and `rightLower` in `dynamic-island.json`:

| Choice | What it does |
| --- | --- |
| `disabled` | No hit strip or popout on that third of the right edge |
| `fastfetch` | Animated teletype fastfetch system profile, refreshed while open |
| `led` | Segmented LED upload/download meters from `/proc/net/dev` with peak hold and auto-ranging |
| `git` | Status of the Dynamic-Island git repo (branch, clean/dirty, ahead/behind, changed files) with a **PULL + DEPLOY** button running `git fetch` + `git merge --ff-only` then `scripts/deploy.sh --local` |

Defaults are upper `fastfetch`, lower `led`. The Git panel auto-detects `~/Dynamic-Island`, `~/Work/dynamic-island`, `~/dynamic-island` and common alternatives; set `gitRepo` in `dynamic-island.json` to override. Hover the right edge to reveal a panel; click the pin to keep it open. While commits are waiting upstream, a pulsing update bump peeks from the right bar at the Git panel position showing the number of commits behind; hover or click it to expand the Git panel.

## Remote update notice

The bar polls the Dynamic Island GitHub repo in the background (10 seconds after startup, then every 15 minutes). When `origin/main` has commits your local checkout is behind, a centered **MU/TH/UR // UPGRADE AVAILABLE** panel appears with RGB-split title ghosting, glitch bursts, scanlines, teletype commit details and sounds. **UPDATE NOW** runs the same safe `git fetch` + `git merge --ff-only` + `scripts/deploy.sh --local` flow as the Git sidebar; **LATER** (or Esc / clicking outside) snoozes the notice until the remote repo changes again. The poll is read-only aside from updating remote-tracking refs (`git fetch`); its state lives in `~/.local/state/omarchy/dynamic-island/update-notice.json`. The repo is auto-detected (`~/Dynamic-Island`, `~/Work/dynamic-island`, …); set `gitRepo` in `dynamic-island.json` to override.

## Available updates quickview (`SUPER + U`)

The bundled `nik.updates` panel lists Arch repository updates (`checkupdates`) and AUR updates (`yay -Qua`, optional). It is read-only when opened; **Update all** runs `omarchy-update -y` with fingerprint or an in-panel password prompt, and progress is logged to `~/.local/state/nik.updates/update.log`. The updates badge at the top of the left toggle rail opens the same panel.

## MU/TH/UR about screen and sounds

Click the `MU/TH/UR INTERFACE 801` glitch title in the expanded pill to open the boot/teletext/fastfetch about sequence. The AVP/MU/TH/UR WAVs live in `plugins/nik.dynamic-island/sounds/` and play through `pw-play`; sound is enabled by default in `AboutPanel.qml` (`soundEnabled: true`). Replace the WAVs with your own if you prefer, or set `soundEnabled: false` to mute.

While the stock bar is active, click the **MU/TH/UR** chip on its left side to return to Dynamic Island. Switch bars at any time with `SUPER + ALT + I`, or:
```bash
~/.config/omarchy/plugins/nik.dynamic-island/bar-toggle.sh toggle
```

## Uninstall

Open the pill **Settings → SHELL** tab and click **UNINSTALL COMPLETELY** (click again to confirm), or run:
```bash
./scripts/uninstall.sh          # asks for confirmation
./scripts/uninstall.sh --yes    # non-interactive
```
The uninstaller removes all bundled Omarchy plugins (including `nik.lock-designs`, `nik.theme-picker` and `nik.muthur`), restores the stock Omarchy bar layout (including the stock clock/network/power widgets and OSD/notifications), re-enables the stock `omarchy.lock`, restores the original idle timers and stock screensaver toggle, strips the Dynamic Island keybindings, removes `dynamic-island.json`, `nik.muthur.json`, lock-designs and other state, removes the OpenCode skill plus the agent-sounds plugin/clips and their OpenCode wiring, and deletes the starter wallpapers copied into `~/Wallpapers` (any custom wallpapers you added are kept). The downloaded repo folder itself is left for you to delete.

## WireGuard remote assistance
Create a NetworkManager WireGuard profile on the new machine (e.g. `nmcli connection import type wireguard file /path/to/tunnel.conf`) or a `wg-quick` profile in `/etc/wireguard/`. The pill's network/VPN indicator and `remco.wireguard` read NetworkManager state, so no provider-specific client is needed.

## Customizing
- Island config (hot-reloads on save): `~/.config/omarchy/dynamic-island.json` — template in `config/dynamic-island.example.json` (left toggle rail is on by default via `sidebarToggles: true`; its bell toggles Do Not Disturb)
- Bar layout / enabled plugins: `~/.config/omarchy/shell.json`
- Right sidebar popouts: Settings → **SIDEBAR** (`rightUpper` / `rightLower` in `dynamic-island.json`), or `gitRepo` for the Git Status panel
- Wi-Fi / internet latency panel: `plugins/nik.dynamic-island/NetworkView.qml` (probes `1.1.1.1` by default; no homelab hosts)
- Flashing VPN warning in the collapsed pill: Settings → **FLASHING VPN WARNING** (stored as `vpnWarning` in `dynamic-island.json`; the expanded status strip keeps the VPN toggle)
- MU/TH/UR sounds: bundled original synthesized WAVs in `plugins/nik.dynamic-island/sounds/`; replace files or set `soundEnabled: false` in `AboutPanel.qml`
