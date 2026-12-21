#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=items.sh
source "$OMAWSL_ROOT_DIR/bin/omawsl-sub/items.sh"

# Standalone item uninstallers ("script:function", invoked with no args).
declare -gA _OMAWSL_UNINSTALLERS=(
  [docker]="docker:omawsl_uninstall_docker"
  [vscode]="app-vscode:omawsl_uninstall_vscode"
  [cursor]="app-cursor:omawsl_uninstall_cursor"
  [neovim]="app-neovim:omawsl_uninstall_neovim"
  [opencode]="app-opencode:omawsl_uninstall_opencode"
  [claude]="app-claude-cli:omawsl_uninstall_claude_cli"
  [codex]="app-codex-cli:omawsl_uninstall_codex_cli"
  [antigravity]="app-antigravity-cli:omawsl_uninstall_antigravity_cli"
  [gh-copilot]="app-gh-copilot:omawsl_uninstall_gh_copilot"
  [herdr]="app-herdr:omawsl_uninstall_herdr"
)

# Category-level uninstallers ("script:function", invoked with the item's label).
declare -gA _OMAWSL_CATEGORY_UNINSTALLERS=(
  [language]="dev-language:omawsl_uninstall_language"
  [cloud]="cloud-clis:omawsl_uninstall_cloud_cli"
  [storage]="storage:omawsl_uninstall_storage"
)

# omawsl_uninstall_dispatch <slug>
omawsl_uninstall_dispatch() {
  local slug="$1" spec script fn

  if [[ -n "${_OMAWSL_UNINSTALLERS[$slug]+x}" ]]; then
    spec="${_OMAWSL_UNINSTALLERS[$slug]}"
    script="${spec%%:*}"
    fn="${spec#*:}"
    # shellcheck source=/dev/null
    source "$OMAWSL_ROOT_DIR/uninstall/$script.sh"
    "$fn"
    return
  fi

  local category=""
  if category="$(omawsl_item_category "$slug")" && [[ -n "${_OMAWSL_CATEGORY_UNINSTALLERS[$category]+x}" ]]; then
    spec="${_OMAWSL_CATEGORY_UNINSTALLERS[$category]}"
    script="${spec%%:*}"
    fn="${spec#*:}"
    # shellcheck source=/dev/null
    source "$OMAWSL_ROOT_DIR/uninstall/$script.sh"
    "$fn" "${OMAWSL_ITEM_LABEL[$slug]}"
    return
  fi

  echo "omawsl: unknown item '$slug'" >&2
  echo "Run 'omawsl install' with no arguments to see the available categories." >&2
  return 1
}

# omawsl_uninstall_deselect <slug>
# Removes the item from its choices.env CSV after a successful uninstall.
omawsl_uninstall_deselect() {
  local slug="$1" category key
  category="$(omawsl_item_category "$slug")" || return 0
  key="${OMAWSL_CATEGORY_CHOICE_KEY[$category]:-}"
  [[ -n "$key" ]] || return 0

  local label="${OMAWSL_ITEM_LABEL[$slug]}" existing
  existing="$(omawsl_load_choice "$key")"
  omawsl_save_choice "$key" "$(omawsl_remove_from_csv "$existing" "$label")"
}

# omawsl_uninstall_command [slug]
omawsl_uninstall_command() {
  local slug="${1:-}"
  if [[ -z "$slug" ]]; then
    echo "Usage: omawsl uninstall <name>" >&2
    return 1
  fi
  omawsl_uninstall_dispatch "$slug" || return
  omawsl_uninstall_deselect "$slug"
}
