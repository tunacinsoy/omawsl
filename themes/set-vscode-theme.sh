#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/.." && pwd)"; unset _d
fi
# shellcheck source=../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

# omawsl_strip_jsonc_comments <file>
# Best-effort comment stripper for structural validation only (never written back).
omawsl_strip_jsonc_comments() {
  sed -E 's#/\*.*\*/##g; s#(^|[^:])//.*$#\1#' "$1"
}

omawsl_native_vscode_settings_path() {
  printf '%s/AppData/Roaming/Code/User/settings.json\n' "$1"
}

# Pure-bash first matching line lookup: populates caller's _line_no and _old_line
# without `grep | head | cut` + `sed` forks (and without SIGPIPE under pipefail).
_omawsl_find_line_containing() {
  local file="$1" needle="$2" line n=0
  _found_line_no=0
  _found_line=""
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1))
    if [[ "$line" == *"$needle"* ]]; then
      _found_line_no="$n"
      _found_line="$line"
      return 0
    fi
  done < "$file"
  return 1
}

# _omawsl_jsonc_update_value <file> <key> <filter> <value_json>
# Line-preserving JSONC editor for a single top-level key; rolls back if
# re-validation fails. Leaves multi-line hand-written values untouched.
_omawsl_jsonc_update_value() {
  local settings_file="$1" key="$2" filter="$3" value="$4"

  local stripped
  stripped="$(mktemp)"
  omawsl_strip_jsonc_comments "$settings_file" > "$stripped"
  if ! jq empty "$stripped" 2>/dev/null; then
    echo "omawsl: $settings_file isn't valid JSON - skipping the $key sync." >&2
    echo "See docs/windows-setup.md#vscode-theme for the manual steps." >&2
    rm -f "$stripped"
    return 0
  fi

  local tmp_edited key_re _found_line_no _found_line new_line new_value
  tmp_edited="$(mktemp)"
  key_re="${key//./\\.}"

  if jq -e --arg key "$key" 'has($key)' "$stripped" >/dev/null; then
    _omawsl_find_line_containing "$settings_file" "\"$key\""
    local prefix old_value rest
    local key_part="^(.*\"$key_re\"[[:space:]]*:[[:space:]]*)"
    local string_value='("([^"\\]|\\.)*")(.*)$'
    local object_value='([[{].*[]}])([[:space:]]*,?[[:space:]]*)$'

    if [[ "$_found_line" =~ $key_part$string_value ]]; then
      prefix="${BASH_REMATCH[1]}" old_value="${BASH_REMATCH[2]}" rest="${BASH_REMATCH[4]}"
    elif [[ "$_found_line" =~ $key_part$object_value ]] && jq empty <<< "${BASH_REMATCH[2]}" 2>/dev/null; then
      prefix="${BASH_REMATCH[1]}" old_value="${BASH_REMATCH[2]}" rest="${BASH_REMATCH[3]}"
    else
      echo "omawsl: $key in $settings_file spans several lines - leaving your own setting alone, skipping the $key sync." >&2
      rm -f "$stripped" "$tmp_edited"
      return 0
    fi

    new_value="$(jq -c --argjson v "$value" "$filter" <<< "$old_value")"
    new_line="$prefix$new_value$rest"
    awk -v n="$_found_line_no" -v content="$new_line" 'NR==n { print content; next } { print }' "$settings_file" > "$tmp_edited"
  else
    local before after
    new_value="$(jq -cn --argjson v "$value" "null | $filter")"
    _omawsl_find_line_containing "$settings_file" "{"
    before="${_found_line%%\{*}"
    after="${_found_line#*\{}"
    printf -v new_line '%s{\n  "%s": %s,\n%s' "$before" "$key" "$new_value" "$after"
    awk -v n="$_found_line_no" -v content="$new_line" 'NR==n { print content; next } { print }' "$settings_file" > "$tmp_edited"
  fi

  # Re-use $stripped buffer for structural validation before writing back.
  omawsl_strip_jsonc_comments "$tmp_edited" > "$stripped"
  if jq empty "$stripped" 2>/dev/null; then
    cp "$tmp_edited" "$settings_file" || {
      echo "omawsl: couldn't write to $settings_file - skipping the $key sync." >&2
      echo "See docs/windows-setup.md#vscode-theme for the manual steps." >&2
    }
  else
    echo "omawsl: the $key sync edit to $settings_file produced invalid JSON - leaving it untouched (backup at $settings_file.bak)." >&2
    echo "See docs/windows-setup.md#vscode-theme for the manual steps." >&2
  fi
  rm -f "$stripped" "$tmp_edited"
}

