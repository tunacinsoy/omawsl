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

# Editor slug -> "script:function" dispatch table for lazy, isolated installs.
declare -gA _OMAWSL_EDITOR_INSTALLERS=(
  [vscode]="app-vscode:omawsl_install_vscode"
  [neovim]="app-neovim:omawsl_install_neovim"
  [opencode]="app-opencode:omawsl_install_opencode"
  [cursor]="app-cursor:omawsl_install_cursor"
  [claude]="app-claude-cli:omawsl_install_claude_cli"
  [codex]="app-codex-cli:omawsl_install_codex_cli"
  [gh-copilot]="app-gh-copilot:omawsl_install_gh_copilot"
  [antigravity]="app-antigravity-cli:omawsl_install_antigravity_cli"
)

# omawsl_install_prompt_multi <header> <preselected_csv> <options...>
omawsl_install_prompt_multi() {
  local header="$1" preselected="$2"; shift 2
  local out line
  local -a lines=()
  out="$(gum choose --no-limit --selected "$preselected" --header "$header" "$@")" || out=""
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -n "$line" ]] && lines+=("$line")
  done <<< "$out"
  omawsl_join_csv "${lines[@]}"
}

# Only passes this run's picks on, so installing one language never touches
# the ones picked before, while still saving the merged list.
omawsl_install_apply_language() {
  local picked="$1" existing="$2" merged
  merged="$(omawsl_merge_csv "$existing" "$picked")"
  export OMAWSL_LANGUAGES="$picked"
  omawsl_save_choice OMAWSL_LANGUAGES "$merged"
  # shellcheck source=/dev/null
  source "$OMAWSL_ROOT_DIR/install/terminal/select-dev-language.sh"
  # shellcheck source=/dev/null
  source "$OMAWSL_ROOT_DIR/install/terminal/cloud-tools.sh"
  omawsl_select_dev_language
  omawsl_cloud_tools
}

# Only passes this run's picks to the installers so installing one editor never
# re-runs previously picked editors, while still saving the merged list.
omawsl_install_apply_editor() {
  local picked="$1" existing="$2" merged
  merged="$(omawsl_merge_csv "$existing" "$picked")"
  omawsl_save_choice OMAWSL_EDITORS "$merged"
  export OMAWSL_EDITORS="$picked"

  local slug label spec script fn
  for slug in "${OMAWSL_SLUGS_EDITOR[@]}"; do
    label="${OMAWSL_ITEM_LABEL[$slug]}"
    omawsl_list_has "$picked" "$label" || continue
    spec="${_OMAWSL_EDITOR_INSTALLERS[$slug]}"
    script="${spec%%:*}"
    fn="${spec#*:}"
    # shellcheck source=/dev/null
    source "$OMAWSL_ROOT_DIR/install/terminal/$script.sh"
    "$fn" || echo "omawsl: failed to install $label - skipping, continuing with the rest." >&2
  done
}

omawsl_install_apply_storage() {
  local picked="$1" existing="$2" merged
  merged="$(omawsl_merge_csv "$existing" "$picked")"
  export OMAWSL_STORAGE="$merged"
  omawsl_save_choice OMAWSL_STORAGE "$merged"
  # shellcheck source=/dev/null
  source "$OMAWSL_ROOT_DIR/install/terminal/select-dev-storage.sh"
  omawsl_install_storage
}

omawsl_install_apply_cloud() {
  local picked="$1" existing="$2" merged
  merged="$(omawsl_merge_csv "$existing" "$picked")"
  export OMAWSL_CLOUD_CLIS="$merged"
  omawsl_save_choice OMAWSL_CLOUD_CLIS "$merged"
  # shellcheck source=/dev/null
  source "$OMAWSL_ROOT_DIR/install/terminal/cloud-clis.sh"
  omawsl_cloud_clis
}

# omawsl_install_category <category> <header>
omawsl_install_category() {
  local category="$1" header="$2"
  local choice_key="${OMAWSL_CATEGORY_CHOICE_KEY[$category]}"
  local existing; existing="$(omawsl_load_choice "$choice_key")"

  local -a labels=()
  omawsl_category_labels "$category" labels

  local picked
  picked="$(omawsl_install_prompt_multi "$header" "$existing" "${labels[@]}")" || picked=""
  "omawsl_install_apply_$category" "$picked" "$existing"
}

omawsl_install_category_language() { omawsl_install_category language "Languages & cloud tools (already-installed items are pre-checked)"; }
omawsl_install_category_editor()   { omawsl_install_category editor   "Editors & AI tooling (already-installed items are pre-checked)"; }
omawsl_install_category_storage()  { omawsl_install_category storage  "Storage (already-installed items are pre-checked)"; }
omawsl_install_category_cloud()    { omawsl_install_category cloud    "Cloud CLIs (already-installed items are pre-checked)"; }

omawsl_install_direct() {
  local category="$1" slug="$2" item_category
  if ! item_category="$(omawsl_item_category "$slug")"; then
    echo "omawsl: unknown item '$slug'" >&2
    return 1
  fi
  if [[ "$item_category" != "$category" ]]; then
    echo "omawsl: '$slug' isn't in the '$category' category (it's '$item_category')" >&2
    return 1
  fi

  local label="${OMAWSL_ITEM_LABEL[$slug]}"
  local existing; existing="$(omawsl_load_choice "${OMAWSL_CATEGORY_CHOICE_KEY[$category]}")"
  "omawsl_install_apply_$category" "$label" "$existing"
}

omawsl_install_interactive() {
  local category
  category="$(gum choose --header "What do you want to add?" "Language/tool" "Cloud CLIs" "Editors & AI tooling" "Storage")" || category=""
  [[ -n "$category" ]] || return 0
  case "$category" in
    "Language/tool")        omawsl_install_category_language ;;
    "Cloud CLIs")           omawsl_install_category_cloud ;;
    "Editors & AI tooling") omawsl_install_category_editor ;;
    "Storage")              omawsl_install_category_storage ;;
  esac
}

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
      echo "omawsl: unknown category '$category' (expected language, cloud, editor, or storage)" >&2
      return 1
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_command "$@"
fi
