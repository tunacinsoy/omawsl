#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../../.." && pwd)"; unset _d
fi
# shellcheck source=../../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# omawsl_install_gum [apt_sources_file] [keyrings_dir]
# Adds Charm's apt repo (covers Ubuntu 24.04+, where distro gum may not exist)
# and installs gum idempotently.
omawsl_install_gum() {
  local apt_sources_file="${1:-/etc/apt/sources.list.d/charm.list}"
  local keyrings_dir="${2:-/etc/apt/keyrings}"

  if [[ ! -f "$apt_sources_file" ]]; then
    sudo install -m 0755 -d "$keyrings_dir"
    curl -fsSL https://repo.charm.sh/apt/gpg.key | sudo gpg --yes --dearmor -o "$keyrings_dir/charm.gpg"
    sudo tee "$apt_sources_file" >/dev/null <<< "deb [signed-by=$keyrings_dir/charm.gpg] https://repo.charm.sh/apt/ * *"
    omawsl_apt_update_force
  else
    omawsl_apt_update_once
  fi

  sudo apt-get install -y gum
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_gum
fi
