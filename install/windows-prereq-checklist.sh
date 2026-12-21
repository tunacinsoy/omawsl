#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# Prints pending Windows-side prerequisites for what was selected.
omawsl_windows_checklist_items() {
  if [[ "${OMAWSL_DOCKER_MODE:-}" == "Docker Desktop for Windows" ]] && ! omawsl_docker_reachable; then
    echo "  - Docker Desktop - docs/windows-setup.md#docker-desktop (install it, enable WSL integration for this distro, verify 'docker' is reachable)"
  fi

  if omawsl_list_has "${OMAWSL_EDITORS:-}" "VS Code" && ! omawsl_code_reachable; then
    echo "  - VS Code - docs/windows-setup.md#vscode (install it, enable the WSL extension, verify 'code' is on PATH)"
  fi

  if omawsl_list_has "${OMAWSL_EDITORS:-}" "Cursor" && ! omawsl_cursor_reachable; then
    echo "  - Cursor - docs/windows-setup.md#cursor (install it, connect to this WSL distro once, verify 'cursor' is on PATH)"
  fi
}

omawsl_windows_prereq_checklist() {
  local items
  items="$(omawsl_windows_checklist_items)"
  [[ -n "$items" ]] || return 0

  cat <<EOF
Before continuing, here's what the Windows side needs for what you picked:

$items

We RECOMMEND stopping here: go complete the steps above on the Windows side first,
then run this script again. Nothing below strictly requires it - the WSL install will
still run fine either way, safely skipping/deferring anything Windows-side that isn't
ready yet rather than failing - but doing it in this order avoids extra back-and-forth
later, and you won't have to remember to come back to it.

EOF

  local reply=""
  read -r -p "Continue installing the WSL side now anyway? [y/N] " reply || true
  if [[ ! "$reply" =~ ^[Yy]$ ]]; then
    echo "Exiting - nothing has been installed yet. Re-run install.sh whenever you're ready."
    exit 0
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_windows_prereq_checklist
fi
