# Configuration

Everything Almanac and the bar plugin need is shared. There is no separate
app config file: the app reads and writes the same files the plugin does.

## Settings

Stored inline in `~/.config/omarchy/shell.json`, in the bar layout entry whose
`id` is `nik.calendar`:

```json
{
  "bar": {
    "layout": {
      "center": [
        { "id": "nik.calendar", "weekStartDay": "monday", "clockHourCycle": 24 }
      ]
    }
  }
}
```

| Key | Values | Default | Used by |
| --- | --- | --- | --- |
| `weekStartDay` | `"monday"`, `"sunday"`, or a weekday name | locale | grid + month math |
| `clockHourCycle` | `24`, `12` | `24` | all times |
| `syncIntervalMinutes` | `0` (manual), `5`, `15`, `30`, `60` | `15` | background sync |
| `notifyUpcomingEvents` | `true`, `false` | `true` | reminders |
| `notifyMinutesBefore` | `"staged"`, `"5"`, `"10"`, `"15"`, `"30"` | `"staged"` | reminder stage |
| `enableMeetingLinks` | `true`, `false` | `true` | Join buttons |

Changing the time format writes `clockHourCycle`, `format` and `verticalFormat`
together: the bar derives its clock label from the format strings, so writing
the cycle alone would leave the bar unchanged.

The plugin also keeps clock-label keys (`format`, `verticalFormat`,
`clockHourCycle`, etc.) in the same entry. The app preserves them when it
writes a setting; it only touches the keys it owns.

## Bar label

Right-clicking the clock walks the label layouts and writes the chosen
`format` back to `shell.json`. The walk stays inside the active 12/24-hour
cycle, so each click changes the layout instead of alternating with an AM/PM
duplicate. The date-first layouts in the ring:

| Format string | Example |
| --- | --- |
| `dddd HH:mm` | Saturday 10:31 |
| `dddd, d MMM, HH:mm` | Saturday, 31 Oct, 10:31 |
| `ddd do, HH:mm` | Sat 31st, 10:31 |
| `do MMM, HH:mm` | 31st Oct, 10:31 |
| `ddd dd/MM, HH:mm` | Sat 31/10, 10:31 |
| `dd/MM HH:mm` | 31/10 10:31 |

`do` is an ordinal-day token handled by the widget, because Qt has no ordinal
specifier: it renders 1st, 2nd, 3rd, 11th, 21st, 31st. Switching 12/24-hour in
Settings maps every layout to its 12-hour twin, so the chosen date shape
survives the hour-cycle change.

The vertical bar keeps its own stacked presets (`verticalFormat`), and the
last layout can be pinned as `formatAlt` if you want a remembered alternate.

## Calendars

`~/.config/omarchy/calendars.json` (mode `0600`) is a JSON array of entries:

```json
[
  {
    "name": "Work",
    "type": "caldav",
    "color": "#30d158",
    "enabled": true,
    "caldavUrl": "https://pXX-caldav.icloud.com/…/calendars/…/",
    "username": "you@example.com",
    "password": "@keyring",
    "secretId": "a1b2c3d4e5f6a7b8"
  }
]
```

`password` and token fields are `@keyring` markers. The real secret lives in
gnome-keyring under `application=chronica`, `secret-id=<secretId>`,
`field=<field>`. Keep the `chronica` application name: renaming it orphans
every stored secret.

Other supported entry shapes:

- `type: "local"` — offline events in `local-events.json`
- `type: "jmap"` + `jmapUrl` / `jmapToken` / `jmapCalendarId`
- Google API: `googleCalendarId`
- read-only feed: `url` (`.ics` / `webcal://`)

The app can enable/disable, rename, recolour and remove entries, and it adds
new accounts by launching the same guided setup the plugin uses.

## Event cache

`~/.local/state/omarchy/calendar-events.json` is rewritten after every sync:

```json
{
  "lastSynced": 1793435734,
  "lastSyncedFormatted": "08:35",
  "totalEvents": 23,
  "configuredCount": 6,
  "calendars": [
    { "name": "Work", "color": "#30d158", "type": "caldav",
      "writable": true, "status": "ok", "count": 23 }
  ],
  "eventsByDate": {
    "2026-10-20": [
      { "id": "…", "title": "Team Meeting", "calendar": "Work",
        "allDay": true, "startTime": "All Day", "startIso": "2026-10-20T00:00:00",
        "color": "#30d158", "recurring": true, "editable": false, "...": "…" }
    ]
  }
}
```

Both UIs watch this file (the app also polls every few seconds as a fallback
for atomic replacements).

## Reminders

While the app is open it checks the cache every 30 seconds and asks the
backend to send a desktop notification for events starting within the
configured window. Reminder text intentionally never contains the event title,
location or calendar name; open the app to see the detail.

## Security notes

- No password or OAuth token is written to `calendars.json` when a keyring is
  available.
- The backend and app never pass secrets on a command line.
- `~/.local/state/omarchy/clipboard-history.json` captures copied text; keep
  its mode at `0600` if you ever copy an app password.
