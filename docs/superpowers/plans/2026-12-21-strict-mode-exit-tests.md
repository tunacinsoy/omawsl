# Strict-mode exit tests Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stop functions that return non-zero by accident from making the real `omawsl` CLI exit silently. Do it with a static lint, real-CLI tests run under `set -e`, and fixes for the live hits (issue #69).

**Architecture:** An awk scanner (`tests/helpers/strict_lint.awk`) reports functions whose last statement, or whose last loop's last body command, is a top-level `&&` list. A bats file unit-tests the scanner and runs it over the repo. A second bats file runs `bash bin/omawsl <subcommand>` end to end with stubs. A `run_strict` helper lets function-level tests run with `set -euo pipefail`.

**Tech Stack:** bash, awk (as shipped in the test image: Ubuntu 26.04), bats. Run the suite with `tests/run`, which uses Docker.

**Spec:** `docs/superpowers/specs/2026-12-21-strict-mode-exit-tests-design.md`

All work happens in the worktree `/Users/tuna/git-repos/omawsl-69` on branch `test/69-strict-mode-lint`. Run the tests with `tests/run <file>`, never with a bare `bats` on macOS, because the suite assumes GNU tools.

## Global Constraints

- Lint scope: `bin/`, `install/`, `uninstall/`, `themes/`, `migrations/`. That means `*.sh` files plus the extensionless scripts in `bin/`.
- Skip a file whose top-level `set -<opts>` line lacks `e`. Today those are `bin/omawsl-herdr-mode`, `bin/omawsl-claude-notify` and `bin/omawsl-copilot-notify`. Files with no `set` line are checked.
- A hit is a function whose last statement is an `&&` list of separate commands. A function whose last statement is a `while`/`for`/`until` loop is also a hit when the loop body's last command is such a list.
- These don't count as hits:
  - `&&` inside `[[ ]]`, `(( ))` or quotes.
  - Endings with `||`.
  - A trailing `return`, `return 0` or `true`.
  - `if`/`case` branches. They are out of scope.
- Opt-out: a `# predicate` comment on the function's opening line, or on the line just above it. Only two functions get it: `omawsl_docker_reachable` (`install/lib.sh`) and `omawsl_doctor_cloud_installed` (`bin/omawsl-sub/doctor.sh`).
- `omawsl_os_release_field` keeps returning 1 with no output when the field is missing.
- Tests never touch the real `~`, the Windows side or the network. Use a temp `HOME` and `OMAWSL_STATE_DIR`, and stubs.
- Existing function-level tests are not migrated to `run_strict`.

## Review Focus

1. A loop closed by `done < "$f"`, `done < <(cmd)` or `done <<< "$x"`. It must be recognised as a loop end. The tests are in Task 1, and `omawsl_pending_migrations` uses `done < <(...)`.
2. `&&` inside a quoted string on the last line, e.g. `echo "a && b"`. This must not be a hit (Task 1).
3. A multi-line `&&` chain as the last statement, where a line ends in `&&` and the next line continues it. This is one statement and is a hit (Task 1).
4. Column-0 `}` or `name() {`-looking text inside an embedded awk program or heredoc. Examples are `install/terminal/app-herdr.sh:79` and `bin/omawsl-sub/keys.sh:44`. It must not produce a false hit; the Task 2 repo run on clean master code proves this.
5. A one-line function, `f() { a && b; }`. It is checked by the same rule (Task 1).

---

### Task 1: The scanner and its unit tests

**Files:**
- Create: `tests/helpers/strict_lint.awk`
- Create: `tests/strict_mode_lint_test.bats` (the unit-test half)

**Interfaces:**
- Produces: `awk -f tests/helpers/strict_lint.awk FILE...`. It prints one line per hit, `FILE:LINE FUNCNAME`, where LINE is the function's opening line. It prints nothing when there are no hits and always exits 0. The file skip rule and the opt-out are handled inside the scanner.
- Produces (in the bats file): `lint_snippet <text>`. It writes `<text>` to `$BATS_TEST_TMPDIR/snippet.sh` and prints the scanner output for it.

