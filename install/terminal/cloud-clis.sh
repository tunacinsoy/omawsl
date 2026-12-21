#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# omawsl_install_azure_cli [apt_sources_file] [keyrings_dir]
# Falls back to the "jammy" suite when Microsoft's repo hasn't published the
# current Ubuntu codename yet (silencing only the expected 404 probe).
omawsl_install_azure_cli() {
  local apt_sources_file="${1:-${OMAWSL_AZURE_CLI_APT_SOURCES_FILE:-/etc/apt/sources.list.d/azure-cli.list}}"
  local keyrings_dir="${2:-${OMAWSL_AZURE_CLI_APT_KEYRINGS_DIR:-/etc/apt/keyrings}}"

  command -v az &>/dev/null && return 0

  local repo_line=""
  if [[ ! -f "$apt_sources_file" ]]; then
    local codename probe_err
    codename="$(omawsl_ubuntu_codename)"
    probe_err="$(curl -fsSL -o /dev/null "https://packages.microsoft.com/repos/azure-cli/dists/$codename/Release" 2>&1)" || {
      [[ "$probe_err" == *"error: 404" ]] || printf '%s\n' "$probe_err" >&2
      codename="jammy"
    }
    repo_line="deb [arch=$(dpkg --print-architecture) signed-by=$keyrings_dir/microsoft.gpg] https://packages.microsoft.com/repos/azure-cli/ $codename main"
  fi

  omawsl_install_apt_repo_package \
    "Azure CLI" az azure-cli \
    "$apt_sources_file" "$keyrings_dir" \
    "microsoft.gpg" "https://packages.microsoft.com/keys/microsoft.asc" \
    "$repo_line"
}

# omawsl_install_gcp_cli [apt_sources_file] [keyrings_dir]
omawsl_install_gcp_cli() {
  local apt_sources_file="${1:-${OMAWSL_GCP_CLI_APT_SOURCES_FILE:-/etc/apt/sources.list.d/google-cloud-sdk.list}}"
  local keyrings_dir="${2:-${OMAWSL_GCP_CLI_APT_KEYRINGS_DIR:-/etc/apt/keyrings}}"

  omawsl_install_apt_repo_package \
    "GCP CLI" gcloud google-cloud-cli \
    "$apt_sources_file" "$keyrings_dir" \
    "google.gpg" "https://packages.cloud.google.com/apt/doc/apt-key.gpg" \
    "deb [signed-by=$keyrings_dir/google.gpg] https://packages.cloud.google.com/apt cloud-sdk main"
}

omawsl_aws_cli_arch() {
  case "$(dpkg --print-architecture)" in
    arm64) echo "aarch64" ;;
    *) echo "x86_64" ;;
  esac
}

# Unguarded install/update steps reused by `omawsl update` (orphan-tools.sh).
omawsl_aws_cli_install_steps() {
  local tmp_dir arch ok=1
  tmp_dir="$(mktemp -d)"
  arch="$(omawsl_aws_cli_arch)"
  {
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$arch.zip" -o "$tmp_dir/awscliv2.zip" &&
    unzip -q "$tmp_dir/awscliv2.zip" -d "$tmp_dir" &&
    sudo "$tmp_dir/aws/install" --update
  } || ok=0
  rm -rf "$tmp_dir"

  if [[ "$ok" -eq 0 ]]; then
    echo "omawsl: AWS CLI install failed (download unreachable?) - skipping, continuing with the rest of the run."
    return 1
  fi
}

omawsl_install_aws_cli() {
  command -v aws &>/dev/null && return 0
  omawsl_aws_cli_install_steps || true
}

omawsl_cloud_clis() {
  local cloud_clis="${OMAWSL_CLOUD_CLIS:-}"
  omawsl_list_has "$cloud_clis" "Azure CLI" && omawsl_install_azure_cli
  omawsl_list_has "$cloud_clis" "AWS CLI"   && omawsl_install_aws_cli
  omawsl_list_has "$cloud_clis" "GCP CLI"   && omawsl_install_gcp_cli
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_cloud_clis
fi
