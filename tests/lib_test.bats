#!/usr/bin/env bats

load 'helpers/stubs'

setup() {
  stub_init
  gum_stub_init
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  source "$REPO_ROOT/install/lib.sh"
}

@test "omawsl_version_ge: greater major version" {
  run omawsl_version_ge "26.04" "24.04"
  [ "$status" -eq 0 ]
}

@test "omawsl_version_ge: equal version" {
  run omawsl_version_ge "24.04" "24.04"
  [ "$status" -eq 0 ]
}

@test "omawsl_version_ge: greater minor, same major" {
  run omawsl_version_ge "24.10" "24.04"
  [ "$status" -eq 0 ]
}

@test "omawsl_version_ge: lesser major version" {
  run omawsl_version_ge "22.04" "24.04"
  [ "$status" -eq 1 ]
}

@test "omawsl_version_ge: lesser minor, same major" {
  run omawsl_version_ge "24.02" "24.04"
  [ "$status" -eq 1 ]
}

@test "omawsl_list_has: item present" {
  run omawsl_list_has "Go,Python,Rust" "Go"
  [ "$status" -eq 0 ]
}

@test "omawsl_list_has: item absent" {
  run omawsl_list_has "Go,Python,Rust" "Java"
  [ "$status" -eq 1 ]
}

@test "omawsl_list_has: does not match as a bare substring" {
  run omawsl_list_has "GoLang,Python" "Go"
  [ "$status" -eq 1 ]
}

@test "omawsl_list_has: empty list never matches" {
  run omawsl_list_has "" "Go"
  [ "$status" -eq 1 ]
}

@test "omawsl_is_wsl2_kernel: real WSL2 kernel string matches" {
  run omawsl_is_wsl2_kernel "6.18.33.2-microsoft-standard-WSL2"
  [ "$status" -eq 0 ]
}

@test "omawsl_is_wsl2_kernel: WSL1-style kernel string does not match" {
  run omawsl_is_wsl2_kernel "4.4.0-19041-Microsoft"
  [ "$status" -eq 1 ]
}

@test "omawsl_is_wsl2_kernel: bare Linux kernel string does not match" {
  run omawsl_is_wsl2_kernel "5.4.0-91-generic"
  [ "$status" -eq 1 ]
}

@test "omawsl_save_choice + omawsl_load_choice: round-trips a value" {
  export OMAWSL_STATE_DIR="$BATS_TEST_TMPDIR/state"
  omawsl_save_choice OMAWSL_LANGUAGES "Go,Python"
  run omawsl_load_choice OMAWSL_LANGUAGES
  [ "$status" -eq 0 ]
  [ "$output" = "Go,Python" ]
}

@test "omawsl_save_choice: overwrites a prior value for the same key" {
  export OMAWSL_STATE_DIR="$BATS_TEST_TMPDIR/state"
  omawsl_save_choice OMAWSL_LANGUAGES "Go"
  omawsl_save_choice OMAWSL_LANGUAGES "Go,Rust"
  run omawsl_load_choice OMAWSL_LANGUAGES
  [ "$output" = "Go,Rust" ]
  [ "$(grep -c '^OMAWSL_LANGUAGES=' "$OMAWSL_STATE_DIR/choices.env")" -eq 1 ]
}

@test "omawsl_save_choice: two different keys are both loadable independently" {
  export OMAWSL_STATE_DIR="$BATS_TEST_TMPDIR/state"
  omawsl_save_choice OMAWSL_LANGUAGES "Go"
  omawsl_save_choice OMAWSL_STORAGE "MySQL"
  run omawsl_load_choice OMAWSL_LANGUAGES
  [ "$output" = "Go" ]
  run omawsl_load_choice OMAWSL_STORAGE
  [ "$output" = "MySQL" ]
}

