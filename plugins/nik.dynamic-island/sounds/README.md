# MU/TH/UR terminal sounds

WAV files for the MU/TH/UR about screen (opened by clicking the MU/TH/UR
glitch title in the expanded pill). Sound is enabled by default in
`AboutPanel.qml` (`soundEnabled: true`).

| File | Source / processing |
| --- | --- |
| `avp-boot.wav` | `tv_ON.WAV` from AVP_Audio.rar, +14 dB, 0.45s |
| `avp-teletype.wav` | `teletype_loop.WAV`, looped 4× to 3.25s, +14 dB |
| `avp-complete.wav` | `complete.WAV`, +4 dB, 0.32s |
| `avp-close.wav` | `teletype_close.WAV`, +8 dB, 0.28s |
| `avp-glitch.wav` | local transition hit, 0.22s |
| `mother.wav` | user-supplied `mother.wav` (Alien Movies Resource, "More great sounds from Mother") |
| `mother1.wav` | user-supplied `mother1 - mother.wav` |
| `mother4.wav` | user-supplied `mother4 - mother.wav` |
| `mother6.wav` | user-supplied `mother6 - mother.wav` (also used by the dock alert) |

Sounds play through `pw-play` from PipeWire. To mute them, set
`soundEnabled: false` in `AboutPanel.qml`, or replace any file with your own
`.wav` of the same name.
