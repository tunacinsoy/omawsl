#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# An `omawsl update` started on older code sources this file right after
# pulling, with the older lib.sh/items.sh already loaded; their load guards
# would keep them, and the helpers below would be missing. Reload both then.
if ! declare -F omawsl_github_api_get omawsl_npm_cli_node >/dev/null; then
  unset _OMAWSL_LIB_LOADED _OMAWSL_ITEMS_LOADED
fi
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=items.sh
source "$OMAWSL_ROOT_DIR/bin/omawsl-sub/items.sh"
# shellcheck source=../../install/terminal/apps-terminal.sh
source "$OMAWSL_ROOT_DIR/install/terminal/apps-terminal.sh"
# shellcheck source=../../install/terminal/app-opencode.sh
source "$OMAWSL_ROOT_DIR/install/terminal/app-opencode.sh"
# shellcheck source=../../install/terminal/app-claude-cli.sh
source "$OMAWSL_ROOT_DIR/install/terminal/app-claude-cli.sh"
# shellcheck source=../../install/terminal/app-codex-cli.sh
source "$OMAWSL_ROOT_DIR/install/terminal/app-codex-cli.sh"
# shellcheck source=../../install/terminal/app-antigravity-cli.sh
source "$OMAWSL_ROOT_DIR/install/terminal/app-antigravity-cli.sh"
# shellcheck source=../../install/terminal/app-gh-copilot.sh
source "$OMAWSL_ROOT_DIR/install/terminal/app-gh-copilot.sh"
# shellcheck source=../../install/terminal/app-herdr.sh
source "$OMAWSL_ROOT_DIR/install/terminal/app-herdr.sh"
# shellcheck source=../../install/terminal/cloud-clis.sh
source "$OMAWSL_ROOT_DIR/install/terminal/cloud-clis.sh"
# shellcheck source=language-updates.sh
source "$OMAWSL_ROOT_DIR/bin/omawsl-sub/language-updates.sh"

# ---------------------------------------------------------------------------
# Declarative registry for "orphan" tools (no apt/mise native updater)
# ---------------------------------------------------------------------------

declare -ga OMAWSL_ORPHAN_SLUGS=(
  zellij lazydocker starship opencode claude codex antigravity gh-copilot aws herdr
)

# Display labels and binaries for orphan tools not in items.sh (item tools
# reuse OMAWSL_ITEM_LABEL and OMAWSL_ITEM_BIN directly).
declare -gA _OMAWSL_ORPHAN_EXTRA_LABELS=(
  [zellij]="Zellij"
  [lazydocker]="LazyDocker"
  [starship]="Starship"
  [herdr]="Herdr"
)

declare -gA _OMAWSL_ORPHAN_EXTRA_BIN=(
  [zellij]=zellij
  [lazydocker]=lazydocker
  [starship]=starship
  [herdr]=herdr
)

declare -gA _OMAWSL_ORPHAN_VERSION_SOURCE=(
  [zellij]="github:zellij-org/zellij"
  [lazydocker]="github:jesseduffield/lazydocker"
  [starship]="github:starship/starship"
  [opencode]="github:anomalyco/opencode"
  [claude]="github:anthropics/claude-code"
  [codex]="npm:@openai/codex"
  [antigravity]="none:"
  [gh-copilot]="npm:@github/copilot"
  [aws]="github-tags:aws/aws-cli"
  [herdr]="github:herdrdev/herdr"
)

declare -gA _OMAWSL_ORPHAN_UPDATER=(
  [zellij]=omawsl_zellij_install_steps
  [lazydocker]=omawsl_lazydocker_install_steps
  [starship]=omawsl_starship_install_steps
  [opencode]=omawsl_opencode_install_steps
  [claude]=omawsl_claude_cli_install_steps
  [codex]=omawsl_codex_cli_install_steps
  [antigravity]=omawsl_antigravity_cli_install_steps
  [gh-copilot]=omawsl_gh_copilot_install_steps
  [aws]=omawsl_aws_cli_install_steps
  [herdr]=omawsl_herdr_install_steps
)

