#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

OMAWSL_CLAUDE_HOOK_MARK="bin/omawsl-claude-notify"

# Unguarded install/update step reused by `omawsl update` (orphan-tools.sh).
omawsl_herdr_install_steps() {
  curl -fsSL https://herdr.dev/install.sh | sh
}

# Maps an omawsl theme slug to Herdr's built-in theme (or "terminal" to inherit
# the Windows Terminal palette synced by `omawsl theme`).
omawsl_herdr_theme_name() {
  case "$1" in
    catppuccin|dracula|gruvbox|kanagawa|nord|one-dark|solarized|tokyo-night) echo "$1" ;;
    rose-pine) echo "rose-pine-dawn" ;;
    *) echo "terminal" ;;
  esac
}

# Rewrites only the [theme] `name = "..."` line in Herdr's config and reloads
# a running server if present.
omawsl_herdr_apply_theme() {
  local config_file="$HOME/.config/herdr/config.toml" line found=0
  [[ -f "$config_file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" == 'name = "'* ]]; then
      found=1
      break
    fi
  done < "$config_file"
  [[ "$found" -eq 1 ]] || return 0

  local herdr_theme
  herdr_theme="$(omawsl_herdr_theme_name "$1")"
  omawsl_sed_replace "$config_file" "s/^name = \".*\"/name = \"$herdr_theme\"/"
  if command -v herdr &>/dev/null; then
    herdr server reload-config >/dev/null 2>&1 || true
  fi
}

