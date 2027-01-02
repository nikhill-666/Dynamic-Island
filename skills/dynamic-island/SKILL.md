---
name: dynamic-island
description: Inspect, customize, and troubleshoot the Dynamic Island pill, bottom dock, sidebars, and its OpenCode / free Big Pickle stats panel on Omarchy (Quickshell/Hyprland). Use when the user asks about the island pill, bar chips, dock modules, sidebars, notifications, timer, reminders, settings, deploy script, or the OpenCode setup check and free-model stats panel.
license: MIT
---

# Dynamic Island (Omarchy)

Blank-canvas Dynamic Island-style top pill, bottom dock and hover sidebars for base Omarchy. Public repo: `https://github.com/nikhill-666/Dynamic-Island`.

## Installed layout

Most things live under `~/.config/omarchy/`; the tiled Equaliser app lives under `~/.config/quickshell/equaliser/` and the Almanac calendar app installs to `~/.local/bin/almanac`.

| Path | Purpose |
| --- | --- |
| `plugins/nik.dynamic-island/` | The pill, expanded chips row and inline panels |
| `plugins/nik.bottom-bar/` | Bottom dock + left/right hover sidebars |
| `plugins/nik.notifications/`, `nik.osd/`, `nik.bar-colors/` | Companion notification/OSD/theme helpers |
| `plugins/nik.timer/`, `nik.calendar/`, `nik.cpu/`, `nik.power/`, `nik.network/` | Bar/chip widgets used by the pill |
| `plugins/nik.updates/` | Available updates quickview panel (`SUPER + U`) and left-rail badge script |
| `plugins/nik.theme-picker/` | Swatch-deck wallpaper selector (`SUPER + P`) reading `~/Wallpapers` |
| `plugins/nik.muthur/` | MU/TH/UR circular app + quick-view launcher (`SUPER + ALT + M`); bundled panels + auto-discovered local apps |
| `plugins/nik.lock-designs/` | Active lock screen service (`omarchy.lock` clone) with Dust Motes design; 67-design picker |
| `plugins/nik.island-switch/` | MU/TH/UR chip on the stock bar to switch back to Dynamic Island |
| `plugins/nik.agent/` | Animated OpenCode agent pill indicator (`indicators: ["nik.agent"]`) |
| `plugins/io.github.gedankenn.omaweather/`, `remco.wireguard/` | Weather and WireGuard status chips |
| `dynamic-island.json` | Island options (hot-reloads on save), including `rightUpper` / `rightLower` / `gitRepo` |
| `shell.json` | `bar.id = "nik.dynamic-island"` and `bar.layout` |
| `~/.config/quickshell/equaliser/` | Equaliser tiled app (`cava-eq-window.qml`, `TiledWindow.qml`, `Theme.qml`, `launch-equaliser.sh`) + desktop entry `~/.local/share/applications/cava-eq-window.desktop` |
| `~/.local/bin/almanac` | Bundled full-screen Almanac calendar app (source `apps/almanac/`), desktop entry `~/.local/share/applications/almanac.desktop` and icon; shares `nik.calendar` backend/data |
| `~/.config/omarchy/calendars.json`, `~/.local/state/omarchy/{calendar-events,local-events}.json`, `~/.local/share/nik.calendar/setup-guide.html` | Calendar accounts (secrets in keyring), synced event cache, offline local events and guided-setup help |
| `plugins/nik.dynamic-island/PaletteView.qml`, `palette-ctl.py`, `palettes/` | Inline colour-palette chooser and Aether palette extraction/apply helper |

The expanded pill's second row has the bar chips plus buttons: notifications, reminders, timer, **OC** (OpenCode/Big Pickle stats), the palette chooser icon and the settings cog. While the OpenCode Quake console workspace (`special:qconsole`) is open, the collapsed pill docks to the left margin so the console tab strip remains visible; hover is paused while docked and the pill re-centers when the console closes. Clicking the centered `MU/TH/UR INTERFACE 801` glitch title opens the full-screen MU/TH/UR about sequence with sounds from `plugins/nik.dynamic-island/sounds/`. When OpenCode is working/waiting, the `nik.agent` indicator animates beside the clock; click it to focus the console and right-click for voice cue options.

## OpenCode / free Big Pickle

No OpenCode Go plan, API key or subscription is used. Free models come from OpenCode v2 itself (`opencode/big-pickle` is the default).

