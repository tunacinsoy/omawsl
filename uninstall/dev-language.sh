#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

omawsl_uninstall_mise_tool() {
  local mise_tool="$1" label="$2"
  if ! command -v mise &>/dev/null; then
    echo "omawsl: mise isn't installed - nothing to remove for $mise_tool."
    return 0
  fi
  mise unuse --global "${mise_tool}@latest"
  echo "omawsl: $label removed."
}

omawsl_uninstall_terraform() {
  local apt_sources_file="${1:-${OMAWSL_TERRAFORM_APT_SOURCES_FILE:-/etc/apt/sources.list.d/hashicorp.list}}"
  local keyrings_dir="${2:-${OMAWSL_TERRAFORM_APT_KEYRINGS_DIR:-/etc/apt/keyrings}}"
  omawsl_uninstall_apt_repo_package \
    "Terraform" terraform terraform "$apt_sources_file" "$keyrings_dir/hashicorp.gpg"
}

omawsl_uninstall_language() {
  case "$1" in
    "Ruby on Rails") omawsl_uninstall_mise_tool ruby "Ruby on Rails" ;;
    "Node.js")       omawsl_uninstall_mise_tool node "Node.js" ;;
    "Go")            omawsl_uninstall_mise_tool go "Go" ;;
    "PHP")           omawsl_uninstall_mise_tool php "PHP" ;;
    "Python")        omawsl_uninstall_mise_tool python "Python" ;;
    "Elixir")
      omawsl_uninstall_mise_tool elixir "Elixir"
      # Erlang is only installed as Elixir's compiler dependency.
      omawsl_uninstall_mise_tool erlang "Erlang"
      ;;
    "Rust")          omawsl_uninstall_mise_tool rust "Rust" ;;
    "Java")          omawsl_uninstall_mise_tool java "Java" ;;
    "Terraform")     omawsl_uninstall_terraform ;;
    *)
      echo "omawsl: unknown language/tool '$1'" >&2
      return 1
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_uninstall_language "$@"
fi
