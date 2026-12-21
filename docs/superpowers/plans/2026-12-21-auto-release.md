# Automatic Releases on Merge Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every merged PR whose title is `feat:`/`fix:`/`perf:`/`revert:`/`type!:` tags the next semver and publishes a GitHub release whose notes are the PR's `## Release notes` section.

**Architecture:** One sourced bash script, `.github/scripts/release.sh`, holds all logic as pure functions (bats-tested). `pr-title.yml` runs its check on every PR; `release.yml` runs on merge, computes the next tag and calls `gh release create`. Mirrors OmaMac's `release.sh`, adapted to OmaWSL's conventions (`omawsl_` function prefix, `set -euo pipefail`, run-when-executed guard, like `.github/scripts/check-corporate-checklist.sh`).

**Tech Stack:** bash, bats, GitHub Actions, `gh` CLI.

**Spec:** `docs/superpowers/specs/2026-12-21-auto-release-design.md`

## Global Constraints

- Default branch is `master`.
- Types: `feat` → minor; `fix|perf|revert` → patch; `<type>!` → major; `docs|test|chore|ci|refactor|build|style` → none. Optional `(scope)` with `[a-z0-9-]+`. A colon then one space then text.
- An optional leading `[n/m] ` (e.g. `[9/9] `, `[7b/8] `: regex `^\[[0-9]+[a-z]?/[0-9]+\] `) is stripped before matching.
- Tags are `vX.Y.Z`; first release continues from the highest existing tag (v1.2.0). Major bump: `vX+1.0.0`.
- Release title `omawsl X.Y.Z`; notes = `## Release notes` section, a blank line, then `(#<PR number>)`.
- A releasing title with empty notes fails the `pr-title` check.
- Do not touch the `version` file.
- Untrusted PR title/body are only ever read from env vars, never interpolated into `run:` scripts (same rule as `corporate-checklist.yml`).
- Function names in this plan replace the spec's unprefixed `release_bump`/`release_next`/`release_notes` (repo convention: `omawsl_` prefix).

## Review Focus

1. Body saved from GitHub's web editor has CRLF line endings → notes must come out without `\r`. (Task 1 test)
2. Author leaves the template's `<!-- ... -->` comment untouched → notes count as empty and a `feat:` PR fails the check. (Task 1 test)
3. Notes with `### ` sub-headings or bullets → kept; only the next `## ` heading ends the section. (Task 1 test)
4. PR with no description at all (empty body) on a `docs:` PR → passes; on a `fix:` PR → fails with a message naming the missing section. (Task 1 test)
5. Near-miss titles (`Feat: x`, `feature: x`, `fix:x`, `fix : x`) → rejected with the help text rather than silently making no release. (Task 1 test)

---

### Task 1: `release.sh` with tests

**Files:**
- Create: `.github/scripts/release.sh` (executable)
- Test: `tests/release_test.bats`
- Also commit: `docs/superpowers/specs/2026-12-21-auto-release-design.md`, this plan

**Interfaces:**
- Produces:
  - `omawsl_release_bump <title>` → stdout `major|minor|patch|none`, exit 0; or stdout `$OMAWSL_RELEASE_HELP`, exit 1.
  - `omawsl_release_next <tag> <major|minor|patch>` → stdout `vX.Y.Z`; exit 1 with stderr message for a non-`vX.Y.Z` tag or unknown bump.
  - `omawsl_release_notes <body>` → stdout the section's text (CR stripped, HTML comments removed incl. multi-line, leading/trailing blank lines trimmed); empty output if missing. Heading match: line `## Release notes` (case-insensitive, trailing spaces allowed); ends at the next line starting `## `.
  - `omawsl_release_check <title> <body>` → exit 0, stdout `OK: merging makes a <bump> release.` or `OK: merging makes no release.`; exit 1, stdout `FAIL: ...` (help text for a bad title; `FAIL: a <type> PR needs a '## Release notes' section saying what changed for users.` for empty notes).
  - When executed (not sourced): `omawsl_release_check "${PR_TITLE:-}" "${PR_BODY:-}"`.