Approach, which the tests don't fix: track the function from `^[A-Za-z_][A-Za-z0-9_]*\(\) *\{` to a `^\}`. Remember the last statement, after joining lines that end in `&&`, and the last body statement seen before the most recent `done…` line. Strip quoted strings and `[[…]]`/`((…))` before testing for `&&`.

- [ ] **Step 1: Write the failing tests** in `tests/strict_mode_lint_test.bats`, with `setup` setting `REPO_ROOT`. Each test calls `run lint_snippet` and asserts on `$output`.
  - Each of these is a hit, so `[[ "$output" == *" f"* ]]` passes:
    - `f() {\n  [[ -n "$x" ]] && echo hi\n}`
    - `f() {\n  cmd && other\n}`
    - `f() {\n  (( a > b )) && printf x\n}`
    - the #68 shape: a `while … do [[ "$line" == "## "* ]] && arr+=(x); done < "$doc"` loop as the last statement
    - the same loop closed with `done < <(cmd)`
    - the same loop closed with `done <<< "$x"`
    - a `for` loop with the same body
    - a two-line chain whose first line ends in `&&`
    - a one-line `f() { a && b; }`
  - Each of these is not a hit, so `[ -z "$output" ]`:
    - the same `&&` ending followed by `return 0`
    - the same ending followed by `true`
    - the `if` form
    - `cmd || echo fallback`
    - a bare `[[ -n "$a" && -n "$b" ]]`
    - a bare `(( a && b ))`
    - `echo "a && b"`
    - `# predicate` on the line above `f() {`
    - `f() { # predicate` on the opening line
    - a `&&` ending inside the last `case` arm, before `esac`
    - a `&&` statement that is not last
    - a file starting with `set -uo pipefail` that holds a hit
  - A file with `set -euo pipefail` and a hit is flagged.
  - The output line has the form `snippet.sh:<opening line> f`.

- [ ] **Step 2: Run the tests and confirm they fail.** Run `tests/run tests/strict_mode_lint_test.bats`. They should fail because `strict_lint.awk` is missing.

- [ ] **Step 3: Implement `tests/helpers/strict_lint.awk`** following the approach above.

- [ ] **Step 4: Run the tests and confirm they pass.** Run `tests/run tests/strict_mode_lint_test.bats`. Every test should pass.

- [ ] **Step 5: Commit**

```bash
git add tests/helpers/strict_lint.awk tests/strict_mode_lint_test.bats
git commit -m "test: awk scanner for functions that end in an && list (#69)"
```

### Task 2: Run the lint over the repo, and fix what it finds

**Files:**
- Modify: `tests/strict_mode_lint_test.bats` (the repo-wide test)
- Create: `tests/cli_strict_test.bats` (`setup` plus the migrate tests)
- Modify: `bin/omawsl-sub/migrate.sh:42`, the `omawsl_pending_migrations` loop
- Modify: `install/lib.sh`, the end of `omawsl_os_release_field`, and a `# predicate` comment on `omawsl_docker_reachable`
- Modify: `bin/omawsl-sub/doctor.sh`, a `# predicate` comment on `omawsl_doctor_cloud_installed`
- Modify: any other file the repo run flags. Fix it with an `if` or `return 0`, never with an opt-out unless the function is a predicate.

**Interfaces:**
- Consumes: the scanner's CLI from Task 1.
- Produces: a `tests/cli_strict_test.bats` `setup` that later tasks extend. It does the following:
  - calls `stub_init` and `gum_stub_init`
  - sets `REPO_ROOT`
  - exports `HOME=$BATS_TEST_TMPDIR/home` and `OMAWSL_STATE_DIR=$BATS_TEST_TMPDIR/state`, and creates both directories
  - calls `stub_hide_command batcat`
  - defines `omawsl() { bash "$REPO_ROOT/bin/omawsl" "$@"; }`, so tests read `run omawsl keys shell`

