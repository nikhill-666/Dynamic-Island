# Dynamic Island

A blank-canvas Dynamic Island-style top bar, bottom dock and hover sidebars for [Omarchy](https://omarchy.org) (Hyprland + Quickshell). Designed to deploy onto a **base Omarchy install** with no homelab, NAS, ARR stack, or VPN-provider account required.

## What's included

### Pill / top bar (`nik.dynamic-island`)
- Time + date and a basic calendar panel
- World time
- MU/TH/UR interface (boot/teletext/about screen)
- Timer
- Reminders
- Weather
- CPU
- Battery
- Bluetooth
- Audio
- Notifications
- Settings panel (pill + dock options, font, screen scale)
- **OpenCode / Big Pickle stats panel** (`OC` button): today + 7-day token/step/activity/model stats from `opencode stats --json`, free model quick-switch, launch button, and a setup check with fix commands
- First-install OpenCode check on first pill expansion (desktop notification + dismissible in-pill alert; re-checkable from Settings)

### Bottom dock + sidebars (`nik.bottom-bar`)
- Workspace strip, temperature, battery/RAM, clock
- Click-cycling center modules (sys, weather, dust motes, cava visualizer)
- Media widget/popout (kept)
- Left sidebar toggle popout and timer bump
- **Right upper panel:** big number `1` (placeholder for your own DNS/network panel)
- **Right lower panel:** big number `2` (placeholder for your own infra panel)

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
  ffmpeg
```

For the **OpenCode / Big Pickle** panel, install [OpenCode v2](https://opencode.ai) (free models, no account or subscription):
```bash
curl -fsSL https://opencode.ai/v2/install | bash
```

| Dependency | Used by |
| --- | --- |
| `wireguard-tools` (`wg`, `wg-quick`), NetworkManager (`nmcli`) | WireGuard remote-assistance tunnel; VPN toggle in the pill/left rail; `remco.wireguard` |
| `cava` | Audio visualizer in the dock and media popout |
| `playerctl` | Media controls/metadata |
| `lm_sensors` (`sensors`) | Temperature in the dock |
| `upower` | Battery details (laptops) |
| `brightnessctl` | Brightness OSD |
| `bluez` / `bluetoothctl` | Bluetooth panel |
| `pw-play` (PipeWire) | Optional UI sounds |
| `python3`, `jq`, `curl` | Weather/calendar helpers and `bar-toggle.sh` |
| `rsync`, `openssh` | Deploying over SSH |
| `opencode` (v2) | Free Big Pickle model, local stats panel and setup check |
| `notify-send` (`libnotify`) | First-install OpenCode setup alert |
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

Add `--force-config` to overwrite an existing `~/.config/omarchy/dynamic-island.json`; by default it is preserved. Existing `shell.json`, `bindings.lua` and `dynamic-island.json` are backed up with timestamps before changes.

The deploy script:
1. Copies all plugins into `~/.config/omarchy/plugins/`
2. Writes `~/.config/omarchy/dynamic-island.json` if absent
3. Patches `~/.config/omarchy/shell.json` to select `nik.dynamic-island` as `bar.id`, enable the companion plugins, and wire the bar widgets into `bar.layout`
4. Adds `SUPER + ALT + I` to `~/.config/hypr/bindings.lua` (if present) to toggle between the pill and stock bar
5. Installs the `dynamic-island` skill into `~/.config/opencode/skills/dynamic-island/`
6. Restarts the Omarchy shell

## OpenCode (free Big Pickle) setup

OpenCode v2 includes free models — `opencode/big-pickle` by default — with **no subscription, API key or Go plan**. On the first pill expansion after install, the pill checks your OpenCode setup once: if OpenCode is missing, out of date, or configured with a model that might need a paid plan, it sends a desktop notification and opens the `OPENCODE · BIG PICKLE` panel with the exact commands to fix it. Dismiss the alert with **DISMISS**, or re-run the check anytime from Settings (**RE-CHECK OPENCODE SETUP**).

To set the free default manually:
```bash
python3 ~/.config/omarchy/plugins/nik.dynamic-island/opencode-ctl.py fix
```

The `OC` button in the expanded pill opens local stats (today + 7-day tokens, prompts, steps, active days, model breakdown), free-model quick switching and a launch button. See `skills/dynamic-island/SKILL.md` for the full reference.

Switch bars at any time with `SUPER + ALT + I`, or:
```bash
~/.config/omarchy/plugins/nik.dynamic-island/bar-toggle.sh toggle
```

## WireGuard remote assistance
Create a NetworkManager WireGuard profile on the new machine (e.g. `nmcli connection import type wireguard file /path/to/tunnel.conf`) or a `wg-quick` profile in `/etc/wireguard/`. The pill's network/VPN indicator and `remco.wireguard` read NetworkManager state, so no provider-specific client is needed.

## Customizing
- Island config (hot-reloads on save): `~/.config/omarchy/dynamic-island.json` — template in `config/dynamic-island.example.json` (left toggle rail is on by default via `sidebarToggles: true`; its bell toggles Do Not Disturb)
- Bar layout / enabled plugins: `~/.config/omarchy/shell.json`
- Right sidebar placeholders: `plugins/nik.bottom-bar/RightNet.qml` (`1`) and `plugins/nik.bottom-bar/RightHomelab.qml` (`2`)
- Wi-Fi / internet latency panel: `plugins/nik.dynamic-island/NetworkView.qml` (probes `1.1.1.1` by default; no homelab hosts)
- Optional UI sounds: drop your own `.wav` files into `plugins/nik.dynamic-island/sounds/` and set `soundEnabled: true` in `AboutPanel.qml`
