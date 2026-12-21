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

omawsl_uninstall_storage() {
  local label="$1" slug=""
  case "$label" in
    MySQL)      slug=mysql ;;
    Redis)      slug=redis ;;
    PostgreSQL) slug=postgresql ;;
    *)
      echo "omawsl: unknown storage option '$label'" >&2
      return 1
      ;;
  esac

  if ! omawsl_docker_reachable; then
    echo "omawsl: 'docker' isn't reachable - nothing to remove for $label."
    return 0
  fi

  local container="${OMAWSL_STORAGE_CONTAINER[$slug]}"
  local volume="${OMAWSL_STORAGE_VOLUME[$slug]}"
  local existing

  existing="$(sudo docker ps -a --format '{{.Names}}')"
  if omawsl_lines_has "$existing" "$container"; then
    sudo docker rm -f "$container" >/dev/null
  fi

  existing="$(sudo docker volume ls --format '{{.Name}}')"
  if omawsl_lines_has "$existing" "$volume"; then
    sudo docker volume rm "$volume" >/dev/null
  fi

  echo "omawsl: $label container removed (or was already not present)."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_uninstall_storage "$@"
fi
