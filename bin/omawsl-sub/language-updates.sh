#!/usr/bin/env bash
set -euo pipefail

# The languages omawsl installed with mise, as rows for the `omawsl update`
# picker. Sourced by orphan-tools.sh, which owns the picker and lib.sh/items.sh.
# Terraform is apt-managed, so it isn't here: `sudo apt upgrade` covers it.

declare -gA _OMAWSL_LANGUAGE_TOOL_LABELS=(
  [ruby]="Ruby" [node]="Node.js" [go]="Go" [php]="PHP" [python]="Python"
  [erlang]="Erlang" [elixir]="Elixir" [rust]="Rust" [java]="Java"
)

omawsl_language_tool_label() {
  printf '%s\n' "${_OMAWSL_LANGUAGE_TOOL_LABELS[$1]}"
}

# The mise tools behind the languages the user chose, one per line. Elixir
# brings Erlang, which goes first because Elixir runs on it.
omawsl_language_tools_chosen() {
  local chosen slug
  chosen="$(omawsl_load_choice OMAWSL_LANGUAGES)"
  for slug in "${OMAWSL_SLUGS_LANGUAGE[@]}"; do
    [[ "$slug" != terraform ]] || continue
    omawsl_list_has "$chosen" "${OMAWSL_ITEM_LABEL[$slug]}" || continue
    [[ "$slug" != elixir ]] || printf 'erlang\n'
    printf '%s\n' "$slug"
  done
}

# omawsl_language_tools_check <result_file>
# Writes one "tool<TAB>current<TAB>latest" line per chosen language that is
# installed; latest is empty when it's up to date. Runs from $HOME so a
# project's mise config is never read. Writes no file when mise can't answer.
omawsl_language_tools_check() {
  local result_file="$1" tools installed outdated tool current latest
  tools="$(omawsl_language_tools_chosen)"
  if [[ -z "$tools" ]]; then
    : > "$result_file"
    return 0
  fi

  installed="$(cd "$HOME" && mise ls --current 2>/dev/null </dev/null)" || return 1
  installed="$(awk '!/\(missing\)/ {print $1}' <<< "$installed")"
  outdated="$(cd "$HOME" && mise outdated --json 2>/dev/null </dev/null)" || return 1
  [[ -n "$outdated" ]] || return 1
  # An object keyed by tool name; a list in older mise versions.
  outdated="$(jq -r '
    if type == "object" then to_entries | map(.value + {key})
    elif type == "array" then . else error end
    | .[] | select(.current) | "\(.name // .key)\t\(.current)\t\(.latest // "")"
  ' <<< "$outdated" 2>/dev/null)" || return 1

  local -A currents=() latests=()
  while IFS=$'\t' read -r tool current latest; do
    [[ -n "$tool" && "$current" != "$latest" ]] || continue
    currents["$tool"]="$current"
    latests["$tool"]="$latest"
  done <<< "$outdated"

  while IFS= read -r tool; do
    omawsl_lines_has "$installed" "$tool" || continue
    printf '%s\t%s\t%s\n' "$tool" "${currents[$tool]:-}" "${latests[$tool]:-}"
  done <<< "$tools" > "$result_file.tmp"
  mv "$result_file.tmp" "$result_file"
}

# npm CLIs omawsl keeps inside mise's Node (omawsl_install_npm_cli_wrapper), as
# [bin]="<npm package> <slug to reinstall it with: omawsl install editor ...>".
declare -gA _OMAWSL_NPM_CLIS=(
  [codex]="@openai/codex codex"
  [copilot]="@github/copilot gh-copilot"
  [tree-sitter]="tree-sitter-cli neovim"
)

# omawsl_npm_cli_version <bin> - its version, or nothing if it doesn't run.
omawsl_npm_cli_version() {
  omawsl_extract_semver "$("$1" --version 2>/dev/null </dev/null || true)"
}

# Upgrades Node.js. The npm CLIs above live inside the mise Node that
# `node@lts` resolves to, so when that is the version being replaced they go
# with it. Puts back the versions that were there: a new one is the user's pick.
_omawsl_language_upgrade_node() {
  local bin version package slug
  local -A before=()
  for bin in "${!_OMAWSL_NPM_CLIS[@]}"; do
    [[ -f "$HOME/.local/bin/$bin" ]] || continue
    before["$bin"]="$(omawsl_npm_cli_version "$bin")"
  done

  (cd "$HOME" && mise upgrade node) || return 1

  for bin in "${!before[@]}"; do
    version="${before[$bin]}"
    [[ -n "$version" ]] || continue
    [[ -z "$(omawsl_npm_cli_version "$bin")" ]] || continue
    read -r package slug <<< "${_OMAWSL_NPM_CLIS[$bin]}"
    # The installers skip a CLI whose wrapper exists, hence the rm.
    omawsl_install_npm_cli_wrapper "$package@$version" "$bin" \
      || echo "omawsl: couldn't put $bin back after the Node.js update - run: rm ~/.local/bin/$bin && omawsl install editor $slug" >&2
  done
}

# omawsl_language_tool_apply_update <tool>
omawsl_language_tool_apply_update() {
  local tool="$1" label ok=1
  label="$(omawsl_language_tool_label "$tool")"

  case "$tool" in
    node) _omawsl_language_upgrade_node || ok=0 ;;
    *)    (cd "$HOME" && mise upgrade "$tool") || ok=0 ;;
  esac

  if [[ "$ok" -eq 0 ]]; then
    echo "omawsl: failed to update $label - skipping, continuing with the rest."
    return 0
  fi
  echo "omawsl: updated $label."

  # Gems belong to one Ruby version, so the new one starts without Rails.
  if [[ "$tool" == ruby ]]; then
    (cd "$HOME" && mise exec -- gem install rails --no-document) \
      || echo "omawsl: couldn't install Rails for the new Ruby - run: gem install rails" >&2
  fi
}
