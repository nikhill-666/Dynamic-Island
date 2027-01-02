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
import subprocess
import sys
import tempfile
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
    "nik.updates",
    "nik.theme-picker",
    "nik.lock-designs",
    "nik.muthur",
]

CHIP_IDS = [
    "nik.cpu",
    "nik.power",
    "nik.network",
    "remco.wireguard",
]

BAR_INDICATORS = [
    "nik.agent",
]


def backup(path):
    if not os.path.exists(path):
        return
    ts = time.strftime("%Y%m%d-%H%M%S")
    shutil.copy2(path, f"{path}.bak-dynamic-island-{ts}")


def snapshot_original(path, name):
    """Keep a one-time copy before the first install modifies a user file."""
    if not os.path.isfile(path):
        return
    snap_dir = os.path.join(HOME, ".local", "state", "omarchy", "dynamic-island")
    snap = os.path.join(snap_dir, name)
    if os.path.exists(snap):
        return
    os.makedirs(snap_dir, exist_ok=True)
    shutil.copy2(path, snap)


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

    snapshot_original(path, "original-shell.json")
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

    # Only one lock screen service may be active: keep the stock lock off and
    # disable any other installed lock clone so nik.lock-designs owns "lock".
    lock_disable = ["omarchy.lock"]
    for pid in ("nik.lock", "io.github.sirjul1337.lock-explorer", "omalive-lock"):
        if os.path.isdir(os.path.join(PLUGINS_DST, pid)):
            lock_disable.append(pid)
    for pid in lock_disable:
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
    managed.update(BAR_INDICATORS)
    kept = [e for e in right if (e.get("id") if isinstance(e, dict) else e) not in managed]
    desired_right = kept + [{"id": pid} for pid in CHIP_IDS + BAR_INDICATORS]
    if right != desired_right:
        right[:] = desired_right
        changed = True

    center_end = section("centerEnd")
    ce_ids = ids(center_end)
    if "io.github.gedankenn.omaweather" not in ce_ids:
        center_end.insert(0, {"id": "io.github.gedankenn.omaweather"})
        changed = True

    # Dust Motes is the lock screen design; make it act as the idle screen by
    # disabling Omarchy's separate ttfx text screensaver and using its timeout
    # for the lock screen instead.
    idle = cfg.get("idle")
    if not isinstance(idle, dict):
        idle = {}
        cfg["idle"] = idle
    try:
        ss = int(idle.get("screensaver", 150))
    except (TypeError, ValueError):
        ss = 150
    try:
        lk = int(idle.get("lock", 300))
    except (TypeError, ValueError):
        lk = 300
    if ss > 0:
        if lk <= 0 or lk > ss:
            lk = ss
        idle["lock"] = lk
        idle["screensaver"] = 0
        changed = True
    elif "screensaver" not in idle:
        idle["screensaver"] = 0
        changed = True
    toggle_dir = os.path.join(HOME, ".local", "state", "omarchy", "toggles")
    screensaver_off = os.path.join(toggle_dir, "screensaver-off")
    marker = os.path.join(HOME, ".local", "state", "omarchy", "dynamic-island",
                          "screensaver-disabled-by-install")
    if not os.path.exists(screensaver_off):
        os.makedirs(toggle_dir, exist_ok=True)
        os.makedirs(os.path.dirname(marker), exist_ok=True)
        if not os.path.exists(marker):
            with open(marker, "w", encoding="utf-8") as f:
                f.write("stock omarchy-screensaver disabled by Dynamic Island deploy\n")
        with open(screensaver_off, "a", encoding="utf-8"):
            pass
        changed = True

    # Keep a MU/TH/UR switch chip on the stock Omarchy bar so the Dynamic
    # Island pill is always one click away after toggling to the stock bar.
    left = section("left")
    if "nik.island-switch" not in ids(left):
        anchor = -1
        for i, entry in enumerate(left):
            if (entry.get("id") if isinstance(entry, dict) else entry) == "omarchy.workspaces":
                anchor = i
                break
        if anchor >= 0:
            left.insert(anchor + 1, {"id": "nik.island-switch"})
        else:
            left.append({"id": "nik.island-switch"})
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


