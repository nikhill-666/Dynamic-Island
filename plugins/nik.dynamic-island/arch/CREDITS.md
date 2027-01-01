# Arch wireframe logo

`ArchLogo.qml`, `arch-mask.webp` and `arch-tint.frag` are derived from
[Brian69B/arch-frame](https://github.com/Brian69B/arch-frame), a Plymouth boot
splash built from [Arch-Wireframe-Plymouth-Theme](https://github.com/dreamsmasher/Arch-Wireframe-Plymouth-Theme)
by dreamsmasher, adapted from a render by /u/RedPanda_UA.

- Animation: the logo-only 240-frame turn from arch-frame, keyed to
  transparency and resampled to 100 frames / 380 x 370 (one 2 s loop at 50 fps)
  for `arch-mask.webp`.
- Colours: taken at runtime from the active Omarchy theme's `colors.toml`,
  replacing the original fixed orange-to-blue ramp.

Licensed under the GNU General Public License v3.0; see `LICENSE` in this
directory. The Arch Linux name and logo are trademarks of Arch Linux; this is
an unofficial fan animation.
