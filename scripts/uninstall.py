#!/usr/bin/env python3
"""Completely uninstall the Dynamic Island UI and restore the stock Omarchy bar.

Removes:
  - all bundled Omarchy plugins and their shell.json entries
  - the Equaliser and Almanac desktop apps and their desktop entries/icons
  - Dynamic Island config, state, keybindings and cached theme-picker state
  - the OpenCode skill, agent-sounds plugin, clips and OpenCode wiring
  - the starter wallpapers copied into ~/Wallpapers (custom files are kept)

Calendar accounts, events, local events and keyring entries are user data and
are intentionally left in place.

Usage:
  uninstall.py [--yes] [--no-restart]
"""

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
OMARCHY = os.path.join(HOME, ".config", "omarchy")
PLUGINS_DST = os.path.join(OMARCHY, "plugins")
STATE = os.path.join(HOME, ".local", "state", "omarchy", "dynamic-island")

PLUGIN_IDS = [
    "nik.dynamic-island",
    "nik.bottom-bar",
    "nik.notifications",
    "nik.osd",
    "nik.bar-colors",
    "nik.timer",
    "nik.calendar",
    "nik.cpu",
    "nik.power",
    "nik.network",
    "nik.updates",
    "nik.theme-picker",
    "nik.lock-designs",
    "nik.muthur",
    "nik.agent",
    "nik.island-switch",
    "io.github.gedankenn.omaweather",
    "remco.wireguard",
]
OVERLAY_PLUGINS = {
    "nik.osd", "nik.notifications", "nik.bottom-bar", "nik.bar-colors",
    "nik.timer", "nik.updates", "nik.theme-picker", "nik.lock-designs",
    "nik.muthur",
}
DISABLED_BY_INSTALL = {
    "omarchy.osd", "omarchy.notifications", "omarchy.lock",
    "nik.lock", "io.github.sirjul1337.lock-explorer", "omalive-lock",
}
MANAGED_BI_IDS = {"nik.cpu", "nik.power", "nik.network", "remco.wireguard", "nik.agent"}
MANAGED_CENTER_IDS = {"nik.calendar"}
MANAGED_CENTER_END_IDS = {"io.github.gedankenn.omaweather"}
MANAGED_LEFT_IDS = {"nik.island-switch"}
ALL_MANAGED_IDS = MANAGED_BI_IDS | MANAGED_CENTER_IDS | MANAGED_CENTER_END_IDS | MANAGED_LEFT_IDS

STARTER_WALLPAPERS = {'2974417.png': '5837ad53ec1da3b48f2211b4697207d9775688c9bc073f503420df8066b7056e', 'wallhaven-9dw2wk.jpg': 'e9f31dad70247f80603182aff4de6051afc47c34666ea40ee246639ffeff40f1', 'wallhaven-kx8967.jpg': 'f4f12622bd12001a8393ff4923164f282bff60dccbfd5329eb640dfae45276ff', 'wallhaven-po89l9.jpg': '3af3b2abd5358bdc803eac78bc0d6462be39ff4f1b143e94d41ef911c693475b', 'wallhaven-vp2w7m.png': '329f732adf15dc9b8d45193d09fb7aff536cbfc8c78fcb9e678ce20eb2fe5b31', 'wallhaven-x62ovv.jpg': '353e4d9709a81294ad4ff9d149a83ce55cc6ceafe7dc89eaddba067bb466cac0', 'wallhaven-x6pd8z.jpg': '54bdf779f136ad7cbd5f7912131441cad143c96610d6f3fee32b2b976e3b1b18', 'wallhaven-xekydd.jpg': '30dd158eb5f70b3b0cce16abc67a40fdc43c50ece9a1ed5527f89a9b92bac370', 'wallhaven-yq5dmg.jpg': 'b5f32c3bee775ea161d4693a72b202a024e59a59c471790e3ef7362c3ea0f2c0', 'wallhaven-yq9o8l.jpg': 'e626700e446fb6d18c542dfbbc06a70bd5f710b4e9e22a2f310b71cd7dd55170', 'wallhaven-zy5d8o.jpg': '7255345ac69d3c9c90358da5622f4a4071f1ae6266db262559bf2979cfa0b731'}

