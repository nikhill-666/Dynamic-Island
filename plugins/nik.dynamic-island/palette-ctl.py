#!/usr/bin/env python3
"""Palette alternatives for the Dynamic Island palette panel.

  palette-ctl.py preview WALLPAPER
  palette-ctl.py apply WALLPAPER MODE

`preview` extracts the palette Aether derives from the wallpaper under every
offered extraction mode, plus the fixed palettes in palettes/*.toml, so the
panel can show real swatches before applying anything. `apply` regenerates the
Omarchy theme from the same wallpaper with the chosen extract mode, or imports
one of the fixed colors.toml palettes, recolouring the shell, terminals and
every other themed app immediately.
"""

import concurrent.futures
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

MODES = [
    "normal",
    "complementary",
    "split-complementary",
    "duotone",
    "colorful",
    "bright",
    "pastel",
    "muted",
]

# Fixed palettes shipped in palettes/*.toml; each is a colors.toml palette
# imported by Aether alongside the extracted wallpaper modes.
PRESET_ORDER = ["robin", "exhaust", "buffalo", "hunter"]

SCRIPT_DIR = Path(__file__).resolve().parent
PRESETS_DIR = SCRIPT_DIR / "palettes"

HOME = Path(os.environ.get("HOME", str(Path.home())))
STATE_HOME = Path(os.environ.get("XDG_STATE_HOME", str(HOME / ".local/state")))
CACHE_HOME = Path(os.environ.get("XDG_CACHE_HOME", str(HOME / ".cache")))
THEME_COLORS = STATE_HOME / "omarchy/current/theme/colors.toml"
STATE_FILE = STATE_HOME / "omarchy/nik.dynamic-island/palette-mode.json"
RESULT_FILE = STATE_HOME / "omarchy/nik.dynamic-island/palette-result.json"
CACHE_FILE = CACHE_HOME / "nik.dynamic-island/palettes.json"

# The role order Aether's --extract-palette JSON uses for its first 8 entries:
# background, red, green, yellow, blue, magenta, cyan, foreground. In an
# Omarchy colors.toml those are named background/red/green/.../foreground.
OMARCHY_ROLE_ORDER = [
    "background",
    "red",
    "green",
    "yellow",
    "blue",
    "magenta",
    "cyan",
    "foreground",
]


def emit(payload):
    print(json.dumps(payload, separators=(",", ":")))


def fail(message):
    emit({"ok": False, "error": message})
    return 1


def resolve_wallpaper(raw):
    if not raw:
        return None, "No wallpaper is set."
    path = os.path.realpath(os.path.expanduser(raw))
    if not os.path.isfile(path):
        return None, "Wallpaper not found: " + raw
    return path, ""


def read_state():
    try:
        data = json.loads(STATE_FILE.read_text())
        if isinstance(data, dict):
            return data
    except Exception:
        pass
    return {}


def write_json(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(payload, indent=2) + "\n")
    os.replace(tmp, path)


def write_state(wallpaper, mode):
    write_json(STATE_FILE, {"wallpaper": wallpaper, "mode": mode, "updated": int(time.time())})


def write_result(payload):
    payload = dict(payload)
    payload["updated"] = time.time()
    write_json(RESULT_FILE, payload)


def parse_roles(raw):
    colors = {}
    for line in str(raw).splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        match = re.search(r"#[0-9A-Fa-f]{6}", value)
        if match:
            colors[key.strip()] = match.group(0).lower()
    if all(key in colors for key in OMARCHY_ROLE_ORDER):
        return [colors[key] for key in OMARCHY_ROLE_ORDER]
    return None


def read_current_roles():
    try:
        return parse_roles(THEME_COLORS.read_text())
    except Exception:
        return None


def load_presets():
    presets = {}
    for preset_id in PRESET_ORDER:
        path = PRESETS_DIR / (preset_id + ".toml")
        try:
            roles = parse_roles(path.read_text())
        except Exception:
            roles = None
        if roles:
            presets[preset_id] = roles
    return presets


def load_cache():
    try:
        data = json.loads(CACHE_FILE.read_text())
        if isinstance(data, dict) and data.get("version") == 1 and isinstance(data.get("entries"), dict):
            return data
    except Exception:
        pass
    return {"version": 1, "entries": {}}


def save_cache(cache):
    try:
        CACHE_FILE.parent.mkdir(parents=True, exist_ok=True)
        tmp = CACHE_FILE.with_name(CACHE_FILE.name + ".tmp")
        tmp.write_text(json.dumps(cache, separators=(",", ":")))
        os.replace(tmp, CACHE_FILE)
    except Exception:
        pass


def extract_mode(wallpaper, mode):
    try:
        proc = subprocess.run(
            [
                "aether",
                "--extract-palette",
                wallpaper,
                "--extract-mode",
                mode,
                "--json",
            ],
            capture_output=True,
            text=True,
            timeout=25,
        )
    except FileNotFoundError:
        return None, "Aether is not installed."
    except subprocess.TimeoutExpired:
        return None, "Aether timed out extracting " + mode + "."
    except Exception as exc:
        return None, str(exc)
    if proc.returncode != 0:
        message = (proc.stderr or proc.stdout or "").strip().splitlines()
        return None, message[-1] if message else "Aether could not extract " + mode + "."
    try:
        data = json.loads(proc.stdout)
        colors = data.get("colors")
        if isinstance(colors, list) and len(colors) >= 8:
            cleaned = [str(c).lower() for c in colors[:16]]
            return cleaned, ""
    except Exception as exc:
        return None, "Could not parse Aether palette: " + str(exc)
    return None, "Aether returned no palette for " + mode + "."


