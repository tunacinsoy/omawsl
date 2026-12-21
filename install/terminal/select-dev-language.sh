#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

omawsl_install_language() {
  mise use --global "${1}@latest"
}

# Installs one mise-managed runtime per selection in OMAWSL_LANGUAGES.
# Terraform lives in the same picker but is handled by cloud-tools.sh.
omawsl_select_dev_language() {
  local languages="${OMAWSL_LANGUAGES:-}"

  if omawsl_list_has "$languages" "Ruby on Rails"; then
    omawsl_install_language ruby
    # Use `mise exec` because `mise use --global` does not activate shims in
    # this non-interactive install shell.
    mise exec ruby@latest -- gem install rails --no-document
  fi

  local entry label tool
  for entry in \
    "Node.js:node" \
    "Go:go" \
    "PHP:php" \
    "Python:python"; do
    label="${entry%%:*}"
    tool="${entry#*:}"
    omawsl_list_has "$languages" "$label" && omawsl_install_language "$tool"
  done

  if omawsl_list_has "$languages" "Elixir"; then
    # Elixir requires Erlang on PATH during post-install.
    omawsl_install_language erlang
    omawsl_install_language elixir
  fi

  omawsl_list_has "$languages" "Rust" && omawsl_install_language rust
  omawsl_list_has "$languages" "Java" && omawsl_install_language java
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_select_dev_language
fi
