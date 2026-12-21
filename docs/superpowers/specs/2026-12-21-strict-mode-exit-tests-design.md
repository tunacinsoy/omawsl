# Catch functions that exit silently under `set -e` (issue #69)

## Why

bats `run` turns `set -e` off for the command it runs, and our tests call
functions directly (`run omawsl_keys_command`). A function that returns
non-zero by accident still passes its tests, but the real CLI
(`bin/omawsl`, `set -euo pipefail`) dies with no message. #68 shipped one
(`omawsl keys`, fixed in 95d20a9). shellcheck doesn't flag the pattern.

A second one is live on master: `omawsl_pending_migrations`
(`bin/omawsl-sub/migrate.sh:42`) ends its loop with
`(( ts > last )) && printf ...`. With no pending migrations, the loop's
status is 1, `pending="$(...)"` fails, and `omawsl migrate` prints nothing
and exits 1. `omawsl update` hides it because it calls migrate inside
`if !`.

## Goals

- A lint test that flags the pattern statically, so it fails before any
  runtime test has to hit the exact input.
- Tests that run the real `bin/omawsl` per subcommand with `set -e` on, and
  check both exit status and expected output.
- Fix `omawsl migrate`, and every other real hit the lint finds.

## Non-goals

- Rewriting existing function-level tests to run strict.
- Linting other `set -e` traps (`local x=$(cmd)`, arithmetic `((x++))` at
  0, etc.). Only the accidental-last-status pattern from the issue.
- shellcheck in CI (still deferred, per the linux-test-ci design).
- Looking inside the last `if`/`case` branch of a function. The issue scopes
  the lint to the last statement and to loop bodies; branches would need a
  block-aware parser. The real-CLI tests are the net for that case. (My
  call.)

## Anti-goals

- A lint so noisy it gets opt-outs sprinkled everywhere. Each opt-out must
  mark a function whose job is to return a test result.
- Tests that touch the real machine (real `~`, real Windows side, network).

## Approaches

1. **awk scan of the source (picked).** Find each function's last
   statement using the repo's layout: `name() {` opens, `}` at column 0
   closes. No new dependency. Unusual formatting could slip past; the
   codebase's layout is uniform, and a missed case is a false negative,
   not a false failure.
2. **`shfmt --to-json` syntax tree.** Exact on any formatting, but adds
   `shfmt` to `tests/Dockerfile` and ties the lint to that tool's JSON
   shape. Rejected for now.

## Design

### 1. Fix: `omawsl_pending_migrations`

Replace the trailing `(( ts > last )) && printf` with an `if`. Add a
real-CLI test (below) that runs `omawsl migrate` on an up-to-date state dir
and expects exit 0 and "up to date".

### 2. Lint test: `tests/strict_mode_lint_test.bats`

- **Files:** every shell file under `bin/`, `install/`, `uninstall/`,
  `themes/`, `migrations/` (`*.sh` plus the extensionless scripts in
  `bin/`). `migrations/` is beyond the issue's list, but migrations run
  under `set -euo pipefail` and new ones are written often; none of them
  has a hit today. (My call.) Skip a file
  whose top-level `set` line enables options without `e` (today:
  `omawsl-herdr-mode`, `omawsl-claude-notify`, `omawsl-copilot-notify`);
  their `&&` endings can't exit early. Files with no `set` line at all
  (`install/lib.sh`, `bin/omawsl-sub/items.sh`, ...) are sourced into strict
  callers, so they are checked.
- **Flag** when a function's last statement is a `&&` list of separate
  commands (`[[ ... ]] && action`, `cmd && action`, `(( ... )) && action`),
  or when the last statement is a `while`/`for`/`until` loop whose body's
  last command is such a list. A `&&` inside `[[ ]]` or `(( ))` doesn't
  count: a function ending in one bare test (`[[ a && b ]]`) returns that
  test on purpose and isn't flagged. `|| fallback` endings are fine (they
  succeed when the fallback does). A trailing `return`, `return 0` or
  `true` after the list is fine. (My call, from the builder check.)
- **Opt-out:** a `# predicate` comment on the function's opening line or
  the line just above it, for a function whose job is returning the test
  result. Today that covers `omawsl_docker_reachable` and
  `omawsl_doctor_cloud_installed`. (`omawsl_lines_has` and
  `omawsl_doctor_docker_proxy_stale` end in a bare test, so they need
  none.)
- **Failure output** lists `file:line function` for each hit and says the
  fix: an `if`, an explicit `return 0`, or `# predicate`.
- The scanner lives in the test file (or a small `tests/helpers/` script)
  and gets its own unit tests: known-bad snippets are flagged, known-good
  ones (the `if` form, `return 0`, `# predicate`, `|| true`) are not.

Real hits besides migrate are fixed in this PR, not opted out, unless the
function is a predicate. `omawsl_os_release_field` gets an `if` with an
explicit `return 1` when the field is missing, so behaviour is unchanged
(its callers rely on that status: `|| true` in `check-version.sh`, and a
deliberate stop via `omawsl_ubuntu_codename` in the cloud-clis,
cloud-tools and docker installers). Making those installers say why they
stop is a separate issue. (My call.)

### 3. Real-CLI tests: `tests/cli_strict_test.bats`

Each test runs `run bash "$REPO_ROOT/bin/omawsl" <args>` with a temp
`HOME` and `OMAWSL_STATE_DIR`, the existing stubs (`gum_stub_respond`,
`stub_command` for curl/docker/sudo and anything else a subcommand would
reach for; all are `export -f`, so the child bash sees them), and asserts
**status and expected output**. Cases, at least:

- `keys`: with a section, with none (gum picks one), unknown section (exit
  1 with the section list), gum cancelled (exit 0, no output).
- `migrate`: up to date; one pending migration.
- `doctor`: on an empty state dir.
- `theme <name>`, and an unknown theme name.
- `install` / `uninstall` usage paths (bad args → usage, non-zero).
- `multiplexer <name>`, `notifications <choice>`.
- `update` against a fake origin: a bare repo seeded with a copy of this
  checkout (no `.git`), so the post-pull re-exec of the pulled
  `bin/omawsl` runs too; stubs keep orphan-tool updates offline.
- `--help` and an unknown command.

### 4. Helper: `run_strict` in `tests/helpers/stubs.bash`

`run_strict <file> <fn> [args...]` runs
`bash -euo pipefail -c 'source "$1"; shift; "$@"'`
through bats `run`, so function-level tests can match production when they
need to. Covered by a test in `tests/stubs_test.bats`. Existing tests are
not migrated to it.

## Done when

- Reverting 95d20a9's `return 0` in `bin/omawsl-sub/keys.sh` makes both the
  lint test and the `keys` real-CLI test fail (checked by hand, stated in
  the PR).
- Reverting the migrate fix makes both fail too.
- `tests/run` is green on the branch; each opt-out marks a real predicate.

## Left to the builder

- Exact awk structure and how one-line functions (`f() { ...; }`) are
  handled (flag them by the same rule if practical; otherwise skip and note
  it).
- Which stubs each real-CLI case needs, found by getting it green.
- Test names and grouping within the two new files.