- [ ] **Step 1: Write the failing tests.**
  - `strict_mode_lint_test.bats` gets the test `"no function in bin/ install/ uninstall/ themes/ migrations/ ends in an accidental && (fix: if, return 0, or # predicate)"`. It runs the scanner over every file in scope. The extensionless files in `bin/` are found by a `bash` shebang. It asserts `[ -z "$output" ]` and echoes the hits when the test fails.
  - `cli_strict_test.bats` gets two tests:
    - `"omawsl migrate on an up-to-date machine says so and exits 0"`. Write the newest timestamp from `migrations/` into `$OMAWSL_STATE_DIR/version`, then assert `status -eq 0` and `*"up to date"*`.
    - `"omawsl migrate runs a pending migration and exits 0"`. Write the second-newest timestamp. Stub what that migration calls, and assert status 0.
  - `lib_test.bats` gets `"omawsl_os_release_field returns 1 with no output when the field is missing"`.

- [ ] **Step 2: Run the tests and confirm they fail.** Run `tests/run tests/strict_mode_lint_test.bats tests/cli_strict_test.bats`.
  - The repo lint test should fail. It should list at least `migrate.sh … omawsl_pending_migrations`, `lib.sh … omawsl_os_release_field`, `lib.sh … omawsl_docker_reachable` and `doctor.sh … omawsl_doctor_cloud_installed`.
  - The up-to-date migrate test should fail with status 1 and empty output.
  - If any other hit appears, record it and fix it in Step 3.

- [ ] **Step 3: Fix the code.**
  - `omawsl_pending_migrations`: replace the `&&` with an `if`.
  - `omawsl_os_release_field`: change the end to `[[ -n "$val" ]] || return 1` followed by `printf '%s\n' "$val"`.
  - Add `# predicate` to the line above each of the two predicates.
  - Fix any other hit the same way.

- [ ] **Step 4: Run the tests and confirm they pass.** Run `tests/run tests/strict_mode_lint_test.bats tests/cli_strict_test.bats tests/lib_test.bats tests/omawsl_migrate_test.bats`. Everything should pass.

- [ ] **Step 5: Commit**

```bash
git add -A tests bin install
git commit -m "fix(migrate): stop \`omawsl migrate\` exiting silently when up to date (#69)"
```

### Task 3: The `run_strict` helper

**Files:**
- Modify: `tests/helpers/stubs.bash`, adding `run_strict` next to the stub helpers
- Modify: `tests/stubs_test.bats`

**Interfaces:**
- Produces: `run_strict <file> <fn> [args...]`. It calls bats `run` on `bash -euo pipefail -c 'source "$1"; shift; "$@"' _ <file> <fn> [args...]`, which sets `$status`/`$output` like `run` does. Stub functions are `export -f`, so they reach the child.

- [ ] **Step 1: Write the failing tests** in `tests/stubs_test.bats`.
  - `"run_strict fails a function that ends in an accidental false, where plain run passes"`. Use a temp file defining `f() { local a; while read -r a; do [[ $a == x ]] && echo hit; done <<< $'x\ny'; }`.
    - `run_strict file f` gives `[ "$status" -ne 0 ]`.
    - `source file; run f` gives `$output == hit`. This proves why the helper exists.
  - `"run_strict passes arguments through and returns the function's output"`: `g() { echo "$1-$2"; }`, then `run_strict file g a b` gives status 0 and output `a-b`.

- [ ] **Step 2: Run the tests and confirm they fail.** Run `tests/run tests/stubs_test.bats`. They should fail with `run_strict: command not found`.

- [ ] **Step 3: Implement `run_strict`** in `tests/helpers/stubs.bash`, with a 3-line comment saying why it exists: bats `run` turns `set -e` off.

- [ ] **Step 4: Run the tests and confirm they pass.** Run `tests/run tests/stubs_test.bats`. Everything should pass.

- [ ] **Step 5: Commit**

```bash
git add tests/helpers/stubs.bash tests/stubs_test.bats
git commit -m "test: add run_strict to run a function under set -euo pipefail (#69)"
```

### Task 4: Real-CLI tests for every subcommand

**Files:**
- Modify: `tests/cli_strict_test.bats`
- Modify: any subcommand a test shows exiting silently. That is a real bug: fix it in the same task, and note it in the commit.

**Interfaces:**
- Consumes: the `setup` and the `omawsl` wrapper from Task 2, plus `gum_stub_respond`, `stub_command`, `stub_command_output_for` and `stub_hide_command` from `tests/helpers/stubs.bash`.

