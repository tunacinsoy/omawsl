#!/usr/bin/env bash
set -euo pipefail

[[ -n "${_OMAWSL_DOCTOR_SOURCED:-}" ]] && return 0
_OMAWSL_DOCTOR_SOURCED=1

_OMAWSL_DOCTOR_SUB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OMAWSL_ROOT_DIR="$(cd "$_OMAWSL_DOCTOR_SUB_DIR/../.." && pwd)"
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"
# shellcheck source=items.sh
source "$_OMAWSL_DOCTOR_SUB_DIR/items.sh"
# shellcheck source=../../install/terminal/docker.sh
source "$OMAWSL_ROOT_DIR/install/terminal/docker.sh"

# Per-run caches for expensive external probes (`mise ls`, `docker ps`).
_omawsl_doctor_mise_current_cache=""
_omawsl_doctor_mise_current_cached=0
_omawsl_doctor_storage_containers_cache=""
_omawsl_doctor_storage_containers_cached=0

# omawsl_doctor_language_installed <slug>
omawsl_doctor_language_installed() {
  local slug="$1"
  case "$slug" in
    terraform) command -v terraform &>/dev/null ;;
    ruby|node|go|php|python|elixir|rust|java)
      if [[ "$_omawsl_doctor_mise_current_cached" -eq 0 ]]; then
        _omawsl_doctor_mise_current_cached=1
        if command -v mise &>/dev/null; then
          local line tool
          while IFS= read -r line; do
            tool="${line%%[[:space:]]*}"
            [[ -n "$tool" ]] && _omawsl_doctor_mise_current_cache+="$tool"$'\n'
          done < <(mise ls --current 2>/dev/null || true)
        fi
      fi
      [[ -n "$_omawsl_doctor_mise_current_cache" && $'\n'"$_omawsl_doctor_mise_current_cache" == *$'\n'"$slug"$'\n'* ]]
      ;;
    *) return 1 ;;
  esac
}

# omawsl_doctor_cloud_installed <slug>
omawsl_doctor_cloud_installed() {
  case "$1" in
    azure) command -v az &>/dev/null ;;
    aws)   command -v aws &>/dev/null ;;
    gcp)   command -v gcloud &>/dev/null ;;
    *)     return 1 ;;
  esac
}

# omawsl_doctor_editor_installed <slug>
omawsl_doctor_editor_installed() {
  case "$1" in
    vscode)      omawsl_code_reachable ;;
    cursor)      omawsl_cursor_reachable ;;
    neovim)      [[ -d "$HOME/.config/nvim" ]] ;;
    opencode)    command -v opencode &>/dev/null ;;
    claude)      command -v claude &>/dev/null ;;
    codex)       command -v codex &>/dev/null ;;
    antigravity) command -v agy &>/dev/null ;;
    gh-copilot)  command -v copilot &>/dev/null ;;
    *)           return 1 ;;
  esac
}

# omawsl_doctor_storage_installed <slug>
# Caches `sudo -n docker ps -a` once per doctor run (non-interactive sudo so
# doctor never blocks on a password prompt).
omawsl_doctor_storage_installed() {
  local container
  case "$1" in
    mysql)      container=omawsl-mysql ;;
    redis)      container=omawsl-redis ;;
    postgresql) container=omawsl-postgresql ;;
    *)          return 1 ;;
  esac
  if [[ "$_omawsl_doctor_storage_containers_cached" -eq 0 ]]; then
    _omawsl_doctor_storage_containers_cached=1
    if omawsl_docker_reachable; then
      _omawsl_doctor_storage_containers_cache="$(sudo -n docker ps -a --format '{{.Names}}' 2>/dev/null || true)"
    fi
  fi
  [[ -n "$_omawsl_doctor_storage_containers_cache" && $'\n'"$_omawsl_doctor_storage_containers_cache"$'\n' == *$'\n'"$container"$'\n'* ]]
}

# _omawsl_doctor_has_proxy_env
_omawsl_doctor_has_proxy_env() {
  [[ -n "$(omawsl_detect_proxy_env HTTP_PROXY)" || -n "$(omawsl_detect_proxy_env HTTPS_PROXY)" ]]
}

# omawsl_doctor_docker_proxy_pending [dir]
omawsl_doctor_docker_proxy_pending() {
  local dir="${1:-${OMAWSL_DOCKER_SERVICE_D_DIR:-/etc/systemd/system/docker.service.d}}"
  [[ "$(omawsl_load_choice OMAWSL_DOCKER_MODE)" == "Docker Desktop for Windows" ]] && return 1
  _omawsl_doctor_has_proxy_env || return 1
  [[ -f "$dir/omawsl-proxy.conf" ]] && return 1
  omawsl_docker_proxy_conflict "$dir" "$dir/omawsl-proxy.conf" && return 1
  return 0
}

