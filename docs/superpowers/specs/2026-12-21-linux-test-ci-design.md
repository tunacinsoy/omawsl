# Linux test runs, locally and in CI

## Why

`tests/*.bats` fake the system, but they assume Linux's GNU tools
(`find -printf`, `setsid`, ...). On a Mac about 160 of them fail for that
reason alone, so the suite can't tell a real regression from a Mac quirk.
And omawsl has no test CI: nothing runs the suite on the commit that merges.

## Goals

- One command runs the suite the same way on macOS, Windows or Linux.
- Every PR runs the suite on GitHub, and a red run blocks the merge.
- How the tests are run is written down once.

## Non-goals

- `tests/machine/*.bats`. They check the real WSL2 machine on purpose, and
  GitHub's hosted runners have no WSL2. They stay `machine/personal`.
- shellcheck in CI. `master` has warnings in 10 files, most of which the
  refactor branch is rewriting. Add it after the refactor lands. (My call.)

## Approaches

1. **One shared script (picked).** `tests/run` builds an Ubuntu 26.04 image
   and runs bats in it. Your laptop and CI both call it. Fast local feedback;
   one definition.
2. **CI only.** Fewest parts, but every fix waits on a push and a CI run.
3. **Separate local and CI setups.** Two definitions that drift. Rejected.

## Design

- `tests/Dockerfile`: `ubuntu:26.04` with bats, git, jq, curl and the other
  real tools the tests call (the builder finds the exact list by getting the
  suite green).
- `tests/run [bats args]`: builds the image, mounts the checkout read-only
  at a fixed path, runs `bats tests/` (not recursive, so `tests/machine/` is
  left out). Extra args go to bats, e.g. `tests/run tests/lib_test.bats`.
  Needs only Docker on the host.
- `.github/workflows/tests.yml`: on `pull_request` and push to `master`,
  `ubuntu-latest`, checks out and calls `tests/run`. Job name `tests`.
- Required check: add `{ "context": "tests", "integration_id": 15368 }` to
  `.github/rulesets/master.json`. Updating the live ruleset with `gh api` is
  done by the maintainer after merge, or by Claude once asked.
- `CONTRIBUTING.md`: list the third check and `tests/run`. Add
  `tests.yml`, `tests/run` and `tests/Dockerfile` to the gate files that are
  never edited to turn a red check green.

## Done when

`tests/run` is all green on master's code, both on a Mac and in CI.