def detect_active_mode(palettes):
    current = read_current_roles()
    matches = []
    if current:
        for mode in MODES + PRESET_ORDER:
            colors = palettes.get(mode)
            if isinstance(colors, list) and len(colors) >= 8 and colors[:8] == current:
                matches.append(mode)
    saved = read_state()
    saved_mode = saved.get("mode") if isinstance(saved, dict) else None
    if saved_mode in matches:
        return saved_mode
    if matches:
        return matches[0]
    return ""


def cmd_preview(args):
    raw = args[0] if args else ""
    wallpaper, error = resolve_wallpaper(raw)
    if error:
        return fail(error)

    try:
        stat = os.stat(wallpaper)
        stamp = {"mtime_ns": stat.st_mtime_ns, "size": stat.st_size}
    except OSError as exc:
        return fail("Could not read wallpaper: " + str(exc))

    cache = load_cache()
    entry = cache["entries"].get(wallpaper)
    cached_modes = {}
    if (
        isinstance(entry, dict)
        and entry.get("mtime_ns") == stamp["mtime_ns"]
        and entry.get("size") == stamp["size"]
        and isinstance(entry.get("modes"), dict)
    ):
        cached_modes = entry["modes"]

    missing = [mode for mode in MODES if not isinstance(cached_modes.get(mode), list)]
    errors = {}
    if missing:
        palettes = dict(cached_modes)
        with concurrent.futures.ThreadPoolExecutor(max_workers=min(8, len(missing))) as pool:
            futures = {pool.submit(extract_mode, wallpaper, mode): mode for mode in missing}
            for future in concurrent.futures.as_completed(futures):
                mode = futures[future]
                colors, message = future.result()
                if colors:
                    palettes[mode] = colors
                else:
                    errors[mode] = message
    else:
        palettes = dict(cached_modes)

    if palettes and palettes != cached_modes:
        # Keep only modes that are still offered, and only successful entries;
        # failed modes are retried next time the panel opens.
        cache["entries"][wallpaper] = {
            "mtime_ns": stamp["mtime_ns"],
            "size": stamp["size"],
            "modes": {mode: palettes[mode] for mode in MODES if mode in palettes},
        }
        # Bound the cache to the 24 most recently written wallpapers.
        entries = cache["entries"]
        if len(entries) > 24:
            keep = sorted(entries.items(), key=lambda item: item[1].get("mtime_ns", 0), reverse=True)[:24]
            cache["entries"] = dict(keep)
        save_cache(cache)

    presets = load_presets()
    all_palettes = dict(palettes)
    all_palettes.update(presets)
    if not all_palettes:
        messages = sorted(set(errors.values()))
        return fail(messages[0] if messages else "Aether could not extract any palette from this wallpaper.")

    saved = read_state()
    saved_mode = saved.get("mode") if isinstance(saved, dict) and saved.get("wallpaper") == wallpaper else ""
    emit(
        {
            "ok": True,
            "wallpaper": wallpaper,
            "wallpaperName": os.path.basename(wallpaper),
            "modes": all_palettes,
            "presets": list(presets.keys()),
            "active": detect_active_mode(all_palettes),
            "saved": saved_mode or "",
            "errors": errors,
        }
    )
    return 0


def apply_failed(mode, message):
    write_result({"ok": False, "mode": mode, "error": message})
    return fail(message)


def cmd_apply(args):
    if len(args) < 2:
        return fail("Usage: palette-ctl.py apply WALLPAPER MODE")
    mode = args[1].strip()
    if mode not in MODES and mode not in PRESET_ORDER:
        return apply_failed(mode, "Unknown palette mode: " + mode)
    wallpaper, error = resolve_wallpaper(args[0])
    if error:
        return apply_failed(mode, error)

    if mode in PRESET_ORDER:
        preset_path = PRESETS_DIR / (mode + ".toml")
        if not preset_path.is_file():
            return apply_failed(mode, "Palette file is missing: " + str(preset_path))
        command = [
            "aether",
            "--import-colors-toml",
            str(preset_path),
            "--wallpaper",
            wallpaper,
        ]
    else:
        command = ["aether", "--generate", wallpaper, "--extract-mode", mode]

    try:
        proc = subprocess.run(
            command,
            capture_output=True,
            text=True,
            timeout=120,
        )
    except FileNotFoundError:
        return apply_failed(mode, "Aether is not installed.")
    except subprocess.TimeoutExpired:
        return apply_failed(mode, "Aether timed out applying the palette.")
    except Exception as exc:
        return apply_failed(mode, str(exc))

    if proc.returncode != 0:
        lines = [line.strip() for line in (proc.stderr or proc.stdout or "").splitlines() if line.strip()]
        return apply_failed(mode, lines[-1] if lines else "Aether could not apply this palette.")

    write_state(wallpaper, mode)
    write_result({"ok": True, "wallpaper": wallpaper, "mode": mode})
    emit({"ok": True, "wallpaper": wallpaper, "mode": mode})
    return 0


def main(argv):
    if len(argv) < 2:
        return fail("Usage: palette-ctl.py preview WALLPAPER | apply WALLPAPER MODE")
    command = argv[1]
    if command == "preview":
        return cmd_preview(argv[2:])
    if command == "apply":
        return cmd_apply(argv[2:])
    return fail("Unknown command: " + command)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
