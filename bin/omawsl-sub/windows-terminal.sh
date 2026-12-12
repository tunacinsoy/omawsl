#!/usr/bin/env bash
set -euo pipefail

[[ -n "${_OMAWSL_WINDOWS_TERMINAL_SOURCED:-}" ]] && return 0
_OMAWSL_WINDOWS_TERMINAL_SOURCED=1

_OMAWSL_WT_SUB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OMAWSL_ROOT_DIR="$(cd "$_OMAWSL_WT_SUB_DIR/../.." && pwd)"
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# omawsl_windows_terminal_settings_path
# Locates Windows Terminal's settings.json (Store package first, then unpackaged).
omawsl_windows_terminal_settings_path() {
  local profile
  profile="$(omawsl_windows_userprofile)" || return 1

  local store_path="$profile/AppData/Local/Packages/Microsoft.WindowsTerminal_8wekyb3d8bbwe/LocalState/settings.json"
  local unpackaged_path="$profile/AppData/Local/Microsoft/Windows Terminal/settings.json"

  if [[ -f "$store_path" ]]; then
    printf '%s\n' "$store_path"
  elif [[ -f "$unpackaged_path" ]]; then
    printf '%s\n' "$unpackaged_path"
  else
    return 1
  fi
}

# omawsl_theme_apply_windows_terminal <scheme_file>
# Merges <scheme_file> into Windows Terminal's `schemes` array and sets it as
# `profiles.defaults.colorScheme`. Validates + transforms in one jq pass before
# backing up, and uses `cp` + `rm` (not `mv`) to avoid drvfs metadata warnings.
omawsl_theme_apply_windows_terminal() {
  local scheme_file="$1"

  if ! command -v jq &>/dev/null; then
    echo "omawsl: 'jq' isn't available - skipping the Windows Terminal color sync."
    echo "See docs/windows-setup.md#windows-terminal-theme for the manual steps."
    return 0
  fi

  local settings_file
  if ! settings_file="$(omawsl_windows_terminal_settings_path)"; then
    echo "omawsl: couldn't find Windows Terminal's settings.json - skipping the Windows Terminal color sync."
    echo "See docs/windows-setup.md#windows-terminal-theme for the manual steps."
    return 0
  fi

  local tmp
  tmp="$(mktemp)"
  if ! jq --slurpfile sf "$scheme_file" '
    ($sf[0]) as $scheme |
    .schemes = ((.schemes // []) | map(select(.name != $scheme.name))) + [$scheme]
    | .profiles.defaults.colorScheme = $scheme.name
  ' "$settings_file" > "$tmp" 2>/dev/null; then
    echo "omawsl: Windows Terminal's settings.json isn't valid JSON - skipping the Windows Terminal color sync."
    echo "See docs/windows-setup.md#windows-terminal-theme for the manual steps."
    rm -f "$tmp"
    return 0
  fi

  cp "$settings_file" "$settings_file.bak"
  cp "$tmp" "$settings_file"
  rm -f "$tmp"
}
