#!/usr/bin/env bash
set -euo pipefail

[[ -n "${_OMAWSL_UNINSTALL_CMD_SOURCED:-}" ]] && return 0
_OMAWSL_UNINSTALL_CMD_SOURCED=1

_OMAWSL_UNINSTALL_SUB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OMAWSL_ROOT_DIR="$(cd "$_OMAWSL_UNINSTALL_SUB_DIR/../.." && pwd)"
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=items.sh
source "$_OMAWSL_UNINSTALL_SUB_DIR/items.sh"

# Dispatch table: slug -> "<uninstall_script>:<function>:<pass_label_flag>".
declare -gA _OMAWSL_UNINSTALL_SPEC=(
  [ruby]="dev-language.sh:omawsl_uninstall_language:1"
  [node]="dev-language.sh:omawsl_uninstall_language:1"
  [go]="dev-language.sh:omawsl_uninstall_language:1"
  [php]="dev-language.sh:omawsl_uninstall_language:1"
  [python]="dev-language.sh:omawsl_uninstall_language:1"
  [elixir]="dev-language.sh:omawsl_uninstall_language:1"
  [rust]="dev-language.sh:omawsl_uninstall_language:1"
  [java]="dev-language.sh:omawsl_uninstall_language:1"
  [terraform]="dev-language.sh:omawsl_uninstall_language:1"
  [azure]="cloud-clis.sh:omawsl_uninstall_cloud_cli:1"
  [aws]="cloud-clis.sh:omawsl_uninstall_cloud_cli:1"
  [gcp]="cloud-clis.sh:omawsl_uninstall_cloud_cli:1"
  [mysql]="storage.sh:omawsl_uninstall_storage:1"
  [redis]="storage.sh:omawsl_uninstall_storage:1"
  [postgresql]="storage.sh:omawsl_uninstall_storage:1"
  [docker]="docker.sh:omawsl_uninstall_docker:0"
  [vscode]="app-vscode.sh:omawsl_uninstall_vscode:0"
  [cursor]="app-cursor.sh:omawsl_uninstall_cursor:0"
  [neovim]="app-neovim.sh:omawsl_uninstall_neovim:0"
  [opencode]="app-opencode.sh:omawsl_uninstall_opencode:0"
  [claude]="app-claude-cli.sh:omawsl_uninstall_claude_cli:0"
  [codex]="app-codex-cli.sh:omawsl_uninstall_codex_cli:0"
  [antigravity]="app-antigravity-cli.sh:omawsl_uninstall_antigravity_cli:0"
  [gh-copilot]="app-gh-copilot.sh:omawsl_uninstall_gh_copilot:0"
  [herdr]="app-herdr.sh:omawsl_uninstall_herdr:0"
)

# omawsl_uninstall_dispatch <slug>
omawsl_uninstall_dispatch() {
  local slug="${1:-}"
  local spec=""
  [[ -n "$slug" ]] && spec="${_OMAWSL_UNINSTALL_SPEC[$slug]:-}"
  if [[ -z "$spec" ]]; then
    printf "omawsl: unknown item '%s'\n" "$slug" >&2
    echo "Run 'omawsl install' with no arguments to see the available categories." >&2
    return 1
  fi

  local script fn pass_label
  IFS=':' read -r script fn pass_label <<< "$spec"
  # shellcheck source=/dev/null
  source "$OMAWSL_ROOT_DIR/uninstall/$script"

  if [[ "$pass_label" -eq 1 ]]; then
    "$fn" "$(omawsl_item_label "$slug")"
  else
    "$fn"
  fi
}

# omawsl_uninstall_deselect <slug>
# Removes a successfully uninstalled item from its choices.env list.
omawsl_uninstall_deselect() {
  local slug="$1"
  local category key
  category="$(omawsl_item_category "$slug")" || return 0
  key="$(omawsl_item_choices_key "$category")" || return 0

  local label existing
  label="$(omawsl_item_label "$slug")"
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
  omawsl_uninstall_dispatch "$slug"
  omawsl_uninstall_deselect "$slug"
}
