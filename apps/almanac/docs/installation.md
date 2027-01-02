# Installation

Almanac is bundled with Dynamic Island under `apps/almanac/`. The repo deploy
builds it and installs the pieces userspace-side, so no sudo is needed for the
app itself.

## Install with the repo deploy

From the Dynamic Island repo root:

```bash
./scripts/deploy.sh --local
```

The installer:

1. Copies `plugins/nik.calendar` to `~/.config/omarchy/plugins/nik.calendar`
   and enables it in `~/.config/omarchy/shell.json` as the clock widget.
2. Builds `apps/almanac` with `qmake6` and `make` and installs the binary at
   `~/.local/bin/almanac`.
3. Installs `~/.local/share/applications/almanac.desktop` and
   `~/.local/share/icons/hicolor/scalable/apps/almanac.svg`, so Almanac appears
   in the MU/TH/UR launcher and desktop menus.
4. Copies the setup guide to
   `~/.local/share/nik.calendar/setup-guide.html`.
5. Creates a local `Local` calendar in `~/.config/omarchy/calendars.json` when
   no calendar config exists yet, so you can add events immediately.

Dependencies: `base-devel`, `qt6-base`, `qt6-declarative`, `qt6-wayland`,
`python`. All are present on a base Omarchy install.

## Build and test manually

```bash
./apps/almanac/bin/build    # compile into apps/almanac/build/
./apps/almanac/bin/test     # Qt tests, no display needed (offscreen)
```

The version comes from `apps/almanac/VERSION`. It is compiled into the app
(the header and Settings show it) and can be bumped before deploying.

## Add calendars

Use the guided setup, from **Settings (`s`) → Calendars** in Almanac or the
clock popup, or run it directly:

```bash
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py          # menu
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py local    # offline local agenda
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py icloud
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py google
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py jmap
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py caldav
python3 ~/.config/omarchy/plugins/nik.calendar/setup.py ics
```

The setup opens the matching section of the offline setup guide in your
browser, asks for the one thing the provider hands out (an app password, a
token, an `.ics` link, or a Google sign-in), checks it works, lets you pick the
calendars and writes them to `~/.config/omarchy/calendars.json`.

- **Local:** offline events in `~/.local/state/omarchy/local-events.json`.
- **Apple iCloud:** CalDAV with an app-specific password from
  [appleid.apple.com](https://appleid.apple.com), not your account password.
- **Google:** Calendar API with your own Google Cloud OAuth app (about five
  minutes once; the setup guide walks through it).
- **Fastmail / JMAP:** an API token from Fastmail's security settings.
- **Nextcloud / other CalDAV:** the CalDAV URL and app password.
- **Any `.ics` / `webcal`:** a read-only feed link (Proton, Outlook, Google
  secret address, and similar).

Secrets are stored in the desktop keyring when `secret-tool` is available;
otherwise `calendars.json` is written with mode `0600`. See
[configuration.md](configuration.md) for the file shapes and shared settings.

## First run

```bash
almanac
```

Or click **ALMANAC** in the pill's calendar panel, the monitor button in the
bar clock popup, or pick **Almanac** in the MU/TH/UR launcher. The window opens
maximised with the bar still visible.

## Uninstall

```bash
./scripts/uninstall.sh --yes
```

That removes the app binary, desktop entry, icon and bundled backend fallback
together with the Dynamic Island plugins. `calendars.json`, the event cache,
local events and keyring entries are user data and are left in place.