# omawsl_json_update_value <settings_file> <key> <jq_filter> [<json>]
# Updates one top-level key in a strict JSON or JSONC settings file.
# Backs up to <settings_file>.bak unless OMAWSL_JSON_NO_BACKUP=1.
omawsl_json_update_value() {
  local settings_file="$1" key="$2" filter="$3" value="${4:-null}"
  [[ -f "$settings_file" ]] || return 0
  command -v jq &>/dev/null || return 0

  if [[ "${OMAWSL_JSON_NO_BACKUP:-}" != 1 ]] && ! cp "$settings_file" "$settings_file.bak"; then
    echo "omawsl: couldn't back up $settings_file - skipping the $key sync." >&2
    echo "See docs/windows-setup.md#vscode-theme for the manual steps." >&2
    return 0
  fi

  # Fast path: strict JSON handled in one jq call.
  local tmp
  tmp="$(mktemp)"
  if jq --arg key "$key" --argjson v "$value" ".[\$key] |= ($filter)" "$settings_file" > "$tmp" 2>/dev/null; then
    if ! cp "$tmp" "$settings_file"; then
      echo "omawsl: couldn't write to $settings_file - skipping the $key sync." >&2
      echo "See docs/windows-setup.md#vscode-theme for the manual steps." >&2
    fi
    rm -f "$tmp"
    return 0
  fi
  rm -f "$tmp"

  _omawsl_jsonc_update_value "$settings_file" "$key" "$filter" "$value"
}

# omawsl_json_set_string_value <settings_file> <key> <value>
omawsl_json_set_string_value() {
  local val_json
  val_json="$(jq -n --arg v "$3" '$v')"
  # shellcheck disable=SC2016
  omawsl_json_update_value "$1" "$2" '$v' "$val_json"
}

# omawsl_vscode_theme_render <palette_json>
# Renders themes/vscode-theme.json.tpl by filling every {{ slot }} from
# <palette_json> in a single jq pass using literal split/join substitution.
omawsl_vscode_theme_render() {
  local palette="$1"
  local tpl="$OMAWSL_ROOT_DIR/themes/vscode-theme.json.tpl"
  [[ -f "$palette" && -f "$tpl" ]] || return 1
  jq -r --rawfile tpl "$tpl" '
    reduce to_entries[] as $e ($tpl; split("{{ " + $e.key + " }}") | join($e.value))
  ' "$palette"
}

# omawsl_theme_set_vscode_settings <settings_file> <color_theme>
omawsl_theme_set_vscode_settings() {
  omawsl_json_set_string_value "$1" "workbench.colorTheme" "$2"
}

# Creates an empty `{}` settings.json when the app's top-level data dir already
# exists (app installed, never customized), without inventing config for absent apps.
omawsl_theme_ensure_vscode_settings_exists() {
  local settings_file="$1"
  [[ -f "$settings_file" ]] && return 0
  local user_dir="${settings_file%/*}"
  local app_dir="${user_dir%/*}"
  [[ -d "$app_dir" ]] || return 0
  mkdir -p "$user_dir"
  echo '{}' > "$settings_file"
}

# omawsl_theme_vscode_settings_files [profile]
# Lists Remote-WSL and (when a Windows profile is available) native Windows
# VS Code and Cursor settings.json paths.
omawsl_theme_vscode_settings_files() {
  local profile="${1-__lookup__}"
  echo "$HOME/.vscode-server/data/Machine/settings.json"
  echo "$HOME/.cursor-server/data/Machine/settings.json"
  if [[ "$profile" == "__lookup__" ]]; then
    profile="$(omawsl_windows_userprofile 2>/dev/null)" || profile=""
  fi
  if [[ -n "$profile" ]]; then
    omawsl_native_vscode_settings_path "$profile"
    echo "$profile/AppData/Roaming/Cursor/User/settings.json"
  fi
}

