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
# shellcheck source=../../install/terminal/docker.sh
source "$OMAWSL_ROOT_DIR/install/terminal/docker.sh"

_omawsl_doctor_choices_loaded=0
_omawsl_doctor_mise_current_cache=""
_omawsl_doctor_mise_current_cached=0
_omawsl_doctor_storage_containers_cache=""
_omawsl_doctor_storage_containers_cached=0

# Reads from the batch-loaded OMAWSL_CHOICES cache during an `omawsl_doctor`
# run, falling back to a direct read when individual check helpers are called
# standalone (e.g. in unit tests).
_omawsl_doctor_choice() {
  if [[ "$_omawsl_doctor_choices_loaded" -eq 1 ]]; then
    printf '%s\n' "${OMAWSL_CHOICES[$1]:-}"
  else
    omawsl_load_choice "$1"
  fi
}

omawsl_doctor_language_installed() {
  local slug="$1"
  case "$slug" in
    terraform) command -v "${OMAWSL_ITEM_BIN[terraform]}" &>/dev/null ;;
    ruby|node|go|php|python|elixir|rust|java)
      if [[ "$_omawsl_doctor_mise_current_cached" -eq 0 ]]; then
        _omawsl_doctor_mise_current_cached=1
        if command -v mise &>/dev/null; then
          _omawsl_doctor_mise_current_cache="$(mise ls --current 2>/dev/null | awk '{print $1}')" || true
        fi
      fi
      omawsl_lines_has "$_omawsl_doctor_mise_current_cache" "$slug"
      ;;
    *) return 1 ;;
  esac
}

# predicate
omawsl_doctor_cloud_installed() {
  [[ "${OMAWSL_ITEM_CATEGORY[$1]:-}" == cloud ]] || return 1
  local bin="${OMAWSL_ITEM_BIN[$1]:-}"
  [[ -n "$bin" ]] && command -v "$bin" &>/dev/null
}

omawsl_doctor_editor_installed() {
  [[ "${OMAWSL_ITEM_CATEGORY[$1]:-}" == editor ]] || return 1
  case "$1" in
    vscode) omawsl_code_reachable ;;
    cursor) omawsl_cursor_reachable ;;
    neovim) [[ -d "$HOME/.config/nvim" ]] ;;
    *)
      local bin="${OMAWSL_ITEM_BIN[$1]:-}"
      [[ -n "$bin" ]] && command -v "$bin" &>/dev/null
      ;;
  esac
}

# Uses `sudo -n` so a report-only diagnostic never triggers an interactive
# password prompt, and caches `docker ps -a` once per doctor run.
omawsl_doctor_storage_installed() {
  local container="${OMAWSL_STORAGE_CONTAINER[$1]:-}"
  [[ -n "$container" ]] || return 1
  if [[ "$_omawsl_doctor_storage_containers_cached" -eq 0 ]]; then
    _omawsl_doctor_storage_containers_cached=1
    if omawsl_docker_reachable; then
      _omawsl_doctor_storage_containers_cache="$(sudo -n docker ps -a --format '{{.Names}}' 2>/dev/null)" || true
    fi
  fi
  omawsl_lines_has "$_omawsl_doctor_storage_containers_cache" "$container"
}

omawsl_doctor_docker_proxy_pending() {
  local dir="${1:-${OMAWSL_DOCKER_SERVICE_D_DIR:-/etc/systemd/system/docker.service.d}}"
  [[ "$(_omawsl_doctor_choice OMAWSL_DOCKER_MODE)" == "Docker Desktop for Windows" ]] && return 1
  local http_proxy_val https_proxy_val
  http_proxy_val="$(omawsl_detect_proxy_env HTTP_PROXY)"
  https_proxy_val="$(omawsl_detect_proxy_env HTTPS_PROXY)"
  [[ -n "$http_proxy_val" || -n "$https_proxy_val" ]] || return 1
  [[ -f "$dir/omawsl-proxy.conf" ]] && return 1
  omawsl_docker_proxy_conflict "$dir" "$dir/omawsl-proxy.conf" && return 1
  return 0
}

