#!/usr/bin/env bash
set -euo pipefail

OMAWSL_REPO="https://github.com/tunacinsoy/omawsl"
OMAWSL_HOME="${OMAWSL_HOME:-$HOME/.local/share/omawsl}"
OMAWSL_REF="${OMAWSL_REF:-master}"

omawsl_clone_failure_help() {
  cat <<'EOF'

omawsl: couldn't reach the omawsl repository on GitHub.

This is almost always one of:
  1. No internet connection right now - check your network and try again.
  2. You're on a corporate/restricted network that blocks github.com -
     ask your IT team to allow it, or run this from an unrestricted
     network instead.

If neither applies, GitHub itself may be having an outage - check
https://www.githubstatus.com and try again shortly.
EOF
}

omawsl_boot() {
  cat <<'BANNER'
================================================
                 o m a w s l
================================================

Bring your WSL2 Ubuntu install up to Omakub-parity in one run.
BANNER

  if [[ "${OMAWSL_ASSUME_YES:-}" != "1" ]]; then
    # Read from /dev/tty so `curl ... | bash` still receives interactive input.
    local reply=""
    read -r -p "Continue? [y/N] " reply < /dev/tty || true
    [[ "$reply" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 1; }
  fi

  sudo apt-get update -qq
  sudo apt-get install -y git curl

  if [[ -d "$OMAWSL_HOME/.git" ]]; then
    echo "omawsl: existing checkout found at $OMAWSL_HOME, pulling latest instead of re-cloning."
    if ! git -C "$OMAWSL_HOME" pull; then
      omawsl_clone_failure_help
      exit 1
    fi
  else
    if ! git clone "$OMAWSL_REPO" "$OMAWSL_HOME"; then
      omawsl_clone_failure_help
      exit 1
    fi
  fi

  if [[ "$OMAWSL_REF" != "master" ]]; then
    git -C "$OMAWSL_HOME" checkout "$OMAWSL_REF"
  fi

  # Run via bash explicitly: git checkouts authored on Windows may lack +x.
  exec bash "$OMAWSL_HOME/install.sh"
}

# No BASH_SOURCE[0] guard: under `curl ... | bash`, BASH_SOURCE is empty
# and indexing it aborts under `set -u`.
omawsl_boot
