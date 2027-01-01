#!/usr/bin/env bash
# Run every check for this plugin. Safe to run any time; nothing here writes to
# the live host, the shell config, or the panel.
#
#   tests/run.sh          all suites
#   tests/run.sh --fast   currently identical (both suites are local)
#
# Suites:
#   lint.sh  qmllint every .qml file
#   model    node --test over test/ (battery Model.js and PowerModel.js)

set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

RC=0
banner() { printf '\n\033[1m== %s\033[0m\n' "$1"; }

suite_cmd() {
  local name="$1"; shift
  banner "$name"
  if "$@" >/tmp/np-suite.$$ 2>&1; then
    sed 's/^/  /' /tmp/np-suite.$$
  else
    sed 's/^/  /' /tmp/np-suite.$$
    RC=1
  fi
  rm -f /tmp/np-suite.$$
}

suite_cmd "lint.sh" ./tests/lint.sh
suite_cmd "node --test test/" node --test test/

echo
if [ $RC -eq 0 ]; then
  echo "ALL SUITES PASS"
else
  echo "SOME SUITES FAILED"
fi
exit $RC
