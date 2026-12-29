#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# predicate
omawsl_language_installed() {
  local installed
  # From $HOME, so a project's own mise config doesn't count.
  installed="$(cd "$HOME" && mise ls --current 2>/dev/null </dev/null)" || return 1
  installed="$(awk '!/\(missing\)/ {print $1}' <<< "$installed")"
  omawsl_lines_has "$installed" "$1"
}

# omawsl_install_language <mise tool>
# Leaves an installed one at its version (and pin): updating is the user's
# choice, made in `omawsl update`.
omawsl_install_language() {
  if omawsl_language_installed "$1"; then
    echo "omawsl: $1 is already installed - to update it, run: omawsl update"
    return 0
  fi
  mise use --global "${1}@latest"
}

# Installs one mise-managed runtime per selection in OMAWSL_LANGUAGES.
# Terraform lives in the same picker but is handled by cloud-tools.sh.
omawsl_select_dev_language() {
  local languages="${OMAWSL_LANGUAGES:-}"

  if omawsl_list_has "$languages" "Ruby on Rails"; then
    omawsl_install_language ruby
    # Use `mise exec` because `mise use --global` does not activate shims in
    # this non-interactive install shell. No version: the global config's Ruby.
    if ! (cd "$HOME" && mise exec -- gem list --installed --exact rails) &>/dev/null; then
      (cd "$HOME" && mise exec -- gem install rails --no-document)
    fi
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
