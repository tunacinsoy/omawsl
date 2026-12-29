#!/usr/bin/env bash
# Core shared library for omawsl.
# Pure bash where possible (runs before apt/tooling is installed, and sourced
# on hot CLI paths). Include-guarded so repeated sourcing across modules is a no-op.

[[ -n "${_OMAWSL_LIB_LOADED:-}" ]] && return 0
_OMAWSL_LIB_LOADED=1

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _omawsl_lib_dir="${BASH_SOURCE[0]%/*}"
  [[ "$_omawsl_lib_dir" == "${BASH_SOURCE[0]}" ]] && _omawsl_lib_dir="."
  OMAWSL_ROOT_DIR="$(cd "$_omawsl_lib_dir/.." && pwd)"
  unset _omawsl_lib_dir
fi

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

OMAWSL_MULTIPLEXER_LABEL_ZELLIJ="Zellij (default)"
OMAWSL_MULTIPLEXER_LABEL_HERDR="Herdr (preview, built for AI coding agents)"

OMAWSL_HERDR_NOTIFY_LABEL_SOUND="Sound"
OMAWSL_HERDR_NOTIFY_LABEL_OFF="Off"

# ---------------------------------------------------------------------------
# Pure-bash string, version, line, and CSV utilities
# ---------------------------------------------------------------------------

