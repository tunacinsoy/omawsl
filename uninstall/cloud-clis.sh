#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

omawsl_uninstall_azure_cli() {
  local apt_sources_file="${1:-${OMAWSL_AZURE_CLI_APT_SOURCES_FILE:-/etc/apt/sources.list.d/azure-cli.list}}"
  local keyrings_dir="${2:-${OMAWSL_AZURE_CLI_APT_KEYRINGS_DIR:-/etc/apt/keyrings}}"
  omawsl_uninstall_apt_repo_package \
    "Azure CLI" az azure-cli "$apt_sources_file" "$keyrings_dir/microsoft.gpg"
}

omawsl_uninstall_gcp_cli() {
  local apt_sources_file="${1:-${OMAWSL_GCP_CLI_APT_SOURCES_FILE:-/etc/apt/sources.list.d/google-cloud-sdk.list}}"
  local keyrings_dir="${2:-${OMAWSL_GCP_CLI_APT_KEYRINGS_DIR:-/etc/apt/keyrings}}"
  omawsl_uninstall_apt_repo_package \
    "GCP CLI" gcloud google-cloud-cli "$apt_sources_file" "$keyrings_dir/google.gpg"
}

omawsl_uninstall_aws_cli() {
  if ! command -v aws &>/dev/null; then
    echo "omawsl: AWS CLI isn't installed - nothing to do."
    return 0
  fi
  sudo rm -rf /usr/local/aws-cli /usr/local/bin/aws /usr/local/bin/aws_completer
  echo "omawsl: AWS CLI removed."
}

omawsl_uninstall_cloud_cli() {
  case "$1" in
    "Azure CLI") omawsl_uninstall_azure_cli ;;
    "AWS CLI")   omawsl_uninstall_aws_cli ;;
    "GCP CLI")   omawsl_uninstall_gcp_cli ;;
    *)
      echo "omawsl: unknown cloud CLI '$1'" >&2
      return 1
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_uninstall_cloud_cli "$@"
fi
