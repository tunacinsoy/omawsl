#!/usr/bin/env bats

load 'helpers/stubs'

setup() {
  stub_init
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export HOME="$BATS_TEST_TMPDIR/home"
  export OMAWSL_STATE_DIR="$BATS_TEST_TMPDIR/state"
  mkdir -p "$HOME"
  source "$REPO_ROOT/install/lib.sh"
  source "$REPO_ROOT/bin/omawsl-sub/items.sh"
  source "$REPO_ROOT/bin/omawsl-sub/doctor.sh"
  stub_command sudo
  unset HTTP_PROXY HTTPS_PROXY NO_PROXY http_proxy https_proxy no_proxy || true
}

@test "omawsl_doctor reports OK for an installed, configured language" {
  omawsl_save_choice OMAWSL_LANGUAGES "Go"
  mise() {
    [[ "$1 $2" == "ls --current" ]] && echo "go      1.26.4  ~/.config/mise/config.toml  latest"
  }
  export -f mise
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[OK]      Go"* ]]
}

@test "omawsl_doctor reports PENDING with the exact install command for a selected-but-missing item" {
  omawsl_save_choice OMAWSL_LANGUAGES "Rust"
  stub_hide_command mise
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[PENDING] Rust - run: omawsl install language rust"* ]]
}

@test "omawsl_doctor reports PENDING for a selected-but-missing cloud CLI" {
  omawsl_save_choice OMAWSL_CLOUD_CLIS "AWS CLI"
  stub_hide_command aws
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[PENDING] AWS CLI - run: omawsl install cloud aws"* ]]
}

@test "omawsl_doctor reports OK for an installed, selected cloud CLI" {
  omawsl_save_choice OMAWSL_CLOUD_CLIS "GCP CLI"
  stub_command gcloud
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[OK]      GCP CLI"* ]]
}

@test "omawsl_doctor reports OK for an installed-but-unselected item alongside a selected one" {
  omawsl_save_choice OMAWSL_CLOUD_CLIS "Azure CLI"
  stub_command az
  stub_command aws
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[OK]      Azure CLI"* ]]
  [[ "$output" == *"[OK]      AWS CLI"* ]]
}

@test "omawsl_doctor stays silent for an item that is neither selected nor installed" {
  omawsl_save_choice OMAWSL_CLOUD_CLIS "Azure CLI"
  stub_command az
  stub_hide_command gcloud
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"GCP CLI"* ]]
}

@test "omawsl_doctor skips categories where nothing was selected" {
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"none selected"* ]]
}

@test "omawsl_doctor reports an installed-but-unselected item even when nothing was ever selected in that category" {
  stub_hide_command az
  stub_command aws
  stub_hide_command gcloud
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[OK]      AWS CLI"* ]]
  [[ "$output" != *"Cloud CLIs:"$'\n'"  (none selected)"* ]]
}

@test "omawsl_doctor_storage_installed only shells out to docker once per doctor run regardless of registry size" {
  omawsl_save_choice OMAWSL_STORAGE "MySQL"
  stub_command docker
  run omawsl_doctor
  [ "$status" -eq 0 ]
  local sudo_docker_ps_calls
  sudo_docker_ps_calls="$(stub_calls | grep -c 'sudo -n docker ps -a' || true)"
  [ "$sudo_docker_ps_calls" -eq 1 ]
}

@test "omawsl_doctor_language_installed only runs the mise pipeline once per doctor run regardless of registry size" {
  omawsl_save_choice OMAWSL_LANGUAGES "Go"
  MISE_CALL_LOG="$BATS_TEST_TMPDIR/mise-calls"
  : > "$MISE_CALL_LOG"
  export MISE_CALL_LOG
  mise() {
    echo "$*" >> "$MISE_CALL_LOG"
    [[ "$1 $2" == "ls --current" ]] && echo "go      1.26.4  ~/.config/mise/config.toml  latest"
  }
  export -f mise
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$MISE_CALL_LOG")" -eq 1 ]
}

@test "omawsl_doctor survives mise ls --current failing instead of aborting the whole run" {
  omawsl_save_choice OMAWSL_LANGUAGES "Go"
  stub_command mise 1
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[PENDING] Go"* ]]
}

@test "omawsl_doctor_language_installed returns false for an unregistered slug instead of an unbound-variable crash" {
  run omawsl_doctor_language_installed nonexistent-slug
  [ "$status" -ne 0 ]
  [[ "$output" != *"unbound variable"* ]]
}

@test "omawsl_doctor_cloud_installed returns false for an unregistered slug instead of a stray-success default" {
  run omawsl_doctor_cloud_installed nonexistent-slug
  [ "$status" -ne 0 ]
}

