# Architecture

Almanac is one of two pieces that share a single calendar store:

```
┌─────────────────────────────┐        ┌──────────────────────────────┐
│ Omarchy bar plugin          │        │ Almanac desktop app          │
│ nik.calendar                │        │ ~/.local/bin/almanac         │
│ (Quickshell / QML)          │        │ (Qt Quick / C++ / qmake)     │
│                             │        │                              │
│ clock + month popup         │        │ month grid + agenda rail     │
│ full-app button ────────────┼───────▶│                              │
└──────────────┬──────────────┘        └──────────────┬───────────────┘
               │                                      │
               │  one JSON line per request           │
               ▼                                      ▼
        ┌──────────────────────────────────────────────────┐
        │ fetch-events.py --serve                          │
        │ sync, save-config, create/update/delete-event,   │
        │ notify                                           │
        └──────────────┬───────────────────────────────────┘
                       │
       ┌───────────────┼────────────────────┬──────────────────┐
       ▼               ▼                    ▼                  ▼
 calendars.json   keyring            calendar-events.json   local-events.json
 accounts +       app passwords      synced event cache     offline events
 feed URLs        and tokens         (read by both UIs)
```

## Why two pieces

The bar widget has to live inside Omarchy's Quickshell process: it owns the bar
slot, the popup coordinates, and the theme hooks. The desktop app is a normal
Hyprland toplevel, so it is a standalone Qt Quick binary instead of a second
Quickshell window. Both use the same Python backend and the same files, so a
change made in one view shows up in the other without a translation layer.

## The backend

`fetch-events.py` is a standard-library-only Python 3 program. In `--serve`
mode it reads one request per line from stdin and writes one response per line
to stdout:

```json
{"id": 12, "cmd": "create-event", "payload": {"title": "Lunch", "...": "..."}}
{"id": 12, "result": {"status": "success", "id": "omarchy-..."}}
```

Commands: `sync`, `save-config`, `create-event`, `update-event`,
`delete-event`, `notify`.

Writes and syncs run in a child process with a deadline, so a stuck network
call cannot hold the serial backend. The process is serial by design: two
writes never race.

### Where the app finds it

1. `~/.config/omarchy/plugins/nik.calendar/fetch-events.py` when the plugin is
   installed — this keeps the app on the same backend version as the bar.
2. Otherwise the copy compiled into the binary (`:/backend/`), extracted to
   `~/.local/share/almanac/backend/` on first use.

`setup.py` and `google-auth.py` travel with it. The setup guide is installed by
the repo deploy at `~/.local/share/nik.calendar/setup-guide.html`, so the
guided setup's "Help" link works with or without the bar plugin running.

## The app

- `src/main.cpp` — application setup, the single-instance socket, maximised
  launch.
- `src/backend.{h,cpp}` — `QProcess` around `fetch-events.py --serve`, file
  watchers for the three shared files, settings read/write into `shell.json`,
  clipboard, URL opening, setup launcher.
- `src/theme.{h,cpp}` — follows the active Omarchy theme
  (`~/.local/state/omarchy/current/theme/colors.toml`) and the Hyprland corner
  radius.
- `src/translator.{h,cpp}` — Omarchy language catalog loader (English catalog
  ships; the scaffolding is ready for more).
- `src/Main.qml` — state, data shaping, shortcuts, layout.
- `src/components/MonthGrid.qml` — fixed six-week grid.
- `src/components/AgendaRail.qml` — the month's events, filters, quick add.
- `src/components/EventDialog.qml` — create/edit/read-only event view.
- `src/components/SettingsDialog.qml` — General and Calendars tabs.
- `src/Model.js` — pure JS date, grid, quick-add and reminder math, shared
  verbatim with the plugin.

### Single instance

A `QLocalServer` named `almanac` holds the session. A second launch connects,
asks the running instance to focus itself (through Hyprland's Lua dispatcher)
and exits, so the bar button never stacks duplicate months.

### Maximised launch

`QQuickWindow::showMaximized()` is only a hint on Wayland and a tiled
Hyprland window ignores it. After mapping, the app asks Hyprland for fullscreen
mode 1 ("maximized": fills the workspace, keeps the bar). Other compositors
simply ignore the call and use the normal window hint.

## Shared state

| Path | Owner | Notes |
| --- | --- | --- |
| `~/.config/omarchy/calendars.json` | plugin | mode `0600`; secrets are `@keyring` markers, never plaintext |
| `~/.local/state/omarchy/calendar-events.json` | backend | synced cache both UIs watch |
| `~/.local/state/omarchy/local-events.json` | backend | offline/local calendar events |
| `~/.config/omarchy/shell.json` | shell | settings live in the `nik.calendar` layout entry |
| `~/.local/state/omarchy/current/theme/colors.toml` | Omarchy | theme source |

The keyring application name is still `chronica` (inherited from the upstream
plugin). Do not rename it — existing CalDAV passwords and Google tokens are
stored under that name.