@test "omawsl_load_choice: unset key returns empty string" {
  export OMAWSL_STATE_DIR="$BATS_TEST_TMPDIR/state"
  run omawsl_load_choice OMAWSL_NEVER_SET
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "omawsl_save_choice + omawsl_load_choice: round-trips a value containing quotes and backslashes without executing it" {
  export OMAWSL_STATE_DIR="$BATS_TEST_TMPDIR/state"
  omawsl_save_choice OMAWSL_USER_NAME 'O"Brien $(touch '"$BATS_TEST_TMPDIR"'/pwned) \done'
  run omawsl_load_choice OMAWSL_USER_NAME
  [ "$output" = 'O"Brien $(touch '"$BATS_TEST_TMPDIR"'/pwned) \done' ]
  [ ! -e "$BATS_TEST_TMPDIR/pwned" ]
}

@test "omawsl_docker_reachable: true when a docker command is present" {
  stub_command docker
  run omawsl_docker_reachable
  [ "$status" -eq 0 ]
}

@test "omawsl_docker_reachable: false when nothing named docker is on PATH" {
  run bash -c '
    export PATH=/nonexistent
    source "'"$REPO_ROOT"'/install/lib.sh"
    omawsl_docker_reachable
  '
  [ "$status" -eq 1 ]
}

@test "omawsl_docker_reachable: false when a docker command is on PATH but not functional" {
  # Docker Desktop drops a 'docker' shim onto every WSL distro's PATH, even
  # ones without WSL integration enabled - running it prints a friendly
  # "activate WSL integration" nudge instead of a real docker invocation, and
  # it exits non-zero. A bare `command -v docker` check can't tell this
  # apart from a genuinely working docker - confirmed as a real false
  # positive on a real machine (Docker Desktop installed, integration not
  # enabled for that distro): the stub satisfied `command -v`, so omawsl
  # believed docker was reachable and let later steps call `sudo docker ...`
  # directly, which then failed with a raw "command not found" instead of
  # omawsl's own graceful deferral message.
  stub_command docker 1
  run omawsl_docker_reachable
  [ "$status" -eq 1 ]
}

@test "omawsl_code_reachable: true when a code command is present" {
  stub_command code
  run omawsl_code_reachable
  [ "$status" -eq 0 ]
}

@test "omawsl_code_reachable: false when nothing named code is on PATH" {
  run bash -c '
    export PATH=/nonexistent
    source "'"$REPO_ROOT"'/install/lib.sh"
    omawsl_code_reachable
  '
  [ "$status" -eq 1 ]
}

@test "omawsl_cursor_reachable: true when a cursor command is present" {
  stub_command cursor
  run omawsl_cursor_reachable
  [ "$status" -eq 0 ]
}

@test "omawsl_cursor_reachable: false when nothing named cursor is on PATH" {
  run bash -c '
    export PATH=/nonexistent
    source "'"$REPO_ROOT"'/install/lib.sh"
    omawsl_cursor_reachable
  '
  [ "$status" -eq 1 ]
}

@test "omawsl_write_version_state copies the given root dir's version file into the state dir" {
  export OMAWSL_STATE_DIR="$BATS_TEST_TMPDIR/state"
  local root="$BATS_TEST_TMPDIR/root"
  mkdir -p "$root"
  echo "1234567890" > "$root/version"
  omawsl_write_version_state "$root"
  [ -f "$OMAWSL_STATE_DIR/version" ]
  [ "$(cat "$OMAWSL_STATE_DIR/version")" = "1234567890" ]
}

@test "omawsl_merge_csv unions two comma lists, deduplicated, a's order first" {
  [[ "$(omawsl_merge_csv "Go,Rust" "Python,Go")" == "Go,Rust,Python" ]]
}

@test "omawsl_merge_csv handles an empty existing list" {
  [[ "$(omawsl_merge_csv "" "Go,Rust")" == "Go,Rust" ]]
}

@test "omawsl_merge_csv handles an empty new list" {
  [[ "$(omawsl_merge_csv "Go,Rust" "")" == "Go,Rust" ]]
}

@test "omawsl_remove_from_csv removes one item, preserving order of the rest" {
  [[ "$(omawsl_remove_from_csv "Go,Rust,Python" "Rust")" == "Go,Python" ]]
}

@test "omawsl_remove_from_csv leaves the list unchanged when the item isn't present" {
  [[ "$(omawsl_remove_from_csv "Go,Rust" "Java")" == "Go,Rust" ]]
}

@test "omawsl_remove_from_csv removing the only item yields an empty string" {
  [[ "$(omawsl_remove_from_csv "Go" "Go")" == "" ]]
}

@test "omawsl_remove_from_csv handles an empty list" {
  [[ "$(omawsl_remove_from_csv "" "Go")" == "" ]]
}

@test "omawsl_remove_from_csv does not match as a bare substring" {
  [[ "$(omawsl_remove_from_csv "GoLang,Python" "Go")" == "GoLang,Python" ]]
}

@test "omawsl_ensure_bashrc_source_line: creates the file and appends the guarded source line when the file doesn't exist yet" {
  local bashrc="$BATS_TEST_TMPDIR/bashrc_missing"
  omawsl_ensure_bashrc_source_line "$bashrc" "$BATS_TEST_TMPDIR/configs/bashrc"
  [ -f "$bashrc" ]
  grep -qF '# >>> omawsl >>>' "$bashrc"
  grep -qF "[ -f \"$BATS_TEST_TMPDIR/configs/bashrc\" ] && source \"$BATS_TEST_TMPDIR/configs/bashrc\"" "$bashrc"
  grep -qF '# <<< omawsl <<<' "$bashrc"
}

@test "omawsl_ensure_bashrc_source_line: leaves pre-existing content untouched and appends after it" {
  local bashrc="$BATS_TEST_TMPDIR/bashrc_existing"
  printf 'export SOME_CORP_VAR=1\n' > "$bashrc"
  omawsl_ensure_bashrc_source_line "$bashrc" "$BATS_TEST_TMPDIR/configs/bashrc"
  grep -qF 'export SOME_CORP_VAR=1' "$bashrc"
  grep -qF '# >>> omawsl >>>' "$bashrc"
  [ "$(grep -c 'export SOME_CORP_VAR=1' "$bashrc")" -eq 1 ]
}

@test "omawsl_ensure_bashrc_source_line: re-running is idempotent, marker appears exactly once, hand-added lines survive" {
  local bashrc="$BATS_TEST_TMPDIR/bashrc_idempotent"
  omawsl_ensure_bashrc_source_line "$bashrc" "$BATS_TEST_TMPDIR/configs/bashrc"
  printf 'some line the user added by hand\n' >> "$bashrc"
  omawsl_ensure_bashrc_source_line "$bashrc" "$BATS_TEST_TMPDIR/configs/bashrc"
  [ "$(grep -c '# >>> omawsl >>>' "$bashrc")" -eq 1 ]
  grep -qF 'some line the user added by hand' "$bashrc"
}

@test "omawsl_install_npm_cli_wrapper installs the package via mise, filters the allow-scripts advisory out of npm's output, and writes an executable wrapper" {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  stub_command_output_for mise "install -g" "$(cat <<'NPM_OUTPUT'
npm warn allow-scripts 1 package has install scripts not yet covered by allowScripts:
npm warn allow-scripts   tree-sitter-cli@0.26.12 (install: node install.js)
npm warn allow-scripts
npm warn allow-scripts Run `npm approve-scripts --allow-scripts-pending` to review, or `npm approve-scripts <pkg>` to allow.
npm warn deprecated some-dep@1.0.0: use something-else instead
added 1 package in 1s
NPM_OUTPUT
)"
  run omawsl_install_npm_cli_wrapper tree-sitter-cli tree-sitter
  [ "$status" -eq 0 ]
  [[ "$(stub_calls)" == *"mise exec node@lts -- npm install -g tree-sitter-cli"* ]]
  [[ "$output" != *"allow-scripts"* ]]
  [[ "$output" == *"npm warn deprecated some-dep"* ]]
  [[ "$output" == *"added 1 package in 1s"* ]]
  [ -x "$HOME/.local/bin/tree-sitter" ]
  [[ "$(cat "$HOME/.local/bin/tree-sitter")" == *"exec mise exec node@lts -- tree-sitter \"\$@\""* ]]
}

