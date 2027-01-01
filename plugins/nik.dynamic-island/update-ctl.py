#!/usr/bin/env python3
"""Remote update poller for the Dynamic Island upgrade notice.

Commands:
  check [repo]       git fetch origin and report whether HEAD is behind
  dismiss <sha>      snooze the notice for this remote commit
  update [repo]      detached: fetch + merge --ff-only + deploy.sh --local
  status             current worker status for the notice UI
  _run <repo>        internal detached worker
"""

import json
import os
import shutil
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
CONFIG = os.path.join(HOME, ".config", "omarchy", "dynamic-island.json")
STATE_DIR = os.path.join(
    os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local", "state"),
    "omarchy", "dynamic-island")
STATE_FILE = os.path.join(STATE_DIR, "update-notice.json")
LOG_FILE = os.path.join(STATE_DIR, "update-notice-update.log")


def run_git(repo, args, timeout=8):
    try:
        p = subprocess.run(["git", "-C", repo] + args, capture_output=True,
                           text=True, timeout=timeout)
        return p.returncode, p.stdout.strip(), p.stderr.strip()
    except (OSError, subprocess.SubprocessError) as e:
        return 127, "", str(e)


def is_repo(path):
    if not path:
        return ""
    p = os.path.abspath(os.path.expanduser(path.strip()))
    code, out, _ = run_git(p, ["rev-parse", "--show-toplevel"], 4)
    return out if code == 0 and out else ""


def config_repo():
    try:
        with open(CONFIG, encoding="utf-8") as f:
            cfg = json.load(f)
        if isinstance(cfg, dict) and isinstance(cfg.get("gitRepo"), str):
            return cfg["gitRepo"]
    except (OSError, ValueError):
        pass
    return ""


def find_repo(arg=""):
    for candidate in (arg, config_repo(), os.environ.get("DYNAMIC_ISLAND_REPO", "")):
        repo = is_repo(candidate)
        if repo:
            return repo
    for candidate in (
        os.path.join(HOME, "Dynamic-Island"),
        os.path.join(HOME, "Work", "dynamic-island"),
        os.path.join(HOME, "dynamic-island"),
        os.path.join(HOME, "Projects", "Dynamic-Island"),
        os.path.join(HOME, "Projects", "dynamic-island"),
        os.path.join(HOME, "src", "Dynamic-Island"),
    ):
        repo = is_repo(candidate)
        if repo:
            return repo
    return ""


def read_state():
    try:
        with open(STATE_FILE, encoding="utf-8") as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def write_state(data):
    os.makedirs(STATE_DIR, exist_ok=True)
    tmp = STATE_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False)
    os.replace(tmp, STATE_FILE)


def pid_alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except (OSError, ValueError, TypeError):
        return False


def log_tail(limit=160):
    try:
        with open(LOG_FILE, encoding="utf-8", errors="replace") as f:
            lines = [line.strip() for line in f.read().splitlines() if line.strip()]
        return lines[-1][:limit] if lines else ""
    except OSError:
        return ""


def current_branch(repo):
    code, branch, _ = run_git(repo, ["symbolic-ref", "--short", "-q", "HEAD"], 4)
    return branch if code == 0 and branch else "main"


def remote_name(repo, branch):
    code, remote, _ = run_git(repo, ["config", "--get", "branch.%s.remote" % branch], 3)
    if code != 0 or not remote or remote == ".":
        return "origin"
    return remote


def check(repo_arg=""):
    repo = find_repo(repo_arg)
    state = read_state()
    if not repo:
        return {"ok": False, "error": "No Dynamic-Island git repo found",
                "updateAvailable": False, "shouldNotify": False}
    if shutil.which("git") is None:
        return {"ok": False, "error": "git is not installed",
                "updateAvailable": False, "shouldNotify": False}
    branch = current_branch(repo)
    remote = remote_name(repo, branch)
    code, _, err = run_git(repo, ["fetch", "--quiet", "--prune", remote], 18)
    if code != 0:
        return {"ok": False, "error": err or "git fetch failed",
                "updateAvailable": False, "shouldNotify": False}

    code, behind_raw, _ = run_git(
        repo, ["rev-list", "--count", "HEAD..%s/%s" % (remote, branch)], 6)
    try:
        behind = max(0, int(behind_raw)) if code == 0 else 0
    except ValueError:
        behind = 0
    _, current_sha, _ = run_git(repo, ["rev-parse", "HEAD"], 4)
    _, remote_sha, _ = run_git(repo, ["rev-parse", "%s/%s" % (remote, branch)], 4)

    commits = []
    if behind > 0:
        code_log, log_raw, _ = run_git(
            repo, ["log", "--reverse", "--format=%h%x1f%s%x1f%an%x1f%cr",
                   "HEAD..%s/%s" % (remote, branch)], 6)
        if code_log == 0 and log_raw:
            for line in log_raw.splitlines()[:8]:
                parts = line.split("\x1f")
                commits.append({
                    "hash": parts[0] if len(parts) > 0 else "",
                    "subject": parts[1] if len(parts) > 1 else "",
                    "author": parts[2] if len(parts) > 2 else "",
                    "age": parts[3] if len(parts) > 3 else "",
                })

    updating = state.get("updating") is True and (
        not state.get("pid") or pid_alive(state.get("pid")))
    if behind <= 0:
        if state.get("notifiedSha") or state.get("dismissedSha"):
            state.pop("notifiedSha", None)
            state.pop("dismissedSha", None)
            write_state(state)
        should_notify = False
    else:
        should_notify = (not updating and bool(remote_sha)
                         and state.get("notifiedSha") != remote_sha
                         and state.get("dismissedSha") != remote_sha)
        if should_notify:
            state["notifiedSha"] = remote_sha
            write_state(state)

    latest = commits[-1] if commits else {}
    return {
        "ok": True,
        "repo": repo,
        "branch": branch,
        "remote": remote,
        "currentSha": current_sha,
        "remoteSha": remote_sha,
        "behind": behind,
        "updateAvailable": behind > 0,
        "shouldNotify": should_notify,
        "commits": commits,
        "latest": latest,
        "updating": updating,
    }


