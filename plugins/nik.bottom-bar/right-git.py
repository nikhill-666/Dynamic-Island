#!/usr/bin/env python3
"""Git status + pull/deploy helper for the right sidebar Git Status panel.

Usage:
  right-git.py status [repo]
  right-git.py update [repo]
  right-git.py _run <repo>        (internal detached worker)
"""

import json
import os
import shutil
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
STATE_DIR = os.path.join(
    os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local", "state"),
    "omarchy", "dynamic-island")
STATE_FILE = os.path.join(STATE_DIR, "right-git.json")
LOG_FILE = os.path.join(STATE_DIR, "right-git-update.log")


def run_git(repo, args, timeout=5):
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
    code, out, _ = run_git(p, ["rev-parse", "--show-toplevel"], 3)
    return out if code == 0 and out else ""


def find_repo(config_arg):
    if config_arg and config_arg.strip():
        return is_repo(config_arg)
    env = os.environ.get("DYNAMIC_ISLAND_REPO", "")
    if env:
        repo = is_repo(env)
        if repo:
            return repo
    candidates = [
        os.path.join(HOME, "Dynamic-Island"),
        os.path.join(HOME, "Work", "dynamic-island"),
        os.path.join(HOME, "dynamic-island"),
        os.path.join(HOME, "Projects", "Dynamic-Island"),
        os.path.join(HOME, "Projects", "dynamic-island"),
        os.path.join(HOME, "src", "Dynamic-Island"),
        os.path.join(HOME, "Documents", "Dynamic-Island"),
    ]
    for candidate in candidates:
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


def log_tail(limit=150):
    try:
        with open(LOG_FILE, encoding="utf-8", errors="replace") as f:
            lines = [line.strip() for line in f.read().splitlines() if line.strip()]
        if not lines:
            return ""
        return lines[-1][:limit]
    except OSError:
        return ""


def status(repo_arg):
    repo = find_repo(repo_arg)
    if not repo:
        return {
            "ok": False,
            "error": "No Dynamic-Island git repo found"
            + (": " + os.path.expanduser(repo_arg.strip()) if repo_arg.strip() else ""),
            "update": read_state(),
        }
    if shutil.which("git") is None:
        return {"ok": False, "error": "git is not installed", "update": read_state()}

    # Refresh remote refs when possible; offline is fine, use the local state.
    run_git(repo, ["fetch", "--quiet", "--prune"], 5)

    _, branch, _ = run_git(repo, ["rev-parse", "--abbrev-ref", "HEAD"])
    code_porcelain, porcelain, _ = run_git(repo, ["status", "--porcelain=v1"])
    dirty_lines = [line for line in porcelain.splitlines() if line.strip()]
    files = []
    for line in dirty_lines[:5]:
        text = line.strip()
        files.append(text if len(text) <= 26 else text[:25] + "…")

    ahead = 0
    behind = 0
    code_ab, ab, _ = run_git(repo, ["rev-list", "--left-right", "--count", "HEAD...@{upstream}"])
    if code_ab != 0 and branch and branch != "detached":
        code_ab, ab, _ = run_git(repo, ["rev-list", "--left-right", "--count", "HEAD...origin/" + branch])
    if code_ab == 0 and ab:
        bits = ab.split()
        if len(bits) >= 2:
            try:
                ahead, behind = int(bits[0]), int(bits[1])
            except ValueError:
                ahead = behind = 0

    code_last, last_raw, _ = run_git(repo, ["log", "-1", "--pretty=%h%x1f%s%x1f%cr"])
    last_subject = ""
    last_age = ""
    last_hash = ""
    if code_last == 0 and last_raw:
        parts = last_raw.split("\x1f")
        last_hash = parts[0] if len(parts) > 0 else ""
        last_subject = parts[1] if len(parts) > 1 else ""
        last_age = parts[2] if len(parts) > 2 else ""
    if len(last_subject) > 30:
        last_subject = last_subject[:29] + "…"

    _, remote, _ = run_git(repo, ["remote", "get-url", "origin"], 3)
    if remote.startswith("git@") and ":" in remote:
        remote = remote.split(":", 1)[0].split("@")[-1] + ":" + remote.split(":", 1)[1]

    state = read_state()
    update = dict(state) if state else {}
    if update.get("running") and update.get("pid") and not pid_alive(update["pid"]):
        update["running"] = False
        if update.get("ok") is None:
            update["ok"] = False
            update["message"] = "Update worker stopped"
    if update.get("finished") and not update.get("running"):
        update["logTail"] = log_tail()

    return {
        "ok": True,
        "repo": repo,
        "name": os.path.basename(repo.rstrip("/")),
        "branch": branch or "detached",
        "dirty": bool(dirty_lines),
        "changed": len(dirty_lines),
        "files": files,
        "ahead": ahead,
        "behind": behind,
        "hash": last_hash,
        "subject": last_subject,
        "age": last_age,
        "remote": remote,
        "update": update,
        "updatedAt": int(time.time() * 1000),
    }


def update(repo_arg):
    repo = find_repo(repo_arg)
    if not repo:
        return {"ok": False, "error": "No Dynamic-Island git repo found"}
    state = read_state()
    if state.get("running") and state.get("pid") and pid_alive(state["pid"]):
        return {"ok": True, "started": False, "alreadyRunning": True, "repo": repo}
    os.makedirs(STATE_DIR, exist_ok=True)
    env = dict(os.environ)
    env["DYNAMIC_ISLAND_REPO"] = repo
    try:
        subprocess.Popen(
            [sys.executable, os.path.abspath(__file__), "_run", repo],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, start_new_session=True, env=env,
            close_fds=True)
    except OSError as e:
        return {"ok": False, "error": str(e)}
    return {"ok": True, "started": True, "repo": repo}


def run_update(repo):
    # Clears the running state when interrupted by a shell restart mid-deploy.
    started = int(time.time() * 1000)
    write_state({"running": True, "pid": os.getpid(), "started": started,
                 "repo": repo, "ok": None, "message": "Pulling and deploying…"})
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
            proc = subprocess.run(["bash", "-lc", script, "right-git", repo],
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
    write_state({
        "running": False,
        "pid": os.getpid(),
        "started": started,
        "finished": finished,
        "repo": repo,
        "ok": ok,
        "message": "Updated and deployed" if ok else f"Update failed (exit {code})",
    })


def main():
    args = sys.argv[1:]
    action = args[0] if args else "status"
    repo_arg = args[1] if len(args) > 1 else ""
    if action == "status":
        print(json.dumps(status(repo_arg), ensure_ascii=False))
    elif action == "update":
        print(json.dumps(update(repo_arg), ensure_ascii=False))
    elif action == "_run" and repo_arg:
        run_update(repo_arg)
    else:
        print(json.dumps({"ok": False, "error": "unknown command"}, ensure_ascii=False))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
