#!/usr/bin/env python3
"""Local OpenCode helper for the Dynamic Island OpenCode/Big Pickle panel.

No API keys or subscriptions are used. Everything comes from the installed
`opencode` CLI (`stats`, `models`, `--version`) and ~/.config/opencode/opencode.json.

Commands:
  stats              Collect today + 7-day usage, free models and config model
  check [--first-run] Verify setup; --first-run only runs once per install
  fix                Apply safe config fixes (default model = opencode/big-pickle)
  ack                Dismiss the first-run alert
  set-model <id>     Set the default model in opencode.json
"""

import json
import os
import shutil
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
CONFIG = os.path.join(HOME, ".config", "opencode", "opencode.json")
STATE = os.path.join(HOME, ".local", "state", "omarchy", "dynamic-island", "opencode-check.json")
FREE_DEFAULT = "opencode/big-pickle"
CLI_TIMEOUT = 25


def run_cli(args, timeout=CLI_TIMEOUT):
    try:
        p = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout.strip(), p.stderr.strip()
    except (OSError, subprocess.SubprocessError) as e:
        return 127, "", str(e)


def parse_json(text, default=None):
    try:
        data = json.loads(text or "")
        return data if isinstance(data, dict) else default
    except (TypeError, ValueError):
        return default


def load_json(path, default=None):
    try:
        with open(path, encoding="utf-8") as f:
            return parse_json(f.read(), default)
    except OSError:
        return default


def write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, path)


def backup(path):
    if not os.path.isfile(path):
        return
    ts = time.strftime("%Y%m%d-%H%M%S")
    shutil.copy2(path, f"{path}.bak-dynamic-island-{ts}")


def opencode_version():
    code, out, _ = run_cli(["opencode", "--version"], 8)
    text = (out or "").strip()
    if code != 0 or not text:
        return None
    parts = text.split()
    for tok in parts:
        if tok.lower().startswith("v"):
            return tok
    return parts[-1] if parts else None


def major_version(version):
    if not version:
        return 0
    digits = "".join(c for c in str(version).lstrip("v") if c.isdigit() or c == ".")
    try:
        return int(digits.split(".")[0])
    except (ValueError, IndexError):
        return 0


def free_models():
    code, out, _ = run_cli(["opencode", "models"], 12)
    if code != 0:
        return []
    models = []
    for line in out.splitlines():
        mid = line.strip().split()[0] if line.strip() else ""
        if mid and (mid == FREE_DEFAULT or mid.endswith("-free")):
            models.append(mid)
    # Big Pickle first, then a stable alphabetical list.
    models = sorted(set(models), key=lambda m: (m != FREE_DEFAULT, m))
    return models[:24]


def config_model():
    cfg = load_json(CONFIG)
    model = cfg.get("model") if cfg else None
    if isinstance(model, str) and model.strip():
        return model.strip()
    return ""


def collect_stats():
    code7, out7, _ = run_cli(["opencode", "stats", "--json", "--days", "7", "--full"])
    code1, out1, _ = run_cli(["opencode", "stats", "--json", "--full"])
    week = parse_json(out7, {}) if code7 == 0 else {}
    today = parse_json(out1, {}) if code1 == 0 else {}
    return {
        "ok": bool(week or today),
        "week": week,
        "today": today,
        "freeModels": free_models(),
        "configModel": config_model(),
        "version": opencode_version(),
        "updatedAt": int(time.time() * 1000),
    }


def read_state():
    return load_json(STATE, {}) or {}


