#!/usr/bin/env bash
# Manage pending Omarchy reminders for the Dynamic Island inline panel.
# Mirrors /usr/share/omarchy/bin/omarchy-reminder's systemd timer layout
# (omarchy-reminder-<minutes>m-<epoch>.timer + runtime message files) but
# skips the confirmation toast so the inline panel can stay open and show the
# list update instead.
#
#   reminder-ctl.sh add <minutes> [message]
#   reminder-ctl.sh cancel <unit>
#   reminder-ctl.sh clear
set -euo pipefail

reminder_dir="${XDG_RUNTIME_DIR:-/tmp}/omarchy-reminders"

refresh_indicator() {
  omarchy-shell -q omarchy.indicators refresh >/dev/null 2>&1 || true
}

add_reminder() {
  local minutes="${1:-}" message custom_message set_at unit message_file
  shift || true
  if [[ ! $minutes =~ ^[0-9]+$ ]] || ((minutes == 0)); then
    echo "reminder-ctl: minutes must be a positive whole number" >&2
    exit 1
  fi

  message="$*"
  custom_message="$message"
  if [[ -z $message ]]; then
    message=$(omarchy-i18n --count "$minutes" reminder.minutesUp "$minutes")
  fi

  set_at=$(date +%s)
  unit="omarchy-reminder-${minutes}m-${set_at}"
  message_file="$reminder_dir/$unit.message"
  mkdir -p "$reminder_dir"
  if [[ -n $custom_message ]]; then
    printf "%s" "$custom_message" >"$message_file"
  fi

  systemd-run --user --quiet --collect --on-active="${minutes}m" --unit="$unit" \
    bash -c 'omarchy-notification-send -g 󰢌 "$(omarchy-i18n reminder.title)" "$1"; rm -f "$2"; omarchy-shell -q omarchy.indicators refresh >/dev/null 2>&1 || true' \
    bash "$message" "$message_file"
  refresh_indicator
}

cancel_reminder() {
  local unit="${1:-}"
  if [[ -z $unit || $unit == */* || $unit != omarchy-reminder-* ]]; then
    echo "reminder-ctl: invalid reminder unit" >&2
    exit 1
  fi
  unit="${unit%.timer}"
  systemctl --user stop "$unit.timer" >/dev/null 2>&1 || true
  systemctl --user stop "$unit.service" >/dev/null 2>&1 || true
  rm -f "$reminder_dir/$unit.message"
  refresh_indicator
}

clear_reminders() {
  local units
  units=$(systemctl --user list-timers --all --no-legend --no-pager "omarchy-reminder-*.timer" 2>/dev/null |
    awk '{ print $(NF - 1), $NF }') || true
  if [[ -n $units ]]; then
    xargs -r systemctl --user stop <<<"$units" >/dev/null 2>&1 || true
  fi
  rm -f "$reminder_dir"/omarchy-reminder-*.message 2>/dev/null || true
  refresh_indicator
}

case ${1:-} in
add)
  shift
  add_reminder "$@"
  ;;
cancel)
  cancel_reminder "${2:-}"
  ;;
clear)
  clear_reminders
  ;;
*)
  echo "Usage: reminder-ctl.sh add <minutes> [message] | cancel <unit> | clear" >&2
  exit 1
  ;;
esac
