#!/usr/bin/env python3
"""Install the Dynamic Island environment into ~/.config/omarchy on this machine.

Run by scripts/deploy.sh (locally or over SSH). Re-runnable; existing config
files are backed up with a timestamp before modification. An existing
~/.config/omarchy/dynamic-island.json is preserved unless --force-config is set.
"""
import argparse
import json
import os
import shutil
import sys
import time

HOME = os.path.expanduser("~")
OMARCHY = os.path.join(HOME, ".config", "omarchy")
PLUGINS_DST = os.path.join(OMARCHY, "plugins")
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

OVERLAY_PLUGINS = [
    "nik.osd",
    "nik.notifications",
    "nik.bottom-bar",
    "nik.bar-colors",
    "nik.timer",
]

CHIP_IDS = [
    "nik.cpu",
    "nik.power",
    "nik.network",
    "remco.wireguard",
]


def backup(path):
    if not os.path.exists(path):
        return
    ts = time.strftime("%Y%m%d-%H%M%S")
    shutil.copy2(path, f"{path}.bak-dynamic-island-{ts}")


def load_json(path, default):
    if not os.path.exists(path):
        return default
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        return data if isinstance(data, dict) else default
    except (ValueError, OSError) as e:
        print(f"warning: could not parse {path}: {e}", file=sys.stderr)
        return default


def save_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")


def copy_plugins():
    src = os.path.join(REPO, "plugins")
    os.makedirs(PLUGINS_DST, exist_ok=True)
    copied = []
    for name in sorted(os.listdir(src)):
        s = os.path.join(src, name)
        if not os.path.isdir(s):
            continue
        d = os.path.join(PLUGINS_DST, name)
        if os.path.exists(d):
            shutil.rmtree(d)
        shutil.copytree(s, d, ignore=shutil.ignore_patterns("*.bak*", "__pycache__", ".DS_Store"))
        copied.append(name)
    return copied


def patch_shell():
    path = os.path.join(OMARCHY, "shell.json")
    cfg = load_json(path, {"version": 1, "bar": {}, "plugins": []})
    changed = False

    backup(path)
    cfg.setdefault("bar", {})

    # Select the Dynamic Island bar option (unloads the stock bar).
    if cfg["bar"].get("id") != "nik.dynamic-island":
        cfg["bar"]["id"] = "nik.dynamic-island"
        changed = True

    # Ensure the companion overlay/service plugins are enabled.
    plugins = cfg.get("plugins")
    if not isinstance(plugins, list):
        plugins = []
        cfg["plugins"] = plugins
    existing = {p.get("id") for p in plugins if isinstance(p, dict)}
    for pid in OVERLAY_PLUGINS:
        if pid not in existing:
            plugins.append({"id": pid})
            existing.add(pid)
            changed = True

    # Disable the stock OSD/notification clones so they do not double up.
    disabled = cfg.get("disabledPlugins")
    if not isinstance(disabled, list):
        disabled = []
        cfg["disabledPlugins"] = disabled
    for pid in ("omarchy.osd", "omarchy.notifications"):
        if pid not in disabled:
            disabled.append(pid)
            changed = True

    # Wire the bar widgets used by the island into bar.layout.
    layout = cfg["bar"].get("layout")
    if not isinstance(layout, dict):
        layout = {}
        cfg["bar"]["layout"] = layout

    def section(name):
        arr = layout.get(name)
        if not isinstance(arr, list):
            arr = []
            layout[name] = arr
        return arr

    def ids(arr):
        return {e.get("id") if isinstance(e, dict) else e for e in arr}

    center = section("center")
    if "nik.calendar" not in ids(center):
        center[:] = [{"id": "nik.calendar", "format": "ddd do, HH:mm", "weekStartDay": "monday"}]
        changed = True

    right = section("right")
    managed = {"omarchy.network", "omarchy.power", "nik.network", "nik.power", "nik.cpu", "remco.wireguard"}
    kept = [e for e in right if (e.get("id") if isinstance(e, dict) else e) not in managed]
    desired_right = kept + [{"id": pid} for pid in CHIP_IDS]
    if right != desired_right:
        right[:] = desired_right
        changed = True

    center_end = section("centerEnd")
    ce_ids = ids(center_end)
    if "io.github.gedankenn.omaweather" not in ce_ids:
        center_end.insert(0, {"id": "io.github.gedankenn.omaweather"})
        changed = True

    if changed:
        save_json(path, cfg)
    return changed


