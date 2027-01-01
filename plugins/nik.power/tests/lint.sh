#!/usr/bin/env bash
# Lint every QML file in this plugin. The panel owns an IpcHandler (manageIpc
# is false), which qmllint has been known to crash on in other plugins; if that
# happens here the file is reported rather than hidden.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2

SHELL_IMPORTS="/usr/share/omarchy/shell"
QT_IMPORTS="/usr/lib/qt6/qml"
FAILED=0

lint() {
  local path="$1"
  local out rc
  out=$(qmllint -I "$SHELL_IMPORTS" -I "$QT_IMPORTS" -I . "$path" 2>&1)
  rc=$?
  if [ $rc -eq 0 ]; then
    printf '  clean   %s\n' "$path"
  elif [ $rc -eq 255 ] && [ -z "$out" ]; then
    printf '  CRASH   %s (qmllint exited 255 with no output)\n' "$path"
    FAILED=1
  else
    printf '  FAILED  %s (exit %d)\n' "$path" "$rc"
    printf '%s\n' "$out" | sed 's/^/          /'
    FAILED=1
  fi
}

echo "qmllint:"
for f in *.qml; do
  lint "$f"
done

echo
if [ $FAILED -eq 0 ]; then
  echo "result: PASS"
  exit 0
fi
echo "result: FAIL"
exit 1
