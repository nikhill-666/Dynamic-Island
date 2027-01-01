#!/usr/bin/env python3
"""Live footprint of the running Omarchy shell, as one JSON object.

Reads /proc only (plus a quick walk of the user plugin folder for disk use),
so it is safe to call from the pill's SHELL settings tab on a timer and right
after a plugin toggle.
"""
import json
import os
import time

CLK_TCK = os.sysconf("SC_CLK_TCK")
PAGE_SIZE = os.sysconf("SC_PAGE_SIZE")
SHELL_DIR = "/usr/share/omarchy/shell"
HOME = os.path.expanduser("~")


def read_cmdline(pid):
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            return f.read().replace(b"\0", b" ").decode(errors="replace").strip()
    except OSError:
        return ""


def find_shell():
    """PID of the omarchy-shell quickshell process (not other quickshell apps)."""
    me = os.getpid()
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        pid = int(entry)
        if pid == me:
            continue
        parts = read_cmdline(pid).split()
        if not parts or "quickshell" not in os.path.basename(parts[0]):
            continue
        if SHELL_DIR in parts:
            return pid
    return 0


def build_children_map():
    children = {}
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        pid = int(entry)
        try:
            with open(f"/proc/{pid}/stat") as f:
                raw = f.read()
            rest = raw[raw.rfind(")") + 2:].split()
            ppid = int(rest[1])
        except (OSError, ValueError, IndexError):
            continue
        children.setdefault(ppid, []).append(pid)
    return children


def descendants(root, children, exclude):
    found = []
    seen = set()
    stack = list(children.get(root, []))
    while stack:
        pid = stack.pop()
        if pid in seen or pid in exclude:
            continue
        seen.add(pid)
        found.append(pid)
        stack.extend(children.get(pid, []))
    return found


def mem_kb(pid):
    rss = 0
    pss = 0
    try:
        with open(f"/proc/{pid}/status") as f:
            for line in f:
                if line.startswith("VmRSS:"):
                    rss = int(line.split()[1])
                    break
    except (OSError, ValueError):
        pass
    try:
        with open(f"/proc/{pid}/smaps_rollup") as f:
            for line in f:
                if line.startswith("Pss:"):
                    pss = int(line.split()[1])
                    break
    except (OSError, ValueError):
        pass
    # smaps_rollup is absent on some kernels; fall back to RSS.
    if pss == 0:
        pss = rss
    return rss, pss


def cpu_ticks(pid):
    try:
        with open(f"/proc/{pid}/stat") as f:
            raw = f.read()
        rest = raw[raw.rfind(")") + 2:].split()
        return int(rest[11]) + int(rest[12])
    except (OSError, ValueError, IndexError):
        return 0


def threads_of(pid):
    try:
        return len(os.listdir(f"/proc/{pid}/task"))
    except OSError:
        return 0


def dir_size(path):
    total = 0
    try:
        for base, _dirs, files in os.walk(path):
            for name in files:
                try:
                    total += os.lstat(os.path.join(base, name)).st_size
                except OSError:
                    pass
    except OSError:
        pass
    return total


def main():
    root_pid = find_shell()
    if not root_pid:
        print(json.dumps({"ok": False}))
        return

    children = build_children_map()
    me = {os.getpid()}
    helpers = descendants(root_pid, children, me)
    pids = [root_pid] + helpers

    root_rss_kb, root_pss_kb = mem_kb(root_pid)
    helper_rss_kb = 0
    helper_pss_kb = 0
    for pid in helpers:
        rss, pss = mem_kb(pid)
        helper_rss_kb += rss
        helper_pss_kb += pss

    # Live CPU% of the shell tree over a short sample. The pill polls this at
    # most every 5 s, and only while the SHELL tab is open. A short-lived
    # helper can exit mid-sample, so sum only PIDs alive at both ends.
    start_ticks = {}
    for pid in pids:
        if os.path.exists(f"/proc/{pid}"):
            start_ticks[pid] = cpu_ticks(pid)
    start_time = time.monotonic()
    time.sleep(0.25)
    end_time = time.monotonic()
    delta_ticks = 0
    for pid, ticks in start_ticks.items():
        if os.path.exists(f"/proc/{pid}"):
            delta_ticks += max(0, cpu_ticks(pid) - ticks)
    elapsed = max(0.001, end_time - start_time)
    cpu_percent = max(0.0, delta_ticks / CLK_TCK / elapsed * 100.0)

    plugins_path = os.path.join(HOME, ".config", "omarchy", "plugins")
    plugins_disk_mb = dir_size(plugins_path) / (1024.0 * 1024.0)

    def mb(kb):
        return round(kb / 1024.0, 1)

    print(json.dumps({
        "ok": True,
        "root_pid": root_pid,
        "root_rss_mb": mb(root_rss_kb),
        "root_pss_mb": mb(root_pss_kb),
        "helper_count": len(helpers),
        "helper_rss_mb": mb(helper_rss_kb),
        "helper_pss_mb": mb(helper_pss_kb),
        "total_rss_mb": mb(root_rss_kb + helper_rss_kb),
        "total_pss_mb": mb(root_pss_kb + helper_pss_kb),
        "cpu_percent": round(cpu_percent, 1),
        "threads": threads_of(root_pid),
        "plugins_disk_mb": round(plugins_disk_mb, 1),
    }))


if __name__ == "__main__":
    main()
