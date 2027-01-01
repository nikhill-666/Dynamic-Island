#!/usr/bin/env bash
# Snapshot of locally published XDG apps for the MU/TH/UR launcher.
#
# Usage: discover-apps.sh [applications-dir] [thumbs-dir]
#
# Output is a stream of 0x1e (RS) separated records, parsed by
# AppDiscovery.js:
#
#   @THUMBS<TAB><space-separated thumb ids>
#   <desktop path>
#   <desktop file contents>
#   @RESOLVED=<path of the Exec command resolved via PATH, or empty>
#
# Read-only: nothing is written. Every *.desktop in the user applications
# dir is included; AppDiscovery.js decides which ones are local apps.
set -u

APPS_DIR="${1:-$HOME/.local/share/applications}"
THUMBS_DIR="${2:-$HOME/.config/omarchy/plugins/nik.muthur/thumbs}"

printf '\036@THUMBS\t'
if [ -d "$THUMBS_DIR" ]; then
  for t in "$THUMBS_DIR"/*.png; do
    [ -r "$t" ] || continue
    b="${t##*/}"
    printf '%s ' "${b%.png}"
  done
fi
printf '\n'

for f in "$APPS_DIR"/*.desktop; do
  [ -r "$f" ] || continue

  # Best-effort first token of Exec, resolved through PATH. The JS parser
  # re-parses the full Exec line properly; this is only the PATH lookup hint.
  ex=$(sed -n 's/^Exec=//p' "$f" | head -n 1)
  cmd=${ex%%[[:space:]]*}
  cmd=${cmd#\"}
  cmd=${cmd%\"}
  resolved=""
  if [ -n "$cmd" ]; then
    resolved=$(command -v "$cmd" 2>/dev/null || true)
  fi

  printf '\036%s\n' "$f"
  cat "$f" 2>/dev/null || true
  printf '\n@RESOLVED=%s\n' "$resolved"
done