_omawsl_orphan_bin() {
  local slug="$1"
  if [[ -n "${_OMAWSL_ORPHAN_EXTRA_BIN[$slug]+x}" ]]; then
    printf '%s\n' "${_OMAWSL_ORPHAN_EXTRA_BIN[$slug]}"
  elif [[ -n "${_OMAWSL_ORPHAN_VERSION_SOURCE[$slug]+x}" && -n "${OMAWSL_ITEM_BIN[$slug]+x}" ]]; then
    printf '%s\n' "${OMAWSL_ITEM_BIN[$slug]}"
  else
    return 1
  fi
}

omawsl_orphan_tool_slugs() {
  printf '%s\n' "${OMAWSL_ORPHAN_SLUGS[@]}"
}

omawsl_orphan_tool_label() {
  local slug="$1"
  if [[ -n "${_OMAWSL_ORPHAN_EXTRA_LABELS[$slug]+x}" ]]; then
    printf '%s\n' "${_OMAWSL_ORPHAN_EXTRA_LABELS[$slug]}"
  elif [[ -n "${_OMAWSL_ORPHAN_VERSION_SOURCE[$slug]+x}" ]]; then
    omawsl_item_label "$slug"
  else
    return 1
  fi
}

omawsl_orphan_tool_installed() {
  local bin
  bin="$(_omawsl_orphan_bin "$1")" || return 1
  command -v "$bin" &>/dev/null
}

omawsl_orphan_extract_semver() {
  omawsl_extract_semver "$1"
}

# ---------------------------------------------------------------------------
# Version resolvers (GitHub Releases, GitHub Tags, npm via mise)
# ---------------------------------------------------------------------------

omawsl_orphan_github_token() {
  omawsl_github_token
}

omawsl_orphan_latest_from_github() {
  omawsl_github_latest_tag "$1"
}

omawsl_orphan_latest_from_github_tags() {
  local repo="$1" tags
  tags="$(omawsl_github_api_get "repos/$repo/tags" \
    | jq -r '.[].name // empty | select(test("^v?[0-9]+\\.[0-9]+\\.[0-9]+$")) | ltrimstr("v")' 2>/dev/null)" || tags=""
  [[ -n "$tags" ]] || return 0
  sort -V <<< "$tags" | tail -n1
}

# omawsl_orphan_latest_from_npm <package> [bin_name]
# Asks with the Node <bin_name> already runs on: `lts` could download another.
omawsl_orphan_latest_from_npm() {
  mise exec "node@$(omawsl_npm_cli_node "${2:-}")" -- npm view "$1" version 2>/dev/null || echo ""
}

omawsl_orphan_tool_version_installed() {
  local bin
  bin="$(_omawsl_orphan_bin "$1")" || return 1
  omawsl_extract_semver "$("$bin" --version 2>/dev/null || true)"
}

omawsl_orphan_tool_version_latest() {
  local spec="${_OMAWSL_ORPHAN_VERSION_SOURCE[$1]:-}"
  [[ -n "$spec" ]] || return 1
  local kind="${spec%%:*}" target="${spec#*:}"
  case "$kind" in
    github)      omawsl_orphan_latest_from_github "$target" ;;
    github-tags) omawsl_orphan_latest_from_github_tags "$target" ;;
    npm)         omawsl_orphan_latest_from_npm "$target" "$(_omawsl_orphan_bin "$1")" ;;
    none)        echo "" ;;
  esac
}

# ---------------------------------------------------------------------------
# Parallel version check with shared deadline
# ---------------------------------------------------------------------------

# Polls a background PID (rather than external `timeout`) so exported bash
# function stubs remain visible in subshells.
omawsl_orphan_wait_with_timeout() {
  local pid="$1" limit="$2"
  local waited=0 max_iterations=$((limit * 10))
  while kill -0 "$pid" 2>/dev/null; do
    if (( waited >= max_iterations )); then
      kill "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      return 1
    fi
    sleep 0.1
    waited=$((waited + 1))
  done
  wait "$pid" 2>/dev/null || true
  return 0
}

