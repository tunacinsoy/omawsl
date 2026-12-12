#!/usr/bin/env bash
set -euo pipefail

[[ -n "${_OMAWSL_VSCODE_THEME_SOURCED:-}" ]] && return 0
_OMAWSL_VSCODE_THEME_SOURCED=1

OMAWSL_VSCODE_THEMES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../install/lib.sh
source "$OMAWSL_VSCODE_THEMES_DIR/../install/lib.sh"

# omawsl_strip_jsonc_comments <file>
# Best-effort comment stripper for structural validation only (never written
# back, so hand-written comments in settings.json stay intact). Preserves
# "http://..." by ignoring `//` immediately preceded by `:`.
omawsl_strip_jsonc_comments() {
  sed -E 's#/\*.*\*/##g; s#(^|[^:])//.*$#\1#' "$1"
}

# omawsl_native_vscode_settings_path <profile>
omawsl_native_vscode_settings_path() {
  printf '%s/AppData/Roaming/Code/User/settings.json\n' "$1"
}

# _omawsl_replace_line <file> <line_no> <replacement> <out_file>
# Replaces 1-based line <line_no> via ENVIRON so backslashes, `&`, `/`, and
# embedded newlines pass through verbatim on both GNU and BSD awk.
_omawsl_replace_line() {
  local file="$1" line_no="$2" replacement="$3" out="$4"
  OMAWSL_LINE_CONTENT="$replacement" awk -v n="$line_no" '
    NR == n { print ENVIRON["OMAWSL_LINE_CONTENT"]; next }
    { print }
  ' "$file" > "$out"
}

# _omawsl_json_warn_skip <message>
_omawsl_json_warn_skip() {
  printf '%s\n' "$1" >&2
  printf 'See docs/windows-setup.md#vscode-theme for the manual steps.\n' >&2
}

# _omawsl_jsonc_apply_edit <in_file> <has_key> <key> <filter> <value> <out_file> <display_file>
# Performs one comment-preserving line edit from <in_file> to <out_file>.
# Returns 0 when an edit was written, 1 when skipped (multiline value).
_omawsl_jsonc_apply_edit() {
  local in_file="$1" has_key="$2" key="$3" filter="$4" value="$5" out_file="$6" display_file="$7"
  local key_re="${key//./\\.}" line_no old_line new_line new_value

  if [[ "$has_key" -eq 1 ]]; then
    line_no="$(grep -n "\"$key_re\"" "$in_file" | head -n 1 | cut -d: -f1)"
    old_line="$(sed -n "${line_no}p" "$in_file")"
    local prefix old_value rest
    local key_part="^(.*\"$key_re\"[[:space:]]*:[[:space:]]*)"
    local string_value='("([^"\\]|\\.)*")(.*)$'
    local object_value='([[{].*[]}])([[:space:]]*,?[[:space:]]*)$'
    if [[ "$old_line" =~ $key_part$string_value ]]; then
      prefix="${BASH_REMATCH[1]}" old_value="${BASH_REMATCH[2]}" rest="${BASH_REMATCH[4]}"
    elif [[ "$old_line" =~ $key_part$object_value ]] &&
      jq empty <<< "${BASH_REMATCH[2]}" 2>/dev/null; then
      prefix="${BASH_REMATCH[1]}" old_value="${BASH_REMATCH[2]}" rest="${BASH_REMATCH[3]}"
    else
      printf "omawsl: %s in %s spans several lines - leaving your own setting alone, skipping the %s sync.\n" \
        "$key" "$display_file" "$key" >&2
      return 1
    fi
    new_value="$(jq -c --argjson v "$value" "$filter" <<< "$old_value")"
    new_line="$prefix$new_value$rest"
    _omawsl_replace_line "$in_file" "$line_no" "$new_line" "$out_file"
  else
    local before after
    new_value="$(jq -cn --argjson v "$value" "null | $filter")"
    line_no="$(grep -n '{' "$in_file" | head -n 1 | cut -d: -f1)"
    old_line="$(sed -n "${line_no}p" "$in_file")"
    before="${old_line%%\{*}"
    after="${old_line#*\{}"
    printf -v new_line '%s{\n  "%s": %s,\n%s' "$before" "$key" "$new_value" "$after"
    _omawsl_replace_line "$in_file" "$line_no" "$new_line" "$out_file"
  fi
}

