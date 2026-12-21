# Linux Test Runs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One command (`tests/run`) runs the bats suite in an Ubuntu 26.04 container on any host, and a required `tests` CI check runs that same command on every PR.

**Architecture:** `tests/Dockerfile` defines the test image. `tests/run` builds it, copies the checkout into the container, and runs bats there as a non-root user. `.github/workflows/tests.yml` only calls `tests/run`. The ruleset and CONTRIBUTING.md add `tests` as a third required check.

**Tech Stack:** bash, Docker, bats-core (Ubuntu package), GitHub Actions, jq.

**Spec:** `docs/superpowers/specs/2026-12-21-linux-test-ci-design.md`

## Global Constraints

- Base image: `ubuntu:26.04`.
- Runs `tests/*.bats` only; `tests/machine/` is never run by `tests/run` or CI.
- The host needs only Docker. Nothing is written into the host checkout.
- The CI job id and check name is exactly `tests`; required with `"integration_id": 15368` (GitHub Actions).
- No shellcheck step (deferred until the refactor branch lands).
- Workflow style follows `.github/workflows/corporate-checklist.yml`: `actions/checkout@v4`, `permissions: contents: read`, a header comment saying why it exists.
- Never weaken a test to turn it green; a skip is allowed only for a test that needs real WSL2, and must say so.

## Review Focus

- **Running as root hides permission bugs** (owner-only dirs, "sudo always fails"). The container runs as a non-root user; Task 1 verifies `id -u` is not 0.
- **Tests writing into the checkout** would leave root-owned or stray files on the host. The checkout is mounted read-only and copied in; Task 1 verifies `git status` on the host is clean after a run.
- **Extra args** (`tests/run tests/lib_test.bats`, `tests/run --filter X tests/`) must reach bats unchanged; Task 1 verifies.
- **Exit code**: a failing test must make `tests/run` exit non-zero, or CI goes green on red; Task 1 verifies with a deliberately failing filter.
- **Tests that need real WSL2** must still run on a real WSL2 machine, not be skipped everywhere; Task 2's skip guard is keyed on the kernel string.

---

### Task 1: The test image and `tests/run`

**Files:**
- Create: `tests/Dockerfile`
- Create: `tests/run` (executable)

**Interfaces:**
- Produces: `tests/run [bats args...]`. No args means `bats tests/`. Exit status is bats's.

- [ ] **Step 1: Write `tests/Dockerfile`.** `FROM ubuntu:26.04`; `apt-get install --no-install-recommends` bats, git, jq, curl, ca-certificates, util-linux (for `setsid`), plus whatever Step 4 shows is missing. Create user `tester` and set `USER tester`. Set git `user.name`/`user.email` for `tester` so tests that commit work.

- [ ] **Step 2: Write `tests/run`.** `set -euo pipefail`; header comment like `tests/machine/run`'s, saying what it runs and that `tests/machine/` is out of scope. Resolve the repo root from `BASH_SOURCE`, `docker build -q -t omawsl-tests -f tests/Dockerfile tests/`, then `docker run --rm -v "$root:/src:ro" omawsl-tests bash -c 'cp -a /src ~/omawsl && cd ~/omawsl && bats "$@"' _ "${@:-tests/}"`. Add `-t` only when stdout is a terminal.

- [ ] **Step 3: Check the plumbing.**
  - `tests/run tests/lib_test.bats` passes.
  - `tests/run --filter 'no such test' tests/` runs 0 tests.
  - `tests/run tests/merge_gate_test.bats --filter 'exactly the two'` with that test temporarily broken exits non-zero (revert after).
  - `docker run --rm omawsl-tests id -u` is not `0`.
  - `git status --short` in the worktree shows only the two new files.

- [ ] **Step 4: Run the whole suite** with `tests/run 2>&1 | tee "$SCRATCH/linux-run.txt"`. Missing-tool failures (`command not found`) go back into the Dockerfile; repeat until the remaining failures are about behavior. Save that failure list for Task 2.

- [ ] **Step 5: Commit**

```bash
git add tests/Dockerfile tests/run
git commit -m "test: run the bats suite in an Ubuntu 26.04 container"
```

### Task 2: Make the suite green on Linux