def install_agent_sounds():
    """Install the OpenCode agent-sounds plugin, clips and attention config."""
    src = os.path.join(REPO, "opencode", "agent-sounds")
    dst = os.path.join(HOME, ".config", "opencode", "plugins", "agent-sounds")
    sounds_src = os.path.join(REPO, "opencode", "sounds")
    sounds_dst = os.path.join(HOME, ".config", "opencode", "sounds")
    changed = False

    if os.path.isdir(src):
        if os.path.exists(dst):
            shutil.rmtree(dst)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copytree(src, dst, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".DS_Store"))
        changed = True
    clip_count = 0
    if os.path.isdir(sounds_src):
        for root, _dirs, files in os.walk(sounds_src):
            rel = os.path.relpath(root, sounds_src)
            target_dir = sounds_dst if rel == "." else os.path.join(sounds_dst, rel)
            os.makedirs(target_dir, exist_ok=True)
            for name in files:
                if name.startswith("."):
                    continue
                s = os.path.join(root, name)
                d = os.path.join(target_dir, name)
                if not os.path.isfile(d) or open(s, "rb").read() != open(d, "rb").read():
                    shutil.copy2(s, d)
                    changed = True
                clip_count += 1

    root = os.path.join(HOME, ".config", "opencode")

    # opencode.json: register the plugin under the v2 `plugins` key.
    oc_path = os.path.join(root, "opencode.json")
    existed = os.path.isfile(oc_path)
    before = open(oc_path, encoding="utf-8").read() if existed else None
    cfg = load_json(oc_path, None)
    if existed and cfg is None:
        print(f"warning: {oc_path} is not valid JSON; agent-sounds not registered", file=sys.stderr)
    else:
        if cfg is None:
            cfg = {"$schema": "https://opencode.ai/config.json"}
        cfg.setdefault("model", "opencode/big-pickle")
        entries = cfg.get("plugins")
        legacy = cfg.pop("plugin", None)
        if entries is None:
            entries = legacy or []
        elif legacy:
            entries = list(legacy) + list(entries)
        if not isinstance(entries, list):
            entries = []
        existing = None
        kept = []
        for entry in entries:
            pkg = entry if isinstance(entry, str) else (entry.get("package") if isinstance(entry, dict) else None)
            if pkg == dst:
                existing = entry
            else:
                kept.append(entry)
        if isinstance(existing, dict):
            new_entry = dict(existing)
            new_entry["package"] = dst
            if not isinstance(new_entry.get("options"), dict):
                new_entry["options"] = {"volume": 1.0}
        else:
            new_entry = {"package": dst, "options": {"volume": 1.0}}
        kept.append(new_entry)
        cfg["plugins"] = kept
        after = json.dumps(cfg, indent=2, ensure_ascii=False) + "\n"
        if after != before:
            if existed:
                backup(oc_path)
            os.makedirs(root, exist_ok=True)
            with open(oc_path, "w", encoding="utf-8") as f:
                f.write(after)
            changed = True

    # cli.json: the plugin raises both cues itself, so quiet OpenCode's own.
    cli_path = os.path.join(root, "cli.json")
    cli_existed = os.path.isfile(cli_path)
    cli_before = open(cli_path, encoding="utf-8").read() if cli_existed else None
    cli = load_json(cli_path, None)
    if cli_existed and cli is None:
        print(f"warning: {cli_path} is not valid JSON; attention settings unchanged", file=sys.stderr)
    else:
        if cli is None:
            cli = {"$schema": "https://opencode.ai/v2/cli.json"}
        attention = cli.get("attention")
        if not isinstance(attention, dict):
            attention = {}
        attention["notifications"] = False
        attention["sound"] = False
        cli["attention"] = attention
        cli_after = json.dumps(cli, indent=2, ensure_ascii=False) + "\n"
        if cli_after != cli_before:
            if cli_existed:
                backup(cli_path)
            os.makedirs(root, exist_ok=True)
            with open(cli_path, "w", encoding="utf-8") as f:
                f.write(cli_after)
            changed = True

    return changed, clip_count


def install_wallpapers():
    """Ensure ~/Wallpapers exists and contains any missing bundled starters."""
    src = os.path.join(REPO, "wallpapers")
    dst = os.path.join(HOME, "Wallpapers")
    os.makedirs(dst, exist_ok=True)
    copied = 0
    if os.path.isdir(src):
        for name in sorted(os.listdir(src)):
            s = os.path.join(src, name)
            if not os.path.isfile(s) or name.startswith("."):
                continue
            d = os.path.join(dst, name)
            if not os.path.exists(d):
                shutil.copy2(s, d)
                copied += 1
    return copied


