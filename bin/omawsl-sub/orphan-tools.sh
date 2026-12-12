#!/usr/bin/env bash
set -euo pipefail

[[ -n "${_OMAWSL_ORPHAN_TOOLS_SOURCED:-}" ]] && return 0
_OMAWSL_ORPHAN_TOOLS_SOURCED=1

_OMAWSL_ORPHAN_SUB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OMAWSL_ROOT_DIR="$(cd "$_OMAWSL_ORPHAN_SUB_DIR/../.." && pwd)"
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=items.sh
source "$_OMAWSL_ORPHAN_SUB_DIR/items.sh"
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

# ------------------------------------------------------------------------------
# Declarative orphan-tool registry (tools without native apt/mise updaters)
# ------------------------------------------------------------------------------

declare -ga _OMAWSL_ORPHAN_SLUGS=(
  zellij lazydocker starship opencode claude codex antigravity gh-copilot aws herdr
)

# Labels for tools not registered in items.sh (always-on / multiplexer tools).
declare -gA _OMAWSL_ORPHAN_EXTRA_LABEL=(
  [zellij]="Zellij"
  [lazydocker]="LazyDocker"
  [starship]="Starship"
  [herdr]="Herdr"
)

# Binary checked via `command -v` and `<bin> --version`.
declare -gA _OMAWSL_ORPHAN_BIN=(
  [zellij]=zellij
  [lazydocker]=lazydocker
  [starship]=starship
  [opencode]=opencode
  [claude]=claude
  [codex]=codex
  [antigravity]=agy
  [gh-copilot]=copilot
  [aws]=aws
  [herdr]=herdr
)

# Upstream latest-version lookup spec: "<strategy>:<target>".
declare -gA _OMAWSL_ORPHAN_UPSTREAM=(
  [zellij]="github:zellij-org/zellij"
  [lazydocker]="github:jesseduffield/lazydocker"
  [starship]="github:starship/starship"
  [opencode]="github:anomalyco/opencode"
  [claude]="github:anthropics/claude-code"
  [codex]="npm:@openai/codex"
  [antigravity]="none:"
  [gh-copilot]="npm:@github/copilot"
  [aws]="github_tags:aws/aws-cli"
  [herdr]="github:herdrdev/herdr"
)