SOUND_FILES = ['done/01-done.wav', 'done/02-finished.wav', 'done/03-all-done.wav', 'done/04-thats-it.wav', 'done/05-all-wrapped-up.wav', 'done/06-ready-when-you-are.wav', 'done/07-complete.wav', 'done/08-there-we-go.wav', 'done/09-handled.wav', 'done/10-done-and-dusted.wav', 'done/11-thats-sorted.wav', 'done/12-all-finished.wav', 'done/13-your-move.wav', 'done/14-task-complete.wav', 'done/15-thats-taken-care-of.wav', 'done/16-finished-up.wav', 'error/01-that-didnt-work.wav', 'error/02-something-went-wrong.wav', 'error/03-i-hit-a-problem.wav', 'error/04-that-failed.wav', 'error/05-ran-into-an-error.wav', 'error/06-it-broke.wav', 'error/07-thats-not-right.wav', 'error/08-we-have-a-problem.wav', 'error/09-that-attempt-failed.wav', 'error/10-i-couldnt-finish-that.wav', 'error/11-theres-an-error.wav', 'error/12-that-went-sideways.wav', 'permission/01-i-need-permission.wav', 'permission/02-may-i-proceed.wav', 'permission/03-waiting-for-approval.wav', 'permission/04-needs-your-say-so.wav', 'permission/05-permission-please.wav', 'permission/06-can-i-go-ahead.wav', 'permission/07-approval-needed.wav', 'permission/08-sign-off.wav', 'permission/09-i-need-the-go-ahead.wav', 'permission/10-your-approval-please.wav', 'question/01-question-for-you.wav', 'question/02-i-need-your-input.wav', 'question/03-your-call.wav', 'question/04-i-have-a-question.wav', 'question/05-waiting-on-you.wav', 'question/06-need-a-decision.wav', 'question/07-what-do-you-think.wav', 'question/08-over-to-you.wav', 'question/09-one-quick-question.wav', 'question/10-which-way-do-you-want-to-go.wav', 'question/11-i-could-use-your-answer.wav', 'question/12-ready-for-your-answer.wav', 'question/13-im-stuck-until-you-answer.wav']


def log(message):
    print(message)


def backup(path):
    if os.path.exists(path):
        ts = time.strftime("%Y%m%d-%H%M%S")
        try:
            shutil.copy2(path, f"{path}.bak-uninstall-{ts}")
        except OSError:
            pass


def load_json(path, default=None):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        return data if isinstance(data, dict) else default
    except (OSError, ValueError):
        return default


def save_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, path)


def stock_shell_config():
    candidates = [
        os.path.join(STATE, "original-shell.json"),
        "/etc/skel/.config/omarchy/shell.json",
        "/usr/share/omarchy/config/shell.json",
    ]
    for path in candidates:
        cfg = load_json(path)
        if cfg:
            return cfg
    return {}