# Runs installed+latest version checks in parallel with one shared deadline.
# Resolves the GitHub token once up front so `gh auth token` never fans out N times.
omawsl_orphan_tools_check_versions() {
  local tmp_dir="$1" timeout_seconds="$2"; shift 2
  local -a slugs=("$@") pids=()
  local slug

  local _OMAWSL_GITHUB_TOKEN_PREFETCHED
  _OMAWSL_GITHUB_TOKEN_PREFETCHED="$(omawsl_github_token)"

  for slug in "${slugs[@]}"; do
    (
      local installed latest
      installed="$(omawsl_orphan_tool_version_installed "$slug" 2>/dev/null || true)"
      latest="$(omawsl_orphan_tool_version_latest "$slug" 2>/dev/null || true)"
      printf '%s\t%s\n' "$installed" "$latest" > "$tmp_dir/$slug.result"
    ) &
    pids+=("$!")
  done

  local deadline=$(( SECONDS + timeout_seconds ))
  local i remaining
  for i in "${!pids[@]}"; do
    remaining=$(( deadline - SECONDS ))
    (( remaining < 0 )) && remaining=0
    omawsl_orphan_wait_with_timeout "${pids[$i]}" "$remaining" || true
    [[ -f "$tmp_dir/${slugs[$i]}.result" ]] || printf '\t\n' > "$tmp_dir/${slugs[$i]}.result"
  done
}

# ---------------------------------------------------------------------------
# Update application & interactive picker
# ---------------------------------------------------------------------------

omawsl_orphan_tool_apply_update() {
  local slug="$1" fn="${_OMAWSL_ORPHAN_UPDATER[$1]:-}"
  if [[ -z "$fn" ]]; then
    echo "omawsl: unknown orphan tool slug '$slug'" >&2
    return 1
  fi

  local label ok=1
  label="$(omawsl_orphan_tool_label "$slug")"
  "$fn" || ok=0

  case "$slug" in
    zellij) omawsl_zellij_ensure_pane_frame_style ;;
    herdr)  omawsl_herdr_handoff_if_stale ;;
  esac

  if [[ "$ok" -eq 0 ]]; then
    echo "omawsl: failed to update $label - skipping, continuing with the rest."
  else
    echo "omawsl: updated $label."
  fi
}

omawsl_orphan_tools_installed_slugs() {
  local slug
  for slug in "${OMAWSL_ORPHAN_SLUGS[@]}"; do
    omawsl_orphan_tool_installed "$slug" && printf '%s\n' "$slug"
  done
  return 0
}

# The picker reads keys from stdin and draws on stderr.
# predicate
omawsl_update_has_tty() {
  [[ -t 0 && -t 2 ]]
}

# omawsl_update_format_row <width> <label> <current> <latest>
omawsl_update_format_row() {
  printf '%-*s  %s → %s\n' "$1" "$2" "${3:-unknown}" "${4:-latest unknown}"
}

# _omawsl_join_labels <label...> - "A, B, C"
_omawsl_join_labels() {
  local joined
  joined="$(omawsl_join_csv "$@")"
  printf '%s\n' "${joined//,/, }"
}

# _omawsl_update_count <tools> <languages> - "11 up to date (10 tools, 1 language)"
_omawsl_update_count() {
  local tools="$1" languages="$2" tool_word=tools language_word=languages
  [[ "$tools" -ne 1 ]] || tool_word=tool
  [[ "$languages" -ne 1 ]] || language_word=language
  printf '%d up to date (%d %s, %d %s)\n' \
    "$((tools + languages))" "$tools" "$tool_word" "$languages" "$language_word"
}

