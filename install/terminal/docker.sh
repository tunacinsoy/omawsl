#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

OMAWSL_DOCKER_MODE_DESKTOP="Docker Desktop for Windows"

omawsl_docker_desktop() {
  omawsl_docker_reachable && return 0

  echo "omawsl: Docker Desktop was selected but 'docker' isn't reachable yet."
  echo "Install Docker Desktop and enable WSL integration for this distro - see docs/windows-setup.md#docker-desktop."
  echo "Nothing else to do here for now; re-run install.sh after completing that step."
}

# Warns if a Docker Desktop interop shim shadows native /usr/bin/docker on PATH.
omawsl_check_docker_path_collision() {
  local which_output="${1:-$(type -ap docker 2>/dev/null || true)}"
  [[ -n "$which_output" ]] || return 0

  local first_path="" line count=0
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    [[ -z "$first_path" ]] && first_path="$line"
    count=$((count + 1))
  done <<< "$which_output"

  if (( count > 1 )) && [[ "$first_path" != "/usr/bin/docker" ]]; then
    echo "omawsl: multiple 'docker' binaries found on PATH:"
    echo "$which_output"
    echo "'$first_path' resolves first, which isn't the natively installed docker-ce."
    echo "Reorder your PATH (e.g. in ~/.bashrc) so /usr/bin/docker comes first, or the"
    echo "Docker Desktop interop version may shadow it unexpectedly."
  fi
}

# omawsl_detect_proxy_env <UPPER_VAR>
# Checks <UPPER_VAR> first, then its lowercase counterpart (pure bash).
omawsl_detect_proxy_env() {
  local var="$1"
  local upper_val="${!var:-}"
  if [[ -n "$upper_val" ]]; then
    printf '%s\n' "$upper_val"
    return 0
  fi
  local lower_var="${var,,}"
  printf '%s\n' "${!lower_var:-}"
}

