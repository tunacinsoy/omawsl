#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# Unguarded install/update step reused by `omawsl update` (orphan-tools.sh).
omawsl_antigravity_cli_install_steps() {
  curl -fsSL https://antigravity.google/cli/install.sh | bash
}

omawsl_install_antigravity_cli() {
  omawsl_list_has "${OMAWSL_EDITORS:-}" "Antigravity CLI" || return 0
  command -v agy &>/dev/null && return 0
  omawsl_antigravity_cli_install_steps
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_antigravity_cli
fi
