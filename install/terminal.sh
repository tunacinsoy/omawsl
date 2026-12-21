#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# Ordered "script:entrypoint" pipeline. Sourced (not sub-shelled) so failures
# abort immediately and shared state (PATH, apt-update cache) carries across steps.
# libraries.sh must precede mise.sh/select-dev-language.sh (C toolchain for Ruby).
OMAWSL_TERMINAL_PIPELINE=(
  "terminal/required/app-gum.sh:omawsl_install_gum"
  "terminal/identification.sh:omawsl_identification"
  "terminal/a-shell.sh:omawsl_install_shell_config"
  "terminal/apps-terminal.sh:omawsl_install_terminal_apps"
  "terminal/docker.sh:omawsl_docker"
  "terminal/libraries.sh:omawsl_install_libraries"
  "terminal/mise.sh:omawsl_install_mise"
  "terminal/select-dev-language.sh:omawsl_select_dev_language"
  "terminal/cloud-tools.sh:omawsl_cloud_tools"
  "terminal/cloud-clis.sh:omawsl_cloud_clis"
  "terminal/select-dev-storage.sh:omawsl_install_storage"
  "terminal/app-vscode.sh:omawsl_install_vscode"
  "terminal/app-neovim.sh:omawsl_install_neovim"
  "terminal/app-opencode.sh:omawsl_install_opencode"
  "terminal/app-cursor.sh:omawsl_install_cursor"
  "terminal/app-claude-cli.sh:omawsl_install_claude_cli"
  "terminal/app-codex-cli.sh:omawsl_install_codex_cli"
  "terminal/app-gh-copilot.sh:omawsl_install_gh_copilot"
  "terminal/app-antigravity-cli.sh:omawsl_install_antigravity_cli"
  "terminal/app-herdr.sh:omawsl_install_herdr"
)

omawsl_run_terminal_scripts() {
  local entry script fn
  for entry in "${OMAWSL_TERMINAL_PIPELINE[@]}"; do
    script="${entry%%:*}"
    fn="${entry#*:}"
    echo "omawsl: running $script"
    # shellcheck source=/dev/null
    source "$OMAWSL_ROOT_DIR/install/$script"
    "$fn"
  done
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_run_terminal_scripts
fi