# omawsl_doctor_docker_proxy_stale [dir]
omawsl_doctor_docker_proxy_stale() {
  local dir="${1:-${OMAWSL_DOCKER_SERVICE_D_DIR:-/etc/systemd/system/docker.service.d}}"
  [[ "$(omawsl_load_choice OMAWSL_DOCKER_MODE)" == "Docker Desktop for Windows" ]] && return 1
  [[ -f "$dir/omawsl-proxy.conf" ]] || return 1
  ! _omawsl_doctor_has_proxy_env
}

# omawsl_doctor_starship_missing
omawsl_doctor_starship_missing() {
  ! command -v starship &>/dev/null
}

# omawsl_doctor_vscode_build <install_dir> <commit>
# Reads the VS Code version from <install_dir>/<commit:0:10>/resources/app/package.json
# in pure bash, falling back to the 10-char short commit if absent.
omawsl_doctor_vscode_build() {
  local short="${2:0:10}"
  local pkg="$1/$short/resources/app/package.json"
  local line
  if [[ -f "$pkg" ]]; then
    while IFS= read -r line; do
      if [[ "$line" =~ \"version\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}"
        return 0
      fi
    done < "$pkg"
  fi
  printf '%s\n' "$short"
}

# omawsl_doctor_vscode_build_mismatch
# Prints "<install_dir>|<cli_build>|<gui_build>" when `code` on PATH targets a
# different VS Code build than the newest CachedData/<commit> folder (issue #35).
# Reads files only - never starts any Windows program.
omawsl_doctor_vscode_build_mismatch() {
  local code_cli profile cli_commit="" gui_commit="" install line entry
  code_cli="$(type -P code)" || return 1
  profile="$(omawsl_windows_userprofile 2>/dev/null)" || return 1

  if [[ -f "$code_cli" ]]; then
    while IFS= read -r line; do
      if [[ "$line" == COMMIT=* ]]; then
        cli_commit="${line#COMMIT=}"
        cli_commit="${cli_commit#\"}"
        cli_commit="${cli_commit%%\"*}"
        break
      fi
    done < "$code_cli"
  fi

  local cached_dir="$profile/AppData/Roaming/Code/CachedData"
  if [[ -d "$cached_dir" ]]; then
    while IFS= read -r entry; do
      if [[ "$entry" =~ ^[0-9a-f]{40}$ ]]; then
        gui_commit="$entry"
        break
      fi
    done < <(ls -t "$cached_dir" 2>/dev/null || true)
  fi

  [[ -n "$cli_commit" && -n "$gui_commit" && "$cli_commit" != "$gui_commit" ]] || return 1
  install="$(dirname "$(dirname "$(readlink -f "$code_cli")")")"
  printf '%s|%s|%s\n' \
    "$install" \
    "$(omawsl_doctor_vscode_build "$install" "$cli_commit")" \
    "$(omawsl_doctor_vscode_build "$install" "$gui_commit")"
}

# omawsl_doctor_report_category <category> <check_fn> <choices_key>
omawsl_doctor_report_category() {
  local category="$1" check_fn="$2" choices_key="$3"
  local selected
  selected="$(omawsl_load_choice "$choices_key")"

  local slug label printed=0
  while IFS= read -r slug; do
    label="$(omawsl_item_label "$slug")"
    if "$check_fn" "$slug"; then
      printf '  [OK]      %s\n' "$label"
      printed=1
    elif omawsl_list_has "$selected" "$label"; then
      printf '  [PENDING] %s - run: omawsl install %s %s\n' "$label" "$category" "$slug"
      printed=1
    fi
  done < <(omawsl_item_slugs "$category")

  if [[ "$printed" -eq 0 ]]; then
    echo "  (none selected)"
  fi
}

# omawsl_doctor_report_multiplexer
omawsl_doctor_report_multiplexer() {
  if [[ "$(omawsl_load_choice OMAWSL_MULTIPLEXER)" == herdr ]]; then
    local autostart_line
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

# omawsl_doctor
omawsl_doctor() {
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

  if [[ "$(omawsl_load_choice OMAWSL_DOCKER_MODE)" == "Docker Desktop for Windows" ]] && ! omawsl_docker_reachable; then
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
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_doctor
fi