@test "omawsl_doctor_storage_installed returns false for an unregistered slug instead of an unbound-variable crash" {
  stub_command docker
  stub_command_output_for sudo "docker ps -a" "omawsl-mysql"
  run omawsl_doctor_storage_installed nonexistent-slug
  [ "$status" -ne 0 ]
  [[ "$output" != *"unbound variable"* ]]
}

@test "omawsl_doctor_storage_installed checks docker with non-interactive sudo to avoid a surprise password prompt" {
  omawsl_save_choice OMAWSL_STORAGE "MySQL"
  stub_command docker
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$(stub_calls)" == *"sudo -n docker ps -a"* ]]
}

@test "omawsl_doctor survives sudo failing to list containers instead of aborting the whole run" {
  omawsl_save_choice OMAWSL_STORAGE "MySQL"
  stub_command docker
  stub_command sudo 1
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[PENDING] MySQL"* ]]
}

@test "omawsl_doctor_editor_installed returns false for an unregistered slug instead of a stray-success default" {
  run omawsl_doctor_editor_installed nonexistent-slug
  [ "$status" -ne 0 ]
}

@test "omawsl_doctor flags a still-unreachable Docker Desktop selection" {
  omawsl_save_choice OMAWSL_DOCKER_MODE "Docker Desktop for Windows"
  stub_hide_command docker
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docker Desktop for Windows"* ]]
}

@test "omawsl_doctor flags a pending docker daemon proxy config in Engine mode" {
  omawsl_save_choice OMAWSL_DOCKER_MODE "Docker Engine only, inside WSL (recommended)"
  export HTTP_PROXY="http://webproxy.example:8080"
  export OMAWSL_DOCKER_SERVICE_D_DIR="$BATS_TEST_TMPDIR/docker.service.d-missing"
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[PENDING] Docker daemon proxy config"* ]]
  [[ "$output" == *"re-run install.sh"* ]]
}

@test "omawsl_doctor stays silent on docker proxy when already configured" {
  omawsl_save_choice OMAWSL_DOCKER_MODE "Docker Engine only, inside WSL (recommended)"
  export HTTP_PROXY="http://webproxy.example:8080"
  local dir="$BATS_TEST_TMPDIR/docker.service.d-configured"
  mkdir -p "$dir"
  printf '[Service]\nEnvironment="HTTP_PROXY=http://webproxy.example:8080"\n' > "$dir/omawsl-proxy.conf"
  export OMAWSL_DOCKER_SERVICE_D_DIR="$dir"
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"Docker daemon proxy config"* ]]
}

@test "omawsl_doctor stays silent on docker proxy when no proxy is set" {
  omawsl_save_choice OMAWSL_DOCKER_MODE "Docker Engine only, inside WSL (recommended)"
  unset HTTP_PROXY HTTPS_PROXY http_proxy https_proxy || true
  export OMAWSL_DOCKER_SERVICE_D_DIR="$BATS_TEST_TMPDIR/docker.service.d-noproxy"
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"Docker daemon proxy config"* ]]
}

@test "omawsl_doctor stays silent on docker proxy when another file already configures it" {
  omawsl_save_choice OMAWSL_DOCKER_MODE "Docker Engine only, inside WSL (recommended)"
  export HTTP_PROXY="http://webproxy.example:8080"
  local dir="$BATS_TEST_TMPDIR/docker.service.d-other-proxy"
  mkdir -p "$dir"
  printf '[Service]\nEnvironment="HTTP_PROXY=http://webproxy.example:8080"\n' > "$dir/99-other-proxy.conf"
  export OMAWSL_DOCKER_SERVICE_D_DIR="$dir"
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"Docker daemon proxy config"* ]]
}

@test "omawsl_doctor flags a stale docker daemon proxy drop-in when the proxy is gone" {
  omawsl_save_choice OMAWSL_DOCKER_MODE "Docker Engine only, inside WSL (recommended)"
  unset HTTP_PROXY HTTPS_PROXY http_proxy https_proxy || true
  local dir="$BATS_TEST_TMPDIR/docker.service.d-stale"
  mkdir -p "$dir"
  printf '[Service]\nEnvironment="HTTP_PROXY=http://webproxy.example:8080"\n' > "$dir/omawsl-proxy.conf"
  export OMAWSL_DOCKER_SERVICE_D_DIR="$dir"
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[PENDING] Docker daemon proxy config looks stale"* ]]
  [[ "$output" == *"re-run install.sh"* ]]
}

