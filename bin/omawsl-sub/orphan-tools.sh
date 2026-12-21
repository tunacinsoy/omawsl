#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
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

# ---------------------------------------------------------------------------
# Declarative registry for "orphan" tools (no apt/mise native updater)
# ---------------------------------------------------------------------------

declare -ga OMAWSL_ORPHAN_SLUGS=(
  zellij lazydocker starship opencode claude codex antigravity gh-copilot aws herdr
)

declare -gA _OMAWSL_ORPHAN_EXTRA_LABELS=(
  [zellij]="Zellij"
  [lazydocker]="LazyDocker"
  [starship]="Starship"
  [herdr]="Herdr"
)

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

omawsl_orphan_tool_slugs() {
  printf '%s\n' "${OMAWSL_ORPHAN_SLUGS[@]}"
}

omawsl_orphan_tool_label() {
  local slug="$1"
  if [[ -n "${_OMAWSL_ORPHAN_EXTRA_LABELS[$slug]+x}" ]]; then
    printf '%s\n' "${_OMAWSL_ORPHAN_EXTRA_LABELS[$slug]}"
  elif [[ -n "${_OMAWSL_ORPHAN_BIN[$slug]+x}" ]]; then
    omawsl_item_label "$slug"
  else
    return 1
  fi
}

omawsl_orphan_tool_installed() {
  local bin="${_OMAWSL_ORPHAN_BIN[$1]:-}"
  [[ -n "$bin" ]] && command -v "$bin" &>/dev/null
}

omawsl_orphan_extract_semver() {
  omawsl_extract_semver "$1"
}

# ---------------------------------------------------------------------------
# Version resolvers (GitHub Releases, GitHub Tags, npm via mise)
# ---------------------------------------------------------------------------

omawsl_orphan_github_token() {
  if [[ -n "${GH_TOKEN:-}" ]]; then
    printf '%s\n' "$GH_TOKEN"
  elif [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf '%s\n' "$GITHUB_TOKEN"
  elif command -v gh &>/dev/null; then
    gh auth token 2>/dev/null || true
  fi
}

omawsl_orphan_github_auth_args() {
  local token
  if [[ -n "${_OMAWSL_GITHUB_TOKEN_PREFETCHED+x}" ]]; then
    token="$_OMAWSL_GITHUB_TOKEN_PREFETCHED"
  else
    token="$(omawsl_orphan_github_token)"
  fi
  [[ -n "$token" ]] && printf '%s\n' "-H" "Authorization: Bearer $token"
  return 0
}

omawsl_orphan_latest_from_github() {
  local repo="$1" tag=""
  local -a auth_args=()
  local arg
  while IFS= read -r arg; do
    [[ -n "$arg" ]] && auth_args+=("$arg")
  done < <(omawsl_orphan_github_auth_args)
  tag="$(curl -fsSL "${auth_args[@]}" "https://api.github.com/repos/$repo/releases/latest" 2>/dev/null \
    | jq -r '.tag_name // empty' 2>/dev/null)" || tag=""
  printf '%s\n' "${tag#v}"
}

omawsl_orphan_latest_from_github_tags() {
  local repo="$1" tags=""
  local -a auth_args=()
  local arg
  while IFS= read -r arg; do
    [[ -n "$arg" ]] && auth_args+=("$arg")
  done < <(omawsl_orphan_github_auth_args)
  tags="$(curl -fsSL "${auth_args[@]}" "https://api.github.com/repos/$repo/tags" 2>/dev/null \
    | jq -r '.[].name // empty' 2>/dev/null)" || tags=""
  { grep -E '^v?[0-9]+\.[0-9]+\.[0-9]+$' <<< "$tags" 2>/dev/null || true; } | sed 's/^v//' | sort -V | tail -n1
}

omawsl_orphan_latest_from_npm() {
  mise exec node@lts -- npm view "$1" version 2>/dev/null || echo ""
}

omawsl_orphan_tool_version_installed() {
  local bin="${_OMAWSL_ORPHAN_BIN[$1]:-}"
  [[ -n "$bin" ]] || return 1
  omawsl_extract_semver "$("$bin" --version 2>/dev/null || true)"
}

omawsl_orphan_tool_version_latest() {
  local spec="${_OMAWSL_ORPHAN_VERSION_SOURCE[$1]:-}"
  [[ -n "$spec" ]] || return 1
  local kind="${spec%%:*}" target="${spec#*:}"
  case "$kind" in
    github)      omawsl_orphan_latest_from_github "$target" ;;
    github-tags) omawsl_orphan_latest_from_github_tags "$target" ;;
    npm)         omawsl_orphan_latest_from_npm "$target" ;;
    none)        echo "" ;;
  esac
}

