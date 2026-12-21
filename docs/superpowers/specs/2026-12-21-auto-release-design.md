# Automatic releases on merge

## Why

Many PRs and quick fixes are coming. Releasing by hand (picking the version, tagging, writing notes) shouldn't be a step anyone has to remember. Every merge that changes what users get should become a release on its own: small, frequent releases, so a fix reaches users right away.

## What

- Merging a PR into `master` makes a release when its title says so (Conventional Commits, as OmaMac does):
  - `feat:` → minor (v1.2.0 → v1.3.0)
  - `fix:`, `perf:`, `revert:` → patch (v1.2.0 → v1.2.1)
  - `type!:` → major (v1.2.0 → v2.0.0)
  - `docs:`, `test:`, `chore:`, `ci:`, `refactor:`, `build:`, `style:` → no release
- An optional leading `[n/m] ` (series numbering, e.g. `[9/9] fix: …`) is accepted and ignored.
- The version lives only in git tags (`vX.Y.Z`), continuing from the latest one (v1.2.0). The `version` file stays as it is: it is the migration timestamp `omawsl migrate` reads, not a release number.
- Release notes are the PR's `## Release notes` section, copied word for word: a short high-level overview of what's new or fixed, usually 1–4 bullets. The release title is `omawsl X.Y.Z`; the notes end with `(#<PR number>)`.
- A PR whose title would make a release must have a non-empty `## Release notes` section. Others may leave it empty or out.

## Goals / non-goals

- Goal: zero manual release steps after merge.
- Goal: OmaWSL and OmaMac work the same way, so one habit covers both.
- Non-goal: grouped, hand-written release notes like v1.2.0's. Each release covers one PR.
- Non-goal: changing the `version` file or `omawsl update`.
- Anti-goal: a release with empty or meaningless notes ("Closes #76").

## Approaches

1. **Port OmaMac's script and workflows, adapted (picked).** Same shape as OmaMac, notes from a dedicated PR section, checked before merge.
2. release-please / semantic-release: rejected. release-please adds a release PR to merge by hand; semantic-release brings Node config and builds notes from commits, not from the PR.
3. Notes from commit messages: rejected. OmaWSL's commits are fine-grained, so the notes would read like a commit log.

## The design

- `.github/scripts/release.sh`, sourced by both workflows and tested:
  - `release_bump <title>` → `major|minor|patch|none`, or the help text and exit 1 for a title without a known type. Strips a leading `[n/m] `.
  - `release_next <tag> <bump>` → the next `vX.Y.Z`.
  - `release_notes <body>` → the text under `## Release notes` up to the next `## ` heading, HTML comments and surrounding blank lines removed; empty if missing.
- `.github/workflows/pr-title.yml` (on opened, edited, synchronize, reopened; job `pr-title`): fails on a bad title, or on a releasing title with empty notes. `edited` re-runs it when the title or body is fixed.
- `.github/workflows/release.yml` (on a merged PR into `master`, one at a time via `concurrency`): computes the bump; if a release, tags the merge commit with the next version and runs `gh release create` with the notes.
- `.github/pull_request_template.md`: a `## Release notes` section right after `## Summary`, with a comment saying what goes there and that docs/ci/chore PRs can leave it empty.
- `.github/rulesets/master.json`: add `pr-title` (GitHub Actions, integration 15368) to the required checks; `tests/merge_gate_test.bats` updated to expect three checks.
- `CONTRIBUTING.md`: a short "Releases" section: title types, the notes section, what happens on merge.
- `tests/release_test.bats`: bump, next version, `[n/m]` prefix, notes extraction.

## After merge (by the maintainer)

Update the live ruleset with the new JSON (`gh api -X PUT repos/tunacinsoy/omawsl/rulesets/<id> --input .github/rulesets/master.json`), as CONTRIBUTING.md describes. This PR itself is `ci:`, so it makes no release.

## Left to the builder

Exact help/error wording; workflow step layout; action versions (match the repo's `actions/checkout@v4`).