- `~/.config/omarchy/plugins/nik.dynamic-island/opencode-ctl.py` collects `opencode stats --json --days 7 --full` and `opencode models`, checks `~/.config/opencode/opencode.json`, and writes check state to `~/.local/state/omarchy/dynamic-island/opencode-check.json`.
- First pill expansion on a fresh install runs `opencode-ctl.py check --first-run` once. If OpenCode is missing, outdated, or its default model is not free, it sends a desktop notification (`notify-send`) and opens the **OPENCODE · BIG PICKLE** panel with exact fix commands. Dismiss it with **DISMISS**; re-run the check anytime from Settings (**RE-CHECK OPENCODE SETUP**) or from the panel's **RE-CHECK** button.
- Commands:
  ```bash
  CTL=~/.config/omarchy/plugins/nik.dynamic-island/opencode-ctl.py
  python3 "$CTL" stats        # today + 7-day stats, free models, config model
  python3 "$CTL" check        # re-run setup checks
  python3 "$CTL" fix          # set default model to opencode/big-pickle (backs up config)
  python3 "$CTL" set-model opencode/big-pickle
  ```
- To launch OpenCode from the panel, click **LAUNCH OPENCODE (BIG PICKLE · FREE)** (uses `omarchy-launch-terminal -- opencode`).

## Common tasks