@test "omawsl_install_npm_cli_wrapper propagates a failed npm install instead of writing a wrapper" {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  stub_command mise 1
  run omawsl_install_npm_cli_wrapper tree-sitter-cli tree-sitter
  [ "$status" -ne 0 ]
  [ ! -f "$HOME/.local/bin/tree-sitter" ]
}

@test "omawsl_lines_has matches whole lines only" {
  local text=$'omawsl-mysql\nomawsl-redis'
  run omawsl_lines_has "$text" "omawsl-redis"
  [ "$status" -eq 0 ]
  run omawsl_lines_has "$text" "omawsl-red"
  [ "$status" -eq 1 ]
  run omawsl_lines_has "" "omawsl-redis"
  [ "$status" -eq 1 ]
}

@test "omawsl_join_csv joins items with commas and handles empty input" {
  [ "$(omawsl_join_csv "Go" "Ruby on Rails" "Rust")" = "Go,Ruby on Rails,Rust" ]
  [ "$(omawsl_join_csv)" = "" ]
}

@test "omawsl_load_choices loads all persisted keys in one pass" {
  export OMAWSL_STATE_DIR="$BATS_TEST_TMPDIR/state"
  omawsl_save_choices \
    OMAWSL_LANGUAGES "Go,Rust" \
    OMAWSL_USER_NAME 'O"Brien \test'
  omawsl_load_choices
  [ "${OMAWSL_CHOICES[OMAWSL_LANGUAGES]}" = "Go,Rust" ]
  [ "${OMAWSL_CHOICES[OMAWSL_USER_NAME]}" = 'O"Brien \test' ]
}

