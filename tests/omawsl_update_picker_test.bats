#!/usr/bin/env bats

# The `omawsl update` picker: one list of outdated tools and languages,
# nothing ticked, and only ticked rows are updated (#64).

load 'helpers/stubs'

setup() {
  stub_init
  gum_stub_init
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export HOME="$BATS_TEST_TMPDIR/home"
  export OMAWSL_STATE_DIR="$BATS_TEST_TMPDIR/state"
  mkdir -p "$HOME/.local/bin" "$OMAWSL_STATE_DIR"
  source "$REPO_ROOT/bin/omawsl-sub/orphan-tools.sh"
  set +eu

  # Installed: Starship, current. Tests add to this.
  stub_hide_command zellij lazydocker opencode claude codex agy gh copilot aws herdr starship mise
  starship() { echo "starship 1.0.0"; }
  omawsl_orphan_tool_version_latest() { echo "1.0.0"; }
  omawsl_update_has_tty() { return 0; }
  export -f starship omawsl_orphan_tool_version_latest omawsl_update_has_tty
}

# fake_mise <installed tools> <outdated json>
fake_mise() {
  export FAKE_MISE_INSTALLED="$1" FAKE_MISE_OUTDATED="$2"
  mise() {
    echo "mise $* (in $PWD)" >> "$STUB_LOG"
    case "$1" in
      ls) printf '%s\n' "$FAKE_MISE_INSTALLED" ;;
      outdated) printf '%s\n' "$FAKE_MISE_OUTDATED" ;;
      upgrade) [[ "$2" != "${FAKE_MISE_FAIL:-}" ]] ;;
    esac
  }
  export -f mise
}

zellij_outdated() {
  zellij() { echo "zellij 0.9.0"; }
  omawsl_zellij_install_steps() { echo "zellij-updated" >> "$STUB_LOG"; }
  omawsl_zellij_ensure_pane_frame_style() { :; }
  export -f zellij omawsl_zellij_install_steps omawsl_zellij_ensure_pane_frame_style
}

PYTHON_GO_OUTDATED='{"python":{"name":"python","current":"3.13.1","latest":"3.14.2"},"go":{"name":"go","current":"1.24.0","latest":"1.25.0"}}'

@test "nothing outdated: no list" {
  omawsl_save_choice OMAWSL_LANGUAGES "Go"
  fake_mise "go 1.25.0" '{}'
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"2 up to date (1 tool, 1 language)."*"nothing to update."* ]]
  [[ "$(stub_calls)" != *"gum"* ]]
}

@test "one list holds outdated tools and languages, unticked, with current ones counted" {
  zellij_outdated
  omawsl_save_choice OMAWSL_LANGUAGES "Node.js,Go,Python"
  fake_mise $'go 1.24.0\nnode 24.1.0\npython 3.13.1' "$PYTHON_GO_OUTDATED"
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  local calls; calls="$(stub_calls)"
  [ "$(grep -c '^gum choose' <<< "$calls")" -eq 1 ]
  [[ "$calls" == *"Zellij  0.9.0 → 1.0.0"* ]]
  [[ "$calls" == *"Python  3.13.1 → 3.14.2"* ]]
  [[ "$calls" == *"Go      1.24.0 → 1.25.0"* ]]
  [[ "$output" == *"2 up to date (1 tool, 1 language)."* ]] # Starship and Node.js
  [[ "$calls" != *"Starship"* && "$calls" != *"Node.js"* ]]
  [[ "$calls" != *"--selected"* ]]
}

@test "enter with nothing ticked updates nothing" {
  zellij_outdated
  omawsl_save_choice OMAWSL_LANGUAGES "Python"
  fake_mise "python 3.13.1" "$PYTHON_GO_OUTDATED"
  gum_stub_respond ""
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"left as is: Zellij, Python."* ]]
  [[ "$(stub_calls)" != *"mise upgrade"* && "$(stub_calls)" != *"zellij-updated"* ]]
}