# Offers every outdated tool and language in one list, nothing ticked: a new
# release can be compromised, so each update is the user's own choice. Tools
# whose latest version can't be looked up are listed too, or they could never
# be updated from here. (Name kept: an `omawsl update` started on older code
# calls it.)
omawsl_orphan_tools_update() {
  local -a slugs=()
  local slug
  for slug in "${OMAWSL_ORPHAN_SLUGS[@]}"; do
    # Starship is always expected; surface it for recovery if missing.
    if [[ "$slug" == starship ]] || omawsl_orphan_tool_installed "$slug"; then
      slugs+=("$slug")
    fi
  done

  echo "omawsl: checking for updates..."
  local tmp_dir languages_pid
  tmp_dir="$(mktemp -d)"
  omawsl_language_tools_check "$tmp_dir/languages" &
  languages_pid=$!
  omawsl_orphan_tools_check_versions "$tmp_dir" 5 "${slugs[@]}"
  # mise asks one server per language, so it gets longer than the tools.
  omawsl_orphan_wait_with_timeout "$languages_pid" 15 || true

  # Row keys are "tool:<slug>" and "language:<mise tool>", in display order.
  local -a keys=() waiting=() unknown=()
  local -A labels=() currents=() latests=()
  local current_tools=0 current_languages=0 languages_checked=1 installed latest tool key
  for slug in "${slugs[@]}"; do
    IFS= read -r latest < "$tmp_dir/$slug.result"
    installed="${latest%%$'\t'*}"
    latest="${latest#*$'\t'}"
    if [[ -n "$latest" && "$installed" == "$latest" ]]; then
      current_tools=$((current_tools + 1))
      continue
    fi
    if [[ -z "$installed" ]] && ! omawsl_orphan_tool_installed "$slug"; then
      installed="not installed"
    fi
    key="tool:$slug"
    keys+=("$key")
    labels["$key"]="$(omawsl_orphan_tool_label "$slug")"
    currents["$key"]="$installed"
    latests["$key"]="$latest"
    if [[ -n "$latest" ]]; then
      waiting+=("${labels[$key]}")
    else
      unknown+=("${labels[$key]}")
    fi
  done

  if [[ -f "$tmp_dir/languages" ]]; then
    while IFS=$'\t' read -r tool installed latest; do
      if [[ -z "$latest" ]]; then
        current_languages=$((current_languages + 1))
        continue
      fi
      key="language:$tool"
      keys+=("$key")
      labels["$key"]="$(omawsl_language_tool_label "$tool")"
      currents["$key"]="$installed"
      latests["$key"]="$latest"
      waiting+=("${labels[$key]}")
    done < "$tmp_dir/languages"
  else
    languages_checked=0
    echo "omawsl: couldn't check your languages for updates."
  fi
  rm -rf "$tmp_dir"

  # Printed rather than put in the list's header, which gum clears.
  if (( current_tools + current_languages > 0 )); then
    echo "omawsl: $(_omawsl_update_count "$current_tools" "$current_languages")."
  fi

  if [[ "${#keys[@]}" -eq 0 ]]; then
    if [[ "$languages_checked" -eq 1 ]]; then
      echo "omawsl: nothing to update."
    fi
    return 0
  fi

  if ! omawsl_update_has_tty; then
    if [[ "${#unknown[@]}" -gt 0 ]]; then
      echo "omawsl: couldn't look up the latest version of: $(_omawsl_join_labels "${unknown[@]}")."
    fi
    if [[ "${#waiting[@]}" -gt 0 ]]; then
      echo "omawsl: updates waiting: $(_omawsl_join_labels "${waiting[@]}"). Run 'omawsl update' in a terminal to pick them."
    fi
    return 0
  fi

  local width=0 row
  for key in "${keys[@]}"; do
    (( ${#labels[$key]} <= width )) || width=${#labels[$key]}
  done
  local -a options=()
  local -A row_keys=()
  for key in "${keys[@]}"; do
    row="$(omawsl_update_format_row "$width" "${labels[$key]}" "${currents[$key]}" "${latests[$key]}")"
    options+=("$row")
    row_keys["$row"]="$key"
  done

  local picked status=0
  picked="$(gum choose --no-limit --header "Pick what to update:" "${options[@]}")" || status=$?
  case "$status" in
    0) ;;
    1|130) picked="" ;; # Esc, Ctrl-C
    *)
      echo "omawsl: couldn't show the update list (gum exited $status) - nothing was updated." >&2
      return 0
      ;;
  esac

  local -A ticked=()
  while IFS= read -r row; do
    [[ -n "$row" && -n "${row_keys[$row]+x}" ]] || continue
    ticked["${row_keys[$row]}"]=1
  done <<< "$picked"

  local -a left=()
  for key in "${keys[@]}"; do
    if [[ -z "${ticked[$key]+x}" ]]; then
      left+=("${labels[$key]}")
      continue
    fi
    case "$key" in
      tool:*)     omawsl_orphan_tool_apply_update "${key#tool:}" ;;
      language:*) omawsl_language_tool_apply_update "${key#language:}" ;;
    esac
  done
  if [[ "${#left[@]}" -gt 0 ]]; then
    echo "omawsl: left as is: $(_omawsl_join_labels "${left[@]}")."
  fi
}