@test "omawsl_apt_update_once caches updates per session until omawsl_apt_update_force" {
  stub_command sudo
  _OMAWSL_APT_UPDATED=0
  omawsl_apt_update_once
  omawsl_apt_update_once
  [ "$(grep -c 'sudo apt-get update -qq' "$STUB_LOG")" -eq 1 ]
  omawsl_apt_update_force
  [ "$(grep -c 'sudo apt-get update -qq' "$STUB_LOG")" -eq 2 ]
}

@test "omawsl_github_latest_tag: falls back to anonymous when the token is rejected" {
  export GH_TOKEN="rejected-token"
  curl() {
    echo "curl $*" >> "$STUB_LOG"
    [[ "$*" == *Authorization* ]] && return 22
    echo '{"tag_name":"v0.44.3"}'
  }
  export -f curl

  run omawsl_github_latest_tag jesseduffield/lazygit
  [ "$status" -eq 0 ]
  [ "$output" = "0.44.3" ]
  [ "$(grep -c '^curl ' "$STUB_LOG")" -eq 2 ]
}

@test "omawsl_github_latest_tag: a valid token needs only one request" {
  export GH_TOKEN="good-token"
  curl() {
    echo "curl $*" >> "$STUB_LOG"
    [[ "$*" == *"Bearer good-token"* ]] || return 22
    echo '{"tag_name":"v1.2.3"}'
  }
  export -f curl

  run omawsl_github_latest_tag owner/repo
  [ "$output" = "1.2.3" ]
  [ "$(grep -c '^curl ' "$STUB_LOG")" -eq 1 ]
}

@test "omawsl_os_release_field returns 1 with no output when the field is missing" {
  printf 'ID=ubuntu\nVERSION_ID="26.04"\n' > "$BATS_TEST_TMPDIR/os-release"
  run omawsl_os_release_field VERSION_CODENAME "$BATS_TEST_TMPDIR/os-release"
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "omawsl_os_release_field prints a quoted field without its quotes" {
  printf 'ID=ubuntu\nVERSION_ID="26.04"\n' > "$BATS_TEST_TMPDIR/os-release"
  run omawsl_os_release_field VERSION_ID "$BATS_TEST_TMPDIR/os-release"
  [ "$status" -eq 0 ]
  [ "$output" = "26.04" ]
}

# --- npm CLI wrappers name one exact Node version (issue #49) ---

fake_lts_node() {
  export HOME="$BATS_TEST_TMPDIR/npm-home" FAKE_LTS="$1"
  mkdir -p "$HOME"
  mise() {
    echo "mise $*" >> "$STUB_LOG"
    [[ "$*" != *"node --version"* ]] || echo "v$FAKE_LTS"
  }
  export -f mise
}

@test "an npm CLI is installed in, and its wrapper runs on, the exact Node lts means now" {
  fake_lts_node 24.19.0
  omawsl_install_npm_cli_wrapper @github/copilot copilot
  [[ "$(stub_calls)" == *"mise exec node@24.19.0 -- npm install -g @github/copilot"* ]]
  grep -qF 'exec mise exec node@24.19.0 -- copilot "$@"' "$HOME/.local/bin/copilot"
  [ "$(omawsl_npm_cli_node copilot)" = 24.19.0 ]
}

@test "reinstalling an npm CLI moves its wrapper to the Node lts means then" {
  fake_lts_node 24.19.0
  omawsl_install_npm_cli_wrapper @github/copilot copilot
  export FAKE_LTS=26.15.1
  omawsl_install_npm_cli_wrapper @github/copilot copilot
  [ "$(omawsl_npm_cli_node copilot)" = 26.15.1 ]
}

@test "uninstalling an npm CLI uses the Node its wrapper names" {
  fake_lts_node 24.19.0
  omawsl_write_npm_cli_wrapper codex 24.19.0
  omawsl_uninstall_npm_cli_wrapper @openai/codex codex
  [[ "$(stub_calls)" == *"mise exec node@24.19.0 -- npm uninstall -g @openai/codex"* ]]
  [ ! -e "$HOME/.local/bin/codex" ]
}

@test "omawsl_npm_cli_node says lts without a wrapper" {
  export HOME="$BATS_TEST_TMPDIR/no-wrappers"
  [ "$(omawsl_npm_cli_node copilot)" = lts ]
}
