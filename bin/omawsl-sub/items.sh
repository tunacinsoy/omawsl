#!/usr/bin/env bash
# Shared slug <-> category/label/choices-key registry used by install,
# uninstall, and doctor so item metadata stays in one single place.

[[ -n "${_OMAWSL_ITEMS_SOURCED:-}" ]] && return 0
_OMAWSL_ITEMS_SOURCED=1

declare -gA _OMAWSL_ITEM_CATEGORY=(
  [ruby]=language      [node]=language      [go]=language
  [php]=language       [python]=language    [elixir]=language
  [rust]=language      [java]=language      [terraform]=language
  [azure]=cloud        [aws]=cloud          [gcp]=cloud
  [vscode]=editor      [neovim]=editor      [opencode]=editor
  [cursor]=editor      [claude]=editor      [codex]=editor
  [gh-copilot]=editor  [antigravity]=editor
  [mysql]=storage      [redis]=storage      [postgresql]=storage
  [docker]=docker
)

declare -gA _OMAWSL_ITEM_LABEL=(
  [ruby]="Ruby on Rails"
  [node]="Node.js"
  [go]="Go"
  [php]="PHP"
  [python]="Python"
  [elixir]="Elixir"
  [rust]="Rust"
  [java]="Java"
  [terraform]="Terraform"
  [azure]="Azure CLI"
  [aws]="AWS CLI"
  [gcp]="GCP CLI"
  [vscode]="VS Code"
  [neovim]="Neovim"
  [opencode]="opencode"
  [cursor]="Cursor"
  [claude]="Claude Code CLI"
  [codex]="Codex CLI"
  [gh-copilot]="GitHub Copilot CLI"
  [antigravity]="Antigravity CLI"
  [mysql]="MySQL"
  [redis]="Redis"
  [postgresql]="PostgreSQL"
)

declare -gA _OMAWSL_CATEGORY_CHOICES_KEY=(
  [language]=OMAWSL_LANGUAGES
  [cloud]=OMAWSL_CLOUD_CLIS
  [editor]=OMAWSL_EDITORS
  [storage]=OMAWSL_STORAGE
)

# Picker order per category (matches install/first-run-choices.sh).
declare -ga _OMAWSL_SLUGS_LANGUAGE=(ruby node go php python elixir rust java terraform)
declare -ga _OMAWSL_SLUGS_CLOUD=(azure aws gcp)
declare -ga _OMAWSL_SLUGS_EDITOR=(vscode neovim opencode cursor claude codex gh-copilot antigravity)
declare -ga _OMAWSL_SLUGS_STORAGE=(mysql redis postgresql)

# omawsl_item_category <slug>
omawsl_item_category() {
  local slug="${1:-}"
  [[ -n "$slug" ]] || return 1
  local cat="${_OMAWSL_ITEM_CATEGORY[$slug]:-}"
  [[ -n "$cat" ]] || return 1
  printf '%s\n' "$cat"
}

# omawsl_item_label <slug>
omawsl_item_label() {
  local slug="${1:-}"
  [[ -n "$slug" ]] || return 1
  local label="${_OMAWSL_ITEM_LABEL[$slug]:-}"
  [[ -n "$label" ]] || return 1
  printf '%s\n' "$label"
}

# omawsl_item_choices_key <category>
omawsl_item_choices_key() {
  local category="${1:-}"
  [[ -n "$category" ]] || return 1
  local key="${_OMAWSL_CATEGORY_CHOICES_KEY[$category]:-}"
  [[ -n "$key" ]] || return 1
  printf '%s\n' "$key"
}

# omawsl_item_slugs <category>
omawsl_item_slugs() {
  case "$1" in
    language) printf '%s\n' "${_OMAWSL_SLUGS_LANGUAGE[@]}" ;;
    cloud)    printf '%s\n' "${_OMAWSL_SLUGS_CLOUD[@]}" ;;
    editor)   printf '%s\n' "${_OMAWSL_SLUGS_EDITOR[@]}" ;;
    storage)  printf '%s\n' "${_OMAWSL_SLUGS_STORAGE[@]}" ;;
    *) return 1 ;;
  esac
}