def install_lock_screen():
    """Sync bundled lock designs and select Dust Motes by default."""
    src = os.path.join(REPO, "plugins", "nik.lock-designs", "designs")
    dst = os.path.join(OMARCHY, "lock-designs")
    os.makedirs(dst, exist_ok=True)
    copied = 0
    if os.path.isdir(src):
        for root, _dirs, files in os.walk(src):
            rel = os.path.relpath(root, src)
            target = dst if rel == "." else os.path.join(dst, rel)
            os.makedirs(target, exist_ok=True)
            for name in files:
                if name.startswith(".") or ".bak" in name:
                    continue
                s = os.path.join(root, name)
                d = os.path.join(target, name)
                same = False
                if os.path.isfile(d):
                    try:
                        with open(s, "rb") as a, open(d, "rb") as b:
                            same = a.read() == b.read()
                    except OSError:
                        same = False
                if not same:
                    shutil.copy2(s, d)
                    copied += 1
    settings_path = os.path.join(dst, "settings.json")
    cfg = load_json(settings_path, {})
    if not isinstance(cfg, dict):
        cfg = {}
    before = json.dumps(cfg, sort_keys=True)
    defaults = {
        "twelveHour": False,
        "design": "my-dustmotes",
        "font": "",
        "unlockTransition": "fade",
        "unlockDurationMs": 400,
    }
    for key, value in defaults.items():
        if key not in cfg:
            cfg[key] = value
    if not cfg.get("design"):
        cfg["design"] = "my-dustmotes"
    settings_changed = json.dumps(cfg, sort_keys=True) != before
    if settings_changed:
        if os.path.isfile(settings_path):
            backup(settings_path)
        save_json(settings_path, cfg)
    return copied, settings_changed


def ensure_lock_pam():
    """Stock password PAM file is required for the lock screen (fingerprint optional)."""
    if os.path.isfile("/etc/pam.d/omarchy-lock-password"):
        return "present"
    import subprocess
    cmd = shutil.which("omarchy-apply-lock") or "/usr/share/omarchy/bin/omarchy-apply-lock"
    if os.path.isfile(cmd):
        try:
            print("Lock password PAM missing; configuring with: omarchy-apply-lock")
            subprocess.run([cmd], check=False)
        except OSError as e:
            print(f"warning: could not run omarchy-apply-lock: {e}", file=sys.stderr)
    if os.path.isfile("/etc/pam.d/omarchy-lock-password"):
        return "configured"
    print("warning: /etc/pam.d/omarchy-lock-password is missing; run: omarchy-apply-lock", file=sys.stderr)
    return "missing"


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


def enable_agent_indicator_once():
    """One-time migration: add the OpenCode agent pill indicator to existing configs."""
    marker = os.path.join(HOME, ".local", "state", "omarchy", "dynamic-island", "agent-indicator-v1")
    if os.path.exists(marker):
        return False
    os.makedirs(os.path.dirname(marker), exist_ok=True)
    with open(marker, "w", encoding="utf-8") as f:
        f.write("nik.agent indicator default migrated\n")
    path = os.path.join(OMARCHY, "dynamic-island.json")
    if not os.path.isfile(path):
        return False
    cfg = load_json(path, None)
    if cfg is None:
        return False
    indicators = cfg.get("indicators")
    if not isinstance(indicators, list):
        indicators = []
    if "nik.agent" not in indicators:
        backup(path)
        indicators.append("nik.agent")
        cfg["indicators"] = indicators
        save_json(path, cfg)
        return True
    return False


def ensure_command(command, package, label):
    """Install a required Arch package (via Omarchy's helper) when missing."""
    if shutil.which(command):
        return "present"
    import subprocess
    candidates = []
    if shutil.which("omarchy-pkg-add"):
        candidates.append(["omarchy-pkg-add", package])
    if shutil.which("sudo") and shutil.which("pacman"):
        candidates.append(["sudo", "pacman", "-S", "--needed", "--noconfirm", package])
    for cmd in candidates:
        try:
            print(f"{label} missing; installing with: {' '.join(cmd)}")
            result = subprocess.run(cmd, check=False)
        except OSError as e:
            print(f"warning: could not run {' '.join(cmd)}: {e}", file=sys.stderr)
            continue
        if result.returncode == 0 and shutil.which(command):
            return "installed"
    print(f"warning: {label} is not installed. Install it with: omarchy pkg add {package}",
          file=sys.stderr)
    return "missing"


