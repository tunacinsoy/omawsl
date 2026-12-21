#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=../../install/terminal/app-herdr.sh
source "$OMAWSL_ROOT_DIR/install/terminal/app-herdr.sh"

omawsl_notifications_set() {
  local slug
  slug="$(omawsl_herdr_notifications_slug "$1")"
  if [[ -z "$slug" ]]; then
    echo "omawsl: unknown notifications choice '$1' - choose sound or off." >&2
    return 1
  fi

  if [[ -f "$HOME/.config/herdr/config.toml" ]]; then
    omawsl_herdr_setup_notifications "$slug" || return 1
    omawsl_save_choice OMAWSL_HERDR_NOTIFICATIONS "$slug"
    echo "omawsl: Herdr notifications set to $slug."
  else
    omawsl_save_choice OMAWSL_HERDR_NOTIFICATIONS "$slug"
    echo "omawsl: Herdr notifications set to $slug - applied when you switch to Herdr (omawsl multiplexer herdr)."
  fi
}

omawsl_notifications_command() {
  local input="${1:-}"
  if [[ -z "$input" ]]; then
    local current
    current="$(omawsl_load_choice OMAWSL_HERDR_NOTIFICATIONS)"
    input="$(gum choose --header "Herdr agent notifications (currently: ${current:-not set})" \
      "$OMAWSL_HERDR_NOTIFY_LABEL_SOUND" "$OMAWSL_HERDR_NOTIFY_LABEL_OFF")" || input=""
    [[ -n "$input" ]] || return 0
  fi
  omawsl_notifications_set "$input"
}
