#!/bin/bash
# Launch-or-focus for the Equaliser tiled widget.
# Starts the window if it isn't running, otherwise focuses the existing one.
DIR="$(cd "$(dirname "$0")" && pwd)"
QML="$DIR/cava-eq-window.qml"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy"
LOG="$STATE/equaliser.log"
mkdir -p "$STATE"

eq_pids() {
  pgrep -f "$QML" 2>/dev/null || true
}

has_window() {
  local pid="$1"
  [[ -n $pid ]] || return 1
  hyprctl clients -j 2>/dev/null |
    jq -e --argjson pid "$pid" 'any(.[]; .pid == $pid and .mapped == true)' >/dev/null 2>&1
}

# Focus an existing visible Equaliser window.
for pid in $(eq_pids); do
  if has_window "$pid"; then
    hyprctl dispatch 'hl.dsp.focus({ window = "title:Equaliser" })' >/dev/null 2>&1 \
      || hyprctl dispatch focuswindow "title:Equaliser" >/dev/null 2>&1 || true
    exit 0
  fi
done

# A Quickshell instance without a window can linger after the WM closes its
# toplevel; recycle it so the launcher opens a fresh window.
stale=$(eq_pids)
if [[ -n $stale ]]; then
  kill $stale 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 0.05
    [[ -z $(eq_pids) ]] && break
  done
  stale=$(eq_pids)
  [[ -n $stale ]] && kill -9 $stale 2>/dev/null || true
fi

QS="$(command -v quickshell 2>/dev/null || echo /usr/bin/quickshell)"
setsid env -u QS_DISABLE_FILE_WATCHER "$QS" -p "$QML" >"$LOG" 2>&1 < /dev/null &
exit 0
