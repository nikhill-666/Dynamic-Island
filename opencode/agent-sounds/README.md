# agent-sounds (OpenCode plugin)

Spoken attention cues and desktop notifications for OpenCode, plus the live
state feed for the Dynamic Island's `nik.agent` pill animation.

OpenCode's own attention system plays one fixed clip per event and decides
whether to notify from terminal focus events that can go stale when the Quake
console is hidden. This plugin does both itself and asks Hyprland whether the
console is really focused.

## How it works

- `~/.config/opencode/cli.json` turns OpenCode's own attention notifications
  and sounds off (`"attention": {"notifications": false, "sound": false}`).
- The plugin listens for run completion, questions, permission requests and
  failures (OpenCode v2 plugin events).
- A cue is both a toast (via `omarchy-notification-send`) and a random clip from
  `~/.config/opencode/sounds/<category>/` (bundled in this repo under
  `opencode/sounds/`). WAV/MP3/OGG/FLAC files can be dropped in to add lines.
- Nothing is shown when the focused window is the agent console showing that
  same session, when Do Not Disturb is on
  (`~/.local/state/omarchy/notifications/quiet.json`), or for subagent sessions.
- Question and permission toasts are sticky and are dismissed when answered.
  Clicking a toast focuses the agent console (`open-console.sh`).
- Every event also updates `~/.local/state/opencode/agent-state.json`
  (`idle` / `working` / `waiting`, waiting kind, counts, sessions) with a 10s
  heartbeat while a run is live. The `nik.agent` Omarchy widget watches that
  file and animates in the Dynamic Island pill.

## Voice toggle and test

The `nik.agent` right-click menu writes `~/.config/opencode/agent-sounds.json`:

```json
{ "voice": true, "volume": 0.9 }
```

`voice: false` keeps notifications and skips spoken clips. Playback uses
`paplay`, falling back to `pw-play` and `ffplay`; volume can also be set with
the plugin option in `~/.config/opencode/opencode.json`
(`{"package": ".../plugins/agent-sounds", "options": {"volume": 1.0}}`).

`test-sound.sh` plays one random clip at the configured volume and backs the
menu's **Test voice** row.

## Categories

| Event | Folder | Toast |
|---|---|---|
| Run finished | `done` | session title · "Session done" |
| Agent asked a question | `question` | question title · "Waiting for your answer" |
| Permission request | `permission` | "Permission needed" · action |
| Run failed | `error` | session title · error message |

Requires `jq`, `libnotify` (`omarchy-notification-send`), and Hyprland's
`hyprctl` (optional; without it cues are still shown). `generate.sh` can
regenerate the bundled TTS clips from a local `ttsd` service if you want a
different voice; the clips are not required to build or install.