@test "only the ticked language is upgraded, from HOME" {
  zellij_outdated
  omawsl_save_choice OMAWSL_LANGUAGES "Go,Python"
  fake_mise $'go 1.24.0\npython 3.13.1' "$PYTHON_GO_OUTDATED"
  gum_stub_respond "Python  3.13.1 → 3.14.2"
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"updated Python."* ]]
  [[ "$output" == *"left as is: Zellij, Go."* ]]
  [ "$(stub_calls | grep '^mise upgrade')" = "mise upgrade python (in $HOME)" ]
  [[ "$(stub_calls)" != *"zellij-updated"* ]]
}

@test "a ticked tool is updated and languages stay" {
  zellij_outdated
  omawsl_save_choice OMAWSL_LANGUAGES "Python"
  fake_mise "python 3.13.1" "$PYTHON_GO_OUTDATED"
  gum_stub_respond "Zellij  0.9.0 → 1.0.0"
  run omawsl_orphan_tools_update
  [[ "$(stub_calls)" == *"zellij-updated"* && "$(stub_calls)" != *"mise upgrade"* ]]
}

@test "Esc at the list updates nothing and exits 0" {
  zellij_outdated
  gum() { return 1; }
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"left as is: Zellij."* ]]
  [[ "$(stub_calls)" != *"zellij-updated"* ]]
}

@test "a list that can't be shown says so" {
  zellij_outdated
  gum() { return 127; }
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"couldn't show the update list"* ]]
}

@test "without a terminal nothing is updated and the waiting updates are printed" {
  zellij_outdated
  omawsl_update_has_tty() { return 1; }
  omawsl_save_choice OMAWSL_LANGUAGES "Python"
  fake_mise "python 3.13.1" "$PYTHON_GO_OUTDATED"
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"updates waiting: Zellij, Python."* ]]
  [[ "$(stub_calls)" != *"gum"* && "$(stub_calls)" != *"mise upgrade"* ]]
}

@test "a tool whose latest version is unknown is listed as such" {
  agy() { echo "agy 1.4.0"; }
  export -f agy
  omawsl_orphan_tool_version_latest() { [[ "$1" == antigravity ]] || echo "1.0.0"; }
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$(stub_calls)" == *"Antigravity CLI  1.4.0 → latest unknown"* ]]
}

@test "a missing Starship is offered, and installed when ticked" {
  unset -f starship
  omawsl_starship_install_steps() { echo "starship-recovered" >> "$STUB_LOG"; }
  gum_stub_respond "Starship  not installed → 1.0.0"
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$(stub_calls)" == *"starship-recovered"* ]]
}

@test "languages omawsl wasn't asked to install aren't offered" {
  omawsl_save_choice OMAWSL_LANGUAGES "Go,Terraform"
  fake_mise $'go 1.24.0\npython 3.13.1' "$PYTHON_GO_OUTDATED"
  run omawsl_orphan_tools_update
  [[ "$(stub_calls)" == *"Go  1.24.0"* ]]
  [[ "$(stub_calls)" != *"Python"* && "$(stub_calls)" != *"Terraform"* ]]
}

@test "a chosen language that isn't installed isn't counted or offered" {
  omawsl_save_choice OMAWSL_LANGUAGES "Go,Python"
  fake_mise $'go 1.25.0\npython 3.14.2 (missing)' '{"python":{"current":null,"latest":"3.14.2"}}'
  omawsl_language_tools_check "$BATS_TEST_TMPDIR/languages"
  [ "$(cat "$BATS_TEST_TMPDIR/languages")" = "$(printf 'go\t\t')" ]
}

@test "Elixir and its Erlang are separate rows, and an older mise's JSON list works" {
  omawsl_save_choice OMAWSL_LANGUAGES "Elixir"
  fake_mise $'erlang 27.0\nelixir 1.18.0' '[{"name":"erlang","current":"27.0","latest":"28.0"},{"name":"elixir","current":"1.18.0","latest":"1.19.0"}]'
  gum_stub_respond "Elixir  1.18.0 → 1.19.0"
  run omawsl_orphan_tools_update
  [[ "$output" == *"left as is: Erlang."* ]]
  [ "$(stub_calls | grep '^mise upgrade')" = "mise upgrade elixir (in $HOME)" ]
}

