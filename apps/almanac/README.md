# Almanac

Almanac is the [Chronica](https://github.com/promaaa/sync-calendar-omarchy)
calendar as a full desktop app: your month on the left, the month's
appointments, quick add and settings on the right.

It is bundled with Dynamic Island under `apps/almanac/`. It reads the same
files as the `nik.calendar` bar plugin and talks to the same
`fetch-events.py --serve` backend, so the pill, the bar popup and the desktop
app stay in sync.

## Two pieces

| Piece | What it is | Where it lives |
| --- | --- | --- |
| **Almanac** | Qt Quick desktop app | `apps/almanac/` → `~/.local/bin/almanac` |
| **Calendar plugin** | Omarchy bar plugin (`nik.calendar`) | `plugins/nik.calendar/` → `~/.config/omarchy/plugins/nik.calendar/` |

The plugin draws the clock and calendar popup and opens Almanac from its
monitor button. The app also works on its own: it bundles the calendar backend
and falls back to it if the bar plugin is absent.

## What it does

- Month grid with ISO week numbers, event dots and per-day counts.
- Agenda rail for the displayed month, grouped by day, with the events' times,
  locations, meeting links and recurrence markers.
- Create, edit and delete events in Google, CalDAV/iCloud, JMAP and local
  calendars; read-only and recurring events open in a read-only view.
- Quick add: type `Lunch tomorrow 1pm` into the title and press Enter.
- Calendar filters, colour cycling, enable/disable and removal.
- In-app settings for week start, 12/24-hour time, sync cadence, reminders and
  meeting links — written to the same `nik.calendar` entry in
  `~/.config/omarchy/shell.json` the bar reads.
- Add calendars (iCloud, Google, Fastmail, CalDAV, `.ics`, local) through the
  same guided setup the plugin uses, in a floating terminal.
- Copy the month as Markdown tasks.
- Follows the active Omarchy theme, including accent and corner radius.

## Install

From the Dynamic Island repo root, deploy installs the plugin and app together:

```bash
./scripts/deploy.sh --local
```

That builds `apps/almanac` with `qmake6` and `make`, installs
`~/.local/bin/almanac`, registers
`~/.local/share/applications/almanac.desktop` and the icon under
`~/.local/share/icons/hicolor/scalable/apps/almanac.svg`, copies the setup
guide, and creates a local `Local` calendar when you have no
`~/.config/omarchy/calendars.json` yet.

Build and test the app on its own:

```bash
./apps/almanac/bin/build
./apps/almanac/bin/test
```

Dependencies are `base-devel`, `qt6-base`, `qt6-declarative`, `qt6-wayland`
and `python`, all present on a base Omarchy install. The app bundles a copy of
the backend Python scripts, so it keeps working if the bar plugin is removed.
When `~/.config/omarchy/plugins/nik.calendar` exists, its `fetch-events.py` is
preferred, so plugin updates are picked up without rebuilding.

## Launch

- Click **ALMANAC** in the pill's calendar panel, or the monitor button in the
  bar clock popup.
- Pick **Almanac** in the MU/TH/UR launcher or desktop app menus.
- Or run `almanac` from a terminal.

Almanac is a normal Hyprland toplevel. On startup it asks the compositor for
Hyprland's maximised state (mode 1 — fills the workspace, keeps the bar), so
no window-rule configuration is needed. `Super+Alt+F` toggles
maximised/full screen, and `Super+Q` closes it like any other window.
Launching it again focuses the open window instead of opening a second copy.

## Calendars and settings

Use **Settings (`s`) → Calendars** to add an account or local calendar, or run
the guided setup directly:

```bash
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py          # menu
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py local    # offline local agenda
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py icloud
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py google
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py jmap
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py caldav
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py ics
```

The guided setup checks the connection, lets you choose which calendars to
add and writes them to `~/.config/omarchy/calendars.json`. Passwords and
tokens go to the desktop keyring when one is available; otherwise the file is
created mode `0600`. A local calendar stores its events in
`~/.local/state/omarchy/local-events.json` and never needs a network account.
See [docs/configuration.md](docs/configuration.md) for the file formats and
every shared setting.

## Data

| Path | Purpose |
| --- | --- |
| `~/.config/omarchy/calendars.json` | Calendar accounts (secrets in the keyring) |
| `~/.local/state/omarchy/calendar-events.json` | Synced event cache |
| `~/.local/state/omarchy/local-events.json` | Offline/local calendar events |
| `~/.config/omarchy/shell.json` | Settings shared with the bar widget |
| `~/.local/share/nik.calendar/setup-guide.html` | Offline setup guide |
| `~/.local/share/almanac/backend/` | Bundled backend, used only when the plugin is absent |

## Documentation

- [Architecture](docs/architecture.md) — the backend protocol, data flow and
  why there is no app-specific database.
- [Configuration](docs/configuration.md) — shared settings, calendar and event
  file formats, keyring rules, reminders.
- [Installation](docs/installation.md) — repo deploy, manual build, calendar
  setup and uninstall.

## Keyboard

| Key | Action |
| --- | --- |
| `n` | New event on the selected day |
| `s` | Settings |
| `r` | Sync now |
| `t` | Today |
| `y` | Copy the month as Markdown |
| `←` `→` | Previous / next day |
| `↑` `↓` | Previous / next week |
| `PgUp` `PgDn` | Previous / next month |
| `Home` `End` | First / last day of the month |
| `Ctrl+Enter` | Save the open event |
| `Esc` | Close the open dialog |

## Repository layout

```
apps/almanac/
  almanac.pro              qmake project
  bin/build                compile into build/
  bin/test                 Qt tests (headless)
  almanac.desktop.in       desktop-entry template used by deploy
  almanac.svg              app icon
  src/main.cpp             app setup, single instance, maximised launch
  src/backend.*            backend process, file watchers, shared settings
  src/theme.*              Omarchy theme follower
  src/translator.*         Omarchy language catalogs
  src/Main.qml             state, shortcuts, 70/30 layout
  src/components/          panel, month grid, agenda rail, dialogs
  src/Model.js             pure date/grid/quick-add math (shared with plugin)
  src/backend/*.py         bundled backend fallback
  tests/                   Qt tests
  docs/                    architecture, configuration, installation
```

## Credits

Calendar sync, CalDAV/Google/JMAP support and the data model come from
Chronica by [promaaa](https://github.com/promaaa/sync-calendar-omarchy), MIT.
The visual language follows [Fetchlab](https://github.com/omacom-io) and
Omarchy's own apps.
