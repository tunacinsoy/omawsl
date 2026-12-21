#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# omawsl_install_terraform [apt_sources_file] [keyrings_dir]
omawsl_install_terraform() {
  local apt_sources_file="${1:-${OMAWSL_TERRAFORM_APT_SOURCES_FILE:-/etc/apt/sources.list.d/hashicorp.list}}"
  local keyrings_dir="${2:-${OMAWSL_TERRAFORM_APT_KEYRINGS_DIR:-/etc/apt/keyrings}}"

  command -v terraform &>/dev/null && return 0

  local repo_line=""
  if [[ ! -f "$apt_sources_file" ]]; then
    repo_line="deb [arch=$(dpkg --print-architecture) signed-by=$keyrings_dir/hashicorp.gpg] https://apt.releases.hashicorp.com $(omawsl_ubuntu_codename) main"
  fi

  omawsl_install_apt_repo_package \
    "Terraform" terraform terraform \
    "$apt_sources_file" "$keyrings_dir" \
    "hashicorp.gpg" "https://apt.releases.hashicorp.com/gpg" \
    "$repo_line"
}

omawsl_cloud_tools() {
  if omawsl_list_has "${OMAWSL_LANGUAGES:-}" "Terraform"; then
    omawsl_install_terraform
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_cloud_tools
fi
