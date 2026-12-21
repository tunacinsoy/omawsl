#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

omawsl_uninstall_vscode() {
  local settings_file="${1:-$HOME/.vscode-server/data/Machine/settings.json}"
  rm -f "$settings_file"
  echo "omawsl: VS Code's omawsl-deployed settings removed."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_uninstall_vscode "$@"
fi