@test "omawsl_doctor stays silent on stale check when a proxy is present and the file exists" {
  omawsl_save_choice OMAWSL_DOCKER_MODE "Docker Engine only, inside WSL (recommended)"
  export HTTP_PROXY="http://webproxy.example:8080"
  local dir="$BATS_TEST_TMPDIR/docker.service.d-configured-present"
  mkdir -p "$dir"
  printf '[Service]\nEnvironment="HTTP_PROXY=http://webproxy.example:8080"\n' > "$dir/omawsl-proxy.conf"
  export OMAWSL_DOCKER_SERVICE_D_DIR="$dir"
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"Docker daemon proxy config"* ]]
}

@test "omawsl_doctor stays silent on stale check for Docker Desktop mode even if omawsl-proxy.conf exists with no proxy" {
  omawsl_save_choice OMAWSL_DOCKER_MODE "Docker Desktop for Windows"
  stub_command docker
  unset HTTP_PROXY HTTPS_PROXY http_proxy https_proxy || true
  local dir="$BATS_TEST_TMPDIR/docker.service.d-desktop-stale"
  mkdir -p "$dir"
  printf '[Service]\nEnvironment="HTTP_PROXY=http://webproxy.example:8080"\n' > "$dir/omawsl-proxy.conf"
  export OMAWSL_DOCKER_SERVICE_D_DIR="$dir"
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"Docker daemon proxy config"* ]]
}

@test "omawsl_doctor reports starship missing and how to fix it" {
  stub_hide_command starship
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[PENDING] Starship not installed"* ]]
  # omawsl migrate no-ops on a machine that already migrated (it only
  # reruns migrations newer than the persisted version state), so it
  # would never actually reinstall starship - omawsl update's orphan-tools
  # phase now offers a real recovery path instead (see
  # bin/omawsl-sub/orphan-tools.sh's omawsl_orphan_tools_update).
  [[ "$output" == *"omawsl update"* ]]
}

@test "omawsl_doctor doesn't flag starship when it is installed" {
  stub_command starship
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[OK]      Starship"* ]]
  [[ "$output" != *"Starship not installed"* ]]
}

@test "omawsl_doctor shows the installed version of languages, tools and cloud CLIs" {
  mise() { echo "python  3.14.2  ~/.config/mise/config.toml  latest"; }
  terraform() { echo "Terraform v1.14.0"; }
  az() { [[ "$1" == version ]] && echo '{ "azure-cli": "2.80.0" }'; }
  zellij() { echo "zellij 0.43.1"; }
  lazydocker() { echo "Version: 0.24.1"; }
  export -f mise terraform az zellij lazydocker
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[OK]      Python 3.14.2"* ]]
  [[ "$output" == *"[OK]      Terraform 1.14.0"* ]]
  [[ "$output" == *"[OK]      Azure CLI 2.80.0"* ]]
  [[ "$output" == *"[OK]      Zellij 0.43.1"* ]]
  [[ "$output" == *"[OK]      LazyDocker 0.24.1"* ]]
}

@test "omawsl_doctor leaves out a version it can't read in time, and still reports the item" {
  gcloud() { sleep 30; }
  aws() { echo "aws-cli/2.30.0 Python/3.13"; }
  export -f gcloud aws
  omawsl_doctor_load_versions 1
  [ -z "${_OMAWSL_DOCTOR_VERSIONS[gcp]}" ]
  [ "${_OMAWSL_DOCTOR_VERSIONS[aws]}" = 2.30.0 ]
  run _omawsl_doctor_ok gcp "GCP CLI"
  [ "$output" = "  [OK]      GCP CLI" ]
}

@test "omawsl_doctor never runs VS Code or Cursor for a version" {
  stub_command code
  stub_command cursor
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$(stub_calls)" != *"code --version"* && "$(stub_calls)" != *"cursor --version"* ]]
}

@test "omawsl_doctor reports zellij as the multiplexer by default" {
  stub_command zellij
  run omawsl_doctor
  [[ "$output" == *"Terminal multiplexer:"* ]]
  [[ "$output" == *"[OK]      Zellij"* ]]
}

@test "omawsl_doctor reports Herdr when chosen and installed" {
  omawsl_save_choice OMAWSL_MULTIPLEXER herdr
  stub_command herdr
  run omawsl_doctor
  [[ "$output" == *"[OK]      Herdr (preview)"* ]]
}

@test "omawsl_doctor reports PENDING when Herdr is chosen but missing" {
  omawsl_save_choice OMAWSL_MULTIPLEXER herdr
  stub_hide_command herdr
  run omawsl_doctor
  [[ "$output" == *"[PENDING] Herdr - run: omawsl multiplexer herdr"* ]]
}