# Unguarded install-steps function and optional post-update hook per tool.
declare -gA _OMAWSL_ORPHAN_INSTALL_FN=(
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

declare -gA _OMAWSL_ORPHAN_POST_UPDATE_FN=(
  [zellij]=omawsl_zellij_ensure_pane_frame_style
  [herdr]=omawsl_herdr_handoff_if_stale
)

# ------------------------------------------------------------------------------
# Registry queries
# ------------------------------------------------------------------------------

omawsl_orphan_tool_slugs() {
  printf '%s\n' "${_OMAWSL_ORPHAN_SLUGS[@]}"
}

omawsl_orphan_tool_label() {
  local slug="${1:-}"
  [[ -n "$slug" ]] || return 1
  if [[ -n "${_OMAWSL_ORPHAN_EXTRA_LABEL[$slug]:-}" ]]; then
    printf '%s\n' "${_OMAWSL_ORPHAN_EXTRA_LABEL[$slug]}"
    return 0
  fi
  [[ -n "${_OMAWSL_ORPHAN_BIN[$slug]:-}" ]] || return 1
  omawsl_item_label "$slug"
}

omawsl_orphan_tool_installed() {
  local slug="${1:-}"
  [[ -n "$slug" ]] || return 1
  local bin="${_OMAWSL_ORPHAN_BIN[$slug]:-}"
  [[ -n "$bin" ]] && command -v "$bin" &>/dev/null
}

omawsl_orphan_tools_installed_slugs() {
  local slug
  for slug in "${_OMAWSL_ORPHAN_SLUGS[@]}"; do
    omawsl_orphan_tool_installed "$slug" && printf '%s\n' "$slug"
  done
  return 0
}

# ------------------------------------------------------------------------------
# Version resolution (pure-bash semver + single-resolution GitHub auth)
# ------------------------------------------------------------------------------

# omawsl_orphan_extract_semver <text>
# Extracts the first X.Y.Z token in pure bash (zero external forks).
omawsl_orphan_extract_semver() {
  if [[ "${1:-}" =~ ([0-9]+\.[0-9]+\.[0-9]+) ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  fi
  return 0
}

# omawsl_orphan_github_token
# Opportunistic GitHub token (GH_TOKEN -> GITHUB_TOKEN -> `gh auth token`).
omawsl_orphan_github_token() {
  if [[ -n "${GH_TOKEN:-}" ]]; then
    printf '%s\n' "$GH_TOKEN"
  elif [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf '%s\n' "$GITHUB_TOKEN"
  elif command -v gh &>/dev/null; then
    gh auth token 2>/dev/null || true
  fi
}

# omawsl_orphan_github_auth_args
# Uses the pre-resolved token during parallel checks (avoiding N concurrent
# `gh auth token` forks), or resolves on demand for standalone calls.
omawsl_orphan_github_auth_args() {
  local token
  if [[ "${_OMAWSL_ORPHAN_GH_TOKEN_CACHED:-0}" -eq 1 ]]; then
    token="${_OMAWSL_ORPHAN_GH_TOKEN_VAL:-}"
  else
    token="$(omawsl_orphan_github_token)"
  fi
  [[ -n "$token" ]] && printf '%s\n' "-H" "Authorization: Bearer $token"
  return 0
}

omawsl_orphan_latest_from_github() {
  local repo="$1"
  local -a auth_args=()
  local arg
  while IFS= read -r arg; do
    [[ -n "$arg" ]] && auth_args+=("$arg")
  done < <(omawsl_orphan_github_auth_args)

  local tag
  tag="$(curl -fsSL "${auth_args[@]}" "https://api.github.com/repos/$repo/releases/latest" 2>/dev/null | jq -r '.tag_name // empty' 2>/dev/null)" || tag=""
  printf '%s\n' "${tag#v}"
}

# Resolves the highest X.Y.Z tag for repos that publish tags without Releases.
omawsl_orphan_latest_from_github_tags() {
  local repo="$1"
  local -a auth_args=()
  local arg
  while IFS= read -r arg; do
    [[ -n "$arg" ]] && auth_args+=("$arg")
  done < <(omawsl_orphan_github_auth_args)

  local version
  version="$(curl -fsSL "${auth_args[@]}" "https://api.github.com/repos/$repo/tags" 2>/dev/null |
    jq -r '[.[]? | .name? // empty | select(test("^v?[0-9]+\\.[0-9]+\\.[0-9]+$")) | ltrimstr("v")] | sort_by(split(".") | map(tonumber)) | last // empty' 2>/dev/null)" || version=""
  printf '%s\n' "$version"
}

omawsl_orphan_latest_from_npm() {
  mise exec node@lts -- npm view "$1" version 2>/dev/null || printf '\n'
}

omawsl_orphan_tool_version_installed() {
  local slug="${1:-}"
  [[ -n "$slug" ]] || return 1
  local bin="${_OMAWSL_ORPHAN_BIN[$slug]:-}"
  [[ -n "$bin" ]] || return 1
  omawsl_orphan_extract_semver "$("$bin" --version 2>/dev/null || true)"
}

omawsl_orphan_tool_version_latest() {
  local slug="${1:-}"
  [[ -n "$slug" ]] || return 1
  local spec="${_OMAWSL_ORPHAN_UPSTREAM[$slug]:-}"
  [[ -n "$spec" ]] || return 1
  local strategy="${spec%%:*}" target="${spec#*:}"
  case "$strategy" in
    github)      omawsl_orphan_latest_from_github "$target" ;;
    github_tags) omawsl_orphan_latest_from_github_tags "$target" ;;
    npm)         omawsl_orphan_latest_from_npm "$target" ;;
    none)        printf '\n' ;;
    *)           return 1 ;;
  esac
}