Every test asserts **both** `$status` and one expected substring of `$output`. Find the stubs each case needs by getting it green: `sudo`, `curl`, `docker`, `mise` and Herdr's installer are the likely ones. No test may reach the network.

- [ ] **Step 1: Write the tests.** One `@test` per row:

| Command | Setup | Expect |
|---|---|---|
| `keys shell` | — | 0, `*"Shell"*` |
| `keys` | `gum_stub_respond "lazygit"` | 0, `*"lazygit"*` |
| `keys` | `gum_stub_respond ""` (cancelled) | 0, empty output |
| `keys nope` | — | 1, `*"unknown section 'nope'"*` and `*"btop"*` |
| `doctor` | empty state, `stub_command sudo` | 0, a section header from `omawsl_doctor`'s output |
| `theme rose-pine` | — | 0, the apply message `omawsl_theme_apply` prints |
| `theme not-a-theme` | — | ≠0, `*"unknown theme"*` |
| `install language` | — | 1, `*"Usage: omawsl install"*` |
| `install bogus x` | — | 1, `*"unknown category 'bogus'"*` |
| `uninstall` | — | 1, `*"Usage: omawsl uninstall"*` |
| `multiplexer zellij` | — | 0, `*"new terminals will open zellij"*` |
| `multiplexer nope` | — | 1, `*"unknown multiplexer"*` |
| `notifications off` | — | 0, `*"notifications set to off"*` |
| `notifications loud` | — | 1, `*"unknown notifications choice"*` |
| `update` | fake origin (below) | 0, `*"update complete"*` |
| `--help` | — | 0, `*"Usage: omawsl"*` |
| `frobnicate` | — | 1, `*"unknown command 'frobnicate'"*` |

Fake origin for `update`:
1. Create a bare repo, and seed it from a copy of `$REPO_ROOT` without its `.git`: `tar --exclude=./.git`, then commit on `master` and push.
2. Clone it to `OMAWSL_HOME=$BATS_TEST_TMPDIR/home-repo`, then push one more commit to the origin so there is something to pull.
3. Set `$OMAWSL_STATE_DIR/version` to the newest migration, so no migrations run.

Stub the orphan-tool version lookups so they don't reach the network. This makes the re-exec of the pulled `bin/omawsl` run under `set -e` too.

- [ ] **Step 2: Run the tests.** Run `tests/run tests/cli_strict_test.bats`.
  - A case that fails because a stub is missing: add the stub and re-run.
  - A case that fails with status ≠ expected and empty output: that's a silent exit. Fix the function, re-run, and confirm the lint still passes.

- [ ] **Step 3: Commit**

```bash
git add -A tests bin install uninstall
git commit -m "test: run every omawsl subcommand through the real CLI under set -e (#69)"
```

### Task 5: Acceptance checks and the full suite

**Files:** none changed. The revert checks are temporary edits that are restored afterwards.

- [ ] **Step 1: Check that reverting 95d20a9 is caught.** Delete `return 0` and its comment at the end of `_omawsl_keys_sections` in `bin/omawsl-sub/keys.sh`. Run `tests/run tests/strict_mode_lint_test.bats tests/cli_strict_test.bats`. Expected:
  - the repo lint test fails and lists `keys.sh … _omawsl_keys_sections`
  - `keys` with gum, `keys` cancelled and `keys nope` fail (the `keys nope` path calls `_omawsl_keys_sections` as well)

  Then run `git checkout bin/omawsl-sub/keys.sh`.

- [ ] **Step 2: Check that reverting the migrate fix is caught.** Put the `&&` form back in `omawsl_pending_migrations` and run the same command. Expected: the lint test and the up-to-date migrate test fail. Then run `git checkout bin/omawsl-sub/migrate.sh`.

- [ ] **Step 3: Run the full suite.** Run `tests/run`. Every test should pass. Note the total test count for the PR.

- [ ] **Step 4: Record the results for the PR body.** Write down which tests failed in Steps 1 and 2, and list each `# predicate` opt-out with a one-line reason.