- **Toggle between pill and stock Omarchy bar:** `SUPER + ALT + I` or `~/.config/omarchy/plugins/nik.dynamic-island/bar-toggle.sh toggle`. While on the stock bar, click the **MU/TH/UR** chip on the left to return; `bar-toggle.sh island` does the same from a terminal.
- **Change pill/dock options:** Settings cog → pill, widgets, dock and screen text-size/scale toggles; or edit `~/.config/omarchy/dynamic-island.json`.
- **Available updates panel:** `SUPER + U` or `omarchy-shell shell toggle nik.updates`. Uses `checkupdates` (pacman-contrib) and optionally `yay -Qua`; state/logs live in `~/.local/state/nik.updates/`.
- **Remote repo update notice:** `update-ctl.py check` polls origin after startup and every 15 min; when behind, a centered MU/TH/UR glitch/teletype overlay offers UPDATE NOW (`fetch` + `merge --ff-only` + deploy) or LATER (dismiss until next remote commit). State: `~/.local/state/omarchy/dynamic-island/update-notice.json`.
- **Flashing VPN warning:** Settings → **FLASHING VPN WARNING** (`vpnWarning` in `dynamic-island.json`); off hides the pulsing red VPN glyph in the collapsed pill only.
- **MU/TH/UR about sounds:** enabled in `AboutPanel.qml` (`soundEnabled: true`); WAVs live in `plugins/nik.dynamic-island/sounds/` and play via `pw-play`.
- **OpenCode agent animation + cues:** `indicator: nik.agent` reads `~/.local/state/opencode/agent-state.json` written by `~/.config/opencode/plugins/agent-sounds/` (clips in `~/.config/opencode/sounds/`). Voice pref: `~/.config/opencode/agent-sounds.json`; `omarchy-shell nik.agent test` plays a clip.
- **Colour palette chooser:** click the palette icon in the expanded pill between **OC** and Settings, or `omarchy-shell nik.dynamic-island panel palette`. Shows live Aether palette cards for EXTRACTED, COMPLEMENTARY, SPLIT, DUOTONE, VIBRANT, BRIGHT, PASTEL, SUBTLE plus fixed ROBIN/EXHAUST/BUFFALO/HUNTER presets. Apply runs `aether --generate` / `--import-colors-toml`; cache `~/.cache/nik.dynamic-island/palettes.json`; state `~/.local/state/omarchy/nik.dynamic-island/palette-mode.json`.
- **Equaliser tiled app:** launch `~/.config/quickshell/equaliser/launch-equaliser.sh` or pick **Equaliser (Tiled)** in the MU/TH/UR launcher (desktop entry auto-discovered). Stereo L/R CAVA with BARS, SCOPE, MIXED, MIRROR, FILLED, RADIAL, PEAK modes, right-click settings (colour, playback/mic input, bar/card opacity), live theme colours and width-aware band count. State `/tmp/cava-eq-window-state.conf`; log `~/.local/state/omarchy/equaliser.log`.
- **Almanac calendar app:** launch `almanac`, click **ALMANAC** in the pill calendar panel or the monitor button in the bar clock popup, or pick **Almanac** in the MU/TH/UR launcher. Month grid + agenda, quick add (`n`), create/edit/delete events, calendar filters/colours, Markdown month copy (`y`), settings (`s`), sync (`r`), today (`t`). Source in `apps/almanac/`; deploy builds `~/.local/bin/almanac`. Add cloud accounts or a local agenda via **Settings → Calendars** or `python3 ~/.config/omarchy/plugins/nik.calendar/setup.py` (`local`, `icloud`, `google`, `jmap`, `caldav`, `ics`). Deploy seeds a local `Local` calendar if `calendars.json` is absent; accounts live in `~/.config/omarchy/calendars.json`, events in `~/.local/state/omarchy/calendar-events.json` and `local-events.json`; shared settings are in the `nik.calendar` entry of `shell.json`.
- **Right sidebar panels:** Settings → **SIDEBAR** sets `rightUpper` / `rightLower` to `disabled`, `fastfetch`, `led` or `git`; higher-level components live in `plugins/nik.bottom-bar/RightPanel.qml` + `RightFastfetch.qml`, `RightLed.qml`, `RightGit.qml`. Hover the right edge to reveal, click the pin to keep open. Git panel runs `right-git.py` (`status` / `update`: `git fetch` + `git merge --ff-only` then `scripts/deploy.sh --local`); override repo path with `gitRepo`.
- **Wallpaper picker:** `SUPER + P` or `omarchy-shell shell toggle nik.theme-picker '{}'`. Reads `~/Wallpapers`; deploy seeds missing starters from repo `wallpapers/`, installs Aether (`omarchy pkg add aether`) when missing, and recolours via `aether --generate`. Settings live in `~/.local/state/omarchy/nik.theme-picker/settings.json`.
- **MU/TH/UR app launcher:** `SUPER + ALT + M` or `omarchy-shell shell toggle nik.muthur '{}'`. Two channels: Applications (Terminal/Browser/Files/Editor + auto-discovered local apps) and Quick View (Timer, Theme Picker, Available Updates, Bar Colour). Type to search, Tab switches channels, Enter/click launches, Esc closes. Settings in `~/.config/omarchy/nik.muthur.json`; inspect with `omarchy-shell nik.muthur snapshot`.
- **Lock screen / idle screensaver (Dust Motes):** `nik.lock-designs` replaces `omarchy.lock` and is selected by default (`~/.config/omarchy/lock-designs/settings.json` → `design: my-dustmotes`, `font: ""`). Deploy disables the stock ttfx screensaver (`screensaver-off` toggle, `idle.screensaver=0`) and reuses its timeout for `idle.lock`, so Dust Motes appears after idle. Idle lock calls `omarchy-shell lock lock`; password PAM `/etc/pam.d/omarchy-lock-password` always works, fingerprint only activates when PAM+fprintd enrollment exist. Picker: `omarchy-shell lock explore`; status/set: `omarchy-shell lock status`, `omarchy-shell lock setDesign my-dustmotes`.
- **WireGuard remote assistance:** import a NetworkManager profile with `nmcli connection import type wireguard file /path/to/tunnel.conf` (or `/etc/wireguard/wg-quick`); no VPN-provider account or client is needed.
- **Re-deploy from the repo:** `./scripts/deploy.sh --local` or `./scripts/deploy.sh user@host`. Existing `dynamic-island.json` is preserved unless `--force-config` is passed; modified files are backed up first.
- **Install the skill on a new machine:** `scripts/install.py` copies `skills/dynamic-island/SKILL.md` to `~/.config/opencode/skills/dynamic-island/SKILL.md`.
- **Uninstall completely:** Settings → SHELL → **UNINSTALL COMPLETELY** (two-step confirm) or `./scripts/uninstall.sh --yes`. Removes bundled plugins, the Equaliser and Almanac apps/desktop entries, restores stock Omarchy bar/keybindings, removes config, palette cache/state, OpenCode skill/sounds/plugin wiring and starter wallpapers (custom `~/Wallpapers` files kept). Calendar accounts/events/keyring entries are left in place as user data.

## Troubleshooting

- **Pill did not appear:** check `omarchy-restart-shell`, then verify `shell.json` has `"bar": {"id": "nik.dynamic-island"}` and that required plugins are not in `disabledPlugins`.
- **OpenCode panel shows SETUP NEEDED:** read the exact command shown in the panel or notification. `python3 "$CTL" fix` handles a paid/invalid/missing default model; install OpenCode v2 if `OPENCODE NEEDED` is shown.
- **Stats blank:** `opencode stats --json --days 7 --full` must succeed; launch OpenCode once to create local stats, then click **RE-CHECK**.
- **QML changes not reflected:** restart the shell with `omarchy-restart-shell` (or check `qmllint` on the edited file).
