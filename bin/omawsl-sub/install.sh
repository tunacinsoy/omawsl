#!/usr/bin/env bash
set -euo pipefail

[[ -n "${_OMAWSL_INSTALL_CMD_SOURCED:-}" ]] && return 0
_OMAWSL_INSTALL_CMD_SOURCED=1

_OMAWSL_INSTALL_SUB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OMAWSL_ROOT_DIR="$(cd "$_OMAWSL_INSTALL_SUB_DIR/../.." && pwd)"
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=items.sh
source "$_OMAWSL_INSTALL_SUB_DIR/items.sh"

# Ordered editor installer specs: "<script>:<function>:<display_label>".
declare -ga _OMAWSL_EDITOR_INSTALLERS=(
  "app-vscode:omawsl_install_vscode:VS Code"
  "app-neovim:omawsl_install_neovim:Neovim"
  "app-opencode:omawsl_install_opencode:opencode"
  "app-cursor:omawsl_install_cursor:Cursor"
  "app-claude-cli:omawsl_install_claude_cli:Claude Code CLI"
  "app-codex-cli:omawsl_install_codex_cli:Codex CLI"
  "app-gh-copilot:omawsl_install_gh_copilot:GitHub Copilot CLI"
  "app-antigravity-cli:omawsl_install_antigravity_cli:Antigravity CLI"
)

# omawsl_install_prompt_multi <header> <preselected_csv> <options...>
omawsl_install_prompt_multi() {
  local header="$1" preselected="$2"; shift 2
  gum choose --no-limit --selected "$preselected" --header "$header" "$@" | paste -sd, -
}

# omawsl_install_apply_language <picked_labels_csv> <existing_labels_csv>
omawsl_install_apply_language() {
  local picked="$1" existing="$2"
  local merged
  merged="$(omawsl_merge_csv "$existing" "$picked")"
  export OMAWSL_LANGUAGES="$merged"
  omawsl_save_choice OMAWSL_LANGUAGES "$merged"
  # shellcheck source=/dev/null
  source "$OMAWSL_ROOT_DIR/install/terminal/select-dev-language.sh"
  # shellcheck source=/dev/null
  source "$OMAWSL_ROOT_DIR/install/terminal/cloud-tools.sh"
  omawsl_select_dev_language
  omawsl_cloud_tools
}

# omawsl_install_apply_editor <picked_labels_csv> <existing_labels_csv>
omawsl_install_apply_editor() {
  local picked="$1" existing="$2"
  local merged
  merged="$(omawsl_merge_csv "$existing" "$picked")"
  omawsl_save_choice OMAWSL_EDITORS "$merged"

  # Expose only this run's picks to the installers so installing one editor
  # does not re-run previously installed editors (issue #16).
  export OMAWSL_EDITORS="$picked"

  local spec script fn label
  for spec in "${_OMAWSL_EDITOR_INSTALLERS[@]}"; do
    IFS=':' read -r script fn label <<< "$spec"
    # shellcheck source=/dev/null
    source "$OMAWSL_ROOT_DIR/install/terminal/$script.sh"
  done

  # Isolate each editor install so one failure cannot abort the remaining picks.
  for spec in "${_OMAWSL_EDITOR_INSTALLERS[@]}"; do
    IFS=':' read -r script fn label <<< "$spec"
    "$fn" || printf 'omawsl: failed to install %s - skipping, continuing with the rest.\n' "$label" >&2
  done
}

# omawsl_install_apply_storage <picked_labels_csv> <existing_labels_csv>
omawsl_install_apply_storage() {
  local picked="$1" existing="$2"
  local merged
  merged="$(omawsl_merge_csv "$existing" "$picked")"
  export OMAWSL_STORAGE="$merged"
  omawsl_save_choice OMAWSL_STORAGE "$merged"
  # shellcheck source=/dev/null
  source "$OMAWSL_ROOT_DIR/install/terminal/select-dev-storage.sh"
  omawsl_install_storage
}