@test "omawsl_doctor flags a ~/.bashrc line that starts zellij for a Herdr user" {
  omawsl_save_choice OMAWSL_MULTIPLEXER herdr
  stub_command herdr
  printf '%s\n' 'export EDITOR=nvim' 'eval "$(zellij setup --generate-auto-start bash)"' '# >>> omawsl >>>' > "$HOME/.bashrc"
  run omawsl_doctor
  [[ "$output" == *"[PENDING] ~/.bashrc:2 starts zellij by itself - delete that line so new terminals open Herdr"* ]]
  [[ "$output" != *"[OK]      Herdr"* ]]
}

@test "omawsl_doctor ignores a zellij auto-start line for a zellij user" {
  stub_command zellij
  printf '%s\n' 'eval "$(zellij setup --generate-auto-start bash)"' > "$HOME/.bashrc"
  run omawsl_doctor
  [[ "$output" == *"[OK]      Zellij"* ]]
  [[ "$output" != *"starts zellij by itself"* ]]
}

@test "omawsl_doctor ignores a commented-out zellij auto-start line" {
  omawsl_save_choice OMAWSL_MULTIPLEXER herdr
  stub_command herdr
  printf '%s\n' '  # eval "$(zellij setup --generate-auto-start bash)"' > "$HOME/.bashrc"
  run omawsl_doctor
  [[ "$output" == *"[OK]      Herdr (preview)"* ]]
  [[ "$output" != *"starts zellij by itself"* ]]
}

@test "omawsl_doctor notes when this machine is testing a branch instead of master" {
  export OMAWSL_HOME="$BATS_TEST_TMPDIR/install"
  git init -q -b master "$OMAWSL_HOME"
  git -C "$OMAWSL_HOME" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
  git -C "$OMAWSL_HOME" checkout -q -b feat/xyz
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[NOTE]    Testing branch 'feat/xyz' - go back: omawsl update --ref master"* ]]
}

@test "omawsl_doctor says nothing about branches on master" {
  export OMAWSL_HOME="$BATS_TEST_TMPDIR/install"
  git init -q -b master "$OMAWSL_HOME"
  git -C "$OMAWSL_HOME" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"Testing branch"* ]]
}

# fake_vscode <cli_commit> <gui_commit>
# A Windows-side VS Code install with builds 1.120.0 (a…) and 1.130.0 (b…)
# whose bin/code asks for <cli_commit>, and a Windows profile whose newest
# CachedData folder (the build the GUI runs) is <gui_commit>. Only files:
# doctor reads them and never runs bin/code.
fake_vscode() {
  local install="$BATS_TEST_TMPDIR/Program Files/Microsoft VS Code"
  mkdir -p "$install/bin" "$install/aaaaaaaaaa/resources/app" "$install/bbbbbbbbbb/resources/app"
  echo '{ "version": "1.120.0" }' > "$install/aaaaaaaaaa/resources/app/package.json"
  echo '{ "version": "1.130.0" }' > "$install/bbbbbbbbbb/resources/app/package.json"
  printf '#!/usr/bin/env sh\nCOMMIT="%s"\nexit 1\n' "$1" > "$install/bin/code"
  chmod +x "$install/bin/code"
  export PATH="$install/bin:$PATH"
  export OMAWSL_WINDOWS_USERS_DIR="$BATS_TEST_TMPDIR/Users"
  mkdir -p "$OMAWSL_WINDOWS_USERS_DIR/testuser/AppData/Roaming/Code/CachedData/$2"
}

A40=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
B40=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

@test "omawsl_doctor warns when code . asks for a different VS Code build than the window runs (issue #35)" {
  fake_vscode "$A40" "$B40"
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"[WARN]"*"code ."*"1.120.0"*"1.130.0"* ]]
  [[ "$output" == *"ask IT to repair VS Code"* ]]
  [[ "$output" == *"WSL: Open Folder in WSL"* ]]
}

@test "omawsl_doctor says nothing about VS Code builds when they match" {
  fake_vscode "$B40" "$B40"
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"[WARN]"* ]]
}

@test "omawsl_doctor says nothing about VS Code builds when code isn't on PATH" {
  stub_hide_command code
  export OMAWSL_WINDOWS_USERS_DIR="$BATS_TEST_TMPDIR/Users"
  mkdir -p "$OMAWSL_WINDOWS_USERS_DIR/testuser/AppData/Roaming/Code/CachedData/$B40"
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"[WARN]"* ]]
}

@test "omawsl_doctor says nothing about VS Code builds when the Windows profile can't be found" {
  fake_vscode "$A40" "$B40"
  export OMAWSL_WINDOWS_USERS_DIR=/nonexistent/omawsl-tests-have-no-windows-side
  run omawsl_doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"[WARN]"* ]]
}