def dismiss(sha):
    state = read_state()
    if sha:
        state["dismissedSha"] = sha
        state["notifiedSha"] = sha
        write_state(state)
    return {"ok": True, "dismissedSha": sha}


def update(repo_arg=""):
    repo = find_repo(repo_arg)
    if not repo:
        return {"ok": False, "error": "No Dynamic-Island git repo found"}
    state = read_state()
    if state.get("updating") and state.get("pid") and pid_alive(state["pid"]):
        return {"ok": True, "started": False, "alreadyRunning": True, "repo": repo}
    os.makedirs(STATE_DIR, exist_ok=True)
    env = dict(os.environ)
    env["DYNAMIC_ISLAND_REPO"] = repo
    try:
        subprocess.Popen(
            [sys.executable, os.path.abspath(__file__), "_run", repo],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, start_new_session=True, env=env, close_fds=True)
    except OSError as e:
        return {"ok": False, "error": str(e)}
    return {"ok": True, "started": True, "repo": repo}


def run_update(repo):
    started = int(time.time() * 1000)
    write_state({
        "updating": True, "pid": os.getpid(), "started": started, "repo": repo,
        "updateOk": None, "updateMessage": "Pulling and deploying…",
    })
    os.makedirs(STATE_DIR, exist_ok=True)
    script = (
        'set -e\n'
        'branch=$(git -C "$1" symbolic-ref --short -q HEAD || echo main)\n'
        'remote=$(git -C "$1" config --get "branch.$branch.remote" 2>/dev/null || true)\n'
        'if [ -z "$remote" ] || [ "$remote" = "." ]; then remote=origin; fi\n'
        'echo "== git fetch $remote =="\n'
        'git -C "$1" fetch --prune "$remote"\n'
        'echo "== git merge --ff-only $remote/$branch =="\n'
        'git -C "$1" merge --ff-only "$remote/$branch"\n'
        'echo "== deploy =="\n'
        'cd "$1"\n'
        'if [ -x scripts/deploy.sh ]; then ./scripts/deploy.sh --local; else python3 scripts/install.py; fi\n'
    )
    code = 127
    try:
        with open(LOG_FILE, "w", encoding="utf-8") as log:
            proc = subprocess.run(["bash", "-lc", script, "update-notice", repo],
                                  stdin=subprocess.DEVNULL, stdout=log,
                                  stderr=subprocess.STDOUT, timeout=600)
            code = proc.returncode
    except (OSError, subprocess.SubprocessError) as e:
        try:
            with open(LOG_FILE, "a", encoding="utf-8") as log:
                log.write(f"\n{e}\n")
        except OSError:
            pass
    finished = int(time.time() * 1000)
    ok = code == 0
    state = read_state()
    state.update({
        "updating": False,
        "finished": finished,
        "updateOk": ok,
        "updateMessage": "Upgrade applied" if ok else f"Upgrade failed (exit {code})",
    })
    write_state(state)


def status():
    state = read_state()
    state["logTail"] = log_tail()
    if state.get("updating") and state.get("pid") and not pid_alive(state["pid"]):
        state["updating"] = False
        state["updateOk"] = False
        state["updateMessage"] = "Upgrade worker stopped"
    return state


def main():
    args = sys.argv[1:]
    action = args[0] if args else "check"
    arg = args[1] if len(args) > 1 else ""
    if action == "check":
        print(json.dumps(check(arg), ensure_ascii=False))
    elif action == "dismiss":
        print(json.dumps(dismiss(arg), ensure_ascii=False))
    elif action == "update":
        print(json.dumps(update(arg), ensure_ascii=False))
    elif action == "status":
        print(json.dumps(status(), ensure_ascii=False))
    elif action == "_run" and arg:
        run_update(arg)
    else:
        print(json.dumps({"ok": False, "error": "unknown command"}, ensure_ascii=False))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
