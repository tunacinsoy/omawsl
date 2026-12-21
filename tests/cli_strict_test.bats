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
