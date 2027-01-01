# nik.agent

An Omarchy bar widget for the OpenCode agent's live state, mounted as an
active-only indicator in the Dynamic Island pill (config key
`indicators: ["nik.agent"]`).

| State | Shape | Meaning |
|---|---|---|
| idle | dim ring with a centre dot, still | nothing running (hidden in the island pill) |
| working | comet tracing an infinity symbol | a run is thinking |
| waiting | red pulsing ring with a breathing, bobbing `?` or `!` | needs an answer or permission |

A question shows `?`; a permission request shows `!`. The tooltip names the
state and the number of sessions involved. Clicking opens the agent console
through `~/.config/opencode/plugins/agent-sounds/open-console.sh`.

## Right-click menu

- **Voice cues** — on/off. Writes the companion plugin's
  `~/.config/opencode/agent-sounds.json`; notifications stay on when voice is
  off, and a missing file means voice on.
- **Test voice** — plays one random clip at the configured volume.

Scriptable forms:

```sh
omarchy-shell nik.agent toggleMenu
omarchy-shell nik.agent voice false
omarchy-shell nik.agent toggleVoice
omarchy-shell nik.agent test
```

## Data

It watches `~/.local/state/opencode/agent-state.json`, written by the
`agent-sounds` OpenCode plugin in `opencode/agent-sounds/` (installed to
`~/.config/opencode/plugins/agent-sounds/` by the deploy script). A file that
has not moved for 45 seconds while claiming to be busy reads as idle, so a dead
server cannot leave the widget spinning forever.

When animations are off (`omarchy toggle animations`), the states are drawn
statically.