- [ ] **Step 1: Write the failing tests** in `tests/release_test.bats` (same `setup` shape as `tests/corporate_checklist_test.bats`, sourcing the script). Tests:
  - `bump: feat is minor` — `feat: x` → `minor`; `feat(herdr): x` → `minor`
  - `bump: fix, perf, revert are patch`
  - `bump: a ! is major` — `fix!: x`, `feat(api)!: x` → `major`
  - `bump: docs, test, chore, ci, refactor, build, style make no release` → `none`
  - `bump: a [n/m] prefix is ignored` — `[9/9] fix: x` → `patch`; `[7b/8] feat: x` → `minor`
  - `bump: near-miss titles fail with the help text` — each of `Feat: x`, `feature: x`, `fix:x`, `fix : x`, `[9/9]fix: x`, `` → status 1, output contains `feat:`
  - `next: bumps each part and resets the lower ones` — `v1.2.3` minor → `v1.3.0`; patch → `v1.2.4`; major → `v2.0.0`; `v1.9.0` minor → `v1.10.0`
  - `next: rejects a tag that isn't vX.Y.Z and an unknown bump` — `1.2.3`, `v1.2` → status 1; `v1.2.3 huge` → status 1
  - `notes: the section's text, up to the next ## heading` — body `## Summary\n\nS\n\n## Release notes\n\n- one\n- two\n\n## Personal machine\n\nx` → exactly `- one\n- two`
  - `notes: ### sub-headings stay in` — `### Herdr` line inside the section is in the output
  - `notes: CRLF is stripped` — output contains no `$'\r'`
  - `notes: the template's comment alone is empty` — section holding only a multi-line `<!--\n...\n-->` → empty output
  - `notes: a missing section is empty`; heading `## Release Notes` also matches
  - `check: a releasing PR with notes passes and names the bump` — output `OK: merging makes a minor release.`
  - `check: a releasing PR without notes fails` — `fix: x` with empty body → status 1, output contains `## Release notes`
  - `check: a non-releasing PR passes without notes` — `docs: x`, empty body → `OK: merging makes no release.`
  - `check: a bad title fails` → status 1, output starts `FAIL:`

- [ ] **Step 2: Run to verify they fail**
  Run: `bats tests/release_test.bats` — Expected: all fail (script missing).

- [ ] **Step 3: Implement `.github/scripts/release.sh`** with the four functions above and `OMAWSL_RELEASE_HELP` (`A PR title starts with its type: feat: (new), fix:, perf:, revert: (a release), or docs:, test:, chore:, ci:, refactor:, build:, style: (no release). A leading [n/m] is fine. Example: feat: omawsl keys`). Header comment in the style of `check-corporate-checklist.sh`. HTML-comment removal must handle comments spanning lines (e.g. `perl -0pe 's/<!--.*?-->//gs'` or a bash loop; `perl` is on ubuntu-latest and macOS). `chmod +x`.

- [ ] **Step 4: Run to verify they pass**
  Run: `bats tests/release_test.bats` then `bats tests/` — Expected: all pass. Run `shellcheck .github/scripts/release.sh` if installed — Expected: no findings.

- [ ] **Step 5: Commit**
  ```bash
  git add .github/scripts/release.sh tests/release_test.bats docs/superpowers
  git commit -m "ci: release logic from PR titles and release notes"
  ```

### Task 2: Workflows, template, ruleset, docs

**Files:**
- Create: `.github/workflows/pr-title.yml`, `.github/workflows/release.yml`
- Modify: `.github/pull_request_template.md`, `.github/rulesets/master.json`, `tests/merge_gate_test.bats`, `CONTRIBUTING.md`

**Interfaces:**
- Consumes: Task 1's functions and run-when-executed entrypoint (env `PR_TITLE`, `PR_BODY`).