# ------------------------------------------------------------------------------
# Parallel version checks + live terminal progress
# ------------------------------------------------------------------------------

# omawsl_orphan_wait_with_timeout <pid> <limit_seconds>
# Poll loop (not external `timeout`) so export -f command stubs stay visible.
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

# omawsl_orphan_tools_check_versions <tmp_dir> <timeout_seconds> <slug...>
# Resolves GitHub auth once, fans out one worker per tool, and bounds total
# wait by a single shared deadline using built-in $SECONDS.
omawsl_orphan_tools_check_versions() {
  local tmp_dir="$1" timeout_seconds="$2"; shift 2
  local -a slugs=("$@") pids=()
  local slug

  local _OMAWSL_ORPHAN_GH_TOKEN_CACHED=1
  local _OMAWSL_ORPHAN_GH_TOKEN_VAL
  _OMAWSL_ORPHAN_GH_TOKEN_VAL="$(omawsl_orphan_github_token)"

  for slug in "${slugs[@]}"; do
    (
      local installed latest
      installed="$(omawsl_orphan_tool_version_installed "$slug" 2>/dev/null || true)"
      latest="$(omawsl_orphan_tool_version_latest "$slug" 2>/dev/null || true)"
      printf '%s\t%s\n' "$installed" "$latest" > "$tmp_dir/$slug.result"
    ) &
    pids+=("$!")
  done

  local deadline=$((SECONDS + timeout_seconds))
  local i remaining
  for i in "${!pids[@]}"; do
    remaining=$((deadline - SECONDS))
    (( remaining < 0 )) && remaining=0
    omawsl_orphan_wait_with_timeout "${pids[$i]}" "$remaining" || true
    [[ -f "$tmp_dir/${slugs[$i]}.result" ]] || printf '\t\n' > "$tmp_dir/${slugs[$i]}.result"
  done
}

omawsl_orphan_tools_format_line() {
  local slug="$1" installed="$2" latest="$3"
  local label status
  label="$(omawsl_orphan_tool_label "$slug")"
  if [[ -z "$latest" ]]; then
    status="unknown"
  elif [[ "$installed" == "$latest" ]]; then
    status="up to date"
  else
    status="update available"
  fi
  printf '%-22s current: %-10s latest: %-10s (%s)' \
    "$label" "${installed:-unknown}" "${latest:-unknown}" "$status"
}

_omawsl_orphan_render_block() {
  local tmp_dir="$1" el_seq="$2"; shift 2
  local slug label installed latest
  for slug in "$@"; do
    printf '%s' "$el_seq"
    if [[ -f "$tmp_dir/$slug.result" ]]; then
      IFS=$'\t' read -r installed latest < "$tmp_dir/$slug.result"
      omawsl_orphan_tools_format_line "$slug" "$installed" "$latest"
      printf '\n'
    else
      label="$(omawsl_orphan_tool_label "$slug")"
      printf '%-22s checking...\n' "$label"
    fi
  done
}

