#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# Deploys shared settings.json for Cursor Remote-WSL; never auto-installs
# Windows software.
omawsl_install_cursor() {
  omawsl_list_has "${OMAWSL_EDITORS:-}" "Cursor" || return 0

  local settings_file="$HOME/.cursor-server/data/Machine/settings.json"
  mkdir -p "${settings_file%/*}"
  cp "$OMAWSL_ROOT_DIR/configs/vscode.json" "$settings_file"

  if ! omawsl_cursor_reachable; then
    echo "omawsl: Cursor isn't reachable yet - install it on Windows and connect to this WSL distro once; the settings above will apply automatically."
    echo "See docs/windows-setup.md#cursor for the full steps."
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_cursor
fi