**Files:** whichever tests or scripts the Task 1 failure list points at. Expected to be small; if the list is over ~15 tests or needs non-trivial product changes, stop and report back before going on.

**Interfaces:**
- Consumes: `tests/run` from Task 1.
- Produces: `tests/run` exits 0 on this branch.

- [ ] **Step 1: Triage each failure** into: (a) test assumes something about the host it shouldn't (fix the test's setup, e.g. stub it); (b) a real bug in omawsl on Linux (fix the script, the test stays as-is); (c) needs real WSL2 (e.g. "passes against the real host (this test runs inside real WSL2 Ubuntu 26.04)"). Write the triage into the PR description draft.

- [ ] **Step 2: For (c) tests**, add at the top of each test body:

```bash
[[ "$(uname -r)" == *microsoft-standard-WSL2* ]] || skip "needs real WSL2"
```

- [ ] **Step 3: Fix (a) and (b)** one cluster at a time, running the affected file with `tests/run tests/<file>.bats` after each.

- [ ] **Step 4: Full run.** `tests/run` → all `ok`, exit 0. Paste the summary line into the PR description.

- [ ] **Step 5: Commit** per cluster, e.g. `git commit -m "test: skip real-host checks outside WSL2"`.

### Task 3: The required `tests` check

**Files:**
- Create: `.github/workflows/tests.yml`
- Modify: `.github/rulesets/master.json` (add the third required check)
- Modify: `tests/merge_gate_test.bats` (expect three checks)
- Modify: `CONTRIBUTING.md` (flow, ruleset section, gate-file list)

**Interfaces:**
- Consumes: `tests/run` from Task 1.

- [ ] **Step 1: Update the gate tests first.** In `tests/merge_gate_test.bats`:
  - Rename the first test to "the ruleset requires exactly the three checks the runner and the workflows produce"; expected sorted contexts `corporate-checklist\nmachine/personal\ntests`; also `grep -qE '^  tests:$' .github/workflows/tests.yml` and `grep -q 'tests/run' .github/workflows/tests.yml`.
  - New test "only GitHub Actions can satisfy tests": its `integration_id` is `15368`.
  - Extend "CONTRIBUTING.md documents both machines..." to also check that the doc mentions `tests/run` and `.github/workflows/tests.yml`.

- [ ] **Step 2: Run them to see them fail.** `tests/run tests/merge_gate_test.bats` → the three edited/new tests fail.

- [ ] **Step 3: Write `.github/workflows/tests.yml`.** Header comment: required by master's ruleset, runs the same `tests/run` as a laptop does, not path-filtered (a required check that skips a PR would leave it waiting forever). Triggers: `pull_request` (opened, synchronize, reopened) and `push` to `master`. One job `tests` on `ubuntu-latest`: checkout, then `tests/run`.

- [ ] **Step 4: Add to `master.json`**: `{ "context": "tests", "integration_id": 15368 }` in `required_status_checks`.

- [ ] **Step 5: Update `CONTRIBUTING.md`.**
  - Intro: nothing reaches `master` until the suite passes in CI and the head commit is tested on both machines.
  - New flow step before the personal machine: run `tests/run` locally (needs only Docker; pass a file or `--filter` to run part of it); the `tests` check runs the same command on GitHub.
  - Ruleset section: "all three checks above"; note `tests` is pinned to GitHub Actions like `corporate-checklist`.
  - Add `.github/workflows/tests.yml`, `tests/run` and `tests/Dockerfile` to the "Never edit the gate's own files" list, and `tests` to the checks never posted by hand.

- [ ] **Step 6: Run** `tests/run` → all pass, exit 0.

- [ ] **Step 7: Commit**

```bash
git add .github/workflows/tests.yml .github/rulesets/master.json tests/merge_gate_test.bats CONTRIBUTING.md
git commit -m "ci: require the bats suite to pass on Ubuntu for every PR"
```

- [ ] **Step 8: Push and open the PR** (with the template's sections). Expected: the `tests` check is green on GitHub. The live ruleset is **not** updated by this plan; after merge, ask the maintainer whether to run `gh api -X PUT repos/tunacinsoy/omawsl/rulesets/<id> --input .github/rulesets/master.json`.
