#!/usr/bin/env bats

load 'helpers/stubs'

setup() {
  stub_init
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export HOME="$BATS_TEST_TMPDIR/home"
  export NODES="$BATS_TEST_TMPDIR/nodes"
  mkdir -p "$HOME/.local/bin" "$NODES"
  mise() {
    echo "mise $*" >> "$STUB_LOG"
    case "$1" in
      ls) local d; for d in "$NODES"/*/; do d="${d%/}"; echo "node  ${d##*/}"; done ;;
      where) echo "$NODES/${2#node@}" ;;
      *) return 1 ;;
    esac
  }
  export -f mise
}

# node_with <version> <bin...>
node_with() {
  local version="$1" bin; shift
  mkdir -p "$NODES/$version/bin"
  for bin in "$@"; do touch "$NODES/$version/bin/$bin"; done
}

lts_wrapper() {
  printf '#!/usr/bin/env bash\nexec mise exec node@lts -- %s "$@"\n' "$1" > "$HOME/.local/bin/$1"
  chmod +x "$HOME/.local/bin/$1"
}

migrate() { bash "$REPO_ROOT/migrations/1798568082.sh"; }

@test "pins each wrapper to the Node its CLI is in, even when a newer Node is there (issue #49)" {
  node_with 24.19.0 copilot tree-sitter
  node_with 26.15.1
  lts_wrapper copilot
  lts_wrapper tree-sitter
  run migrate
  [ "$status" -eq 0 ]
  [[ "$output" == *"copilot now runs on Node.js 24.19.0, and mise updates won't change that."* ]]
  [ "$(cat "$HOME/.local/bin/copilot")" = $'#!/usr/bin/env bash\nexec mise exec node@24.19.0 -- copilot "$@"' ]
  grep -q 'node@24.19.0 -- tree-sitter' "$HOME/.local/bin/tree-sitter"
  [ -x "$HOME/.local/bin/copilot" ]
  [ ! -e "$HOME/.local/bin/codex" ]
  # Nothing that could download: only lookups.
  ! stub_calls | grep -vE '^mise (ls|where) '
}

@test "picks the newest Node that has the CLI" {
  node_with 9.11.0 codex
  node_with 24.19.0 codex
  lts_wrapper codex
  run migrate
  grep -q 'node@24.19.0 --' "$HOME/.local/bin/codex"
}

@test "says how to reinstall a CLI no Node has, and leaves its wrapper" {
  node_with 26.15.1
  lts_wrapper copilot
  run migrate
  [ "$status" -eq 0 ]
  [[ "$output" == *"rm ~/.local/bin/copilot && omawsl install editor gh-copilot"* ]]
  grep -q 'node@lts' "$HOME/.local/bin/copilot"
}

@test "leaves other files and already pinned wrappers alone" {
  node_with 24.19.0 copilot codex
  echo 'my own copilot' > "$HOME/.local/bin/copilot"
  printf 'exec mise exec node@22.1.0 -- codex "$@"\n' > "$HOME/.local/bin/codex"
  run migrate
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.local/bin/copilot")" = 'my own copilot' ]
  grep -q 'node@22.1.0' "$HOME/.local/bin/codex"
  [ -z "$(stub_calls)" ]
}

@test "no-ops without mise" {
  lts_wrapper copilot
  unset -f mise
  stub_hide_command mise
  run migrate
  [ "$status" -eq 0 ]
  grep -q 'node@lts' "$HOME/.local/bin/copilot"
}
