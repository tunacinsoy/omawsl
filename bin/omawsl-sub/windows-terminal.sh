#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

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

# Merges a theme's Windows Terminal scheme into settings.json and sets it as the
# default profile's colorScheme. Always backs up first; uses `cp` + `rm` (not `mv`)
# because renaming across Linux tmpfs -> Windows drvfs emits harmless but noisy
# metadata-preservation errors.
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

  if ! jq empty "$settings_file" 2>/dev/null; then
    echo "omawsl: Windows Terminal's settings.json isn't valid JSON - skipping the Windows Terminal color sync."
    echo "See docs/windows-setup.md#windows-terminal-theme for the manual steps."
    return 0
  fi

  cp "$settings_file" "$settings_file.bak"

  local tmp
  tmp="$(mktemp)"
  if ! jq --slurpfile schemes "$scheme_file" '
    $schemes[0] as $scheme
    | .schemes = ((.schemes // []) | map(select(.name != $scheme.name))) + [$scheme]
    | .profiles.defaults.colorScheme = $scheme.name
  ' "$settings_file" > "$tmp" || ! [[ -s "$tmp" ]]; then
    echo "omawsl: the Windows Terminal settings edit produced invalid JSON - leaving settings.json untouched (backup at $settings_file.bak)." >&2
    rm -f "$tmp"
    return 1
  fi

  cp "$tmp" "$settings_file"
  rm -f "$tmp"
}
