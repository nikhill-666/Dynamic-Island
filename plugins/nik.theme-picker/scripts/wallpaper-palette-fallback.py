#!/usr/bin/env python3
"""Generate an Omarchy colors.toml from a wallpaper still without matugen/Aether.

Uses ffmpeg (or ImageMagick) only to sample 64x64 RGB pixels, then derives a
cohesive dark/light palette with Python's standard library.
"""

import colorsys
import math
import os
import subprocess
import sys
from collections import Counter


def sample_rgb(path):
    cmd = ["ffmpeg", "-v", "error", "-i", path, "-vf", "scale=64:64:flags=area",
           "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    try:
        raw = subprocess.run(cmd, capture_output=True, timeout=20).stdout
        if len(raw) >= 3:
            return [tuple(raw[i:i + 3]) for i in range(0, len(raw) - 2, 3)]
    except (OSError, subprocess.SubprocessError):
        pass
    try:
        raw = subprocess.run(["magick", path, "-resize", "64x64!", "-depth", "8",
                              "rgb:-"], capture_output=True, timeout=20).stdout
        if len(raw) >= 3:
            return [tuple(raw[i:i + 3]) for i in range(0, len(raw) - 2, 3)]
    except (OSError, subprocess.SubprocessError):
        pass
    return []


def clamp(value, lo, hi):
    return max(lo, min(hi, value))


def mix(a, b, p):
    return tuple(a[i] * (1 - p) + b[i] * p for i in range(3))


def hex_of(rgb):
    r, g, b = (int(round(clamp(v, 0, 255))) for v in rgb)
    return f"#{r:02x}{g:02x}{b:02x}"


def hsv_hex(h, s, v):
    r, g, b = colorsys.hsv_to_rgb(h % 1.0, clamp(s, 0, 1), clamp(v, 0, 1))
    return hex_of((r * 255, g * 255, b * 255))


def luminance(rgb):
    r, g, b = (v / 255.0 for v in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def build_palette(pixels, mode):
    dark = mode != "light"
    if not pixels:
        # Sensible neutral fallback if the image could not be sampled.
        pixels = [(80, 86, 100), (130, 120, 100), (60, 100, 120)]

    total = len(pixels)
    avg = tuple(sum(p[i] for p in pixels) / total for i in range(3))
    avg_h, avg_s, avg_v = colorsys.rgb_to_hsv(*(v / 255.0 for v in avg))

    # Quantized bins for dominant/accent colours.
    bins = Counter()
    for r, g, b in pixels:
        bins[(r // 24 * 24 + 12, g // 24 * 24 + 12, b // 24 * 24 + 12)] += 1
    top = bins.most_common(48)

    def bin_score(item):
        rgb, count = item
        h, s, v = colorsys.rgb_to_hsv(*(c / 255.0 for c in rgb))
        return count * (0.35 + s * 1.4) * (0.55 + 0.45 * abs(v - 0.5) * 2)

    dominant = max(top, key=lambda item: item[1])[0] if top else avg
    vivid = max(top, key=bin_score)[0] if top else avg
    vivid_h, vivid_s, vivid_v = colorsys.rgb_to_hsv(*(c / 255.0 for c in vivid))
    if vivid_s < 0.15:
        vivid_h, vivid_s = avg_h, max(avg_s, 0.35)

    accent_h = vivid_h
    accent_s = clamp(max(vivid_s, 0.45), 0.42, 0.82)

    if dark:
        bg = hsv_hex(accent_h, clamp(avg_s * 0.32 + 0.08, 0.06, 0.34), 0.105)
        bg_rgb = tuple(int(bg[i:i + 2], 16) for i in (1, 3, 5))
        surface_rgb = mix(bg_rgb, (255, 255, 255), 0.06)
        sel_rgb = mix(bg_rgb, (255, 255, 255), 0.16)
        fg = hsv_hex(accent_h, clamp(avg_s * 0.18, 0.03, 0.18), 0.92)
        fg_rgb = tuple(int(fg[i:i + 2], 16) for i in (1, 3, 5))
        muted = hsv_hex(accent_h, clamp(avg_s * 0.20, 0.05, 0.22), 0.58)
        dark_fg = hsv_hex(accent_h, clamp(avg_s * 0.25, 0.05, 0.25), 0.76)
        accent = hsv_hex(accent_h, accent_s, 0.82)
        tone = 0.74
        tone_dim = 0.58
        bright_p = 0.25
    else:
        bg = hsv_hex(accent_h, clamp(avg_s * 0.18 + 0.03, 0.03, 0.20), 0.93)
        bg_rgb = tuple(int(bg[i:i + 2], 16) for i in (1, 3, 5))
        surface_rgb = mix(bg_rgb, (0, 0, 0), 0.04)
        sel_rgb = mix(bg_rgb, (0, 0, 0), 0.11)
        fg = hsv_hex(accent_h, clamp(avg_s * 0.20, 0.04, 0.22), 0.14)
        fg_rgb = tuple(int(fg[i:i + 2], 16) for i in (1, 3, 5))
        muted = hsv_hex(accent_h, clamp(avg_s * 0.20, 0.06, 0.24), 0.42)
        dark_fg = hsv_hex(accent_h, clamp(avg_s * 0.25, 0.05, 0.25), 0.30)
        accent = hsv_hex(accent_h, accent_s, 0.50)
        tone = 0.42
        tone_dim = 0.34
        bright_p = 0.18

    # ANSI ramp: reuse image hues near the usual role centres, otherwise
    # synthesize from the accent hue so every theme stays complete.
    target_hues = {
        "red": 0.0, "orange": 0.07, "yellow": 0.14, "green": 0.33,
        "cyan": 0.50, "blue": 0.60, "magenta": 0.82, "brown": 0.06,
    }
    vivid_bins = []
    for rgb, count in top:
        h, s, v = colorsys.rgb_to_hsv(*(c / 255.0 for c in rgb))
        if s >= 0.22 and v >= 0.12:
            vivid_bins.append((rgb, count, h, s, v))

    ansis = {}
    for name, target in target_hues.items():
        best = None
        for rgb, count, h, s, v in vivid_bins:
            dist = min(abs(h - target), 1 - abs(h - target))
            score = count * s / (0.08 + dist)
            if best is None or score > best[0]:
                best = (score, rgb, h, s, v, dist)
        if best and best[5] < 0.16:
            # Adapt hue toward the role centre while keeping the wallpaper mood.
            hue = target if name in ("red", "orange", "yellow", "green", "cyan", "blue", "magenta") else best[2]
            if name == "brown":
                hue = 0.07
            sat = clamp(max(best[3], 0.45), 0.38, 0.78)
            val = tone if name not in ("red", "orange", "brown") else tone
            ansis[name] = hsv_hex(hue, sat, val)
        else:
            hue = target if name != "red" else (0.0 if dark else 0.0)
            ansis[name] = hsv_hex(hue, 0.62, tone if dark else tone_dim + 0.08)

    def brighten(hex_color):
        rgb = tuple(int(hex_color[i:i + 2], 16) for i in (1, 3, 5))
        return hex_of(mix(rgb, (255, 255, 255), bright_p))

    dark_bg = hex_of(mix(bg_rgb, (0, 0, 0), 0.30 if dark else 0.22))
    darker_bg = hex_of(mix(bg_rgb, (0, 0, 0), 0.55 if dark else 0.36))
    lighter_bg = hex_of(surface_rgb)
    sel = hex_of(sel_rgb)
    bright_fg = fg

    def strip(hex_color):
        return hex_color.lstrip("#")

    lines = [
        "# Generado por omarchy-wallpaper-theme (fallback palette) desde:",
        f"# {os.environ.get('PALETTE_SOURCE', '')}",
        f'mode = "{mode}"',
        "",
        f'background            = "{bg}"',
        f'foreground            = "{fg}"',
        f'muted                 = "{muted}"',
        f'accent                = "{accent}"',
        f'selection             = "{sel}"',
        "",
        f'dark_background       = "{dark_bg}"',
        f'darker_background     = "{darker_bg}"',
        f'lighter_background    = "{lighter_bg}"',
        "",
        f'dark_foreground       = "{dark_fg}"',
        f'light_foreground      = "{fg}"',
        f'bright_foreground     = "{bright_fg}"',
        "",
        f'selection_background  = "{sel}"',
        f'selection_foreground  = "{bright_fg}"',
        f'cursor                = "{bright_fg}"',
        "",
        f'red            = "{ansis["red"]}"',
        f'orange         = "{ansis["orange"]}"',
        f'yellow         = "{ansis["yellow"]}"',
        f'green          = "{ansis["green"]}"',
        f'cyan           = "{ansis["cyan"]}"',
        f'blue           = "{ansis["blue"]}"',
        f'magenta        = "{ansis["magenta"]}"',
        f'brown          = "{ansis["brown"]}"',
        "",
        f'bright_red     = "{brighten(ansis["red"])}"',
        f'bright_yellow  = "{brighten(ansis["yellow"])}"',
        f'bright_green   = "{brighten(ansis["green"])}"',
        f'bright_cyan    = "{brighten(ansis["cyan"])}"',
        f'bright_blue    = "{brighten(ansis["blue"])}"',
        f'bright_magenta = "{brighten(ansis["magenta"])}"',
        "",
        f'hyprland_active_border   = "rgb({strip(accent)}) rgb({strip(fg)}) rgb({strip(accent)}) 45deg"',
        f'hyprland_inactive_border = "rgba({strip(muted)}99)"',
    ]
    return "\n".join(lines) + "\n"


def main():
    if len(sys.argv) < 2:
        print("usage: wallpaper-palette-fallback.py <still> [mode]", file=sys.stderr)
        return 2
    still = sys.argv[1]
    pixels = sample_rgb(still)
    if len(sys.argv) > 2 and sys.argv[2] in ("dark", "light"):
        mode = sys.argv[2]
    else:
        avg = luminance(tuple(sum(p[i] for p in pixels) / max(1, len(pixels)) for i in range(3))) if pixels else 0
        mode = "light" if avg > 0.55 else "dark"
    sys.stdout.write(build_palette(pixels, mode))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
