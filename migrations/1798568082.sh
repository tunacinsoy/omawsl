#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OMAWSL_ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# The wrappers for Codex, Copilot and tree-sitter ran `mise exec node@lts`.
# Which Node that is depends on mise's own release: updating mise moves it
# from 24 to 26, where these CLIs aren't installed (issue #49). This points
# each wrapper at the exact Node version its CLI is in. Nothing is downloaded,
# and a machine where `lts` already moved works again.
command -v mise &>/dev/null || exit 0

versions=""
for entry in codex:codex copilot:gh-copilot tree-sitter:neovim; do
  bin="${entry%%:*}"
  [[ -f "$HOME/.local/bin/$bin" ]] || continue
  # Only omawsl's own wrapper, and only one that isn't pinned yet.
  grep -q 'mise exec node@lts --' "$HOME/.local/bin/$bin" || continue

  if [[ -z "$versions" ]]; then
    versions="$(mise ls --installed node --no-header | awk '{print $2}' | sort -rV)"
  fi
  found=""
  while IFS= read -r version; do
    [[ -n "$version" ]] || continue
    node_dir="$(mise where "node@$version" 2>/dev/null)" || continue
    if [[ -e "$node_dir/bin/$bin" ]]; then
      found="$version"
      break
    fi
  done <<< "$versions"

  if [[ -n "$found" ]]; then
    omawsl_write_npm_cli_wrapper "$bin" "$found"
    echo "omawsl: $bin now runs on Node.js $found, and mise updates won't change that."
  else
    echo "omawsl: $bin isn't in any Node.js mise has - to reinstall it, run: rm ~/.local/bin/$bin && omawsl install editor ${entry#*:}" >&2
  fi
done