# ---------------------------------------------------------------------------
# Parallel version check with shared deadline & live TTY rendering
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
  _OMAWSL_GITHUB_TOKEN_PREFETCHED="$(omawsl_orphan_github_token)"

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

omawsl_orphan_tools_live_check() {
  local tmp_dir="$1" timeout_seconds="$2"; shift 2
  local -a slugs=("$@")
  local -A labels=()
  local slug installed latest

  # Cache labels and terminal control codes once instead of forking per frame.
  local cuu el
  cuu="$(tput cuu "${#slugs[@]}" 2>/dev/null || true)"
  el="$(tput el 2>/dev/null || true)"

  for slug in "${slugs[@]}"; do
    labels["$slug"]="$(omawsl_orphan_tool_label "$slug")"
    printf '%-22s checking...\n' "${labels[$slug]}"
  done

  omawsl_orphan_tools_check_versions "$tmp_dir" "$timeout_seconds" "${slugs[@]}" &
  local runner_pid=$!

  while kill -0 "$runner_pid" 2>/dev/null; do
    sleep 0.2
    printf '%s' "$cuu"
    for slug in "${slugs[@]}"; do
      printf '%s' "$el"
      if [[ -f "$tmp_dir/$slug.result" ]]; then
        IFS=$'\t' read -r installed latest < "$tmp_dir/$slug.result"
        omawsl_orphan_tools_format_line "$slug" "$installed" "$latest"
        printf '\n'
      else
        printf '%-22s checking...\n' "${labels[$slug]}"
      fi
    done
  done
  wait "$runner_pid" 2>/dev/null || true

  printf '%s' "$cuu"
  for slug in "${slugs[@]}"; do
    printf '%s' "$el"
    IFS=$'\t' read -r installed latest < "$tmp_dir/$slug.result"
    omawsl_orphan_tools_format_line "$slug" "$installed" "$latest"
    printf '\n'
  done
}

# ---------------------------------------------------------------------------
# Update application & interactive picker
# ---------------------------------------------------------------------------

omawsl_orphan_tool_apply_update() {
  local slug="$1" label ok=1
  label="$(omawsl_orphan_tool_label "$slug")"
  case "$slug" in
    zellij)      omawsl_zellij_install_steps || ok=0; omawsl_zellij_ensure_pane_frame_style ;;
    lazydocker)  omawsl_lazydocker_install_steps || ok=0 ;;
    starship)    omawsl_starship_install_steps || ok=0 ;;
    opencode)    omawsl_opencode_install_steps || ok=0 ;;
    claude)      omawsl_claude_cli_install_steps || ok=0 ;;
    codex)       omawsl_codex_cli_install_steps || ok=0 ;;
    antigravity) omawsl_antigravity_cli_install_steps || ok=0 ;;
    gh-copilot)  omawsl_gh_copilot_install_steps || ok=0 ;;
    aws)         omawsl_aws_cli_install_steps || ok=0 ;;
    herdr)       omawsl_herdr_install_steps || ok=0; omawsl_herdr_handoff_if_stale ;;
    *) echo "omawsl: unknown orphan tool slug '$slug'" >&2; return 1 ;;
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

omawsl_orphan_tools_update() {
  local -a slugs=()
  local slug
  while IFS= read -r slug; do
    [[ -n "$slug" ]] && slugs+=("$slug")
  done < <(omawsl_orphan_tools_installed_slugs)

  # Starship is always expected; surface it for recovery if missing.
  if ! omawsl_orphan_tool_installed starship; then
    slugs+=(starship)
  fi

  if [[ "${#slugs[@]}" -eq 0 ]]; then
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
  if [[ "${#selected[@]}" -gt 0 ]]; then
    preselected="$(printf '%s\n' "${selected[@]}" | paste -sd, -)"
  fi

  local picked
  picked="$(gum choose --no-limit --selected "$preselected" \
    --header "Update orphan tools (no native updater of their own)" "${options[@]}")" || picked=""
  [[ -n "$picked" ]] || return 0

  local chosen_line
  while IFS= read -r chosen_line; do
    [[ -n "$chosen_line" ]] || continue
    if [[ -n "${line_to_slug[$chosen_line]+x}" ]]; then
      omawsl_orphan_tool_apply_update "${line_to_slug[$chosen_line]}"
    else
      for slug in "${slugs[@]}"; do
        if [[ "$chosen_line" == "$(omawsl_orphan_tool_label "$slug")"* ]]; then
          omawsl_orphan_tool_apply_update "$slug"
          break
        fi
      done
    fi
  done <<< "$picked"
}
