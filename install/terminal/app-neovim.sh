#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# Installs a modern tree-sitter-cli via mise Node (Ubuntu Noble's apt 0.20.8
# lacks the `build` subcommand LazyVim's nvim-treesitter requires, issue #17).
# Guards on our ~/.local/bin wrapper specifically so an older apt binary on
# PATH doesn't mask the install.
omawsl_install_treesitter_cli() {
  [[ -x "$HOME/.local/bin/tree-sitter" ]] && return 0
  omawsl_install_npm_cli_wrapper tree-sitter-cli tree-sitter
}

omawsl_install_neovim() {
  omawsl_list_has "${OMAWSL_EDITORS:-}" "Neovim" || return 0

  omawsl_apt_update_once
  sudo apt-get install -y neovim

  if [[ ! -d "$HOME/.config/nvim" ]]; then
    git clone https://github.com/LazyVim/starter "$HOME/.config/nvim"
    rm -rf "$HOME/.config/nvim/.git"
  fi

  omawsl_install_treesitter_cli
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_neovim
fi
