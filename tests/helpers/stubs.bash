#!/usr/bin/env bash
# Shared bats test helpers: command stubbing + a canned-response queue for
# the `gum` stub used across multiple test files.

STUB_LOG=""
export STUB_LOG

# The suite runs on a real WSL machine, so no test may find the real
# /mnt/c/Users: omawsl_windows_userprofile looks here instead. A test that
# needs a Windows profile builds one under its own BATS_TEST_TMPDIR.
export OMAWSL_WINDOWS_USERS_DIR=/nonexistent/omawsl-tests-have-no-windows-side

# Registry root for stub_command_output_for's per-command accumulated
# matchers - see that function for why this exists.
STUB_OUTPUT_REGISTRY_ROOT=""
export STUB_OUTPUT_REGISTRY_ROOT

stub_init() {
  STUB_LOG="$(mktemp "$BATS_TEST_TMPDIR/stub_log.XXXXXX")"
  STUB_OUTPUT_REGISTRY_ROOT="$(mktemp -d "$BATS_TEST_TMPDIR/stub_output_registry.XXXXXX")"
}

stub_calls() {
  cat "$STUB_LOG"
}

# stub_command <name> [exit_code]
# Defines and exports a bash function named <name> that appends its
# invocation to STUB_LOG and returns exit_code (default 0), instead of
# running the real command. export -f makes it visible to child bash
# processes too (e.g. `run bash script.sh` in bats).
stub_command() {
  local name="$1" exit_code="${2:-0}"
  eval "
${name}() {
  echo \"${name} \$*\" >> \"\$STUB_LOG\"
  return ${exit_code}
}
export -f ${name}
"
}

# stub_command_output_for <name> <arg_substring> <output>
# Like stub_command, but when an invocation's arguments contain
# <arg_substring>, the stub also prints <output> to its own stdout (any
# other invocation stays a plain dumb stub - just the logged line, no
# stdout) - for commands whose callers parse their output conditionally,
# e.g. a GitHub API JSON response piped to grep to resolve a release
# version. Matching only a specific substring (rather than printing
# <output> unconditionally on every call) matters here: some commands
# pipe this stub's stdout straight into a real interpreter. <output> is
# captured into a temp file at stub-setup time so it survives eval's
# quoting without any variable-indirection tricks.
#
# A second call for the same <name> (e.g. two different GitHub API URLs
# both fetched via curl in the same test) accumulates onto the first
# rather than replacing it - each <arg_substring>/<output> pair is
# recorded in its own registry entry under STUB_OUTPUT_REGISTRY_ROOT, and
# the stub function body is rebuilt from every entry registered so far
# each time this is called.
stub_command_output_for() {
  local name="$1" arg_substring="$2" output="$3"
  local registry_dir="$STUB_OUTPUT_REGISTRY_ROOT/${name}"
  mkdir -p "$registry_dir"
  local entry_dir; entry_dir="$(mktemp -d "$registry_dir/XXXXXX")"
  printf '%s' "$arg_substring" > "$entry_dir/substring"
  printf '%s' "$output" > "$entry_dir/output"

  local cases="" entry substr
  for entry in "$registry_dir"/*/; do
    substr="$(cat "${entry}substring")"
    cases+="    *'${substr}'*) cat \"${entry}output\" ;;
"
  done

  eval "
${name}() {
  echo \"${name} \$*\" >> \"\$STUB_LOG\"
  case \"\$*\" in
${cases}
  esac
  return 0
}
export -f ${name}
"
}

# --- gum response queue -----------------------------------------------
# gum_stub_init must run before gum_stub_respond / using the gum stub.
# gum_stub_respond "line1
# line2" queues one gum-choose response (real newlines = multiple picked
# items for a multi-select, matching what `gum choose --no-limit` actually
# emits: one selection per line). Responses are returned in the order
# queued, one per call to `gum`.

GUM_RESPONSE_DIR=""
export GUM_RESPONSE_DIR

gum_stub_init() {
  GUM_RESPONSE_DIR="$(mktemp -d "$BATS_TEST_TMPDIR/gum_response.XXXXXX")"
  echo 0 > "$GUM_RESPONSE_DIR/.next"
  echo 0 > "$GUM_RESPONSE_DIR/.call"
}

gum_stub_respond() {
  local n; n="$(cat "$GUM_RESPONSE_DIR/.next")"
  printf '%s' "$1" > "$GUM_RESPONSE_DIR/response-$n"
  echo $((n + 1)) > "$GUM_RESPONSE_DIR/.next"
}

gum() {
  echo "gum $*" >> "$STUB_LOG"
  local n; n="$(cat "$GUM_RESPONSE_DIR/.call")"
  echo $((n + 1)) > "$GUM_RESPONSE_DIR/.call"
  cat "$GUM_RESPONSE_DIR/response-$n" 2>/dev/null || true
}
export -f gum

# stub_hide_command <name> [<name> ...]
# Exports a PATH pointing at a fresh directory of symlinks to every real
# binary from the standard system directories, except the given name(s) -
# which are simply never linked in, so `command -v <name>` genuinely fails
# regardless of whether that command happens to be really installed
# somewhere on this host. More robust than excluding whole directories
# (which would also hide bash/coreutils living in the same /usr/bin,
# /bin) or a fixed "safe" directory list (which breaks the moment the
# excluded command gets installed to a new location - happened twice
# already: Docker Desktop's /mnt/c/... interop, then a real native
# docker-ce install; the same risk applies to any tool a test needs to
# simulate as "not installed", e.g. terraform/az after a real Task 6 run).
stub_hide_command() {
  local hide_names=("$@")
  local shadow_dir; shadow_dir="$(mktemp -d "$BATS_TEST_TMPDIR/stub_hide_command.XXXXXX")"
  local sysdir hide
  for sysdir in /usr/local/sbin /usr/local/bin /usr/sbin /usr/bin /sbin /bin /usr/games /usr/local/games /usr/lib/wsl/lib; do
    [[ -d "$sysdir" ]] || continue
    # One `ln` invocation per directory (target-directory mode) instead of
    # one per file: forking `ln` per file - thousands of forks on a real
    # dev machine (/usr/bin alone can hold 1000+ entries) - made this
    # helper, which runs in `setup()` for every single test across the
    # whole suite, the dominant cost of a full bats run (multiple minutes
    # for what should be a sub-second stub setup). A later sysdir's file
    # of the same name fails silently (2>/dev/null) since the earlier
    # symlink already exists, preserving the original first-sysdir-wins
    # precedence.
    ln -s -t "$shadow_dir" "$sysdir"/* 2>/dev/null || true
  done
  for hide in "${hide_names[@]}"; do
    rm -f "$shadow_dir/$hide"
  done
  export PATH="$shadow_dir"
}

# run_strict <file> <fn> [args...]
# bats `run` turns `set -e` off, so a helper that returns non-zero by
# accident goes unnoticed; production (`bin/omawsl`) would stop there.
# This sources <file> and calls <fn> under `set -euo pipefail` instead.
run_strict() {
  run bash -euo pipefail -c 'source "$1"; shift; "$@"' _ "$@"
}
