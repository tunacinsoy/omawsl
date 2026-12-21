#!/usr/bin/env bash
# Shared alert helpers for agent notification hooks (omawsl-claude-notify,
# omawsl-copilot-notify). Callers set ROOT before sourcing.
# Plays Ubuntu's freedesktop sounds via paplay inside Linux (never starts
# Windows programs).

input=""

# Fast-exits (status 0) before spawning jq or reading stdin whenever alerts
# cannot fire (outside Herdr, sound disabled, or jq absent).
omawsl_agent_alert_start() {
  [[ "${HERDR_ENV:-}" == 1 ]] || exit 0
  # shellcheck source=../install/lib.sh
  source "$ROOT/install/lib.sh"
  [[ "$(omawsl_load_choice OMAWSL_HERDR_NOTIFICATIONS)" == sound ]] || exit 0
  command -v jq &>/dev/null || exit 0
  input="$(cat)"
  [[ -n "$input" ]] || exit 0
}

# omawsl_agent_alert <done|request>
omawsl_agent_alert() {
  local sound_file="message-new-instant.oga"
  [[ "$1" == "done" ]] && sound_file="complete.oga"
  paplay "${OMAWSL_NOTIFY_SOUND_DIR:-/usr/share/sounds/freedesktop/stereo}/$sound_file" >/dev/null 2>&1 || true
}