# Applies all four VS Code theme keys to a single strict-JSON settings file in
# one jq invocation and one write. Returns 1 if the file is not strict JSON.
_omawsl_vscode_apply_strict_json() {
  local file="$1" base="$2" scope="$3" theme_file="$4"
  local tmp
  tmp="$(mktemp)"
  if jq --arg base "$base" --arg scope "$scope" --slurpfile theme "$theme_file" '
    def scoped($val):
      (if type == "object" then . else {} end)
      | del(
          .["[Default Dark Modern]"],
          .["[Default Light Modern]"],
          .["[Default Dark Modern][Dark Modern]"],
          .["[Default Light Modern][Light Modern]"]
        )
      + {($scope): $val};
    .["workbench.colorTheme"] = $base
    | .["workbench.colorCustomizations"] |= scoped($theme[0].colors)
    | .["editor.tokenColorCustomizations"] |= scoped({textMateRules: $theme[0].tokenColors})
    | .["editor.semanticTokenColorCustomizations"] |= scoped({enabled: true, rules: $theme[0].semanticTokenColors})
  ' "$file" > "$tmp" 2>/dev/null; then
    if ! cp "$tmp" "$file"; then
      echo "omawsl: couldn't write to $file - skipping the VS Code theme sync for it." >&2
      echo "See docs/windows-setup.md#vscode-theme for the manual steps." >&2
    fi
    rm -f "$tmp"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

# omawsl_theme_apply_vscode <theme_dir>
# Applies the theme colors to Remote-WSL and native VS Code/Cursor settings.json
# files without starting any Windows program. Uses a single batched jq pass for
# strict JSON files and falls back to comment-preserving JSONC edits otherwise.
omawsl_theme_apply_vscode() {
  local theme_dir="$1"
  command -v jq &>/dev/null || return 0

  local theme_file
  theme_file="$(mktemp)"
  if ! omawsl_vscode_theme_render "$theme_dir/vscode-palette.json" > "$theme_file"; then
    rm -f "$theme_file"
    return 0
  fi

  local theme_type base="Default Dark Modern" scope="[Default Dark Modern][Dark Modern]"
  theme_type="$(jq -r .type "$theme_file" 2>/dev/null || true)"
  if [[ "$theme_type" == light ]]; then
    base="Default Light Modern"
    scope="[Default Light Modern][Light Modern]"
  fi

  # Resolve the Windows profile once (avoids duplicate /mnt/c drvfs scans).
  local profile=""
  if profile="$(omawsl_windows_userprofile)"; then
    omawsl_theme_ensure_vscode_settings_exists "$(omawsl_native_vscode_settings_path "$profile")"
    omawsl_theme_ensure_vscode_settings_exists "$profile/AppData/Roaming/Cursor/User/settings.json"
  fi

  # Lazily extracted only if a JSONC file is encountered.
  local jsonc_loaded=0 colors="" token_rules="" semantic="" scoped=""
  local file
  while IFS= read -r file; do
    [[ -f "$file" ]] || continue
    if ! cp "$file" "$file.bak"; then
      echo "omawsl: couldn't back up $file - skipping the VS Code theme sync for it." >&2
      echo "See docs/windows-setup.md#vscode-theme for the manual steps." >&2
      continue
    fi

    if _omawsl_vscode_apply_strict_json "$file" "$base" "$scope" "$theme_file"; then
      continue
    fi

    # JSONC fallback: extract the three payload chunks once, then edit on a local
    # temp copy so drvfs only sees a single final write-back.
    if [[ "$jsonc_loaded" -eq 0 ]]; then
      jsonc_loaded=1
      {
        IFS= read -r colors
        IFS= read -r token_rules
        IFS= read -r semantic
      } < <(jq -c '.colors, {textMateRules: .tokenColors}, {enabled: true, rules: .semanticTokenColors}' "$theme_file")
      scoped="(if type == \"object\" then . else {} end)
        | del(.[\"[Default Dark Modern]\"], .[\"[Default Light Modern]\"],
              .[\"[Default Dark Modern][Dark Modern]\"], .[\"[Default Light Modern][Light Modern]\"])
        + {\"$scope\": \$v}"
    fi

    local work
    work="$(mktemp)"
    cp "$file" "$work"
    OMAWSL_JSON_NO_BACKUP=1 omawsl_theme_set_vscode_settings "$work" "$base"
    OMAWSL_JSON_NO_BACKUP=1 omawsl_json_update_value "$work" workbench.colorCustomizations "$scoped" "$colors"
    OMAWSL_JSON_NO_BACKUP=1 omawsl_json_update_value "$work" editor.tokenColorCustomizations "$scoped" "$token_rules"
    OMAWSL_JSON_NO_BACKUP=1 omawsl_json_update_value "$work" editor.semanticTokenColorCustomizations "$scoped" "$semantic"
    cp "$work" "$file" || true
    rm -f "$work"
  done < <(omawsl_theme_vscode_settings_files "$profile")

  rm -f "$theme_file"
}