def ensure_aether():
    """Install Aether (stock Omarchy theming app) when it is missing."""
    return ensure_command("aether", "aether", "Aether")


def ensure_cava():
    """Install cava (dock/media audio visualizer) when it is missing."""
    return ensure_command("cava", "cava", "cava")


def install_equaliser():
    """Install the CAVA Equaliser tiled widget and its desktop entry."""
    src = os.path.join(REPO, "apps", "equaliser")
    if not os.path.isdir(src):
        return False
    dst = os.path.join(HOME, ".config", "quickshell", "equaliser")
    os.makedirs(dst, exist_ok=True)
    changed = False
    for name in ("cava-eq-window.qml", "TiledWindow.qml", "Theme.qml",
                 "launch-equaliser.sh"):
        s = os.path.join(src, name)
        if not os.path.isfile(s):
            continue
        d = os.path.join(dst, name)
        same = False
        if os.path.isfile(d):
            try:
                with open(s, "rb") as a, open(d, "rb") as b:
                    same = a.read() == b.read()
            except OSError:
                same = False
        if not same:
            shutil.copy2(s, d)
            changed = True
    launcher = os.path.join(dst, "launch-equaliser.sh")
    if os.path.isfile(launcher):
        os.chmod(launcher, 0o755)
    template_path = os.path.join(src, "cava-eq-window.desktop.in")
    if os.path.isfile(template_path):
        with open(template_path, encoding="utf-8") as f:
            desktop_text = f.read().replace("__LAUNCHER__", launcher)
        apps_dir = os.path.join(HOME, ".local", "share", "applications")
        os.makedirs(apps_dir, exist_ok=True)
        desktop_path = os.path.join(apps_dir, "cava-eq-window.desktop")
        before = None
        if os.path.isfile(desktop_path):
            try:
                with open(desktop_path, encoding="utf-8") as f:
                    before = f.read()
            except OSError:
                before = None
        if before != desktop_text:
            if before is not None:
                backup(desktop_path)
            with open(desktop_path, "w", encoding="utf-8") as f:
                f.write(desktop_text)
            changed = True
    return changed


def install_calendar_assets():
    """Install the setup guide and seed a local calendar on a fresh machine."""
    changed = []
    guide_src = os.path.join(PLUGINS_DST, "nik.calendar", "docs", "index.html")
    guide_dst = os.path.join(HOME, ".local", "share", "nik.calendar", "setup-guide.html")
    if os.path.isfile(guide_src):
        same = False
        if os.path.isfile(guide_dst):
            try:
                with open(guide_src, "rb") as a, open(guide_dst, "rb") as b:
                    same = a.read() == b.read()
            except OSError:
                same = False
        if not same:
            os.makedirs(os.path.dirname(guide_dst), exist_ok=True)
            shutil.copy2(guide_src, guide_dst)
            changed.append("setup guide")
    calendar_path = os.path.join(OMARCHY, "calendars.json")
    if not os.path.exists(calendar_path):
        save_json(calendar_path, [{
            "name": "Local",
            "type": "local",
            "color": "#a6e3a1",
            "enabled": True,
        }])
        try:
            os.chmod(calendar_path, 0o600)
        except OSError:
            pass
        changed.append("default local calendar")
    return changed


def almanac_source_mtime(src):
    """Newest mtime among files that affect the Almanac binary."""
    latest = 0.0
    candidates = [os.path.join(src, "almanac.pro"), os.path.join(src, "VERSION")]
    for root, dirs, files in os.walk(os.path.join(src, "src")):
        dirs[:] = [d for d in dirs if d not in ("__pycache__", ".git")]
        for name in files:
            if name.startswith(".") or ".bak" in name:
                continue
            candidates.append(os.path.join(root, name))
    for path in candidates:
        try:
            latest = max(latest, os.path.getmtime(path))
        except OSError:
            pass
    return latest


