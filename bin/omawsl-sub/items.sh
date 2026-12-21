#!/usr/bin/env bash
# Single source of truth for all installable, uninstallable, and doctor-tracked
# items. Reused by install.sh, uninstall.sh, doctor.sh, and orphan-tools.sh.

[[ -n "${_OMAWSL_ITEMS_LOADED:-}" ]] && return 0
_OMAWSL_ITEMS_LOADED=1

# Ordered slug lists per category (matches first-run-choices.sh picker order).
declare -ga OMAWSL_SLUGS_LANGUAGE=(ruby node go php python elixir rust java terraform)
declare -ga OMAWSL_SLUGS_CLOUD=(azure aws gcp)
declare -ga OMAWSL_SLUGS_EDITOR=(vscode neovim opencode cursor claude codex gh-copilot antigravity)
declare -ga OMAWSL_SLUGS_STORAGE=(mysql redis postgresql)

declare -gA OMAWSL_ITEM_CATEGORY=(
  [ruby]=language [node]=language [go]=language [php]=language
  [python]=language [elixir]=language [rust]=language [java]=language
  [terraform]=language
  [azure]=cloud [aws]=cloud [gcp]=cloud
  [vscode]=editor [neovim]=editor [opencode]=editor [cursor]=editor
  [claude]=editor [codex]=editor [gh-copilot]=editor [antigravity]=editor
  [mysql]=storage [redis]=storage [postgresql]=storage
  [docker]=docker
)

declare -gA OMAWSL_ITEM_LABEL=(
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

declare -gA OMAWSL_CATEGORY_CHOICE_KEY=(
  [language]=OMAWSL_LANGUAGES
  [cloud]=OMAWSL_CLOUD_CLIS
  [editor]=OMAWSL_EDITORS
  [storage]=OMAWSL_STORAGE
)

# omawsl_item_category <slug>
omawsl_item_category() {
  [[ -n "${OMAWSL_ITEM_CATEGORY[$1]+x}" ]] || return 1
  printf '%s\n' "${OMAWSL_ITEM_CATEGORY[$1]}"
}

# omawsl_item_label <slug>
omawsl_item_label() {
  [[ -n "${OMAWSL_ITEM_LABEL[$1]+x}" ]] || return 1
  printf '%s\n' "${OMAWSL_ITEM_LABEL[$1]}"
}

# omawsl_item_slugs <category>
omawsl_item_slugs() {
  case "$1" in
    language) printf '%s\n' "${OMAWSL_SLUGS_LANGUAGE[@]}" ;;
    cloud)    printf '%s\n' "${OMAWSL_SLUGS_CLOUD[@]}" ;;
    editor)   printf '%s\n' "${OMAWSL_SLUGS_EDITOR[@]}" ;;
    storage)  printf '%s\n' "${OMAWSL_SLUGS_STORAGE[@]}" ;;
    *) return 1 ;;
  esac
}