# omawsl_json_update_value <settings_file> <key> <jq_filter> [<json>]
# Updates one top-level key in a JSON or JSONC settings.json using <jq_filter>
# with <json> bound to $v. Backs up to <settings_file>.bak unless
# OMAWSL_JSON_NO_BACKUP=1. Edits JSONC line-by-line so comments survive and
# re-validates before committing.
omawsl_json_update_value() {
  local settings_file="$1" key="$2" filter="$3" value="${4:-null}"
  [[ -f "$settings_file" ]] || return 0
  command -v jq &>/dev/null || return 0

  if [[ "${OMAWSL_JSON_NO_BACKUP:-}" != 1 ]] && ! cp "$settings_file" "$settings_file.bak"; then
    _omawsl_json_warn_skip "omawsl: couldn't back up $settings_file - skipping the $key sync."
    return 0
  fi

  # Fast path: strict JSON - validate and transform in one jq pass.
  local tmp
  tmp="$(mktemp)"
  if jq --arg key "$key" --argjson v "$value" ".[\$key] |= ($filter)" "$settings_file" > "$tmp" 2>/dev/null; then
    if ! cp "$tmp" "$settings_file"; then
      _omawsl_json_warn_skip "omawsl: couldn't write to $settings_file - skipping the $key sync."
    fi
    rm -f "$tmp"
    return 0
  fi
  rm -f "$tmp"

  # JSONC path: validate a comment-stripped copy, edit the original line-by-line.
  local stripped has_key
  stripped="$(mktemp)"
  omawsl_strip_jsonc_comments "$settings_file" > "$stripped"
  if ! has_key="$(jq -r --arg key "$key" 'if has($key) then 1 else 0 end' "$stripped" 2>/dev/null)"; then
    _omawsl_json_warn_skip "omawsl: $settings_file isn't valid JSON - skipping the $key sync."
    rm -f "$stripped"
    return 0
  fi

  local tmp_edited
  tmp_edited="$(mktemp)"
  if ! _omawsl_jsonc_apply_edit "$settings_file" "$has_key" "$key" "$filter" "$value" "$tmp_edited" "$settings_file"; then
    rm -f "$stripped" "$tmp_edited"
    return 0
  fi

  # Re-validate edited output before committing; roll back on any syntax error.
  local recheck
  recheck="$(mktemp)"
  omawsl_strip_jsonc_comments "$tmp_edited" > "$recheck"
  if jq empty "$recheck" 2>/dev/null; then
    if ! cp "$tmp_edited" "$settings_file"; then
      _omawsl_json_warn_skip "omawsl: couldn't write to $settings_file - skipping the $key sync."
    fi
  else
    _omawsl_json_warn_skip "omawsl: the $key sync edit to $settings_file produced invalid JSON - leaving it untouched (backup at $settings_file.bak)."
  fi
  rm -f "$stripped" "$tmp_edited" "$recheck"
}

# omawsl_json_set_string_value <settings_file> <key> <value>
omawsl_json_set_string_value() {
  # shellcheck disable=SC2016
  omawsl_json_update_value "$1" "$2" '$v' "$(jq -n --arg v "$3" '$v')"
}

# omawsl_vscode_theme_render <palette_json>
# Renders themes/vscode-theme.json.tpl with every {{ slot }} filled from
# <palette_json> in a single awk pass (replaces the old O(N*M) bash loop).
omawsl_vscode_theme_render() {
  local palette="$1"
  local tpl="$OMAWSL_VSCODE_THEMES_DIR/vscode-theme.json.tpl"
  [[ -f "$palette" && -f "$tpl" ]] || return 1

  local entries
  entries="$(jq -r 'to_entries[] | "\(.key)\t\(.value)"' "$palette")" || return 1

  awk -F'\t' '
    NR == FNR { map["{{ " $1 " }}"] = $2; next }
    {
      out = ""
      s = $0
      while (match(s, /\{\{ [^}]+ \}\}/)) {
        tok = substr(s, RSTART, RLENGTH)
        out = out substr(s, 1, RSTART - 1) ((tok in map) ? map[tok] : tok)
        s = substr(s, RSTART + RLENGTH)
      }
      print out s
    }
  ' <(printf '%s\n' "$entries") "$tpl"
}

