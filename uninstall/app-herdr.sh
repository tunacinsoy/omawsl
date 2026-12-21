#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=../install/terminal/app-herdr.sh
source "$OMAWSL_ROOT_DIR/install/terminal/app-herdr.sh"

# Refuses to run inside an active Herdr pane (stopping the server would end the
# session). Stops Herdr, removes its binary/hooks/config, and reverts to zellij.
omawsl_uninstall_herdr() {
  if [[ -n "${HERDR_ENV:-}" ]]; then
    echo "omawsl: you're inside Herdr right now - uninstalling would end this session. Run 'omawsl multiplexer zellij', open a new terminal, and uninstall from there." >&2
    return 1
  fi
  if command -v herdr &>/dev/null; then
    herdr server stop >/dev/null 2>&1 || true
  fi
  rm -f "$HOME/.local/bin/herdr"
  omawsl_claude_hooks_remove
  omawsl_copilot_hooks_remove
  rm -rf "$HOME/.config/herdr"
  if [[ "$(omawsl_load_choice OMAWSL_MULTIPLEXER)" == herdr ]]; then
    omawsl_save_choice OMAWSL_MULTIPLEXER zellij
    echo "omawsl: new terminals will open zellij again."
  fi
  echo "omawsl: Herdr removed."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_uninstall_herdr
fi