# omawsl_toml_set <file> <table1> <key1> <val1> [<table2> <key2> <val2> ...]
# Sets one or more `key = value` lines inside standard `[table]` sections in a
# single awk pass, preserving all other lines. Appends missing keys at the end
# of their table and missing tables at EOF. Values are written verbatim.
omawsl_toml_set() {
  local file="$1"; shift
  (($# >= 3 && $# % 3 == 0)) || return 1

  local spec=""
  while (($# >= 3)); do
    spec+="${1}"$'\x1f'"${2}"$'\x1f'"${3}"$'\n'
    shift 3
  done

  local tmp
  tmp="$(mktemp)"
  awk -v spec="$spec" '
    BEGIN {
      n = split(spec, recs, "\n")
      count = 0
      for (i = 1; i <= n; i++) {
        if (recs[i] == "") continue
        split(recs[i], f, "\x1f")
        count++
        tbl[count] = "[" f[1] "]"
        key[count] = f[2]
        out[count] = f[2] " = " f[3]
      }
      cur = ""
    }
    function flush_table(    i) {
      if (cur == "") return
      for (i = 1; i <= count; i++) {
        if (tbl[i] == cur && !done[i]) { print out[i]; done[i] = 1 }
      }
    }
    /^[[:space:]]*\[/ {
      flush_table()
      cur = ""
      for (i = 1; i <= count; i++) {
        if ($0 == tbl[i]) { cur = tbl[i]; seen[i] = 1 }
      }
      print
      next
    }
    cur != "" {
      matched = 0
      for (i = 1; i <= count; i++) {
        if (tbl[i] == cur && $0 ~ "^[[:space:]]*" key[i] "[[:space:]]*=") {
          if (!done[i]) { print out[i]; done[i] = 1 }
          matched = 1
          break
        }
      }
      if (matched) next
    }
    { print }
    END {
      flush_table()
      for (i = 1; i <= count; i++) {
        if (!seen[i]) {
          if (!appended[tbl[i]]) {
            print ""
            print tbl[i]
            appended[tbl[i]] = 1
          }
          print out[i]
        }
      }
    }
  ' "$file" > "$tmp"
  cat "$tmp" > "$file"
  rm -f "$tmp"
}

# Disables Herdr's built-in alerts (omawsl-claude-notify/omawsl-copilot-notify
# handle agent notifications instead) and reloads a running server if present.
omawsl_herdr_apply_notifications() {
  local config_file="$HOME/.config/herdr/config.toml"
  [[ -f "$config_file" ]] || return 0
  omawsl_toml_set "$config_file" \
    ui.sound enabled false \
    ui.toast delivery '"off"'
  if command -v herdr &>/dev/null; then
    herdr server reload-config >/dev/null 2>&1 || true
  fi
}

# Adds omawsl's Stop, Notification, and PreToolUse(AskUserQuestion) hooks to
# ~/.claude/settings.json without clobbering user hooks, repointing stale paths
# from moved checkouts or dev worktrees.
omawsl_claude_hooks_install() {
  local dir="$HOME/.claude"
  local file="$dir/settings.json"
  if [[ ! -d "$dir" ]]; then
    echo "omawsl: Claude Code hasn't run yet, so it can't notify you - start it once, then run: omawsl notifications" >&2
    return 0
  fi
  if ! command -v jq &>/dev/null; then
    echo "omawsl: jq is missing, so Claude Code can't be set up to notify you - install it (sudo apt-get install jq), then run: omawsl notifications" >&2
    return 0
  fi
  [[ -f "$file" ]] || echo '{}' > "$file"
  if ! jq -e 'type == "object"' "$file" >/dev/null 2>&1; then
    echo "omawsl: $file isn't valid JSON - leaving it alone, so Claude Code won't notify you. Fix it, then run: omawsl notifications" >&2
    return 0
  fi
  local root="${OMAWSL_HERDR_REPO_ROOT:-$OMAWSL_ROOT_DIR}"
  local tmp
  tmp="$(mktemp)"
  jq --arg cmd "\"$root/bin/omawsl-claude-notify\"" --arg mark "$OMAWSL_CLAUDE_HOOK_MARK" '
    def add($event; $matcher; $arg):
      if any(.hooks[$event][]?.hooks[]?; (.command // "") | contains($mark)) then .
      else .hooks[$event] += [
        (if $matcher then {matcher: $matcher} else {} end)
        + {hooks: [{type: "command", command: ($cmd + " " + $arg), async: true, timeout: 10}]}
      ]
      end;
    def ours: (.command // "") | contains($mark);
    def current: (.command // "") | startswith($cmd + " ");
    .hooks //= {}
    | .hooks |= with_entries(
        if (.value | type) == "array" then
          .value |= map(
            if (.hooks | type) == "array" and any(.hooks[]; ours and (current | not))
            then (.hooks |= map(select(ours and (current | not) | not))) | select((.hooks | length) > 0)
            else . end)
        else . end)
    | add("Stop"; null; "stop")
    | add("Notification"; null; "notify")
    | add("PreToolUse"; "AskUserQuestion"; "ask")
  ' "$file" > "$tmp" && cat "$tmp" > "$file"
  rm -f "$tmp"
}

# Removes only omawsl's hook entries from ~/.claude/settings.json, leaving
# untouched files byte-for-byte identical.
omawsl_claude_hooks_remove() {
  local file="$HOME/.claude/settings.json" line found=0
  [[ -f "$file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" == *"$OMAWSL_CLAUDE_HOOK_MARK"* ]]; then
      found=1
      break
    fi
  done < "$file"
  [[ "$found" -eq 1 ]] || return 0
  command -v jq &>/dev/null || return 0
  jq -e 'type == "object"' "$file" >/dev/null 2>&1 || return 0

  local tmp
  tmp="$(mktemp)"
  jq --arg mark "$OMAWSL_CLAUDE_HOOK_MARK" '
    if (.hooks | type) != "object" then . else
      .hooks |= with_entries(
        .value |= (if type == "array" then
          map(if (.hooks | type) == "array"
              then .hooks |= map(select((.command // "") | contains($mark) | not))
              else . end)
          | map(select((.hooks | type) != "array" or (.hooks | length) > 0))
        else . end)
      )
      | .hooks |= with_entries(select(.value != []))
      | if .hooks == {} then del(.hooks) else . end
    end
  ' "$file" > "$tmp" && cat "$tmp" > "$file"
  rm -f "$tmp"
}

omawsl_copilot_hooks_file() {
  printf '%s\n' "${COPILOT_HOME:-$HOME/.copilot}/hooks/omawsl.json"
}

omawsl_copilot_hooks_install() {
  command -v copilot &>/dev/null ||
    omawsl_list_has "$(omawsl_load_choice OMAWSL_EDITORS)" "GitHub Copilot CLI" ||
    return 0
  local root="${OMAWSL_HERDR_REPO_ROOT:-$OMAWSL_ROOT_DIR}"
  local file cmd
  file="$(omawsl_copilot_hooks_file)"
  cmd="\\\"$root/bin/omawsl-copilot-notify\\\""
  mkdir -p "${file%/*}"
  cat > "$file" <<EOF
{
  "version": 1,
  "hooks": {
    "agentStop": [{"type": "command", "bash": "$cmd stop", "timeoutSec": 10}],
    "notification": [{"type": "command", "bash": "$cmd notify", "timeoutSec": 10}]
  }
}
EOF
}

omawsl_copilot_hooks_remove() {
  rm -f "$(omawsl_copilot_hooks_file)"
}

# Configures paplay/freedesktop sounds (via WSLg PulseAudio, Linux-only) and
# agent hooks for `sound` or removes hooks for `off`.
omawsl_herdr_setup_notifications() {
  local slug="$1"
  if [[ "$slug" == sound ]]; then
    local sounds="${OMAWSL_NOTIFY_SOUND_DIR:-/usr/share/sounds/freedesktop/stereo}"
    if ! command -v paplay &>/dev/null || [[ ! -f "$sounds/complete.oga" ]]; then
      sudo apt-get install -y pulseaudio-utils sound-theme-freedesktop || true
      hash -r
    fi
    if ! command -v paplay &>/dev/null; then
      echo "omawsl: couldn't install pulseaudio-utils (paplay) - agents can't play sounds without it." >&2
      return 1
    fi
    if [[ ! -f "$sounds/complete.oga" ]]; then
      echo "omawsl: couldn't install sound-theme-freedesktop - agents have no sounds to play without it." >&2
      return 1
    fi
    [[ -n "${PULSE_SERVER:-}" ]] ||
      echo "omawsl: no WSLg audio here (PULSE_SERVER is unset) - sounds won't be heard until WSLg is available." >&2
  fi
  case "$slug" in
    off)
      omawsl_claude_hooks_remove
      omawsl_copilot_hooks_remove
      ;;
    *)
      omawsl_claude_hooks_install
      omawsl_copilot_hooks_install
      ;;
  esac
  omawsl_herdr_apply_notifications
}

# Reads the currently applied omawsl theme from zellij's config in pure bash.
omawsl_zellij_current_theme() {
  local config_file="$HOME/.config/zellij/config.kdl" line
  [[ -f "$config_file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" =~ ^theme\ \"([^\"]*)\" ]]; then
      printf '%s\n' "${BASH_REMATCH[1]}"
      return 0
    fi
  done < "$config_file"
}

# Copy-if-absent deployment of configs/herdr.toml, adopting the active omawsl
# theme and any pre-selected notifications choice.
omawsl_install_herdr_config() {
  local root="${OMAWSL_HERDR_REPO_ROOT:-$OMAWSL_ROOT_DIR}"
  local config_file="$HOME/.config/herdr/config.toml"
  [[ -f "$config_file" ]] && return 0
  mkdir -p "${config_file%/*}"
  sed "s#@OMAWSL_ROOT@#$root#g" "$root/configs/herdr.toml" > "$config_file"

  local theme
  theme="$(omawsl_zellij_current_theme)"
  [[ -n "$theme" ]] && omawsl_herdr_apply_theme "$theme"

  local notifications
  notifications="$(omawsl_load_choice OMAWSL_HERDR_NOTIFICATIONS)"
  if [[ -n "$notifications" ]]; then
    omawsl_herdr_setup_notifications "$notifications" ||
      echo "omawsl: Herdr notifications not fully set up - retry with: omawsl notifications $notifications" >&2
  fi
}

# Hands a running stale Herdr server over to the newly installed binary.
omawsl_herdr_handoff_if_stale() {
  command -v herdr &>/dev/null || return 0
  command -v jq &>/dev/null || return 0
  local bin new
  bin="$(command -v herdr)"
  new="$(omawsl_extract_semver "$(herdr --version 2>/dev/null || true)")"
  [[ -n "$new" ]] || return 0
  herdr status server --json 2>/dev/null |
    jq -e --arg v "$new" '.running == true and (.version != $v or .server_binary_stale == true)' >/dev/null 2>&1 ||
    return 0
  local out
  if out="$(herdr server live-handoff --import-exe "$bin" --expected-version "$new" 2>&1)" &&
    ! jq -e '.error' <<< "$out" >/dev/null 2>&1; then
    echo "omawsl: moved your Herdr session to the new server ($new)."
  else
    echo "omawsl: Herdr $new is installed, but your running session is still on the old server. Finish with: herdr server live-handoff --import-exe $bin --expected-version $new"
  fi
}

omawsl_herdr_ensure_installed() {
  command -v herdr &>/dev/null && return 0
  omawsl_herdr_install_steps || true
  hash -r
  command -v herdr &>/dev/null
}

omawsl_install_herdr() {
  [[ "${OMAWSL_MULTIPLEXER:-}" == herdr ]] || return 0
  if ! omawsl_herdr_ensure_installed; then
    echo "omawsl: Herdr couldn't be installed - new terminals will open zellij. Try again later with: omawsl multiplexer herdr" >&2
    export OMAWSL_MULTIPLEXER=zellij
    omawsl_save_choice OMAWSL_MULTIPLEXER zellij
    return 0
  fi
  omawsl_install_herdr_config
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_install_herdr
fi
