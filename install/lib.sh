#!/usr/bin/env bash
# Shared dependency-free helpers sourced by install.sh, installers, and bin/omawsl.

[[ -n "${_OMAWSL_LIB_SOURCED:-}" ]] && return 0
_OMAWSL_LIB_SOURCED=1

# omawsl_version_ge <version> <minimum>
# Compares two "MAJOR.MINOR" strings using pure bash arithmetic (no bc).
omawsl_version_ge() {
  local version="$1" minimum="$2"
  local v_major="${version%%.*}" m_major="${minimum%%.*}"
  local v_minor="${version#*.}" m_minor="${minimum#*.}"
  v_minor="${v_minor%%.*}" m_minor="${m_minor%%.*}"
  if (( 10#$v_major > 10#$m_major )); then
    return 0
  elif (( 10#$v_major < 10#$m_major )); then
    return 1
  else
    (( 10#$v_minor >= 10#$m_minor ))
  fi
}

# omawsl_list_has <comma_delimited_list> <item>
# Whole-token membership check on a comma-delimited string.
omawsl_list_has() {
  [[ ",$1," == *",$2,"* ]]
}

# omawsl_is_wsl2_kernel <kernel_release_string>
omawsl_is_wsl2_kernel() {
  [[ "$1" == *microsoft-standard-WSL2* ]]
}

# omawsl_is_wsl2
omawsl_is_wsl2() {
  omawsl_is_wsl2_kernel "$(uname -r)"
}

# omawsl_choices_dir
# Directory holding persisted choices and version state (overridable via OMAWSL_STATE_DIR).
omawsl_choices_dir() {
  printf '%s\n' "${OMAWSL_STATE_DIR:-$HOME/.local/state/omawsl}"
}

# omawsl_save_choice <key> <value>
# Atomically upserts KEY="escaped_value" in choices.env without external grep.
# Escapes backslashes before quotes so omawsl_load_choice reverses it cleanly.
omawsl_save_choice() {
  local key="$1" value="$2"
  local dir="${OMAWSL_STATE_DIR:-$HOME/.local/state/omawsl}"
  mkdir -p "$dir"

  local file="$dir/choices.env"
  local tmp
  tmp="$(mktemp "$dir/.choices.env.XXXXXX")"

  local prefix="${key}=" line
  if [[ -f "$file" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      [[ "$line" == "$prefix"* ]] && continue
      printf '%s\n' "$line"
    done < "$file" > "$tmp"
  fi

  local escaped="${value//\\/\\\\}"
  escaped="${escaped//\"/\\\"}"
  printf '%s="%s"\n' "$key" "$escaped" >> "$tmp"
  mv "$tmp" "$file"
}

# omawsl_load_choice <key>
# Prints the persisted value for <key>, or an empty line if unset.
# Reads in pure bash (zero forks) and never sources/evals choices.env, so
# values containing `$`, backticks, or quotes cannot execute code.
omawsl_load_choice() {
  local key="$1"
  local file="${OMAWSL_STATE_DIR:-$HOME/.local/state/omawsl}/choices.env"
  if [[ ! -f "$file" ]]; then
    printf '\n'
    return 0
  fi

  local prefix="${key}=" line matched=""
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" == "$prefix"* ]] && matched="$line"
  done < "$file"

  if [[ -z "$matched" ]]; then
    printf '\n'
    return 0
  fi

  matched="${matched#"$prefix"}"
  matched="${matched#\"}"
  matched="${matched%\"}"
  matched="${matched//\\\"/\"}"
  matched="${matched//\\\\/\\}"
  printf '%s\n' "$matched"
}

# omawsl_docker_reachable
# True if `docker` is on PATH and functional (not an unintegrated Docker Desktop shim).
omawsl_docker_reachable() {
  command -v docker &>/dev/null && docker info &>/dev/null
}

# omawsl_code_reachable
omawsl_code_reachable() {
  command -v code &>/dev/null
}

# omawsl_cursor_reachable
omawsl_cursor_reachable() {
  command -v cursor &>/dev/null
}

# omawsl_windows_userprofile
# Resolves the Windows profile path under /mnt/c/Users purely by reading the
# filesystem (never starts cmd.exe or powershell.exe). Overridable via
# OMAWSL_WINDOWS_USERS_DIR for tests.
omawsl_windows_userprofile() {
  local users_dir="${OMAWSL_WINDOWS_USERS_DIR:-/mnt/c/Users}" dir name
  local -a profiles=()
  for dir in "$users_dir"/*/; do
    dir="${dir%/}"
    name="${dir##*/}"
    case "$name" in
      Default|"Default User"|Public|"All Users"|defaultuser*) continue ;;
    esac
    [[ -d "$dir/AppData" ]] && profiles+=("$dir")
  done

  if ((${#profiles[@]} == 1)); then
    printf '%s\n' "${profiles[0]}"
    return 0
  fi
  ((${#profiles[@]} > 1)) || return 1

  local user="${USER:-}"
  for dir in "${profiles[@]}"; do
    name="${dir##*/}"
    if [[ -n "$user" && "${name,,}" == "${user,,}" ]]; then
      printf '%s\n' "$dir"
      return 0
    fi
  done

  local names=""
  for dir in "${profiles[@]}"; do
    names+="${names:+, }${dir##*/}"
  done
  printf 'omawsl: found several Windows profiles (%s) and none is named %s - skipping the Windows-side theme settings.\n' "$names" "$USER" >&2
  return 1
}

# omawsl_write_version_state <root_dir>
# Copies <root_dir>/version into the state dir so fresh installs start current.
omawsl_write_version_state() {
  local root_dir="$1"
  local dir="${OMAWSL_STATE_DIR:-$HOME/.local/state/omawsl}"
  mkdir -p "$dir"
  cp "$root_dir/version" "$dir/version"
}

# omawsl_merge_csv <a> <b>
# Order-preserving, deduplicated union of two comma-delimited lists.
omawsl_merge_csv() {
  local result="$1" b="$2"
  local -a items=()
  local item
  IFS=',' read -ra items <<< "$b"
  for item in "${items[@]}"; do
    [[ -z "$item" ]] && continue
    if ! omawsl_list_has "$result" "$item"; then
      result="${result:+$result,}$item"
    fi
  done
  printf '%s\n' "$result"
}

# omawsl_remove_from_csv <csv> <item>
# Removes one whole-token item from a comma-delimited list, preserving order.
omawsl_remove_from_csv() {
  local csv="$1" item="$2"
  local -a items=()
  local result="" tok
  IFS=',' read -ra items <<< "$csv"
  for tok in "${items[@]}"; do
    [[ -z "$tok" || "$tok" == "$item" ]] && continue
    result="${result:+$result,}$tok"
  done
  printf '%s\n' "$result"
}

# omawsl_install_npm_cli_wrapper <npm_package> <bin_name>
# Installs <npm_package> under a private mise-managed Node LTS runtime and
# creates $HOME/.local/bin/<bin_name>, filtering benign npm allow-scripts noise.
omawsl_install_npm_cli_wrapper() {
  local package="$1" bin_name="$2"
  local npm_output line
  if ! npm_output="$(mise exec node@lts -- npm install -g "$package" 2>&1)"; then
    printf '%s\n' "$npm_output" >&2
    return 1
  fi

  if [[ -n "$npm_output" ]]; then
    while IFS= read -r line; do
      [[ "$line" == "npm warn allow-scripts"* ]] && continue
      printf '%s\n' "$line"
    done <<< "$npm_output"
  fi

  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/$bin_name" <<WRAPPER
#!/usr/bin/env bash
exec mise exec node@lts -- $bin_name "\$@"
WRAPPER
  chmod +x "$HOME/.local/bin/$bin_name"
}

# omawsl_ensure_bashrc_source_line <bashrc_file> <target_file>
# Idempotently appends one marker-delimited source line without editing user lines.
omawsl_ensure_bashrc_source_line() {
  local bashrc_file="$1" target_file="$2"
  local line
  if [[ -f "$bashrc_file" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      [[ "$line" == *'# >>> omawsl >>>'* ]] && return 0
    done < "$bashrc_file"
  fi
  {
    printf '\n# >>> omawsl >>>\n'
    printf '[ -f "%s" ] && source "%s"\n' "$target_file" "$target_file"
    printf '# <<< omawsl <<<\n'
  } >> "$bashrc_file"
}

# Shared multiplexer picker labels (first-run-choices.sh and `omawsl multiplexer`).
# shellcheck disable=SC2034
OMAWSL_MULTIPLEXER_LABEL_ZELLIJ="Zellij (default)"
OMAWSL_MULTIPLEXER_LABEL_HERDR="Herdr (preview, built for AI coding agents)"

# omawsl_multiplexer_slug <label_or_slug>
omawsl_multiplexer_slug() {
  case "$1" in
    "$OMAWSL_MULTIPLEXER_LABEL_HERDR"|herdr) printf 'herdr\n' ;;
    *) printf 'zellij\n' ;;
  esac
}

# omawsl_bashrc_zellij_autostart_line [bashrc_file]
# Prints the 1-based line number of the first uncommented `zellij setup
# --generate-auto-start` line, or returns 1 if absent.
omawsl_bashrc_zellij_autostart_line() {
  local bashrc_file="${1:-$HOME/.bashrc}"
  [[ -f "$bashrc_file" ]] || return 1
  local line n=0
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1))
    if [[ "$line" =~ ^[^#]*zellij\ setup\ --generate-auto-start ]]; then
      printf '%d\n' "$n"
      return 0
    fi
  done < "$bashrc_file"
  return 1
}

# Shared Herdr notification picker labels.
OMAWSL_HERDR_NOTIFY_LABEL_SOUND="Sound"
OMAWSL_HERDR_NOTIFY_LABEL_OFF="Off"

# omawsl_herdr_notifications_slug <label_or_slug>
omawsl_herdr_notifications_slug() {
  case "$1" in
    "$OMAWSL_HERDR_NOTIFY_LABEL_SOUND"|sound) printf 'sound\n' ;;
    "$OMAWSL_HERDR_NOTIFY_LABEL_OFF"|off) printf 'off\n' ;;
  esac
}

# omawsl_testing_branch [checkout_dir]
# Prints the current branch name when it is not `master`, else returns 1.
omawsl_testing_branch() {
  local dir="${1:-${OMAWSL_HOME:-$HOME/.local/share/omawsl}}"
  local branch
  branch="$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null)" || return 1
  [[ -n "$branch" && "$branch" != master ]] || return 1
  printf '%s\n' "$branch"
}
