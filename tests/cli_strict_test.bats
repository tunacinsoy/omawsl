#!/usr/bin/env bats

# Runs the real `bin/omawsl` per subcommand, with `set -euo pipefail` on as
# in production. bats `run` turns `set -e` off for a function it calls, so
# function-level tests can't see a function that returns non-zero by
# accident; here the CLI exits silently and the test sees it (#69).

load 'helpers/stubs'

setup() {
  stub_init
  gum_stub_init
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export HOME="$BATS_TEST_TMPDIR/home"
  export OMAWSL_STATE_DIR="$BATS_TEST_TMPDIR/state"
  mkdir -p "$HOME" "$OMAWSL_STATE_DIR"
  stub_hide_command batcat
}

omawsl() { bash "$REPO_ROOT/bin/omawsl" "$@"; }

# fake_migrations <ts...> - a migrations dir holding one no-op migration per
# timestamp, and a repo version file at the newest one.
fake_migrations() {
  export OMAWSL_MIGRATIONS_DIR="$BATS_TEST_TMPDIR/migrations"
  export OMAWSL_VERSION_FILE="$BATS_TEST_TMPDIR/version"
  mkdir -p "$OMAWSL_MIGRATIONS_DIR"
  local ts
  for ts in "$@"; do
    printf '#!/usr/bin/env bash\necho "migration %s ran"\n' "$ts" > "$OMAWSL_MIGRATIONS_DIR/$ts.sh"
  done
  printf '%s\n' "${@: -1}" > "$OMAWSL_VERSION_FILE"
}

@test "omawsl migrate on an up-to-date machine says so and exits 0" {
  fake_migrations 100 200
  echo 200 > "$OMAWSL_STATE_DIR/version"
  run omawsl migrate
  [ "$status" -eq 0 ]
  [[ "$output" == *"up to date"* ]]
}

@test "omawsl migrate runs a pending migration and exits 0" {
  fake_migrations 100 200
  echo 100 > "$OMAWSL_STATE_DIR/version"
  run omawsl migrate
  [ "$status" -eq 0 ]
  [[ "$output" == *"migration 200 ran"* ]]
  [ "$(cat "$OMAWSL_STATE_DIR/version")" = 200 ]
}

# --- keys ------------------------------------------------------------------

@test "omawsl keys shell prints the Shell section" {
  run omawsl keys shell
  [ "$status" -eq 0 ]
  [[ "$output" == *"## Shell"* ]]
}

@test "omawsl keys with no section shows the one picked" {
  gum_stub_respond "lazygit"
  run omawsl keys
  [ "$status" -eq 0 ]
  [[ "$output" == *"## lazygit"* ]]
}

@test "omawsl keys exits 0 with nothing printed when the picker is cancelled" {
  gum_stub_respond ""
  run omawsl keys
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [[ "$(stub_calls)" == *"gum choose"* ]]
}

@test "omawsl keys with an unknown section says so and lists the sections" {
  run omawsl keys nope
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown section 'nope'"* ]]
  [[ "$output" == *"btop"* ]]
}

# --- doctor ----------------------------------------------------------------

@test "omawsl doctor runs to the end on a machine with nothing chosen" {
  stub_command sudo
  unset HTTP_PROXY HTTPS_PROXY NO_PROXY http_proxy https_proxy no_proxy || true
  run omawsl doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"(none selected)"* ]]
  [[ "$output" == *"Zellij"* ]]
}

# --- theme -----------------------------------------------------------------

@test "omawsl theme <name> applies the theme" {
  run omawsl theme rose-pine
  [ "$status" -eq 0 ]
  # A successful apply prints nothing; the always-written starship config
  # is the evidence it ran to the end.
  cmp "$REPO_ROOT/themes/rose-pine/starship.toml" "$HOME/.config/starship.toml"
}

@test "omawsl theme with an unknown name says so" {
  run omawsl theme not-a-theme
  [ "$status" -ne 0 ]
  [[ "$output" == *"unknown theme"* ]]
}

# --- install / uninstall ---------------------------------------------------

@test "omawsl install with a category but no item prints usage" {
  run omawsl install language
  [ "$status" -eq 1 ]
  [[ "$output" == *"Usage: omawsl install"* ]]
}

@test "omawsl install with an unknown category says so" {
  run omawsl install bogus x
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown category 'bogus'"* ]]
}

@test "omawsl uninstall with no name prints usage" {
  run omawsl uninstall
  [ "$status" -eq 1 ]
  [[ "$output" == *"Usage: omawsl uninstall"* ]]
}

# --- multiplexer / notifications -------------------------------------------

@test "omawsl multiplexer zellij switches new terminals to zellij" {
  run omawsl multiplexer zellij
  [ "$status" -eq 0 ]
  [[ "$output" == *"new terminals will open zellij"* ]]
}

@test "omawsl multiplexer with an unknown name says so" {
  run omawsl multiplexer nope
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown multiplexer"* ]]
}

@test "omawsl notifications off saves the choice" {
  run omawsl notifications off
  [ "$status" -eq 0 ]
  [[ "$output" == *"notifications set to off"* ]]
}

@test "omawsl notifications with an unknown choice says so" {
  run omawsl notifications loud
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown notifications choice"* ]]
}

# --- update ----------------------------------------------------------------

@test "omawsl update pulls from origin and finishes on the pulled code" {
  local origin="$BATS_TEST_TMPDIR/origin.git" seed="$BATS_TEST_TMPDIR/seed"
  export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=tester@example.invalid
  export GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=tester@example.invalid
  git init -q --bare "$origin"
  git clone -q "$origin" "$seed" 2>/dev/null
  git -C "$seed" checkout -q -B master
  tar -C "$REPO_ROOT" --exclude=./.git --exclude=./.superpowers -cf - . | tar -C "$seed" -xf -
  git -C "$seed" add -A
  git -C "$seed" commit -q -m seed
  git -C "$seed" push -q origin master

  export OMAWSL_HOME="$BATS_TEST_TMPDIR/home-repo"
  git clone -q "$origin" "$OMAWSL_HOME"
  echo "pulled" > "$seed/PULLED"
  # The pulled code says so, to tell its post-pull steps from this process's.
  sed -i 's/itself is up to date\./itself is up to date (pulled code)./' "$seed/bin/omawsl-sub/update.sh"
  git -C "$seed" add PULLED bin/omawsl-sub/update.sh
  git -C "$seed" commit -q -m next
  git -C "$seed" push -q origin master

  # No migrations pending, and orphan-tool lookups stay offline.
  cp "$REPO_ROOT/version" "$OMAWSL_STATE_DIR/version"
  stub_command curl 1
  stub_command gh 1
  stub_command mise 1

  run omawsl update
  [ "$status" -eq 0 ]
  [ -f "$OMAWSL_HOME/PULLED" ]
  [[ "$output" == *"itself is up to date (pulled code)."* ]]
}

# --- top level -------------------------------------------------------------

@test "omawsl --help prints usage" {
  run omawsl --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: omawsl"* ]]
}

@test "omawsl with an unknown command says so" {
  run omawsl frobnicate
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown command 'frobnicate'"* ]]
}
