#!/usr/bin/env bats

load 'helpers/stubs'

setup() {
  stub_init
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  source "$REPO_ROOT/.github/scripts/release.sh"
}

# body <release-notes-lines...>
# A PR body with a Summary, the given Release notes lines, and a section after.
body() {
  printf '## Summary\n\nSomething.\n\n## Release notes\n\n'
  printf '%s\n' "$@"
  printf '\n## Personal machine\n\nRun it.\n'
}

@test "bump: feat is minor" {
  [ "$(omawsl_release_bump 'feat: x')" = minor ]
  [ "$(omawsl_release_bump 'feat(herdr): x')" = minor ]
}

@test "bump: fix, perf, revert are patch" {
  [ "$(omawsl_release_bump 'fix: x')" = patch ]
  [ "$(omawsl_release_bump 'perf: x')" = patch ]
  [ "$(omawsl_release_bump 'revert: x')" = patch ]
}

@test "bump: a ! is major" {
  [ "$(omawsl_release_bump 'fix!: x')" = major ]
  [ "$(omawsl_release_bump 'feat(api)!: x')" = major ]
}

@test "bump: docs, test, chore, ci, refactor, build, style make no release" {
  local t
  for t in docs test chore ci refactor build style; do
    [ "$(omawsl_release_bump "$t: x")" = none ]
  done
}

@test "bump: a [n/m] prefix is ignored" {
  [ "$(omawsl_release_bump '[9/9] fix: x')" = patch ]
  [ "$(omawsl_release_bump '[7b/8] feat: x')" = minor ]
}

@test "bump: near-miss titles fail with the help text" {
  local t
  for t in 'Feat: x' 'feature: x' 'fix:x' 'fix : x' '[9/9]fix: x' ''; do
    run omawsl_release_bump "$t"
    [ "$status" -eq 1 ]
    [[ "$output" == *"feat:"* ]]
  done
}

@test "next: bumps each part and resets the lower ones" {
  [ "$(omawsl_release_next v1.2.3 minor)" = v1.3.0 ]
  [ "$(omawsl_release_next v1.2.3 patch)" = v1.2.4 ]
  [ "$(omawsl_release_next v1.2.3 major)" = v2.0.0 ]
  [ "$(omawsl_release_next v1.9.0 minor)" = v1.10.0 ]
}

@test "next: rejects a tag that isn't vX.Y.Z and an unknown bump" {
  run omawsl_release_next 1.2.3 patch
  [ "$status" -eq 1 ]
  run omawsl_release_next v1.2 patch
  [ "$status" -eq 1 ]
  run omawsl_release_next v1.2.3 huge
  [ "$status" -eq 1 ]
}

@test "notes: the section's text, up to the next ## heading" {
  run omawsl_release_notes "$(body '- one' '- two')"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf -- '- one\n- two')" ]
}

@test "notes: ### sub-headings stay in" {
  run omawsl_release_notes "$(body '### Herdr' '' '- one')"
  [ "$output" = "$(printf -- '### Herdr\n\n- one')" ]
}

@test "notes: CRLF is stripped" {
  run omawsl_release_notes "$(body '- one' '- two' | sed 's/$/\r/')"
  [[ "$output" != *$'\r'* ]]
  [ "$output" = "$(printf -- '- one\n- two')" ]
}

@test "notes: the template's comment alone is empty" {
  run omawsl_release_notes "$(body '<!--' 'What users get, in 1-4 short bullets.' '-->')"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "notes: a comment next to real notes is dropped, the notes stay" {
  run omawsl_release_notes "$(body '<!-- What users get. -->' '- one')"
  [ "$output" = "- one" ]
}

@test "notes: a missing section is empty" {
  run omawsl_release_notes "$(printf '## Summary\n\nSomething.\n')"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "notes: '## Release Notes' also matches" {
  run omawsl_release_notes "$(printf '## Release Notes \n\n- one\n')"
  [ "$output" = "- one" ]
}

@test "check: a releasing PR with notes passes and names the bump" {
  run omawsl_release_check 'feat: x' "$(body '- one')"
  [ "$status" -eq 0 ]
  [ "$output" = "OK: merging makes a minor release." ]
}

@test "check: a releasing PR without notes fails" {
  run omawsl_release_check 'fix: x' ''
  [ "$status" -eq 1 ]
  [[ "$output" == FAIL:*"## Release notes"* ]]
}

@test "check: a releasing PR with only the template's comment fails" {
  run omawsl_release_check 'fix: x' "$(body '<!--' 'What users get.' '-->')"
  [ "$status" -eq 1 ]
}

@test "check: a non-releasing PR passes without notes" {
  run omawsl_release_check 'docs: x' ''
  [ "$status" -eq 0 ]
  [ "$output" = "OK: merging makes no release." ]
}

@test "check: a bad title fails" {
  run omawsl_release_check 'Update stuff' "$(body '- one')"
  [ "$status" -eq 1 ]
  [[ "$output" == FAIL:* ]]
}

@test "run as a script, it checks PR_TITLE and PR_BODY" {
  PR_TITLE='fix: x' PR_BODY='' run bash "$REPO_ROOT/.github/scripts/release.sh"
  [ "$status" -eq 1 ]
  PR_TITLE='fix: x' PR_BODY="$(body '- one')" run bash "$REPO_ROOT/.github/scripts/release.sh"
  [ "$status" -eq 0 ]
}

@test "notes: an unclosed <!-- hides nothing: everything after it is dropped" {
  run omawsl_release_notes "$(body '<!-- What users get.' '- one')"
  [ -z "$output" ]
  run omawsl_release_check 'fix: x' "$(body '<!-- What users get.' '- one')"
  [ "$status" -eq 1 ]
}

@test "release.yml queues merged releases per job, so a closed-unmerged PR can't cancel one" {
  local wf="$REPO_ROOT/.github/workflows/release.yml"
  ! grep -qE '^concurrency:' "$wf"
  grep -qE '^    concurrency:' "$wf"
}
