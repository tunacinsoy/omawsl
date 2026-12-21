#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

omawsl_default_full_name() {
  local entry gecos
  entry="$(getent passwd "${USER:-$(id -un)}" 2>/dev/null || true)"
  [[ -n "$entry" ]] || return 0
  IFS=':' read -r _ _ _ _ gecos _ <<< "$entry"
  printf '%s\n' "${gecos%%,*}"
}

# Always prompts for git identity at first run, pre-filled from passwd/git config.
omawsl_identification() {
  local default_name default_email
  default_name="$(omawsl_default_full_name)"
  default_email="$(git config --global user.email 2>/dev/null || true)"

  OMAWSL_USER_NAME="$(gum input --header "Full name (for git commits)" --value "$default_name")"
  OMAWSL_USER_EMAIL="$(gum input --header "Email (for git commits)" --value "$default_email")"

  export OMAWSL_USER_NAME OMAWSL_USER_EMAIL

  git config --global user.name "$OMAWSL_USER_NAME"
  git config --global user.email "$OMAWSL_USER_EMAIL"

  omawsl_save_choices \
    OMAWSL_USER_NAME "$OMAWSL_USER_NAME" \
    OMAWSL_USER_EMAIL "$OMAWSL_USER_EMAIL"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_identification
fi