# omawsl_theme_set_vscode_settings <settings_file> <color_theme>
omawsl_theme_set_vscode_settings() {
  omawsl_json_set_string_value "$1" "workbench.colorTheme" "$2"
}

# omawsl_theme_ensure_vscode_settings_exists <settings_file>
# Creates an empty `{}` settings.json only if the app's top-level data dir
# already exists (meaning the app is installed and has run at least once).
omawsl_theme_ensure_vscode_settings_exists() {
  local settings_file="$1"
  [[ -f "$settings_file" ]] && return 0
  local app_dir
  app_dir="$(dirname "$(dirname "$settings_file")")"
  [[ -d "$app_dir" ]] || return 0
  mkdir -p "$(dirname "$settings_file")"
  printf '{}\n' > "$settings_file"
}

# _omawsl_theme_apply_vscode_file <file> <payload_file>
# Applies all 4 VS Code theme settings to a single file: 1 jq pass + 1 write
# for strict JSON, or a batched validate-once/write-once pass for JSONC.
_omawsl_theme_apply_vscode_file() {
  local file="$1" payload_file="$2"

  if ! cp "$file" "$file.bak"; then
    _omawsl_json_warn_skip "omawsl: couldn't back up $file - skipping the VS Code theme sync for it."
    return 0
  fi

  # Fast path: strict JSON - apply all 4 keys in one jq call and one write.
  local tmp
  tmp="$(mktemp)"
  if jq --slurpfile pf "$payload_file" '
    ($pf[0]) as $p |
    def set_scoped($val):
      (if type == "object" then . else {} end)
      | del(
          .["[Default Dark Modern]"],
          .["[Default Light Modern]"],
          .["[Default Dark Modern][Dark Modern]"],
          .["[Default Light Modern][Light Modern]"]
        )
      + {($p.scope): $val};
    .["workbench.colorTheme"] = $p.base
    | .["workbench.colorCustomizations"] |= set_scoped($p.colors)
    | .["editor.tokenColorCustomizations"] |= set_scoped($p.tokens)
    | .["editor.semanticTokenColorCustomizations"] |= set_scoped($p.semantic)
  ' "$file" > "$tmp" 2>/dev/null; then
    if ! cp "$tmp" "$file"; then
      _omawsl_json_warn_skip "omawsl: couldn't write to $file - skipping the VS Code theme sync for it."
    fi
    rm -f "$tmp"
    return 0
  fi
  rm -f "$tmp"

  # JSONC fallback: validate once, batch all 4 edits in a scratch file,
  # re-validate once, and write the target file once.
  local stripped
  stripped="$(mktemp)"
  omawsl_strip_jsonc_comments "$file" > "$stripped"
  local has_theme has_colors has_tokens has_semantic
  if ! {
    IFS= read -r has_theme
    IFS= read -r has_colors
    IFS= read -r has_tokens
    IFS= read -r has_semantic
  } < <(jq -r '
    (if has("workbench.colorTheme") then 1 else 0 end),
    (if has("workbench.colorCustomizations") then 1 else 0 end),
    (if has("editor.tokenColorCustomizations") then 1 else 0 end),
    (if has("editor.semanticTokenColorCustomizations") then 1 else 0 end)
  ' "$stripped" 2>/dev/null); then
    _omawsl_json_warn_skip "omawsl: $file isn't valid JSON - skipping the VS Code theme sync for it."
    rm -f "$stripped"
    return 0
  fi
  rm -f "$stripped"

  local base_json scope colors tokens semantic
  {
    IFS= read -r base_json
    IFS= read -r scope
    IFS= read -r colors
    IFS= read -r tokens
    IFS= read -r semantic
  } < <(jq -r '(.base | tojson), .scope, (.colors | tojson), (.tokens | tojson), (.semantic | tojson)' "$payload_file")

  local scoped_filter="(if type == \"object\" then . else {} end)
    | del(.[\"[Default Dark Modern]\"], .[\"[Default Light Modern]\"],
          .[\"[Default Dark Modern][Dark Modern]\"], .[\"[Default Light Modern][Light Modern]\"])
    + {\"$scope\": \$v}"

  local work step recheck changed=0
  work="$(mktemp)"
  step="$(mktemp)"
  cp "$file" "$work"

  # shellcheck disable=SC2016
  if _omawsl_jsonc_apply_edit "$work" "$has_theme" workbench.colorTheme '$v' "$base_json" "$step" "$file"; then
    mv "$step" "$work"
    changed=1
  fi
  if _omawsl_jsonc_apply_edit "$work" "$has_colors" workbench.colorCustomizations "$scoped_filter" "$colors" "$step" "$file"; then
    mv "$step" "$work"
    changed=1
  fi
  if _omawsl_jsonc_apply_edit "$work" "$has_tokens" editor.tokenColorCustomizations "$scoped_filter" "$tokens" "$step" "$file"; then
    mv "$step" "$work"
    changed=1
  fi
  if _omawsl_jsonc_apply_edit "$work" "$has_semantic" editor.semanticTokenColorCustomizations "$scoped_filter" "$semantic" "$step" "$file"; then
    mv "$step" "$work"
    changed=1
  fi

  if [[ "$changed" -eq 1 ]]; then
    recheck="$(mktemp)"
    omawsl_strip_jsonc_comments "$work" > "$recheck"
    if jq empty "$recheck" 2>/dev/null; then
      if ! cp "$work" "$file"; then
        _omawsl_json_warn_skip "omawsl: couldn't write to $file - skipping the VS Code theme sync for it."
      fi
    else
      _omawsl_json_warn_skip "omawsl: the VS Code theme sync edit to $file produced invalid JSON - leaving it untouched (backup at $file.bak)."
    fi
    rm -f "$recheck"
  fi
  rm -f "$work" "$step"
}

# omawsl_theme_apply_vscode <theme_dir>
# Applies the theme's colors to VS Code and Cursor (Remote-WSL and native
# Windows settings) via settings.json alone - never runs Windows binaries.
omawsl_theme_apply_vscode() {
  local theme_dir="$1"
  command -v jq &>/dev/null || return 0

  # Resolve the Windows profile once and collect existing target files before
  # rendering the 1,300-line theme template (zero work if no editor is present).
  local -a settings_files=(
    "$HOME/.vscode-server/data/Machine/settings.json"
    "$HOME/.cursor-server/data/Machine/settings.json"
  )
  local profile
  if profile="$(omawsl_windows_userprofile)"; then
    local native_code native_cursor
    native_code="$(omawsl_native_vscode_settings_path "$profile")"
    native_cursor="$profile/AppData/Roaming/Cursor/User/settings.json"
    omawsl_theme_ensure_vscode_settings_exists "$native_code"
    omawsl_theme_ensure_vscode_settings_exists "$native_cursor"
    settings_files+=("$native_code" "$native_cursor")
  fi

  local -a existing_files=()
  local file
  for file in "${settings_files[@]}"; do
    [[ -f "$file" ]] && existing_files+=("$file")
  done
  ((${#existing_files[@]} > 0)) || return 0

  local theme
  theme="$(omawsl_vscode_theme_render "$theme_dir/vscode-palette.json")" || return 0

  # Build the combined payload once (single jq call over the rendered theme).
  local payload_file
  payload_file="$(mktemp)"
  jq -c '
    (if .type == "light" then "Default Light Modern" else "Default Dark Modern" end) as $base |
    (if .type == "light" then "[Default Light Modern][Light Modern]" else "[Default Dark Modern][Dark Modern]" end) as $scope |
    {
      base: $base,
      scope: $scope,
      colors: .colors,
      tokens: {textMateRules: .tokenColors},
      semantic: {enabled: true, rules: .semanticTokenColors}
    }
  ' <<< "$theme" > "$payload_file"

  for file in "${existing_files[@]}"; do
    _omawsl_theme_apply_vscode_file "$file" "$payload_file"
  done

  rm -f "$payload_file"
}

# omawsl_theme_vscode_settings_files
# Lists all candidate VS Code/Cursor settings.json paths (Remote-WSL + native).
omawsl_theme_vscode_settings_files() {
  printf '%s\n' \
    "$HOME/.vscode-server/data/Machine/settings.json" \
    "$HOME/.cursor-server/data/Machine/settings.json"
  local profile
  if profile="$(omawsl_windows_userprofile 2>/dev/null)"; then
    omawsl_native_vscode_settings_path "$profile"
    printf '%s/AppData/Roaming/Cursor/User/settings.json\n' "$profile"
  fi
}
