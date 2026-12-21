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

omawsl_multiplexer_current() {
  omawsl_multiplexer_slug "$(omawsl_load_choice OMAWSL_MULTIPLEXER)"
}

# Installs Herdr and deploys its config before persisting the choice so a
# failed download leaves the previous multiplexer untouched.
omawsl_multiplexer_set() {
  local slug="$1"
  case "$slug" in
    zellij) ;;
    herdr)
      if ! omawsl_herdr_ensure_installed; then
        echo "omawsl: Herdr install failed - staying on $(omawsl_multiplexer_current)." >&2
        return 1
      fi
      omawsl_install_herdr_config
      ;;
    *)
      echo "omawsl: unknown multiplexer '$slug' - choose zellij or herdr." >&2
      return 1
      ;;
  esac

  omawsl_save_choice OMAWSL_MULTIPLEXER "$slug"
  echo "omawsl: new terminals will open $slug - open a new terminal to switch."

  local autostart_line
  if [[ "$slug" == herdr ]] && autostart_line="$(omawsl_bashrc_zellij_autostart_line)"; then
    echo "omawsl: ~/.bashrc:$autostart_line starts zellij by itself - delete that line so new terminals open Herdr."
  fi
  if [[ "$slug" == herdr && -z "$(omawsl_load_choice OMAWSL_HERDR_NOTIFICATIONS)" ]]; then
    echo "omawsl: choose how Herdr tells you an agent is done with: omawsl notifications"
  fi
}

omawsl_multiplexer_command() {
  local input="${1:-}"
  if [[ -z "$input" ]]; then
    local choice
    choice="$(gum choose --header "Terminal multiplexer (currently: $(omawsl_multiplexer_current))" \
      "$OMAWSL_MULTIPLEXER_LABEL_ZELLIJ" "$OMAWSL_MULTIPLEXER_LABEL_HERDR")" || choice=""
    [[ -n "$choice" ]] || return 0
    input="$(omawsl_multiplexer_slug "$choice")"
  fi
  omawsl_multiplexer_set "$input"
}
