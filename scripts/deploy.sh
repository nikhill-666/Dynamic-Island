#!/usr/bin/env bash
# Deploy the Dynamic Island environment on this machine or over SSH.
#
#   ./scripts/deploy.sh --local            # install on this machine
#   ./scripts/deploy.sh user@host          # install on a remote Omarchy host
#   ./scripts/deploy.sh --force-config --local
#
# Re-runnable. Existing shell.json / bindings.lua / dynamic-island.json are
# backed up with timestamps before changes; an existing dynamic-island.json is
# preserved unless --force-config is passed.
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FORCE_CONFIG=0
TARGET=""

for arg in "$@"; do
  case "$arg" in
    --local) TARGET="" ;;
    --force-config) FORCE_CONFIG=1 ;;
    -h|--help)
      sed -n '2,11p' "${BASH_SOURCE[0]}"
      exit 0 ;;
    *) TARGET="$arg" ;;
  esac
done

EXTRA=()
if [[ "$FORCE_CONFIG" == 1 ]]; then EXTRA+=(--force-config); fi

if [[ -z "$TARGET" ]]; then
  python3 "$SRC/scripts/install.py" "${EXTRA[@]}"
  exit 0
fi

ssh -o BatchMode=yes -o ConnectTimeout=8 "$TARGET" true
REMOTE_DIR="$(ssh -o BatchMode=yes "$TARGET" 'mktemp -d /tmp/dynamic-island.XXXXXX')"
trap 'ssh -o BatchMode=yes "$TARGET" "rm -rf $REMOTE_DIR" >/dev/null 2>&1 || true' EXIT

rsync -a --delete \
  --exclude '.git' --exclude '*.bak*' --exclude '__pycache__' --exclude '.DS_Store' \
  -e 'ssh -o BatchMode=yes -o ConnectTimeout=8' \
  "$SRC/" "$TARGET:$REMOTE_DIR/"

ssh -o BatchMode=yes "$TARGET" \
  "python3 $REMOTE_DIR/scripts/install.py ${EXTRA[*]:-}"
