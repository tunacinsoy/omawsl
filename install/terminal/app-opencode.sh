#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# Unguarded install/update step reused by `omawsl update` (orphan-tools.sh).
omawsl_opencode_install_steps() {
  curl -fsSL https://opencode.ai/install | bash
}

# Checks both PATH and ~/.opencode/bin directly (bashrc only adds that dir in a
# new shell, so re-running install in the same shell stays idempotent).
omawsl_install_opencode() {
  omawsl_list_has "${OMAWSL_EDITORS:-}" "opencode" || return 0
  if command -v opencode &>/dev/null || [[ -x "$HOME/.opencode/bin/opencode" ]]; then
    return 0
  fi
  omawsl_opencode_install_steps
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_opencode
fi