def cleanup_shell_config():
    path = os.path.join(OMARCHY, "shell.json")
    if not os.path.isfile(path):
        return False
    cfg = load_json(path)
    if cfg is None:
        log(f"warning: {path} is not valid JSON; left unchanged")
        return False
    before = json.dumps(cfg, sort_keys=True)
    stock_layout = (stock_shell_config().get("bar") or {}).get("layout") or {}

    bar = cfg.get("bar")
    if not isinstance(bar, dict):
        bar = {}
        cfg["bar"] = bar
    if bar.get("id") == "nik.dynamic-island":
        bar.pop("id", None)

    plugins = cfg.get("plugins")
    if isinstance(plugins, list):
        cfg["plugins"] = [
            entry for entry in plugins
            if not (isinstance(entry, dict) and entry.get("id") in OVERLAY_PLUGINS)
            and not (isinstance(entry, str) and entry in OVERLAY_PLUGINS)
        ]

    disabled = cfg.get("disabledPlugins")
    if isinstance(disabled, list):
        kept = [id for id in disabled if id not in DISABLED_BY_INSTALL]
        if kept:
            cfg["disabledPlugins"] = kept
        else:
            cfg.pop("disabledPlugins", None)

    layout = bar.get("layout")
    if isinstance(layout, dict):
        removed_center = False
        for section, entries in list(layout.items()):
            if not isinstance(entries, list):
                continue
            kept = []
            for entry in entries:
                eid = entry.get("id") if isinstance(entry, dict) else entry
                if eid in ALL_MANAGED_IDS:
                    if section == "center" and eid in MANAGED_CENTER_IDS:
                        removed_center = True
                    continue
                kept.append(entry)
            layout[section] = kept

        if removed_center and not layout.get("center"):
            stock_center = stock_layout.get("center")
            if isinstance(stock_center, list) and stock_center:
                layout["center"] = json.loads(json.dumps(stock_center))
            else:
                layout["center"] = [{
                    "id": "omarchy.clock",
                    "format": "dddd HH:mm",
                    "formatAlt": "d MMMM 'W'ww yyyy",
                    "verticalFormat": "HH\n—\nmm",
                }]

        stock_right = stock_layout.get("right") if isinstance(stock_layout.get("right"), list) else []
        right_entries = layout.get("right") if isinstance(layout.get("right"), list) else []
        present = set()
        for entries in layout.values():
            if not isinstance(entries, list):
                continue
            for entry in entries:
                eid = entry.get("id") if isinstance(entry, dict) else entry
                if eid:
                    present.add(eid)
        # Restore the stock network/power chips that the installer replaced,
        # at their original stock positions, while preserving user changes.
        restore_ids = {"omarchy.network", "omarchy.power"} - present
        by_id = {}
        for entry in right_entries:
            eid = entry.get("id") if isinstance(entry, dict) else entry
            if eid and eid not in by_id:
                by_id[eid] = entry
        merged = []
        used = set()
        for entry in stock_right:
            eid = entry.get("id") if isinstance(entry, dict) else entry
            if not eid or eid in used:
                continue
            if eid in by_id:
                merged.append(by_id[eid])
                used.add(eid)
            elif eid in restore_ids:
                merged.append(json.loads(json.dumps(entry)))
                used.add(eid)
        for entry in right_entries:
            eid = entry.get("id") if isinstance(entry, dict) else entry
            if eid not in used:
                merged.append(entry)
                used.add(eid)
        if merged or right_entries:
            layout["right"] = merged

    # Restore the pre-install idle timers (we disable the stock screensaver and
    # repurpose its timeout for the Dust Motes lock screen).
    stock_cfg = stock_shell_config()
    stock_idle = stock_cfg.get("idle")
    idle = cfg.get("idle")
    if isinstance(stock_idle, dict) and isinstance(idle, dict):
        if idle.get("screensaver") == 0 and stock_idle.get("screensaver", 0) != 0:
            cfg["idle"] = json.loads(json.dumps(stock_idle))
        elif "screensaver" in idle and stock_idle.get("screensaver") != idle.get("screensaver") and stock_idle.get("screensaver") is not None:
            # only restore if lock was also changed by our migration
            pass

    after = json.dumps(cfg, sort_keys=True)
    if before != after:
        backup(path)
        save_json(path, cfg)
        return True
    return False


def cleanup_bindings():
    path = os.path.join(HOME, ".config", "hypr", "bindings.lua")
    if not os.path.isfile(path):
        return False
    with open(path, encoding="utf-8") as f:
        lines = f.readlines()
    markers = (
        "bar-toggle.sh toggle",
        "omarchy-shell shell toggle nik.updates",
        "shell toggle nik.theme-picker",
        'panel = "nik.muthur"',
    )
    headers = {
        "-- Dynamic Island / Omarchy bar toggle",
        "-- Available updates quickview panel",
        "-- Wallpaper picker",
        "-- MU/TH/UR launcher (app launcher)",
    }
    kept = []
    removed = False
    for line in lines:
        stripped = line.strip()
        if stripped in headers or any(m in line for m in markers):
            removed = True
            continue
        kept.append(line)
    if not removed:
        return False
    backup(path)
    with open(path, "w", encoding="utf-8") as f:
        f.write("".join(kept).rstrip("\n") + "\n")
    return True


