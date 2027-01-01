# Weyland-Yutani static badge

`WeylandBadge.qml` shows `weyland-badge.png`: frame 0 of the Weyland-Yutani
Corp vector lockup supplied at
`~/Downloads/weyland-yutani-vector-logo-seeklogo/weyland-yutani-seeklogo.ai`,
rasterised from its vector paths (via `pdftocairo`/`rsvg-convert`) and cropped
to a transparent 380 x 192 badge with a soft edge glow.

`weyland-tint.vert` / `weyland-tint.frag` recolour and glitch it at runtime:
the yellow W is classified by chroma (`r - b`) and mapped to
`Commons.Color.accent`, while the grey triangles/text map to
`Commons.Color.foreground`; the baked glow is preserved via alpha. While
`active` and not reduced-motion, `WeylandBadge.qml` drives `glitchTime` with
`FrameAnimation`: stepped horizontal tear bands and occasional bursts, RGB
red/cyan ghost split, scanlines, grain, sparse snow and frame flicker.
`glitchAmount = 0` (inactive/reduced-motion) leaves the clean static badge.
`useThemeColors: false` falls back to brand yellow `#ffff00` / grey `#b2b2b2`.

In the weather panel, `WeatherView.qml` places this static badge at 28%
opacity behind the restored spinning Arch wireframe (`arch/ArchLogo.qml`).

Weyland-Yutani is a fictional trademark from the Alien franchise; used here
as a private fan desktop graphic.