# omawsl_install_apply_cloud <picked_labels_csv> <existing_labels_csv>
omawsl_install_apply_cloud() {
  local picked="$1" existing="$2"
  local merged
  merged="$(omawsl_merge_csv "$existing" "$picked")"
  export OMAWSL_CLOUD_CLIS="$merged"
  omawsl_save_choice OMAWSL_CLOUD_CLIS "$merged"
  # shellcheck source=/dev/null
  source "$OMAWSL_ROOT_DIR/install/terminal/cloud-clis.sh"
  omawsl_cloud_clis
}

# _omawsl_install_category_prompt <category> <header> <apply_fn>
_omawsl_install_category_prompt() {
  local category="$1" header="$2" apply_fn="$3"
  local choices_key existing picked slug
  choices_key="$(omawsl_item_choices_key "$category")"
  existing="$(omawsl_load_choice "$choices_key")"

  local -a labels=()
  while IFS= read -r slug; do
    labels+=("$(omawsl_item_label "$slug")")
  done < <(omawsl_item_slugs "$category")

  picked="$(omawsl_install_prompt_multi "$header" "$existing" "${labels[@]}")" || picked=""
  "$apply_fn" "$picked" "$existing"
}

omawsl_install_category_language() {
  _omawsl_install_category_prompt language \
    "Languages & cloud tools (already-installed items are pre-checked)" \
    omawsl_install_apply_language
}

omawsl_install_category_editor() {
  _omawsl_install_category_prompt editor \
    "Editors & AI tooling (already-installed items are pre-checked)" \
    omawsl_install_apply_editor
}

omawsl_install_category_storage() {
  _omawsl_install_category_prompt storage \
    "Storage (already-installed items are pre-checked)" \
    omawsl_install_apply_storage
}

omawsl_install_category_cloud() {
  _omawsl_install_category_prompt cloud \
    "Cloud CLIs (already-installed items are pre-checked)" \
    omawsl_install_apply_cloud
}

# omawsl_install_direct <category> <slug>
omawsl_install_direct() {
  local category="$1" slug="$2"
  local item_category
  if ! item_category="$(omawsl_item_category "$slug")"; then
    printf "omawsl: unknown item '%s'\n" "$slug" >&2
    return 1
  fi
  if [[ "$item_category" != "$category" ]]; then
    printf "omawsl: '%s' isn't in the '%s' category (it's '%s')\n" "$slug" "$category" "$item_category" >&2
    return 1
  fi

  local label choices_key existing
  label="$(omawsl_item_label "$slug")"
  choices_key="$(omawsl_item_choices_key "$category")"
  existing="$(omawsl_load_choice "$choices_key")"

  "omawsl_install_apply_${category}" "$label" "$existing"
}

# omawsl_install_interactive
omawsl_install_interactive() {
  local category
  category="$(gum choose --header "What do you want to add?" \
    "Language/tool" "Cloud CLIs" "Editors & AI tooling" "Storage")" || category=""
  [[ -n "$category" ]] || return 0
  case "$category" in
    "Language/tool")        omawsl_install_category_language ;;
    "Cloud CLIs")           omawsl_install_category_cloud ;;
    "Editors & AI tooling") omawsl_install_category_editor ;;
    "Storage")              omawsl_install_category_storage ;;
  esac
}

# omawsl_install_command [category] [item]
omawsl_install_command() {
  local category="${1:-}" item="${2:-}"

  if [[ -z "$category" ]]; then
    omawsl_install_interactive
    return
  fi

  if [[ -z "$item" ]]; then
    echo "Usage: omawsl install [category] [item]" >&2
    echo "Categories: language, cloud, editor, storage" >&2
    return 1
  fi

  case "$category" in
    language|cloud|editor|storage) omawsl_install_direct "$category" "$item" ;;
    *)
      printf "omawsl: unknown category '%s' (expected language, cloud, editor, or storage)\n" "$category" >&2
      return 1
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_command "$@"
fi