def remove_path(path):
    try:
        if os.path.islink(path) or os.path.isfile(path):
            os.unlink(path)
            return True
        if os.path.isdir(path):
            shutil.rmtree(path)
            return True
    except OSError as e:
        log(f"warning: could not remove {path}: {e}")
    return False


def cleanup_plugins():
    removed = []
    for pid in PLUGIN_IDS:
        path = os.path.join(PLUGINS_DST, pid)
        if os.path.exists(path) or os.path.islink(path):
            if remove_path(path):
                removed.append(pid)
    return removed


def cleanup_opencode():
    root = os.path.join(HOME, ".config", "opencode")
    plugin_dir = os.path.join(root, "plugins", "agent-sounds")

    oc_path = os.path.join(root, "opencode.json")
    config = load_json(oc_path)
    if config is not None:
        before = json.dumps(config, sort_keys=True)
        for key in ("plugins", "plugin"):
            entries = config.get(key)
            if not isinstance(entries, list):
                continue
            kept = []
            removed = False
            for entry in entries:
                pkg = entry if isinstance(entry, str) else (
                    entry.get("package") if isinstance(entry, dict) else None)
                if pkg:
                    try:
                        expanded = os.path.abspath(os.path.expanduser(str(pkg)))
                    except Exception:
                        expanded = str(pkg)
                    if expanded == os.path.abspath(plugin_dir) or "plugins/agent-sounds" in str(pkg):
                        removed = True
                        continue
                kept.append(entry)
            if removed:
                if kept:
                    config[key] = kept
                else:
                    config.pop(key, None)
        if isinstance(config.get("plugins"), list) and not config["plugins"]:
            config.pop("plugins", None)
        if json.dumps(config, sort_keys=True) != before:
            backup(oc_path)
            save_json(oc_path, config)
            log("Removed agent-sounds from OpenCode config")

    cli_path = os.path.join(root, "cli.json")
    cli = load_json(cli_path)
    if cli is not None:
        before = json.dumps(cli, sort_keys=True)
        attention = cli.get("attention")
        if isinstance(attention, dict):
            for key in ("notifications", "sound"):
                if attention.get(key) is False:
                    attention.pop(key, None)
            if not attention:
                cli.pop("attention", None)
        if json.dumps(cli, sort_keys=True) != before:
            backup(cli_path)
            save_json(cli_path, cli)
            log("Restored OpenCode attention settings")

    remove_path(plugin_dir)
    sounds_root = os.path.join(root, "sounds")
    for rel in SOUND_FILES:
        remove_path(os.path.join(sounds_root, rel))
    for category in ("done", "error", "permission", "question"):
        directory = os.path.join(sounds_root, category)
        try:
            if os.path.isdir(directory) and not os.listdir(directory):
                os.rmdir(directory)
        except OSError:
            pass
    try:
        if os.path.isdir(sounds_root) and not os.listdir(sounds_root):
            os.rmdir(sounds_root)
    except OSError:
        pass
    remove_path(os.path.join(root, "agent-sounds.json"))
    remove_path(os.path.join(root, "skills", "dynamic-island"))
    remove_path(os.path.join(HOME, ".local", "state", "opencode", "agent-state.json"))


def cleanup_equaliser():
    removed = []
    targets = (
        os.path.join(HOME, ".config", "quickshell", "equaliser"),
        os.path.join(HOME, ".local", "share", "applications", "cava-eq-window.desktop"),
        os.path.join(HOME, ".local", "state", "omarchy", "equaliser.log"),
        "/tmp/cava-eq-window-state.conf",
    )
    for path in targets:
        if os.path.exists(path) or os.path.islink(path):
            if remove_path(path):
                removed.append(path)
    try:
        if os.path.isdir("/tmp/cava-eq-window") and not os.listdir("/tmp/cava-eq-window"):
            os.rmdir("/tmp/cava-eq-window")
    except OSError:
        pass
    return removed


