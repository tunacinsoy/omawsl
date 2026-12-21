#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

omawsl_install_libraries() {
  omawsl_apt_update_once
  sudo apt-get install -y \
    build-essential pkg-config autoconf bison clang rustc pipx \
    libssl-dev libreadline-dev zlib1g-dev libyaml-dev libncurses5-dev \
    libffi-dev libgdbm-dev libjemalloc2 \
    libvips imagemagick libmagickwand-dev mupdf mupdf-tools \
    redis-tools sqlite3 libsqlite3-0 libsqlite3-dev libmysqlclient-dev libpq-dev \
    libcurl4-openssl-dev libgd-dev libicu-dev libzip-dev libonig-dev \
    postgresql-client postgresql-client-common \
    unzip
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_libraries
fi
