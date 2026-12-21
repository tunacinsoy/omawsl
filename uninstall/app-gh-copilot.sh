#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# Sweeps @github/copilot across every installed mise Node version (issue #16),
# removes the wrapper and deprecated gh extension, updates choices.env, and
# flags any third-party `copilot` still on PATH.
omawsl_uninstall_gh_copilot() {
  if command -v mise &>/dev/null; then
    local _tool version
    while read -r _tool version _ || [[ -n "${version:-}" ]]; do
      [[ -n "${version:-}" ]] || continue
      mise exec "node@$version" -- npm uninstall -g @github/copilot || true
      version=""
    done < <(mise ls --installed node --no-header 2>/dev/null || true)
  fi
  rm -f "$HOME/.local/bin/copilot"

  omawsl_gh_copilot_remove_old_extension

  local editors
  editors="$(omawsl_load_choice OMAWSL_EDITORS)"
  omawsl_save_choice OMAWSL_EDITORS "$(omawsl_remove_from_csv "$editors" "GitHub Copilot CLI")"

  hash -r
  local leftover path
  leftover="$(type -ap copilot 2>/dev/null || true)"
  if [[ -n "$leftover" ]]; then
    echo "omawsl: removed omawsl's GitHub Copilot CLI, but another \`copilot\` that omawsl didn't install is still on PATH:"
    while IFS= read -r path; do echo "  $path"; done <<< "$leftover"
    return 0
  fi
  echo "omawsl: GitHub Copilot CLI removed."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_uninstall_gh_copilot
fi
