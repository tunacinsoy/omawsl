#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=migrate.sh
source "$OMAWSL_ROOT_DIR/bin/omawsl-sub/migrate.sh"

# Pulls latest omawsl (optionally switching branches via --ref), runs pending
# migrations, and offers updates for orphan tools. After the pull it re-execs
# the freshly pulled bin/omawsl for the remaining steps: this process still
# has the pre-pull lib.sh loaded (and lib.sh's load guard stops a re-source),
# so newly pulled scripts sourced from here could call helpers it lacks.
omawsl_update() {
  if [[ -n "${OMAWSL_UPDATE_AFTER_PULL:-}" ]]; then
    unset OMAWSL_UPDATE_AFTER_PULL
    omawsl_update_after_pull "${OMAWSL_HOME:-$HOME/.local/share/omawsl}"
    return
  fi

  local ref=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --ref)
        if [[ -z "${2:-}" ]]; then
          echo "Usage: omawsl update [--ref <branch>]" >&2
          return 1
        fi
        ref="$2"
        shift 2
        ;;
      *)
        echo "omawsl: unknown option '$1'" >&2
        echo "Usage: omawsl update [--ref <branch>]" >&2
        return 1
        ;;
    esac
  done

  local home_dir="${OMAWSL_HOME:-$HOME/.local/share/omawsl}"

  if [[ ! -d "$home_dir/.git" ]]; then
    echo "omawsl: no checkout found at $home_dir - nothing to update." >&2
    return 1
  fi

  if [[ -n "$(git -C "$home_dir" status --porcelain)" ]]; then
    echo "omawsl: $home_dir has local changes - refusing to 'git pull' over them." >&2
    echo "Commit, stash, or discard those changes yourself, then re-run 'omawsl update'." >&2
    return 1
  fi

  if [[ -n "$ref" ]]; then
    echo "omawsl: switching to '$ref'..."
    if ! git -C "$home_dir" fetch -q origin "$ref" 2>/dev/null; then
      echo "omawsl: couldn't fetch '$ref' from GitHub - is it pushed? Nothing changed." >&2
      return 1
    fi
    if ! git -C "$home_dir" checkout -q "$ref"; then
      echo "omawsl: couldn't switch to '$ref'. Nothing changed." >&2
      return 1
    fi
  fi

  echo "omawsl: pulling latest..."
  if ! git -C "$home_dir" pull; then
    echo "omawsl: 'git pull' failed - check your network connection and try again." >&2
    return 1
  fi

  # Through `bash`, not the file's own +x: git tracks bin/omawsl as 100644,
  # so a real checkout's copy isn't executable (same as ~/.local/bin/omawsl).
  if [[ -f "$home_dir/bin/omawsl" ]]; then
    OMAWSL_UPDATE_AFTER_PULL=1 exec bash "$home_dir/bin/omawsl" update
  fi
  omawsl_update_after_pull "$home_dir"
}

# omawsl_update_after_pull <home_dir>
# The post-pull steps: migrations, orphan-tool updates, reminders.
omawsl_update_after_pull() {
  local home_dir="$1"

  if ! omawsl_migrate; then
    echo "omawsl: warning - migrate step failed; continuing with orphan-tool updates." >&2
  fi

  echo "omawsl: update complete."

  if ! declare -F omawsl_orphan_tools_update >/dev/null; then
    # shellcheck source=orphan-tools.sh
    source "$OMAWSL_ROOT_DIR/bin/omawsl-sub/orphan-tools.sh"
  fi
  omawsl_orphan_tools_update

  echo "omawsl: languages/cloud tools -> mise upgrade, or 'omawsl install language <x>'. System packages -> sudo apt upgrade. Full breakdown: docs/updating.md."

  local testing
  if testing="$(omawsl_testing_branch "$home_dir")"; then
    echo "omawsl: this machine is testing '$testing', not master - go back with: omawsl update --ref master"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_update "$@"
fi
