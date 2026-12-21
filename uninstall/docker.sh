#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=../bin/omawsl-sub/items.sh
source "$OMAWSL_ROOT_DIR/bin/omawsl-sub/items.sh"

# Best-effort sweep over every omawsl-managed storage container and volume.
omawsl_uninstall_omawsl_containers() {
  omawsl_docker_reachable || return 0
  local slug
  for slug in "${OMAWSL_SLUGS_STORAGE[@]}"; do
    sudo docker rm -f "${OMAWSL_STORAGE_CONTAINER[$slug]}" >/dev/null 2>&1 || true
  done
  for slug in "${OMAWSL_SLUGS_STORAGE[@]}"; do
    sudo docker volume rm "${OMAWSL_STORAGE_VOLUME[$slug]}" >/dev/null 2>&1 || true
  done
}

# Removes docker-ce, its apt repo/keyring, and omawsl-proxy.conf (leaving
# Docker Desktop setups and the user's docker group membership untouched).
omawsl_uninstall_docker() {
  local apt_sources_file="${1:-/etc/apt/sources.list.d/docker.list}"
  local keyrings_dir="${2:-/etc/apt/keyrings}"
  local docker_service_d_dir="${3:-/etc/systemd/system/docker.service.d}"

  if [[ "$(omawsl_load_choice OMAWSL_DOCKER_MODE)" == "Docker Desktop for Windows" ]]; then
    echo "omawsl: Docker was set up via Docker Desktop for Windows - omawsl never installed it, so there's nothing to uninstall here."
    echo "Uninstall Docker Desktop yourself on the Windows side if you want to remove it."
    return 0
  fi

  omawsl_uninstall_omawsl_containers

  if ! command -v docker &>/dev/null; then
    echo "omawsl: docker-ce isn't installed - nothing more to do."
    return 0
  fi

  sudo apt-get purge -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  sudo rm -f "$apt_sources_file" "$keyrings_dir/docker.gpg" "$docker_service_d_dir/omawsl-proxy.conf"
  echo "omawsl: docker-ce removed. Your user's docker group membership was left in place - run 'sudo gpasswd -d \"\$USER\" docker' yourself if you want that removed too."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_uninstall_docker "$@"
fi
