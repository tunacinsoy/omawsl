#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# omawsl_check_version [os_release_file] [arch] [kernel]
# Verifies Ubuntu >= 24.04 on a supported architecture under WSL2. Arguments
# default to live host values and can be overridden in unit tests.
omawsl_check_version() {
  local os_release_file="${1:-/etc/os-release}"
  local arch="${2:-$(uname -m)}"
  local kernel="${3:-$(uname -r)}"

  if [[ ! -f "$os_release_file" ]]; then
    echo "omawsl: cannot find $os_release_file - this doesn't look like a supported Linux system." >&2
    return 1
  fi

  local id version_id
  id="$(omawsl_os_release_field ID "$os_release_file" || true)"
  version_id="$(omawsl_os_release_field VERSION_ID "$os_release_file" || true)"

  if [[ "$id" != "ubuntu" ]]; then
    echo "omawsl: detected OS '$id', but omawsl only supports Ubuntu." >&2
    return 1
  fi

  if ! omawsl_version_ge "$version_id" "24.04"; then
    echo "omawsl: Ubuntu $version_id detected, but omawsl requires Ubuntu 24.04 or later." >&2
    return 1
  fi

  case "$arch" in
    x86_64|amd64|aarch64|arm64) ;;
    *)
      echo "omawsl: unsupported architecture '$arch'." >&2
      return 1
      ;;
  esac

  if ! omawsl_is_wsl2_kernel "$kernel"; then
    echo "omawsl: this doesn't look like WSL2 (kernel: $kernel). omawsl is built for WSL2 Ubuntu specifically - WSL1 lacks the systemd/networking support this tool relies on. See https://learn.microsoft.com/windows/wsl/install for upgrading to WSL2." >&2
    return 1
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_check_version
fi