@test "when mise can't answer, tools are still offered and it doesn't claim all is current" {
  omawsl_save_choice OMAWSL_LANGUAGES "Go"
  fake_mise "go 1.24.0" 'not json'
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"couldn't check your languages"* ]]
  [[ "$output" != *"nothing to update"* ]]

  zellij_outdated
  run omawsl_orphan_tools_update
  [[ "$(stub_calls)" == *"Zellij  0.9.0 → 1.0.0"* ]]
}

@test "a failed language upgrade is reported and the rest continue" {
  omawsl_save_choice OMAWSL_LANGUAGES "Go,Python"
  fake_mise $'go 1.24.0\npython 3.13.1' "$PYTHON_GO_OUTDATED"
  export FAKE_MISE_FAIL=go
  gum_stub_respond $'Go      1.24.0 → 1.25.0\nPython  3.13.1 → 3.14.2'
  run omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"failed to update Go"* ]]
  [[ "$output" == *"updated Python."* ]]
}

@test "a Ruby upgrade puts Rails on the new Ruby" {
  fake_mise "" '{}'
  run omawsl_language_tool_apply_update ruby
  [[ "$(stub_calls)" == *"mise upgrade ruby "*"mise exec -- gem install rails --no-document"* ]]
}

# npm_cli <bin> <gone|stays> - a wrapper at 0.5.0 that does or doesn't
# survive `mise upgrade node`.
npm_cli() {
  cat > "$HOME/.local/bin/$1" <<SH
#!/usr/bin/env bash
if [[ "$2" == gone ]] && grep -q '^mise upgrade node' "\$STUB_LOG"; then exit 127; fi
echo "$1 0.5.0"
SH
  chmod +x "$HOME/.local/bin/$1"
  export PATH="$HOME/.local/bin:$PATH"
}

@test "a Node.js upgrade puts back the npm CLIs it removed, at the same version" {
  fake_mise "" '{}'
  npm_cli codex gone
  npm_cli tree-sitter gone
  npm_cli copilot stays
  omawsl_install_npm_cli_wrapper() { echo "npm-wrapper $*" >> "$STUB_LOG"; }
  run omawsl_language_tool_apply_update node
  [ "$status" -eq 0 ]
  [ "$(stub_calls | grep '^npm-wrapper' | sort)" = $'npm-wrapper @openai/codex@0.5.0 codex\nnpm-wrapper tree-sitter-cli@0.5.0 tree-sitter' ]
}

@test "an npm CLI that can't be put back names a command that reinstalls it" {
  fake_mise "" '{}'
  npm_cli tree-sitter gone
  omawsl_install_npm_cli_wrapper() { return 1; }
  run omawsl_language_tool_apply_update node
  [ "$status" -eq 0 ]
  [[ "$output" == *"rm ~/.local/bin/tree-sitter && omawsl install editor neovim"* ]]
}

@test "every npm CLI omawsl installs is put back after a Node.js upgrade" {
  local bin count=0
  while read -r bin; do
    count=$((count + 1))
    [[ -n "${_OMAWSL_NPM_CLIS[$bin]+x}" ]] || { echo "missing: $bin"; return 1; }
  done < <(grep -rhE '^ +omawsl_install_npm_cli_wrapper ' "$REPO_ROOT/install/terminal" | awk '{print $3}')
  [ "$count" -eq "${#_OMAWSL_NPM_CLIS[@]}" ]
}

@test "the update step finishes under set -e with a language outdated" {
  omawsl_save_choice OMAWSL_LANGUAGES "Go"
  fake_mise "go 1.24.0" "$PYTHON_GO_OUTDATED"
  run_strict "$REPO_ROOT/bin/omawsl-sub/orphan-tools.sh" omawsl_orphan_tools_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"updates waiting: "*"Go."* ]]
}
