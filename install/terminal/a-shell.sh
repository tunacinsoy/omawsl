#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# Appends at most one guarded source line to ~/.bashrc; never overwrites
# ~/.bashrc or touches ~/.inputrc (docs/config-safety.md).
omawsl_install_shell_config() {
  omawsl_ensure_bashrc_source_line "$HOME/.bashrc" "$OMAWSL_ROOT_DIR/configs/bashrc"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_shell_config
fi
