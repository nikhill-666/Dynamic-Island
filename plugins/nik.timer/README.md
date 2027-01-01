# Timer (`nik.timer`)

A keyboard-summoned ember-fuse countdown timer, invoked like the other `nik.*`
panels with **SUPER + ALT + T**.

## What it does

- **Presets:** 5, 9, 15, 30 and 60 minutes. Click one to start at once, or move
  with the arrow keys and press Enter.
- **Custom duration:** press Tab (or just start typing digits) to focus the
  input. Accepts minutes (`25`), `m:ss` (`1:30`), `h:mm:ss` (`1:02:03`) or
  explicit units (`90s`, `5m`, `1.5h`).
- **Ember-fuse animation:** a glowing spiral coil burns from the rim toward the
  centre. The ember sheds sparks as it travels and turns urgent near the end;
  at zero it bursts with rings and rays.
- **Alert on expiry:** loops Defender's "enemy appear" sweep
  (`assets/defender_15_APPEAR.wav`, from the Defender sound pull) three times
  and posts a critical desktop notification that stays until dismissed. If the
  panel is open it switches to the Time's up alert with Again / Dismiss.
- **Runs while hidden:** closing the panel leaves the timer running in the
  shell; reopen it at any time to see the remaining time. State is saved to
  `~/.local/state/nik.timer/state.json` so a shell restart or plugin reload does
  not lose an active timer.

## Keys

| Key | Idle | Running / paused | Expired |
| --- | --- | --- | --- |
| `←` / `→` | choose preset | — | — |
| `Tab` | focus custom field (Tab again returns) | — | — |
| `Enter` / `Space` | start chosen preset or custom | pause / resume | Again |
| `+` / `=` | — | add one minute | — |
| `C` / `Backspace` / `Delete` | — | cancel to setup | — |
| `D` | — | — | dismiss + close |
| `Esc` | close | hide (timer keeps running) | dismiss alert + close |

## Files

- `Timer.qml` — panel host contract, timer state, persistence, alert, layout,
  and `ShellIpc` target `nik.timer` (`snapshot`, `setCustomText`, `startPreset`,
  `startCustom`, `stepPreset`, `togglePause`, `addMinute`, `cancel`, `restart`,
  `reset`, `dismiss`) used by the Dynamic Island inline Timer panel
- `BurnDial.qml` — the spiral fuse Canvas animation and centre readout
- `TimerButton.qml` — pill button used by presets and actions
- `Model.js` — duration parsing and formatting helpers
- `assets/defender_15_APPEAR.wav` — alarm sound (Defender enemy-appear sweep)

## Dynamic Island panel

The pill's timer button opens a connected inline Timer panel
(`nik.dynamic-island/TimerView.qml`), driven by the `nik.timer` IPC snapshot
and actions above. It uses a copy of the BurnDial and Model helpers
(`BurnDial.qml`, `TimerModel.js`). Both UIs share the same timer state, so a
timer started in either view (or left running after closing the panel) keeps
counting down, persists across shell restarts, and alerts on expiry. The
`SUPER + ALT + T` overlay remains available for keyboard summoning.