# True if any other .conf drop-in in <dir> already configures a proxy.
omawsl_docker_proxy_conflict() {
  local dir="$1" own_file="$2" f line
  [[ -d "$dir" ]] || return 1
  for f in "$dir"/*.conf; do
    [[ -f "$f" && "$f" != "$own_file" ]] || continue
    while IFS= read -r line || [[ -n "$line" ]]; do
      [[ "$line" == *"Environment="*"PROXY"* ]] && return 0
    done < "$f" 2>/dev/null
  done
  return 1
}

# Writes an exclusively owned systemd drop-in (`omawsl-proxy.conf`) when shell
# proxy vars are present, backing off if another drop-in already sets a proxy.
# Idempotent: skips write & daemon restart when content is unchanged.
omawsl_configure_docker_proxy() {
  local dir="${1:-${OMAWSL_DOCKER_SERVICE_D_DIR:-/etc/systemd/system/docker.service.d}}"
  local own_file="$dir/omawsl-proxy.conf"

  local http_proxy_val https_proxy_val no_proxy_val
  http_proxy_val="$(omawsl_detect_proxy_env HTTP_PROXY)"
  https_proxy_val="$(omawsl_detect_proxy_env HTTPS_PROXY)"
  no_proxy_val="$(omawsl_detect_proxy_env NO_PROXY)"

  # Escape literal % to %% for systemd unit specifier rules.
  http_proxy_val="${http_proxy_val//%/%%}"
  https_proxy_val="${https_proxy_val//%/%%}"
  no_proxy_val="${no_proxy_val//%/%%}"

  [[ -n "$http_proxy_val" || -n "$https_proxy_val" ]] || return 0

  if omawsl_docker_proxy_conflict "$dir" "$own_file"; then
    echo "omawsl: found an existing proxy config elsewhere in $dir - leaving it as-is, not adding omawsl's own."
    if [[ -f "$own_file" ]]; then
      sudo rm -f "$own_file"
      sudo systemctl daemon-reload
      sudo systemctl restart docker
    fi
    return 0
  fi

  local -a lines=("[Service]")
  [[ -n "$http_proxy_val" ]] && lines+=("Environment=\"HTTP_PROXY=$http_proxy_val\"")
  [[ -n "$https_proxy_val" ]] && lines+=("Environment=\"HTTPS_PROXY=$https_proxy_val\"")
  [[ -n "$no_proxy_val" ]] && lines+=("Environment=\"NO_PROXY=$no_proxy_val\"")
  local content
  content="$(printf '%s\n' "${lines[@]}")"

  local existing
  existing="$(sudo cat "$own_file" 2>/dev/null || true)"
  [[ "$existing" == "$content" ]] && return 0

  sudo mkdir -p "$dir"
  printf '%s\n' "$content" | sudo tee "$own_file" >/dev/null
  sudo chmod 0600 "$own_file"
  sudo systemctl daemon-reload
  sudo systemctl restart docker
  echo "omawsl: configured Docker daemon proxy from HTTP_PROXY/HTTPS_PROXY."
}

# omawsl_install_docker_ce [apt_sources_file] [keyrings_dir]
omawsl_install_docker_ce() {
  local apt_sources_file="${1:-/etc/apt/sources.list.d/docker.list}"
  local keyrings_dir="${2:-/etc/apt/keyrings}"

  omawsl_apt_update_once
  sudo apt-get install -y ca-certificates curl gnupg

  if [[ ! -f "$apt_sources_file" ]]; then
    local codename
    codename="$(omawsl_ubuntu_codename)"
    sudo install -m 0755 -d "$keyrings_dir"
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --yes --dearmor -o "$keyrings_dir/docker.gpg"
    sudo chmod a+r "$keyrings_dir/docker.gpg"
    sudo tee "$apt_sources_file" >/dev/null <<< "deb [arch=$(dpkg --print-architecture) signed-by=$keyrings_dir/docker.gpg] https://download.docker.com/linux/ubuntu $codename stable"
    omawsl_apt_update_force
  fi

  sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
}

# omawsl_docker_engine [wsl_conf] [apt_sources_file] [keyrings_dir] [docker_service_d_dir]
# Enables WSL systemd first (exiting the sourced install run cleanly so the
# user can `wsl --shutdown` and resume), then installs docker-ce and proxy config.
omawsl_docker_engine() {
  local wsl_conf="${1:-${OMAWSL_WSL_CONF_FILE:-/etc/wsl.conf}}"
  local apt_sources_file="${2:-${OMAWSL_DOCKER_APT_SOURCES_FILE:-/etc/apt/sources.list.d/docker.list}}"
  local keyrings_dir="${3:-${OMAWSL_DOCKER_APT_KEYRINGS_DIR:-/etc/apt/keyrings}}"
  local docker_service_d_dir="${4:-${OMAWSL_DOCKER_SERVICE_D_DIR:-/etc/systemd/system/docker.service.d}}"

  if ! grep -Eq '^[[:space:]]*systemd[[:space:]]*=[[:space:]]*true[[:space:]]*$' "$wsl_conf" 2>/dev/null; then
    printf '[boot]\nsystemd=true\n' | sudo tee -a "$wsl_conf" >/dev/null
    echo "omawsl: WSL systemd support was just enabled."
    echo "Run 'wsl --shutdown' from Windows (PowerShell/cmd), reopen this terminal, then re-run install.sh to finish Docker setup."
    exit 0
  fi

  omawsl_install_docker_ce "$apt_sources_file" "$keyrings_dir"
  omawsl_configure_docker_proxy "$docker_service_d_dir"

  sudo usermod -aG docker "$USER"
  echo "omawsl: open a new terminal (or run 'newgrp docker') before using Docker without sudo."

  omawsl_check_docker_path_collision
}

omawsl_docker_final_reminder() {
  if [[ "${OMAWSL_DOCKER_MODE:-}" != "$OMAWSL_DOCKER_MODE_DESKTOP" ]]; then
    echo "omawsl: remember to open a new terminal (or run 'newgrp docker') before using Docker without sudo."
  fi
}

omawsl_docker() {
  if [[ "${OMAWSL_DOCKER_MODE:-}" == "$OMAWSL_DOCKER_MODE_DESKTOP" ]]; then
    omawsl_docker_desktop
  else
    omawsl_docker_engine
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_docker
fi
