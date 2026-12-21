#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

omawsl_migrations_dir() {
  printf '%s\n' "${OMAWSL_MIGRATIONS_DIR:-$OMAWSL_ROOT_DIR/migrations}"
}

omawsl_migration_timestamps() {
  local dir="${OMAWSL_MIGRATIONS_DIR:-$OMAWSL_ROOT_DIR/migrations}"
  [[ -d "$dir" ]] || return 0
  local f base
  for f in "$dir"/*.sh; do
    [[ -e "$f" ]] || continue
    base="${f##*/}"
    printf '%s\n' "${base%.sh}"
  done | sort -n
}

omawsl_last_migrated_timestamp() {
  local file="${OMAWSL_STATE_DIR:-$HOME/.local/state/omawsl}/version"
  if [[ -f "$file" ]]; then
    local val
    IFS= read -r val < "$file" || val=0
    printf '%s\n' "${val:-0}"
  else
    echo 0
  fi
}

omawsl_pending_migrations() {
  local last ts
  last="$(omawsl_last_migrated_timestamp)"
  while IFS= read -r ts; do
    [[ -n "$ts" ]] || continue
    if (( ts > last )); then
      printf '%s\n' "$ts"
    fi
  done < <(omawsl_migration_timestamps)
}

# Runs every migration newer than recorded state, persisting progress after each
# one. A failing migration stops further migrations (to preserve ordering) and
# stays unrecorded so the next run retries it, while returning 0 so callers like
# `omawsl update` still reach unrelated tool updates.
omawsl_migrate() {
  local pending dir state_dir
  pending="$(omawsl_pending_migrations)"
  dir="$(omawsl_migrations_dir)"
  state_dir="$(omawsl_choices_dir)"

  if [[ -z "$pending" ]]; then
    echo "omawsl: no pending migrations - up to date."
  else
    mkdir -p "$state_dir"
    local ts
    while IFS= read -r ts; do
      [[ -n "$ts" ]] || continue
      echo "omawsl: running migration $ts..."
      if bash "$dir/$ts.sh"; then
        printf '%s\n' "$ts" > "$state_dir/version"
      else
        echo "omawsl: warning - migration $ts failed and will be retried on the next 'omawsl migrate'/'omawsl update' run." >&2
        return 0
      fi
    done <<< "$pending"
    echo "omawsl: migrations complete."
  fi

  local version_file="${OMAWSL_VERSION_FILE:-$OMAWSL_ROOT_DIR/version}"
  local repo_version current
  IFS= read -r repo_version < "$version_file"
  current="$(omawsl_last_migrated_timestamp)"
  if (( repo_version > current )); then
    mkdir -p "$state_dir"
    printf '%s\n' "$repo_version" > "$state_dir/version"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_migrate
fi
