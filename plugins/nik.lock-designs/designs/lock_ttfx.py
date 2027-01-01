#!/usr/bin/env python3
"""Run ttfx's decrypt effect on one line of text and print replayable frames.

Usage: lock_ttfx.py <text> [<cipher-colors>] [<final-gradient-stops>]

Output is compact JSON for the lockscreen TtfxText component:
  {"width": N, "palette": ["rrggbb", ...], "frames": [["chars", [colorIndex...]], ...]}
The color arguments are space-separated hex values without '#' (ttfx's format).
Exits non-zero (so the QML falls back to static text) if ttfx fails.
"""
import json
import re
import subprocess
import sys

ESC = re.compile(r"\x1b\[([0-9;]*)m")
COLOR = re.compile(r"^38;2;(\d+);(\d+);(\d+)$")


def parse_frames(data):
    frames = []
    i = 0
    while i < len(data):
        line_end = data.find(b"\n", i)
        if line_end < 0:
            break
        try:
            size = int(data[i:line_end])
        except ValueError:
            break
        payload = data[line_end + 1:line_end + 1 + size]
        frames.append(payload.decode("utf-8", "replace"))
        i = line_end + 1 + size
        if i < len(data) and data[i:i + 1] == b"\n":
            i += 1
    return frames


def frame_cells(frame):
    chars = []
    colors = []
    pos = 0
    color = "ffffff"
    for match in ESC.finditer(frame):
        for ch in frame[pos:match.start()]:
            if ch not in "\r\n":
                chars.append(ch)
                colors.append(color)
        params = match.group(1)
        color_match = COLOR.match(params)
        if color_match:
            color = "%02x%02x%02x" % tuple(int(part) for part in color_match.groups())
        elif params in ("", "0"):
            color = "ffffff"
        pos = match.end()
    for ch in frame[pos:]:
        if ch not in "\r\n":
            chars.append(ch)
            colors.append(color)
    return chars, colors


def main():
    if len(sys.argv) < 2:
        return 1
    text = sys.argv[1]
    if not text or "\n" in text:
        return 1
    cipher = sys.argv[2].split() if len(sys.argv) > 2 and sys.argv[2].strip() else []
    final = sys.argv[3].split() if len(sys.argv) > 3 and sys.argv[3].strip() else []

    args = ["ttfx", "--seed", "3", "--parity-dump", "decrypt"]
    if cipher:
        args += ["--ciphertext-colors", *cipher]
    if final:
        args += ["--final-gradient-stops", *final]
    try:
        proc = subprocess.run(
            args,
            input=text.encode("utf-8"),
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
    except Exception:
        return 1
    if proc.returncode != 0 or not proc.stdout:
        return 1

    raw_frames = parse_frames(proc.stdout)
    if not raw_frames:
        return 1
    cells = [frame_cells(frame) for frame in raw_frames]
    width = max((len(chars) for chars, _ in cells), default=0)
    if width <= 0:
        return 1

    palette = []
    palette_index = {}
    frames = []
    for chars, colors in cells:
        if len(chars) < width:
            chars += [" "] * (width - len(chars))
        elif len(chars) > width:
            chars = chars[:width]
        if len(colors) < width:
            colors += ["ffffff"] * (width - len(colors))
        elif len(colors) > width:
            colors = colors[:width]
        indices = []
        for color in colors:
            if color not in palette_index:
                palette_index[color] = len(palette)
                palette.append(color)
            indices.append(palette_index[color])
        frames.append(["".join(chars), indices])

    json.dump({"width": width, "palette": palette, "frames": frames}, sys.stdout,
              separators=(",", ":"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