def ensure_almanac_build_tools():
    tools = [
        ("qmake6", "qt6-base", "Qt6 qmake"),
        ("make", "base-devel", "make"),
        ("g++", "base-devel", "g++"),
    ]
    if all(shutil.which(cmd) for cmd, _pkg, _label in tools):
        return True
    for cmd, package, label in tools:
        if not shutil.which(cmd) and ensure_command(cmd, package, label) == "missing":
            return False
    return all(shutil.which(cmd) for cmd, _pkg, _label in tools)


def build_almanac(src):
    """Compile apps/almanac into a temporary shadow build; return binary path."""
    if not ensure_almanac_build_tools():
        print("warning: Almanac build tools are missing; install qt6-base, qt6-declarative, "
              "qt6-wayland and base-devel", file=sys.stderr)
        return None
    build_dir = tempfile.mkdtemp(prefix="almanac-build-")
    try:
        project = os.path.join(src, "almanac.pro")
        jobs = str(max(1, os.cpu_count() or 1))
        steps = (
            ["qmake6", project],
            ["make", f"-j{jobs}"],
        )
        for cmd in steps:
            result = subprocess.run(cmd, cwd=build_dir, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, text=True)
            if result.returncode != 0:
                tail = "\n".join(result.stdout.strip().splitlines()[-12:])
                print(f"warning: Almanac build failed ({' '.join(cmd)}):\n{tail}",
                      file=sys.stderr)
                return None
        binary = os.path.join(build_dir, "almanac")
        if not os.path.isfile(binary):
            print("warning: Almanac build produced no binary", file=sys.stderr)
            return None
        dst_dir = os.path.join(HOME, ".local", "bin")
        os.makedirs(dst_dir, exist_ok=True)
        dst = os.path.join(dst_dir, "almanac")
        tmp = dst + ".tmp-dynamic-island"
        shutil.copy2(binary, tmp)
        os.chmod(tmp, 0o755)
        os.replace(tmp, dst)
        return dst
    except OSError as e:
        print(f"warning: could not build Almanac: {e}", file=sys.stderr)
        return None
    finally:
        shutil.rmtree(build_dir, ignore_errors=True)


def install_almanac():
    """Build and install the bundled Almanac calendar desktop app."""
    src = os.path.join(REPO, "apps", "almanac")
    if not os.path.isdir(src):
        return "missing"
    changed = False
    failed = False
    binary = os.path.join(HOME, ".local", "bin", "almanac")
    rebuild = True
    if os.path.isfile(binary):
        try:
            rebuild = almanac_source_mtime(src) > os.path.getmtime(binary)
        except OSError:
            rebuild = True
    if rebuild:
        built = build_almanac(src)
        if built:
            binary = built
            changed = True
        else:
            failed = True
    if not os.path.isfile(binary):
        return "failed"

    icon_src = os.path.join(src, "almanac.svg")
    icon_dst = os.path.join(HOME, ".local", "share", "icons", "hicolor",
                            "scalable", "apps", "almanac.svg")
    if os.path.isfile(icon_src):
        same = False
        if os.path.isfile(icon_dst):
            try:
                with open(icon_src, "rb") as a, open(icon_dst, "rb") as b:
                    same = a.read() == b.read()
            except OSError:
                same = False
        if not same:
            os.makedirs(os.path.dirname(icon_dst), exist_ok=True)
            shutil.copy2(icon_src, icon_dst)
            changed = True

    desktop_src = os.path.join(src, "almanac.desktop.in")
    desktop_dst = os.path.join(HOME, ".local", "share", "applications", "almanac.desktop")
    if os.path.isfile(desktop_src):
        with open(desktop_src, encoding="utf-8") as f:
            desktop_text = f.read().replace("__EXEC__", binary)
        before = None
        if os.path.isfile(desktop_dst):
            try:
                with open(desktop_dst, encoding="utf-8") as f:
                    before = f.read()
            except OSError:
                before = None
        if before != desktop_text:
            if before is not None:
                backup(desktop_dst)
            os.makedirs(os.path.dirname(desktop_dst), exist_ok=True)
            with open(desktop_dst, "w", encoding="utf-8") as f:
                f.write(desktop_text)
            changed = True

    if failed:
        return "failed"
    return "updated" if changed else "unchanged"