def cleanup_almanac():
    removed = []
    targets = (
        os.path.join(HOME, ".local", "bin", "almanac"),
        os.path.join(HOME, ".local", "share", "applications", "almanac.desktop"),
        os.path.join(HOME, ".local", "share", "icons", "hicolor", "scalable", "apps", "almanac.svg"),
        os.path.join(HOME, ".local", "share", "almanac"),
        os.path.join(HOME, ".local", "share", "nik.calendar", "setup-guide.html"),
    )
    for path in targets:
        if os.path.exists(path) or os.path.islink(path):
            if remove_path(path):
                removed.append(path)
    for directory in (
        os.path.join(HOME, ".local", "share", "nik.calendar"),
    ):
        try:
            if os.path.isdir(directory) and not os.listdir(directory):
                os.rmdir(directory)
        except OSError:
            pass
    return removed


def cleanup_state():
    marker = os.path.join(STATE, "screensaver-disabled-by-install")
    if os.path.isfile(marker):
        remove_path(os.path.join(HOME, ".local", "state", "omarchy", "toggles", "screensaver-off"))
    remove_path(os.path.join(OMARCHY, "dynamic-island.json"))
    remove_path(os.path.join(OMARCHY, "nik.muthur.json"))
    remove_path(os.path.join(HOME, ".local", "state", "omarchy", "nik.dynamic-island"))
    remove_path(os.path.join(HOME, ".cache", "nik.dynamic-island"))
    remove_path(STATE)
    remove_path(os.path.join(OMARCHY, "lock-designs"))
    remove_path(os.path.join(HOME, ".local", "state", "nik.updates"))
    remove_path(os.path.join(HOME, ".local", "state", "omarchy", "nik.theme-picker"))
    for name in ("wallpaper-favorites.json", "wallpaper-palettes.json"):
        remove_path(os.path.join(HOME, ".cache", "quickshell", name))


def cleanup_wallpapers():
    root = os.path.join(HOME, "Wallpapers")
    if not os.path.isdir(root):
        return
    for name, digest in STARTER_WALLPAPERS.items():
        path = os.path.join(root, name)
        try:
            if not os.path.isfile(path) or os.path.islink(path):
                continue
            with open(path, "rb") as f:
                current = hashlib.sha256(f.read()).hexdigest()
            if current == digest:
                os.unlink(path)
        except OSError as e:
            log(f"warning: could not remove {path}: {e}")
    try:
        if os.path.isdir(root) and not os.listdir(root):
            os.rmdir(root)
    except OSError:
        pass


def restart_ui(no_restart=False):
    if no_restart:
        return
    hypr = shutil.which("omarchy-restart-hyprctl") or shutil.which("hyprctl")
    if hypr:
        try:
            if os.path.basename(hypr) == "hyprctl":
                subprocess.run(["hyprctl", "reload"], check=False, timeout=15)
            else:
                subprocess.run([hypr], check=False, timeout=15)
        except (OSError, subprocess.SubprocessError):
            pass
    shell = shutil.which("omarchy-restart-shell")
    if shell:
        try:
            subprocess.run([shell], check=False, timeout=30)
            log("Restarted the Omarchy shell")
            return
        except (OSError, subprocess.SubprocessError):
            pass
    log("Restart the Omarchy shell to finish restoring the stock bar.")


def main():
    parser = argparse.ArgumentParser(description="Uninstall Dynamic Island completely")
    parser.add_argument("--yes", "-y", action="store_true", help="skip confirmation")
    parser.add_argument("--no-restart", action="store_true")
    args = parser.parse_args()

    if not args.yes:
        try:
            answer = input("Uninstall Dynamic Island completely and restore the stock Omarchy bar? [y/N] ")
        except EOFError:
            answer = ""
        if answer.strip().lower() not in ("y", "yes"):
            log("Cancelled.")
            return 1

    if cleanup_shell_config():
        log("Restored stock Omarchy bar layout in shell.json")
    if cleanup_bindings():
        log("Removed Dynamic Island keybindings")
    removed = cleanup_plugins()
    if removed:
        log(f"Removed {len(removed)} plugins: {', '.join(removed)}")
    if cleanup_equaliser():
        log("Removed Equaliser tiled app panel")
    if cleanup_almanac():
        log("Removed Almanac calendar app")
    cleanup_opencode()
    cleanup_state()
    cleanup_wallpapers()
    log("Dynamic Island uninstalled.")
    restart_ui(args.no_restart)
    return 0


if __name__ == "__main__":
    sys.exit(main())