- [ ] **Step 1: Update the failing tests** in `tests/merge_gate_test.bats`:
  - Rename/adjust the first test to `the ruleset requires exactly the three checks the runner and the workflows produce`: sorted contexts equal `corporate-checklist\nmachine/personal\npr-title`; also `grep -qE '^  pr-title:$' .github/workflows/pr-title.yml`.
  - Add `only GitHub Actions can satisfy pr-title`: its `integration_id` is `15368`.
  - Add `the PR template has a Release notes section` : `grep -q '^## Release notes$' .github/pull_request_template.md`.
  - Add `CONTRIBUTING.md documents releases`: `grep -q '^## Releases$' CONTRIBUTING.md` and `grep -q '## Release notes' CONTRIBUTING.md`.

- [ ] **Step 2: Run to verify they fail**
  Run: `bats tests/merge_gate_test.bats` — Expected: the new/changed tests fail.

- [ ] **Step 3: Implement**
  - `pr-title.yml`: header comment (required by master's ruleset; title type decides the release; `edited` re-runs on title/body fixes; not path-filtered). `on: pull_request: types: [opened, edited, synchronize, reopened]`, `permissions: contents: read`, job id `pr-title`, `actions/checkout@v4`, env `PR_TITLE`/`PR_BODY` from the event, `run: bash .github/scripts/release.sh`.
  - `release.yml`: `on: pull_request: types: [closed], branches: [master]`; `permissions: contents: write`; `concurrency: { group: release, cancel-in-progress: false }`; `if: github.event.pull_request.merged == true`; checkout `ref: master`, `fetch-depth: 0`; env `GH_TOKEN`, `TITLE`, `BODY`, `NUMBER`, `SHA` (`merge_commit_sha`). Script: source `release.sh`; `bump=$(omawsl_release_bump "$TITLE")` (a bad title here exits non-zero — fine, the check blocked it already); `none` → echo and exit 0; `last=$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -1)`; `next=$(omawsl_release_next "${last:-v0.0.0}" "$bump")`; write `omawsl_release_notes "$BODY"`, a blank line, `(#$NUMBER)` to `$RUNNER_TEMP/notes.md`; `gh release create "$next" --target "$SHA" --title "omawsl ${next#v}" --notes-file "$RUNNER_TEMP/notes.md"`; append `Released $next: $TITLE` to `$GITHUB_STEP_SUMMARY`.
  - PR template: after `## Summary`'s comment, add `## Release notes` with a comment: `What users get, in 1-4 short bullets. Copied into the GitHub release when this merges. feat:/fix:/perf:/revert: PRs need it; docs:/ci:/chore: and the rest can leave it empty.`
  - `master.json`: add `{ "context": "pr-title", "integration_id": 15368 }` to `required_status_checks`.
  - `CONTRIBUTING.md`: in "The ruleset", change "both checks above" to "both checks above and `pr-title`"; add a `## Releases` section after "The flow": title types and their bumps (table or list), the `[n/m]` prefix, the `## Release notes` section and that it's copied verbatim, merging tags `vX.Y.Z` and publishes `omawsl X.Y.Z`, the `version` file is the migration stamp and unrelated.

- [ ] **Step 4: Run to verify**
  Run: `bats tests/` — Expected: all pass. If `actionlint` is installed: `actionlint .github/workflows/*.yml` — Expected: no findings. `jq . .github/rulesets/master.json` — Expected: valid.

- [ ] **Step 5: Commit**
  ```bash
  git add .github CONTRIBUTING.md tests/merge_gate_test.bats
  git commit -m "ci: release every feat/fix merge with its PR's release notes"
  ```

### After the PR (maintainer, not the implementer)

Open the PR titled `ci: automatic releases on merge`. After merging, update the live ruleset: `gh api repos/tunacinsoy/omawsl/rulesets` for the id, then `gh api -X PUT repos/tunacinsoy/omawsl/rulesets/<id> --input .github/rulesets/master.json`.