# omawsl_version_ge <version> <minimum>
# Compares MAJOR.MINOR strings in pure bash (no bc dependency).
omawsl_version_ge() {
  local version="$1" minimum="$2"
  local v_major="${version%%.*}" m_major="${minimum%%.*}"
  local v_minor="${version#*.}" m_minor="${minimum#*.}"
  v_minor="${v_minor%%.*}" m_minor="${m_minor%%.*}"
  if (( 10#$v_major > 10#$m_major )); then
    return 0
  elif (( 10#$v_major < 10#$m_major )); then
    return 1
  fi
  (( 10#$v_minor >= 10#$m_minor ))
}

# omawsl_extract_semver <text>
# Prints the first X.Y.Z token from <text>, or empty string if absent.
omawsl_extract_semver() {
  if [[ "$1" =~ ([0-9]+\.[0-9]+\.[0-9]+) ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  fi
  return 0
}

# omawsl_lines_has <multiline_text> <needle>
# Exact whole-line membership check in pure bash (zero forks, zero SIGPIPE).
omawsl_lines_has() {
  [[ -n "$1" && $'\n'"$1"$'\n' == *$'\n'"$2"$'\n'* ]]
}

# omawsl_list_has <csv> <item>
# Whole-token membership check on a comma-delimited string.
omawsl_list_has() {
  [[ ",$1," == *",$2,"* ]]
}

# omawsl_join_csv <items...>
# Joins arguments with commas in pure bash (zero forks).
omawsl_join_csv() {
  local IFS=','
  printf '%s\n' "$*"
}

# omawsl_merge_csv <a> <b>
# Order-preserving, deduplicated union of two comma-delimited lists.
omawsl_merge_csv() {
  local result="$1" b="$2" item
  local -a items=()
  IFS=',' read -ra items <<< "$b"
  for item in "${items[@]}"; do
    [[ -n "$item" ]] || continue
    if ! omawsl_list_has "$result" "$item"; then
      result="${result:+$result,}$item"
    fi
  done
  printf '%s\n' "$result"
}

# omawsl_remove_from_csv <csv> <item>
# Removes one whole-token item from a comma-delimited list, preserving order.
omawsl_remove_from_csv() {
  local csv="$1" item="$2" result="" tok
  local -a items=()
  IFS=',' read -ra items <<< "$csv"
  for tok in "${items[@]}"; do
    [[ -n "$tok" && "$tok" != "$item" ]] || continue
    result="${result:+$result,}$tok"
  done
  printf '%s\n' "$result"
}

# omawsl_multiplexer_slug <label_or_slug>
omawsl_multiplexer_slug() {
  case "$1" in
    "$OMAWSL_MULTIPLEXER_LABEL_HERDR"|herdr) echo "herdr" ;;
    *) echo "zellij" ;;
  esac
}

# omawsl_herdr_notifications_slug <label_or_slug>
omawsl_herdr_notifications_slug() {
  case "$1" in
    "$OMAWSL_HERDR_NOTIFY_LABEL_SOUND"|sound) echo "sound" ;;
    "$OMAWSL_HERDR_NOTIFY_LABEL_OFF"|off) echo "off" ;;
  esac
}

# ---------------------------------------------------------------------------
# Environment & platform detection
# ---------------------------------------------------------------------------

# omawsl_is_wsl2_kernel <kernel_release>
omawsl_is_wsl2_kernel() {
  [[ "$1" == *microsoft-standard-WSL2* ]]
}

omawsl_is_wsl2() {
  omawsl_is_wsl2_kernel "$(uname -r)"
}

# Checks PATH and `docker info`: Docker Desktop installs a shim that exits
# non-zero when WSL integration is disabled for this distro.
# predicate
omawsl_docker_reachable() {
  command -v docker &>/dev/null && docker info &>/dev/null
}

omawsl_code_reachable() {
  command -v code &>/dev/null
}

omawsl_cursor_reachable() {
  command -v cursor &>/dev/null
}

# omawsl_os_release_field <field> [file]
# Reads one KEY=value field from /etc/os-release in pure bash without sourcing it.
omawsl_os_release_field() {
  local field="$1" file="${2:-/etc/os-release}" line val=""
  [[ -f "$file" ]] || return 1
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" == "${field}="* ]]; then
      val="${line#${field}=}"
      val="${val%\"}"
      val="${val#\"}"
      break
    fi
  done < "$file"
  [[ -n "$val" ]] || return 1
  printf '%s\n' "$val"
}

# omawsl_ubuntu_codename [file]
omawsl_ubuntu_codename() {
  omawsl_os_release_field VERSION_CODENAME "${1:-/etc/os-release}"
}

# omawsl_windows_userprofile
# Resolves the Windows user profile under /mnt/c/Users without starting any
# Windows program (CONTRIBUTING.md). Fails quietly when no Windows side exists.
omawsl_windows_userprofile() {
  local users_dir="${OMAWSL_WINDOWS_USERS_DIR:-/mnt/c/Users}" dir name
  local -a profiles=()
  for dir in "$users_dir"/*/; do
    [[ -d "$dir" ]] || continue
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
  echo "omawsl: found several Windows profiles ($names) and none is named $USER - skipping the Windows-side theme settings." >&2
  return 1
}

# omawsl_testing_branch [checkout_dir]
# Prints the current branch name if it differs from master; fails otherwise.
omawsl_testing_branch() {
  local dir="${1:-${OMAWSL_HOME:-$HOME/.local/share/omawsl}}" branch
  branch="$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null)" || return 1
  [[ -n "$branch" && "$branch" != master ]] || return 1
  printf '%s\n' "$branch"
}

# ---------------------------------------------------------------------------
# GitHub API helpers
# ---------------------------------------------------------------------------

# omawsl_github_token
# Resolves a GitHub token (GH_TOKEN > GITHUB_TOKEN > gh auth token) to avoid
# anonymous API rate limits on shared corporate NAT IPs.
omawsl_github_token() {
  if [[ -n "${_OMAWSL_GITHUB_TOKEN_PREFETCHED+x}" ]]; then
    printf '%s\n' "$_OMAWSL_GITHUB_TOKEN_PREFETCHED"
  elif [[ -n "${GH_TOKEN:-}" ]]; then
    printf '%s\n' "$GH_TOKEN"
  elif [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf '%s\n' "$GITHUB_TOKEN"
  elif command -v gh &>/dev/null; then
    gh auth token 2>/dev/null || true
  fi
}

# omawsl_github_api_get <api-path>
# GETs https://api.github.com/<api-path> and prints the body. Sends a token
# when one is available, but falls back to an anonymous request if the
# authenticated one fails: a token for a GitHub Enterprise host or an expired
# `gh` login gets 401 here, and must not do worse than no token at all.
omawsl_github_api_get() {
  local url="https://api.github.com/$1" token="" body=""
  token="$(omawsl_github_token)"
  if [[ -n "$token" ]] \
    && body="$(curl -fsSL -H "Authorization: Bearer $token" "$url" 2>/dev/null)"; then
    printf '%s\n' "$body"
    return 0
  fi
  curl -fsSL "$url" 2>/dev/null
}

# omawsl_github_latest_tag <owner/repo>
# Fetches the latest GitHub release tag (leading 'v' stripped). Uses optional
# auth and parses JSON via jq (or pure-bash fallback before jq is installed).
omawsl_github_latest_tag() {
  local repo="$1" body="" tag=""
  body="$(omawsl_github_api_get "repos/$repo/releases/latest")" || return 0
  if command -v jq &>/dev/null; then
    tag="$(jq -r '.tag_name // empty' <<< "$body" 2>/dev/null)" || tag=""
  elif [[ "$body" =~ \"tag_name\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]]; then
    tag="${BASH_REMATCH[1]}"
  fi
  printf '%s\n' "${tag#v}"
}

# ---------------------------------------------------------------------------
# Persisted state (choices.env & version)
# ---------------------------------------------------------------------------

declare -gA OMAWSL_CHOICES=()

omawsl_choices_dir() {
  printf '%s\n' "${OMAWSL_STATE_DIR:-$HOME/.local/state/omawsl}"
}

# omawsl_save_choices <key1> <val1> [<key2> <val2> ...]
# Atomically persists one or more KEY="value" entries to choices.env in a
# single read/write pass. Escapes \ and " so values round-trip safely.
omawsl_save_choices() {
  (($# >= 2 && $# % 2 == 0)) || return 1
  local dir="${OMAWSL_STATE_DIR:-$HOME/.local/state/omawsl}"
  [[ -d "$dir" ]] || mkdir -p "$dir"
  local file="$dir/choices.env"

  local -A updates=()
  local -a order=()
  local key val
  while (($# >= 2)); do
    key="$1"; val="$2"; shift 2
    [[ -n "${updates[$key]+x}" ]] || order+=("$key")
    updates["$key"]="$val"
  done

  local -a out=()
  local line existing_key
  if [[ -f "$file" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      existing_key="${line%%=*}"
      if [[ "$line" == *=* && -n "${updates[$existing_key]+x}" ]]; then
        continue
      fi
      out+=("$line")
    done < "$file"
  fi

  local escaped
  for key in "${order[@]}"; do
    escaped="${updates[$key]//\\/\\\\}"
    escaped="${escaped//\"/\\\"}"
    out+=("${key}=\"${escaped}\"")
  done

  local tmp
  tmp="$(mktemp "$dir/.choices.env.XXXXXX")"
  printf '%s\n' "${out[@]}" > "$tmp"
  mv -f "$tmp" "$file"
}

# omawsl_save_choice <key> <value>
omawsl_save_choice() {
  omawsl_save_choices "$1" "$2"
}

# omawsl_load_choices
# Reads choices.env once in pure bash into the associative array OMAWSL_CHOICES
# (zero forks, never eval'd or sourced).
omawsl_load_choices() {
  OMAWSL_CHOICES=()
  local file="${OMAWSL_STATE_DIR:-$HOME/.local/state/omawsl}/choices.env"
  [[ -f "$file" ]] || return 0
  local line key val
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" == *=* ]] || continue
    key="${line%%=*}"
    val="${line#*=}"
    val="${val#\"}"
    val="${val%\"}"
    val="${val//\\\"/\"}"
    val="${val//\\\\/\\}"
    OMAWSL_CHOICES["$key"]="$val"
  done < "$file"
}

# omawsl_load_choice <key>
# Pure-bash reader for a single key in choices.env (zero forks, never eval'd).
omawsl_load_choice() {
  local key="$1"
  local file="${OMAWSL_STATE_DIR:-$HOME/.local/state/omawsl}/choices.env"
  [[ -f "$file" ]] || { echo ""; return 0; }
  local line match=""
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" == "${key}="* ]] && match="$line"
  done < "$file"
  [[ -n "$match" ]] || { echo ""; return 0; }
  match="${match#*=\"}"
  match="${match%\"}"
  match="${match//\\\"/\"}"
  match="${match//\\\\/\\}"
  printf '%s\n' "$match"
}

# omawsl_write_version_state <root_dir>
omawsl_write_version_state() {
  local root_dir="$1"
  local dir="${OMAWSL_STATE_DIR:-$HOME/.local/state/omawsl}"
  [[ -d "$dir" ]] || mkdir -p "$dir"
  cp "$root_dir/version" "$dir/version"
}

# ---------------------------------------------------------------------------
# Config-safety & file helpers
# ---------------------------------------------------------------------------

# omawsl_ensure_bashrc_source_line <bashrc_file> <target_file>
# Idempotently appends one guarded marker block sourcing <target_file>.
omawsl_ensure_bashrc_source_line() {
  local bashrc_file="$1" target_file="$2"
  [[ -f "$bashrc_file" ]] || : > "$bashrc_file"
  local line
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" == *'# >>> omawsl >>>'* ]] && return 0
  done < "$bashrc_file"
  printf '\n# >>> omawsl >>>\n[ -f "%s" ] && source "%s"\n# <<< omawsl <<<\n' \
    "$target_file" "$target_file" >> "$bashrc_file"
}

# omawsl_bashrc_zellij_autostart_line [bashrc_file]
# Prints the 1-based line number of the first uncommented zellij auto-start
# line in ~/.bashrc; returns 1 when none exists.
omawsl_bashrc_zellij_autostart_line() {
  local bashrc_file="${1:-$HOME/.bashrc}"
  [[ -f "$bashrc_file" ]] || return 1
  local line n=0
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1))
    if [[ "$line" == *"zellij setup --generate-auto-start"* ]]; then
      local before="${line%%zellij setup --generate-auto-start*}"
      if [[ "$before" != *"#"* ]]; then
        printf '%d\n' "$n"
        return 0
      fi
    fi
  done < "$bashrc_file"
  return 1
}

# omawsl_copy_config_if_absent <src> <dst>
# Copy-if-absent deployment helper so user-edited configs are never overwritten.
omawsl_copy_config_if_absent() {
  local src="$1" dst="$2"
  [[ -f "$dst" ]] && return 0
  mkdir -p "${dst%/*}"
  cp "$src" "$dst"
}

# omawsl_sed_replace <file> <sed_expr>
# Portable in-place sed replacement (avoids GNU vs BSD `sed -i` differences).
omawsl_sed_replace() {
  local file="$1" expr="$2" tmp
  tmp="$(mktemp)"
  sed -E "$expr" "$file" > "$tmp"
  cat "$tmp" > "$file"
  rm -f "$tmp"
}

# ---------------------------------------------------------------------------
# Package & tool installation helpers
# ---------------------------------------------------------------------------

_OMAWSL_APT_UPDATED="${_OMAWSL_APT_UPDATED:-0}"

# Runs `sudo apt-get update -qq` once per process session (avoids redundant
# cache refreshes during a full install.sh run, while staying standalone-safe).
omawsl_apt_update_once() {
  [[ "$_OMAWSL_APT_UPDATED" -eq 1 ]] && return 0
  sudo apt-get update -qq
  _OMAWSL_APT_UPDATED=1
}

# Forces an apt cache refresh (required immediately after adding a new repo).
omawsl_apt_update_force() {
  sudo apt-get update -qq
  _OMAWSL_APT_UPDATED=1
}

# omawsl_install_apt_repo_package <label> <cmd> <pkg> <sources_file> <keyrings_dir> <gpg_name> <gpg_url> <repo_line>
# Idempotent, failure-isolated third-party apt repo + package installer.
# Cleans up a broken sources file on failure so later apt-get calls stay clean.
omawsl_install_apt_repo_package() {
  local label="$1" cmd="$2" pkg="$3" sources_file="$4" keyrings_dir="$5"
  local gpg_name="$6" gpg_url="$7" repo_line="$8"

  command -v "$cmd" &>/dev/null && return 0

  local ok=1
  {
    if [[ ! -f "$sources_file" ]]; then
      sudo install -m 0755 -d "$keyrings_dir" &&
      curl -fsSL "$gpg_url" | sudo gpg --yes --dearmor -o "$keyrings_dir/$gpg_name" &&
      sudo tee "$sources_file" >/dev/null <<< "$repo_line" &&
      omawsl_apt_update_force
    fi &&
    sudo apt-get install -y "$pkg"
  } || ok=0

  if [[ "$ok" -eq 0 ]]; then
    sudo rm -f "$sources_file"
    echo "omawsl: $label install failed (repo unreachable?) - skipping, continuing with the rest of the run."
  fi
}

# omawsl_uninstall_apt_repo_package <label> <cmd> <pkg> <sources_file> <keyring_file>
omawsl_uninstall_apt_repo_package() {
  local label="$1" cmd="$2" pkg="$3" sources_file="$4" keyring_file="$5"
  if ! command -v "$cmd" &>/dev/null; then
    echo "omawsl: $label isn't installed - nothing to do."
    return 0
  fi
  sudo apt-get purge -y "$pkg"
  sudo rm -f "$sources_file" "$keyring_file"
  echo "omawsl: $label removed."
}

# omawsl_write_npm_cli_wrapper <bin_name> <node_version>
omawsl_write_npm_cli_wrapper() {
  local bin_name="$1" node_version="$2"
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/$bin_name" <<WRAPPER
#!/usr/bin/env bash
exec mise exec node@$node_version -- $bin_name "\$@"
WRAPPER
  chmod +x "$HOME/.local/bin/$bin_name"
}

# omawsl_npm_cli_node <bin_name>
# The Node version <bin_name>'s wrapper runs it with, or "lts" without one.
omawsl_npm_cli_node() {
  local wrapper="$HOME/.local/bin/$1" text=""
  [[ ! -f "$wrapper" ]] || text="$(< "$wrapper")"
  if [[ "$text" =~ mise\ exec\ node@([^[:space:]]+)\ -- ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  else
    echo lts
  fi
}

# omawsl_install_npm_cli_wrapper <npm_package> <bin_name>
# Installs <npm_package> globally via a private mise-managed Node runtime and
# writes an executable wrapper in ~/.local/bin/<bin_name>. The wrapper names
# the exact Node the package went into: npm globals belong to one Node
# version, and `lts` moves to another one when mise itself is updated (#49).
omawsl_install_npm_cli_wrapper() {
  local package="$1" bin_name="$2" node_version npm_output line
  node_version="$(omawsl_extract_semver "$(mise exec node@lts -- node --version 2>/dev/null || true)")"
  node_version="${node_version:-lts}"
  npm_output="$(mise exec "node@$node_version" -- npm install -g "$package" 2>&1)" || {
    printf '%s\n' "$npm_output" >&2
    return 1
  }
  # Filter npm >=11.16 allow-scripts advisory noise (npm/cli#9463) while keeping
  # all other warnings visible.
  while IFS= read -r line; do
    [[ "$line" == "npm warn allow-scripts"* ]] && continue
    printf '%s\n' "$line"
  done <<< "$npm_output"

  omawsl_write_npm_cli_wrapper "$bin_name" "$node_version"
}

# omawsl_uninstall_npm_cli_wrapper <npm_package> <bin_name>
omawsl_uninstall_npm_cli_wrapper() {
  local package="$1" bin_name="$2"
  if command -v mise &>/dev/null; then
    mise exec "node@$(omawsl_npm_cli_node "$bin_name")" -- npm uninstall -g "$package" || true
  fi
  rm -f "$HOME/.local/bin/$bin_name"
}

# omawsl_gh_copilot_remove_old_extension
# Removes the deprecated `gh-copilot` gh extension (superseded by standalone
# `@github/copilot`). Drains `gh extension list` into a variable to avoid
# SIGPIPE under pipefail.
omawsl_gh_copilot_remove_old_extension() {
  local exts line
  exts="$(gh extension list 2>/dev/null || true)"
  while IFS= read -r line; do
    if [[ "$line" == "gh-copilot"* || "$line" == "gh copilot"* ]]; then
      gh extension remove gh-copilot 2>/dev/null || true
      return 0
    fi
  done <<< "$exts"
}
