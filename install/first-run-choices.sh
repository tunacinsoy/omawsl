#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=../bin/omawsl-sub/items.sh
source "$OMAWSL_ROOT_DIR/bin/omawsl-sub/items.sh"

omawsl_prompt_single() {
  local header="$1"; shift
  gum choose --header "$header" "$@"
}

# Multi-select with nothing pre-checked; joins lines into CSV in pure bash.
# A cancelled picker (Esc / Ctrl-C) returns gum's non-zero status so the
# caller's `set -e` stops install.sh instead of saving an empty choice.
omawsl_prompt_multi() {
  local header="$1"; shift
  local out line
  local -a picked=()
  out="$(gum choose --no-limit --header "$header" "$@")" || return $?
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -n "$line" ]] && picked+=("$line")
  done <<< "$out"
  omawsl_join_csv "${picked[@]}"
}

omawsl_first_run_choices() {
  local -a editor_labels=() language_labels=() cloud_labels=() storage_labels=()
  omawsl_category_labels editor editor_labels
  omawsl_category_labels language language_labels
  omawsl_category_labels cloud cloud_labels
  omawsl_category_labels storage storage_labels

  OMAWSL_NETWORK_MODE="$(omawsl_prompt_single "Are you on a corporate/restricted network?" \
    "Corporate / restricted network" "Personal / unrestricted")"

  OMAWSL_DOCKER_MODE="$(omawsl_prompt_single "Docker: how should it be set up?" \
    "Docker Engine only, inside WSL (recommended)" "Docker Desktop for Windows")"

  OMAWSL_EDITORS="$(omawsl_prompt_multi "Editors & AI tooling (space to select, enter to confirm)" \
    "${editor_labels[@]}")"

  OMAWSL_LANGUAGES="$(omawsl_prompt_multi "Languages & cloud tools" \
    "${language_labels[@]}")"

  OMAWSL_CLOUD_CLIS="$(omawsl_prompt_multi "Cloud CLIs" \
    "${cloud_labels[@]}")"

  OMAWSL_STORAGE="$(omawsl_prompt_multi "Storage (Docker containers)" \
    "${storage_labels[@]}")"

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