# omawsl_orphan_tools_live_check <tmp_dir> <timeout_seconds> <slug...>
# Caches tput escape sequences once before polling to avoid ~55 forks/sec.
omawsl_orphan_tools_live_check() {
  local tmp_dir="$1" timeout_seconds="$2"; shift 2
  local -a slugs=("$@")
  local cuu_seq el_seq
  cuu_seq="$(tput cuu "${#slugs[@]}" 2>/dev/null || true)"
  el_seq="$(tput el 2>/dev/null || true)"

  _omawsl_orphan_render_block "$tmp_dir" "" "${slugs[@]}"

  omawsl_orphan_tools_check_versions "$tmp_dir" "$timeout_seconds" "${slugs[@]}" &
  local runner_pid=$!

  while kill -0 "$runner_pid" 2>/dev/null; do
    sleep 0.2
    printf '%s' "$cuu_seq"
    _omawsl_orphan_render_block "$tmp_dir" "$el_seq" "${slugs[@]}"
  done
  wait "$runner_pid" 2>/dev/null || true

  printf '%s' "$cuu_seq"
  _omawsl_orphan_render_block "$tmp_dir" "$el_seq" "${slugs[@]}"
}

# ------------------------------------------------------------------------------
# Apply updates & interactive entry point
# ------------------------------------------------------------------------------

omawsl_orphan_tool_apply_update() {
  local slug="${1:-}"
  local install_fn=""
  [[ -n "$slug" ]] && install_fn="${_OMAWSL_ORPHAN_INSTALL_FN[$slug]:-}"
  if [[ -z "$install_fn" ]]; then
    printf "omawsl: unknown orphan tool slug '%s'\n" "$slug" >&2
    return 1
  fi

  local label ok=1
  label="$(omawsl_orphan_tool_label "$slug")"
  "$install_fn" || ok=0

  local post_fn="${_OMAWSL_ORPHAN_POST_UPDATE_FN[$slug]:-}"
  [[ -n "$post_fn" ]] && "$post_fn"

  if [[ "$ok" -eq 0 ]]; then
    printf 'omawsl: failed to update %s - skipping, continuing with the rest.\n' "$label"
  else
    printf 'omawsl: updated %s.\n' "$label"
  fi
}

omawsl_orphan_tools_update() {
  local -a slugs=()
  local slug
  for slug in "${_OMAWSL_ORPHAN_SLUGS[@]}"; do
    omawsl_orphan_tool_installed "$slug" && slugs+=("$slug")
  done

  # Starship is meant to be universal; include it when missing so `omawsl update`
  # can recover from a failed install.
  if ! omawsl_orphan_tool_installed starship; then
    slugs+=(starship)
  fi

  if ((${#slugs[@]} == 0)); then
    echo "omawsl: no orphan tools installed - nothing to check."
    return 0
  fi

  local tmp_dir
  tmp_dir="$(mktemp -d)"
  if [[ -t 1 ]]; then
    omawsl_orphan_tools_live_check "$tmp_dir" 5 "${slugs[@]}"
  else
    omawsl_orphan_tools_check_versions "$tmp_dir" 5 "${slugs[@]}"
  fi

  local any_available=0 any_unknown=0
  local -a options=() selected=()
  local -A line_to_slug=()
  local installed latest line
  for slug in "${slugs[@]}"; do
    IFS=$'\t' read -r installed latest < "$tmp_dir/$slug.result"
    line="$(omawsl_orphan_tools_format_line "$slug" "$installed" "$latest")"
    options+=("$line")
    line_to_slug["$line"]="$slug"
    if [[ -z "$latest" ]]; then
      any_unknown=1
    elif [[ "$installed" != "$latest" ]]; then
      any_available=1
      selected+=("$line")
    fi
  done
  rm -rf "$tmp_dir"

  if [[ "$any_available" -eq 0 && "$any_unknown" -eq 0 ]]; then
    echo "omawsl: everything is already up to date."
    return 0
  fi

  local preselected=""
  if ((${#selected[@]} > 0)); then
    local IFS=','
    preselected="${selected[*]}"
  fi

  local picked
  picked="$(gum choose --no-limit --selected "$preselected" --header "Update orphan tools (no native updater of their own)" "${options[@]}")" || picked=""
  [[ -n "$picked" ]] || return 0

  local chosen_line matched_slug
  while IFS= read -r chosen_line; do
    [[ -z "$chosen_line" ]] && continue
    matched_slug="${line_to_slug[$chosen_line]:-}"
    if [[ -z "$matched_slug" ]]; then
      for slug in "${slugs[@]}"; do
        if [[ "$chosen_line" == "$(omawsl_orphan_tool_label "$slug")"* ]]; then
          matched_slug="$slug"
          break
        fi
      done
    fi
    [[ -n "$matched_slug" ]] && omawsl_orphan_tool_apply_update "$matched_slug"
  done <<< "$picked"
}