def install_skill():
    src = os.path.join(REPO, "skills", "dynamic-island", "SKILL.md")
    if not os.path.isfile(src):
        return False
    dst = os.path.join(HOME, ".config", "opencode", "skills", "dynamic-island", "SKILL.md")
    if os.path.isfile(dst):
        with open(src, encoding="utf-8") as a, open(dst, encoding="utf-8") as b:
            if a.read() == b.read():
                return False
    backup(dst)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copy2(src, dst)
    return True


def install_island_config(force=False):
    path = os.path.join(OMARCHY, "dynamic-island.json")
    if os.path.exists(path) and not force:
        return False
    backup(path)
    shutil.copy2(os.path.join(REPO, "config", "dynamic-island.example.json"), path)
    return True


def enable_sidebar_toggles_once():
    """One-time migration: earlier example configs shipped sidebarToggles=false.

    The deploy script preserves existing config files, so a re-deploy would
    otherwise leave the left toggle rail (DND, stay-awake, night light, ...)
    hidden forever. Run once per home directory; later user choices are kept.
    """
    marker = os.path.join(HOME, ".local", "state", "omarchy", "dynamic-island", "sidebar-toggles-v2")
    if os.path.exists(marker):
        return False
    os.makedirs(os.path.dirname(marker), exist_ok=True)
    with open(marker, "w", encoding="utf-8") as f:
        f.write("sidebarToggles default migrated\n")
    path = os.path.join(OMARCHY, "dynamic-island.json")
    if not os.path.isfile(path):
        return False
    cfg = load_json(path, None)
    if cfg is None:
        return False
    if cfg.get("sidebarToggles") is False or "sidebarToggles" not in cfg:
        backup(path)
        cfg["sidebarToggles"] = True
        save_json(path, cfg)
        return True
    return False


def restart_shell():
    import subprocess
    for name in ("omarchy-restart-shell", "omarchy-refresh-shell"):
        cmd = shutil.which(name)
        if not cmd:
            continue
        try:
            subprocess.run([cmd], check=False, timeout=30)
            print(f"Restarted Omarchy shell via {name}")
            return
        except (OSError, subprocess.SubprocessError):
            continue
    print("Could not restart Omarchy shell automatically; log out and back in.")


def install_keybind():
    path = os.path.join(HOME, ".config", "hypr", "bindings.lua")
    if not os.path.exists(path):
        return False
    marker = "bar-toggle.sh"
    text = open(path, encoding="utf-8").read()
    if marker in text:
        return False
    backup(path)
    toggle = os.path.join(PLUGINS_DST, "nik.dynamic-island", "bar-toggle.sh")
    block = (
        "\n-- Dynamic Island / Omarchy bar toggle\n"
        f'o.rebind("SUPER + ALT + I", "Toggle Dynamic Island / Omarchy bar", "{toggle} toggle")\n'
    )
    with open(path, "a", encoding="utf-8") as f:
        f.write(block)
    return True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--force-config", action="store_true",
                    help="overwrite an existing dynamic-island.json")
    ap.add_argument("--no-restart", action="store_true")
    args = ap.parse_args()

    copied = copy_plugins()
    print(f"Installed {len(copied)} plugins: {', '.join(copied)}")
    if install_island_config(args.force_config):
        print("Created ~/.config/omarchy/dynamic-island.json")
    else:
        print("Kept existing ~/.config/omarchy/dynamic-island.json")
    if enable_sidebar_toggles_once():
        print("Enabled sidebarToggles in ~/.config/omarchy/dynamic-island.json (one-time migration)")
    if patch_shell():
        print("Patched ~/.config/omarchy/shell.json")
    if install_keybind():
        print("Added SUPER + ALT + I toggle to ~/.config/hypr/bindings.lua")
    if install_skill():
        print("Installed dynamic-island OpenCode skill")
    if not args.no_restart:
        restart_shell()
    print("Done.")


if __name__ == "__main__":
    main()
