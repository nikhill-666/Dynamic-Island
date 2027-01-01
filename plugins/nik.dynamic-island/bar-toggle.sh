#!/usr/bin/env bash
# Switch the top bar between the Dynamic Island pill and Omarchy's stock bar.
#
#   bar-toggle.sh [toggle|island|stock|status|init]
#
# Each bar is an Omarchy `bar` option:
#   island -> bar.id = "nik.dynamic-island" (stock bar unloaded)
#   stock  -> bar.id removed / "omarchy.bar"  (island unloaded)
# Only the active bar is loaded, and bar.id persists through shell restarts.
set -euo pipefail

# Works from Hyprland keybinds and plain SSH sessions alike.
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"
if [[ -z ${XDG_RUNTIME_DIR:-} && -d /run/user/$(id -u) ]]; then
  export XDG_RUNTIME_DIR="/run/user/$(id -u)"
fi

CONFIG_FILE="$HOME/.config/omarchy/shell.json"
BAR_OFF="$HOME/.local/state/omarchy/toggles/bar-off"
ISLAND_ID="nik.dynamic-island"

read_mode() {
  local bar_id="omarchy.bar"
  if [[ -r $CONFIG_FILE ]]; then
    bar_id=$(jq -r '.bar.id // "omarchy.bar"' "$CONFIG_FILE" 2>/dev/null || printf 'omarchy.bar')
  fi
  if [[ $bar_id == "$ISLAND_ID" ]]; then
    printf 'island'
  else
    printf 'stock'
  fi
}

clear_park_flag() {
  # Retire the old panel-era bar-off flag so the stock bar is never hidden.
  rm -f "$BAR_OFF" 2>/dev/null || true
}

set_mode() {
  local mode="$1"
  clear_park_flag
  if [[ $mode == "island" ]]; then
    omarchy bar use "$ISLAND_ID" >/dev/null
  else
    omarchy bar reset >/dev/null
  fi
  printf '%s\n' "$mode"
}

mode=$(read_mode)
case "${1:-toggle}" in
  init)
    clear_park_flag
    printf '%s\n' "$mode"
    ;;
  status)
    printf '%s\n' "$mode"
    ;;
  island|pill|show)
    set_mode island
    ;;
  stock|bar|original)
    set_mode stock
    ;;
  toggle|"")
    if [[ $mode == "island" ]]; then
      set_mode stock
    else
      set_mode island
    fi
    ;;
  *)
    echo "Usage: bar-toggle.sh [toggle|island|stock|status|init]" >&2
    exit 2
    ;;
esac
