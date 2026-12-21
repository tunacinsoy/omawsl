#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=../../bin/omawsl-sub/items.sh
source "$OMAWSL_ROOT_DIR/bin/omawsl-sub/items.sh"

_omawsl_storage_containers_cache=""
_omawsl_storage_containers_cached=0

# omawsl_ensure_container <name> <docker run args...>
# Idempotent: skips creation when <name> already exists. Uses `sudo docker`
# because `usermod -aG docker` from docker.sh does not take effect until the
# next login session.
omawsl_ensure_container() {
  local name="$1"; shift
  local containers
  if [[ "$_omawsl_storage_containers_cached" -eq 1 ]]; then
    containers="$_omawsl_storage_containers_cache"
  else
    containers="$(sudo docker ps -a --format '{{.Names}}')"
  fi

  omawsl_lines_has "$containers" "$name" && return 0
  sudo docker run -d --name "$name" --restart unless-stopped "$@"
  if [[ "$_omawsl_storage_containers_cached" -eq 1 ]]; then
    _omawsl_storage_containers_cache+="${_omawsl_storage_containers_cache:+$'\n'}$name"
  fi
}

# Creates one local-dev Docker container per selection in OMAWSL_STORAGE,
# querying existing containers once per batch instead of once per container.
omawsl_install_storage() {
  local storage="${OMAWSL_STORAGE:-}"
  [[ -n "$storage" ]] || return 0

  if ! omawsl_docker_reachable; then
    echo "omawsl: skipping storage containers - 'docker' isn't reachable yet."
    echo "Finish Docker setup (see the checklist above), then re-run install.sh."
    return 0
  fi

  _omawsl_storage_containers_cache="$(sudo docker ps -a --format '{{.Names}}')"
  _omawsl_storage_containers_cached=1

  if omawsl_list_has "$storage" "MySQL"; then
    omawsl_ensure_container "${OMAWSL_STORAGE_CONTAINER[mysql]}" \
      -p 3306:3306 \
      -e MYSQL_ROOT_PASSWORD=password \
      -v "${OMAWSL_STORAGE_VOLUME[mysql]}:/var/lib/mysql" \
      mysql:8
  fi

  if omawsl_list_has "$storage" "Redis"; then
    omawsl_ensure_container "${OMAWSL_STORAGE_CONTAINER[redis]}" \
      -p 6379:6379 \
      -v "${OMAWSL_STORAGE_VOLUME[redis]}:/data" \
      redis:7
  fi

  if omawsl_list_has "$storage" "PostgreSQL"; then
    omawsl_ensure_container "${OMAWSL_STORAGE_CONTAINER[postgresql]}" \
      -p 5432:5432 \
      -e POSTGRES_PASSWORD=password \
      -v "${OMAWSL_STORAGE_VOLUME[postgresql]}:/var/lib/postgresql/data" \
      postgres:16
  fi

  _omawsl_storage_containers_cached=0
  _omawsl_storage_containers_cache=""
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_storage
fi