omawsl_doctor_docker_proxy_stale() {
  local dir="${1:-${OMAWSL_DOCKER_SERVICE_D_DIR:-/etc/systemd/system/docker.service.d}}"
  [[ "$(_omawsl_doctor_choice OMAWSL_DOCKER_MODE)" == "Docker Desktop for Windows" ]] && return 1
  [[ -f "$dir/omawsl-proxy.conf" ]] || return 1
  local http_proxy_val https_proxy_val
  http_proxy_val="$(omawsl_detect_proxy_env HTTP_PROXY)"
  https_proxy_val="$(omawsl_detect_proxy_env HTTPS_PROXY)"
  [[ -z "$http_proxy_val" && -z "$https_proxy_val" ]]
}

omawsl_doctor_starship_missing() {
  ! command -v starship &>/dev/null
}

# omawsl_doctor_vscode_build <install_dir> <commit>
# Prints the VS Code version for <commit>, or the 10-char short commit.
omawsl_doctor_vscode_build() {
  local pkg="$1/${2:0:10}/resources/app/package.json" line
  if [[ -f "$pkg" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      if [[ "$line" =~ \"version\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}"
        return 0
      fi
    done < "$pkg"
  fi
  printf '%s\n' "${2:0:10}"
}

# omawsl_doctor_vscode_build_mismatch
# Prints "<install_dir>|<cli_build>|<gui_build>" when `code .` and the Windows
# VS Code GUI run different commits (reads files only; never starts Windows apps).
omawsl_doctor_vscode_build_mismatch() {
  local code_cli profile cli_commit="" gui_commit="" install line
  code_cli="$(type -P code)" || return 1
  profile="$(omawsl_windows_userprofile 2>/dev/null)" || return 1

  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" =~ ^COMMIT=\"([^\"]+)\" ]]; then
      cli_commit="${BASH_REMATCH[1]}"
      break
    fi
  done < "$code_cli" 2>/dev/null

  local cached_dir="$profile/AppData/Roaming/Code/CachedData" d name newest_dir=""
  for d in "$cached_dir"/*; do
    [[ -e "$d" ]] || continue
    name="${d##*/}"
    [[ "$name" =~ ^[0-9a-f]{40}$ ]] || continue
    if [[ -z "$newest_dir" || "$d" -nt "$newest_dir" ]]; then
      newest_dir="$d"
      gui_commit="$name"
    fi
  done

  [[ -n "$cli_commit" && -n "$gui_commit" && "$cli_commit" != "$gui_commit" ]] || return 1
  local resolved
  resolved="$(readlink -f "$code_cli")"
  install="${resolved%/*/*}"
  printf '%s|%s|%s\n' \
    "$install" \
    "$(omawsl_doctor_vscode_build "$install" "$cli_commit")" \
    "$(omawsl_doctor_vscode_build "$install" "$gui_commit")"
}

# Reports every registered item that is installed (even if unselected) or
# selected-but-missing; stays quiet about items neither selected nor installed.
omawsl_doctor_report_category() {
  local category="$1" check_fn="$2" choices_key="$3"
  local selected; selected="$(_omawsl_doctor_choice "$choices_key")"
  local -n _slugs="OMAWSL_SLUGS_${category^^}"
  local slug label printed=0

  for slug in "${_slugs[@]}"; do
    label="${OMAWSL_ITEM_LABEL[$slug]}"
    if "$check_fn" "$slug"; then
      echo "  [OK]      $label"
      printed=1
    elif omawsl_list_has "$selected" "$label"; then
      echo "  [PENDING] $label - run: omawsl install $category $slug"
      printed=1
    fi
  done

  [[ "$printed" -eq 1 ]] || echo "  (none selected)"
}

omawsl_doctor_report_multiplexer() {
  if [[ "$(_omawsl_doctor_choice OMAWSL_MULTIPLEXER)" == herdr ]]; then
    local autostart_line=""
    autostart_line="$(omawsl_bashrc_zellij_autostart_line)" || autostart_line=""
    if ! command -v herdr &>/dev/null; then
      echo "  [PENDING] Herdr - run: omawsl multiplexer herdr (new terminals open zellij until then)"
    elif [[ -z "$autostart_line" ]]; then
      echo "  [OK]      Herdr (preview)"
    fi
    if [[ -n "$autostart_line" ]]; then
      echo "  [PENDING] ~/.bashrc:$autostart_line starts zellij by itself - delete that line so new terminals open Herdr"
    fi
  elif command -v zellij &>/dev/null; then
    echo "  [OK]      Zellij"
  else
    echo "  [PENDING] Zellij not installed - re-run install.sh"
  fi
}

omawsl_doctor() {
  omawsl_load_choices
  _omawsl_doctor_choices_loaded=1
  _omawsl_doctor_mise_current_cached=0
  _omawsl_doctor_mise_current_cache=""
  _omawsl_doctor_storage_containers_cached=0
  _omawsl_doctor_storage_containers_cache=""

  echo "omawsl doctor - checking what's installed/configured:"

  local testing
  if testing="$(omawsl_testing_branch)"; then
    echo
    echo "omawsl itself:"
    echo "  [NOTE]    Testing branch '$testing' - go back: omawsl update --ref master"
  fi

  echo
  echo "Languages:"
  omawsl_doctor_report_category language omawsl_doctor_language_installed OMAWSL_LANGUAGES

  echo
  echo "Cloud CLIs:"
  omawsl_doctor_report_category cloud omawsl_doctor_cloud_installed OMAWSL_CLOUD_CLIS

  echo
  echo "Editors & AI tooling:"
  omawsl_doctor_report_category editor omawsl_doctor_editor_installed OMAWSL_EDITORS

  local vscode_mismatch install cli_build gui_build
  if vscode_mismatch="$(omawsl_doctor_vscode_build_mismatch)"; then
    IFS='|' read -r install cli_build gui_build <<< "$vscode_mismatch"
    echo "  [WARN]    VS Code: \`code .\` asks for $cli_build but VS Code runs $gui_build, so each \`code .\` reinstalls the WSL server and drops open windows."
    echo "            Fix: ask IT to repair VS Code in $install so only one build is left."
    echo "            Until then: open WSL folders from VS Code (Ctrl+R, or F1 > \"WSL: Open Folder in WSL\") instead of \`code .\`."
  fi

  echo
  echo "Storage:"
  omawsl_doctor_report_category storage omawsl_doctor_storage_installed OMAWSL_STORAGE

  echo
  echo "Terminal multiplexer:"
  omawsl_doctor_report_multiplexer

  local docker_mode
  docker_mode="$(_omawsl_doctor_choice OMAWSL_DOCKER_MODE)"
  if [[ "$docker_mode" == "Docker Desktop for Windows" ]] && ! omawsl_docker_reachable; then
    echo
    echo "Docker:"
    echo "  [PENDING] Docker Desktop for Windows - see docs/windows-setup.md#docker-desktop"
  elif omawsl_doctor_docker_proxy_pending; then
    echo
    echo "Docker:"
    echo "  [PENDING] Docker daemon proxy config - re-run install.sh to pick up your HTTP_PROXY/HTTPS_PROXY"
  elif omawsl_doctor_docker_proxy_stale; then
    echo
    echo "Docker:"
    echo "  [PENDING] Docker daemon proxy config looks stale - no HTTP_PROXY/HTTPS_PROXY is set in this shell, but omawsl-proxy.conf still exists. Off that network now? sudo rm <path-to-omawsl-proxy.conf> && sudo systemctl daemon-reload && sudo systemctl restart docker. Still on it? Export the proxy vars and re-run install.sh instead."
  fi

  if omawsl_doctor_starship_missing; then
    echo
    echo "Starship:"
    echo "  [PENDING] Starship not installed - prompt is using the legacy fallback. Re-run: omawsl update"
  fi

  _omawsl_doctor_choices_loaded=0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_doctor
fi
