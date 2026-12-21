#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=../../themes/set-vscode-theme.sh
source "$OMAWSL_ROOT_DIR/themes/set-vscode-theme.sh"

# Deploys configs/vscode.json to VS Code Remote-WSL's machine settings (inert
# until VS Code connects via Remote-WSL).
omawsl_install_vscode_settings() {
  local settings_file="${1:-$HOME/.vscode-server/data/Machine/settings.json}"
  mkdir -p "${settings_file%/*}"
  cp "$OMAWSL_ROOT_DIR/configs/vscode.json" "$settings_file"
}

# Checks Windows VS Code's extensions folder for ms-vscode-remote.remote-wsl
# without running any Windows binary (CONTRIBUTING.md). Returns 0 when the
# Windows profile cannot be resolved so we don't print a false nag.
omawsl_vscode_has_wsl_extension() {
  local profile ext
  profile="$(omawsl_windows_userprofile)" || return 0
  for ext in "$profile"/.vscode/extensions/ms-vscode-remote.remote-wsl-*; do
    [[ -d "$ext" ]] && return 0
  done
  return 1
}

omawsl_install_vscode() {
  omawsl_list_has "${OMAWSL_EDITORS:-}" "VS Code" || return 0

  omawsl_install_vscode_settings

  if ! omawsl_code_reachable; then
    echo "omawsl: VS Code isn't reachable yet - install it on Windows and add its WSL extension."
    echo "See docs/windows-setup.md#vscode for the full steps."
  elif ! omawsl_vscode_has_wsl_extension; then
    echo "omawsl: add VS Code's WSL extension (ms-vscode-remote.remote-wsl) in VS Code on Windows: Extensions view, search \"WSL\"."
    echo "See docs/windows-setup.md#vscode for the full steps."
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_vscode
fi