def install_uninstaller():
    src = os.path.join(REPO, "scripts", "uninstall.py")
    dst = os.path.join(PLUGINS_DST, "nik.dynamic-island", "uninstall.py")
    if not os.path.isfile(src):
        return False
    shutil.copy2(src, dst)
    os.chmod(dst, 0o755)
    return True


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
        return []
    text = open(path, encoding="utf-8").read()
    additions = []
    toggle = os.path.join(PLUGINS_DST, "nik.dynamic-island", "bar-toggle.sh")
    if "bar-toggle.sh" not in text:
        additions.append(
            "\n-- Dynamic Island / Omarchy bar toggle\n"
            f'o.rebind("SUPER + ALT + I", "Toggle Dynamic Island / Omarchy bar", "{toggle} toggle")\n'
        )
    if "omarchy-shell shell toggle nik.updates" not in text:
        additions.append(
            "\n-- Available updates quickview panel\n"
            'o.bind("SUPER + U", "Available updates", "omarchy-shell shell toggle nik.updates")\n'
        )
    if "shell toggle nik.theme-picker" not in text:
        additions.append(
            "\n-- Wallpaper picker\n"
            'o.bind("SUPER + P", "Wallpaper picker", "omarchy-shell shell toggle nik.theme-picker \'{}\'")\n'
        )
    if "MU/TH/UR launcher" not in text and "SUPER + ALT + M" not in text:
        additions.append(
            "\n-- MU/TH/UR launcher (app launcher)\n"
            'o.bind("SUPER + ALT + M", "MU/TH/UR launcher", { panel = "nik.muthur" })\n'
        )
    if not additions:
        return []
    snapshot_original(path, "original-bindings.lua")
    backup(path)
    with open(path, "a", encoding="utf-8") as f:
        f.write("".join(additions))
    labels = []
    if any("bar-toggle.sh" in block for block in additions):
        labels.append("SUPER + ALT + I bar toggle")
    if any("nik.updates" in block for block in additions):
        labels.append("SUPER + U updates panel")
    if any("nik.theme-picker" in block for block in additions):
        labels.append("SUPER + P wallpaper picker")
    if any("nik.muthur" in block for block in additions):
        labels.append("SUPER + ALT + M MU/TH/UR launcher")
    return labels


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
    seeded = install_wallpapers()
    if seeded:
        print(f"Seeded {seeded} starter wallpapers into ~/Wallpapers")
    if enable_sidebar_toggles_once():
        print("Enabled sidebarToggles in ~/.config/omarchy/dynamic-island.json (one-time migration)")
    if enable_agent_indicator_once():
        print("Added nik.agent indicator to ~/.config/omarchy/dynamic-island.json (one-time migration)")
    if patch_shell():
        print("Patched ~/.config/omarchy/shell.json")
    keybinds = install_keybind()
    if keybinds:
        print("Added keybindings to ~/.config/hypr/bindings.lua: " + ", ".join(keybinds))
    if install_skill():
        print("Installed dynamic-island OpenCode skill")
    lock_copied, lock_settings = install_lock_screen()
    if lock_copied or lock_settings:
        print("Configured Dust Motes lock screen (nik.lock-designs) and idle screensaver")
    sounds_changed, clips = install_agent_sounds()
    if sounds_changed:
        print(f"Installed agent-sounds OpenCode plugin and {clips} clips")
    aether_state = ensure_aether()
    if aether_state == "installed":
        print("Installed Aether for wallpaper theming")
    elif aether_state == "missing":
        print("Aether could not be installed; run: omarchy pkg add aether")
    cava_state = ensure_cava()
    if cava_state == "installed":
        print("Installed cava for the dock/media visualizer")
    elif cava_state == "missing":
        print("cava could not be installed; run: omarchy pkg add cava")
    if install_equaliser():
        print("Installed Equaliser tiled app panel")
    calendar_changes = install_calendar_assets()
    if calendar_changes:
        print("Configured calendar support: " + ", ".join(calendar_changes))
    almanac_state = install_almanac()
    if almanac_state == "updated":
        print("Installed Almanac calendar app (~/.local/bin/almanac)")
    elif almanac_state == "unchanged":
        print("Almanac calendar app is up to date")
    elif almanac_state == "failed":
        print("Almanac calendar app could not be built; the calendar plugin still works")
    install_uninstaller()
    pam_state = ensure_lock_pam()
    if pam_state == "configured":
        print("Configured lock screen password PAM")
    elif pam_state == "missing":
        print("Lock screen password PAM could not be configured; run: omarchy-apply-lock")
    if not args.no_restart:
        restart_shell()
    print("Done.")


if __name__ == "__main__":
    main()