def issues_for(version, models, cfg_model, stats_ok):
    issues = []
    exe = shutil.which("opencode")
    if not exe:
        issues.append({
            "code": "missing-opencode",
            "title": "OpenCode is not installed",
            "message": "Install OpenCode v2 to use the free Big Pickle model with no subscription.",
            "fix": "curl -fsSL https://opencode.ai/v2/install | bash",
            "autoFixable": False,
        })
        return issues

    if major_version(version) < 2:
        issues.append({
            "code": "old-opencode",
            "title": "OpenCode v2 is required",
            "message": f"Found {version}; free models require OpenCode v2.",
            "fix": "opencode upgrade  (or reinstall from https://opencode.ai)",
            "autoFixable": False,
        })

    if FREE_DEFAULT not in models:
        issues.append({
            "code": "big-pickle-unavailable",
            "title": "Big Pickle not in free model list",
            "message": "Run 'opencode models' to check connectivity or free-tier availability.",
            "fix": "opencode models",
            "autoFixable": False,
        })

    if not os.path.isfile(CONFIG):
        issues.append({
            "code": "missing-config",
            "title": "OpenCode config missing",
            "message": "~/.config/opencode/opencode.json is absent; set Big Pickle as the default free model.",
            "fix": "opencode-ctl.py fix  (or run the deploy script)",
            "autoFixable": True,
        })
    elif load_json(CONFIG) is None:
        issues.append({
            "code": "invalid-config",
            "title": "OpenCode config is not valid JSON",
            "message": "~/.config/opencode/opencode.json could not be parsed.",
            "fix": "Back up and repair ~/.config/opencode/opencode.json, then run 'opencode-ctl.py fix'.",
            "autoFixable": True,
        })
    elif cfg_model and not (cfg_model == FREE_DEFAULT or cfg_model.endswith("-free")):
        issues.append({
            "code": "paid-default",
            "title": "Default model may need a subscription",
            "message": f"Default is '{cfg_model}', which is not a free model.",
            "fix": "opencode-ctl.py fix  (sets default to opencode/big-pickle)",
            "autoFixable": True,
        })

    if not stats_ok:
        issues.append({
            "code": "stats-unavailable",
            "title": "OpenCode stats unavailable",
            "message": "Could not read local usage stats. Start OpenCode once, then reopen this panel.",
            "fix": "opencode",
            "autoFixable": False,
        })

    return issues


def do_check(first_run=False):
    state = read_state()
    if first_run and state.get("firstRunDone"):
        return {
            "ok": True,
            "firstRun": True,
            "skipped": True,
            "alreadyDone": True,
            "issues": [],
            "version": opencode_version(),
            "freeModels": free_models(),
            "configModel": config_model(),
        }

    version = opencode_version()
    models = free_models()
    cfg_model = config_model()
    code, out, _ = run_cli(["opencode", "stats", "--json", "--full"], 12)
    stats_ok = code == 0 and bool(parse_json(out))
    issues = issues_for(version, models, cfg_model, stats_ok)
    result = {
        "ok": len(issues) == 0,
        "firstRun": bool(first_run),
        "skipped": False,
        "alreadyDone": bool(state.get("firstRunDone")),
        "version": version,
        "bigPickleAvailable": FREE_DEFAULT in models,
        "freeModelCount": len(models),
        "configModel": cfg_model,
        "issues": issues,
        "checkedAt": int(time.time() * 1000),
    }
    if first_run:
        state["firstRunDone"] = True
    state["lastResult"] = result
    write_json(STATE, state)
    return result


def set_model(target):
    if not target or (target != FREE_DEFAULT and not target.endswith("-free")):
        return False
    cfg = load_json(CONFIG)
    if cfg is None:
        cfg = {"$schema": "https://opencode.ai/config.json"}
    if cfg.get("model") != target:
        backup(CONFIG)
        cfg["model"] = target
        write_json(CONFIG, cfg)
    return True


def do_fix():
    cfg = load_json(CONFIG)
    if cfg is None:
        cfg = {"$schema": "https://opencode.ai/config.json"}
    if cfg.get("model") != FREE_DEFAULT:
        backup(CONFIG)
        cfg["model"] = FREE_DEFAULT
        write_json(CONFIG, cfg)
    return do_check(False)


def main():
    args = sys.argv[1:]
    cmd = args[0] if args else "stats"

    if cmd == "stats":
        print(json.dumps(collect_stats(), ensure_ascii=False))
    elif cmd == "check":
        print(json.dumps(do_check("--first-run" in args), ensure_ascii=False))
    elif cmd == "fix":
        print(json.dumps(do_fix(), ensure_ascii=False))
    elif cmd == "ack":
        state = read_state()
        state["alertAcknowledged"] = True
        write_json(STATE, state)
        print(json.dumps({"ok": True}, ensure_ascii=False))
    elif cmd == "set-model" and len(args) > 1:
        ok = set_model(args[1])
        print(json.dumps({"ok": ok, "model": args[1]}, ensure_ascii=False))
    else:
        print(json.dumps({"ok": False, "error": "unknown command"}, ensure_ascii=False))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
