#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

omawsl_prompt_single() {
  local header="$1"; shift
  gum choose --header "$header" "$@"
}

# Multi-select with nothing pre-checked by default; joins lines into CSV.
omawsl_prompt_multi() {
  local header="$1"; shift
  gum choose --no-limit --header "$header" "$@" | paste -sd, -
}

omawsl_first_run_choices() {
  OMAWSL_NETWORK_MODE="$(omawsl_prompt_single "Are you on a corporate/restricted network?" \
    "Corporate / restricted network" "Personal / unrestricted")"

  OMAWSL_DOCKER_MODE="$(omawsl_prompt_single "Docker: how should it be set up?" \
    "Docker Engine only, inside WSL (recommended)" "Docker Desktop for Windows")"

  OMAWSL_EDITORS="$(omawsl_prompt_multi "Editors & AI tooling (space to select, enter to confirm)" \
    "VS Code" "Neovim" "opencode" "Cursor" \
    "Claude Code CLI" "Codex CLI" "GitHub Copilot CLI" "Antigravity CLI")"

  OMAWSL_LANGUAGES="$(omawsl_prompt_multi "Languages & cloud tools" \
    "Ruby on Rails" "Node.js" "Go" "PHP" "Python" "Elixir" "Rust" "Java" \
    "Terraform")"

  OMAWSL_CLOUD_CLIS="$(omawsl_prompt_multi "Cloud CLIs" \
    "Azure CLI" "AWS CLI" "GCP CLI")"

  OMAWSL_STORAGE="$(omawsl_prompt_multi "Storage (Docker containers)" \
    "MySQL" "Redis" "PostgreSQL")"

  OMAWSL_FONT_MODE="$(omawsl_prompt_single "Which font did you set up in Windows Terminal? (docs/windows-setup.md#fonts)" \
    "Nerd Font (enhanced)" "Cascadia Mono (zero install)")"

  OMAWSL_MULTIPLEXER="$(omawsl_multiplexer_slug "$(omawsl_prompt_single "Terminal multiplexer - what should every new terminal open?" \
    "$OMAWSL_MULTIPLEXER_LABEL_ZELLIJ" "$OMAWSL_MULTIPLEXER_LABEL_HERDR")")"

  OMAWSL_HERDR_NOTIFICATIONS=""
  if [[ "$OMAWSL_MULTIPLEXER" == herdr ]]; then
    OMAWSL_HERDR_NOTIFICATIONS="$(omawsl_herdr_notifications_slug "$(omawsl_prompt_single "Herdr: how should it tell you an agent finished or needs input?" \
      "$OMAWSL_HERDR_NOTIFY_LABEL_SOUND" "$OMAWSL_HERDR_NOTIFY_LABEL_OFF")")"
  fi

  export OMAWSL_NETWORK_MODE OMAWSL_DOCKER_MODE OMAWSL_EDITORS OMAWSL_LANGUAGES \
    OMAWSL_CLOUD_CLIS OMAWSL_STORAGE OMAWSL_FONT_MODE OMAWSL_MULTIPLEXER OMAWSL_HERDR_NOTIFICATIONS

  local -a pairs=(
    OMAWSL_NETWORK_MODE "$OMAWSL_NETWORK_MODE"
    OMAWSL_DOCKER_MODE "$OMAWSL_DOCKER_MODE"
    OMAWSL_EDITORS "$OMAWSL_EDITORS"
    OMAWSL_LANGUAGES "$OMAWSL_LANGUAGES"
    OMAWSL_CLOUD_CLIS "$OMAWSL_CLOUD_CLIS"
    OMAWSL_STORAGE "$OMAWSL_STORAGE"
    OMAWSL_FONT_MODE "$OMAWSL_FONT_MODE"
    OMAWSL_MULTIPLEXER "$OMAWSL_MULTIPLEXER"
  )
  [[ -n "$OMAWSL_HERDR_NOTIFICATIONS" ]] && pairs+=(OMAWSL_HERDR_NOTIFICATIONS "$OMAWSL_HERDR_NOTIFICATIONS")

  omawsl_save_choices "${pairs[@]}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_first_run_choices
fi
