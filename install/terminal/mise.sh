#!/usr/bin/env bash
set -euo pipefail

# Installs mise (https://mise.jdx.dev) idempotently and adds ~/.local/bin to
# PATH immediately so subsequent sourced pipeline scripts find it.
omawsl_install_mise() {
  [[ ":$PATH:" == *":$HOME/.local/bin:"* ]] || export PATH="$HOME/.local/bin:$PATH"
  command -v mise &>/dev/null && return 0
  curl -fsSL https://mise.run | sh
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_mise
fi
