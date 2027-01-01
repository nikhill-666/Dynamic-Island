#!/usr/bin/env bash
# Completely uninstall the Dynamic Island UI and restore the stock Omarchy bar.
#
#   ./scripts/uninstall.sh          # asks for confirmation
#   ./scripts/uninstall.sh --yes    # non-interactive
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "$HERE/uninstall.py" "$@"
