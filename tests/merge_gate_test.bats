#!/usr/bin/env bats

load 'helpers/stubs'

setup() {
  stub_init
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  RULESET="$REPO_ROOT/.github/rulesets/master.json"
}

@test "the ruleset requires exactly the three checks the workflows produce" {
  run jq -r '.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[].context' "$RULESET"
  [ "$status" -eq 0 ]
  [ "$(sort <<< "$output")" = "$(printf 'corporate-checklist\npr-title\ntests')" ]
  grep -qE '^  corporate-checklist:$' "$REPO_ROOT/.github/workflows/corporate-checklist.yml"
  grep -qE '^  tests:$' "$REPO_ROOT/.github/workflows/tests.yml"
  grep -q 'tests/run' "$REPO_ROOT/.github/workflows/tests.yml"
  grep -qE '^  pr-title:$' "$REPO_ROOT/.github/workflows/pr-title.yml"
}

@test "only GitHub Actions can satisfy pr-title" {
  [ "$(jq '.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[] | select(.context == "pr-title") | .integration_id' "$RULESET")" = 15368 ]
}

@test "the PR template has a Release notes section" {
  grep -q '^## Release notes$' "$REPO_ROOT/.github/pull_request_template.md"
}

@test "CONTRIBUTING.md documents releases" {
  grep -q '^## Releases$' "$REPO_ROOT/CONTRIBUTING.md"
  grep -q '## Release notes' "$REPO_ROOT/CONTRIBUTING.md"
}

@test "the ruleset has no bypass and requires up-to-date branches" {
  [ "$(jq '.bypass_actors | length' "$RULESET")" -eq 0 ]
  [ "$(jq '.rules[] | select(.type == "required_status_checks") | .parameters.strict_required_status_checks_policy' "$RULESET")" = true ]
  [ "$(jq -r '.enforcement' "$RULESET")" = active ]
}

@test "the ruleset only allows changes through pull requests and protects master itself" {
  run jq -r '.rules[].type' "$RULESET"
  [[ "$output" == *pull_request* ]]
  [[ "$output" == *deletion* ]]
  [[ "$output" == *non_fast_forward* ]]
  [ "$(jq -r '.conditions.ref_name.include[0]' "$RULESET")" = "~DEFAULT_BRANCH" ]
}

@test "CONTRIBUTING.md documents the test suite, the corporate machine and how the ruleset is applied" {
  local doc="$REPO_ROOT/CONTRIBUTING.md"
  grep -q '## Corporate machine' "$doc"
  grep -q 'gh api -X POST repos/tunacinsoy/omawsl/rulesets --input .github/rulesets/master.json' "$doc"
  grep -q 'tests/run' "$doc"
  grep -q '.github/workflows/tests.yml' "$doc"
}

@test "no personal-machine gate is left behind" {
  [ ! -e "$REPO_ROOT/tests/machine" ]
  ! grep -rq 'machine/personal\|tests/machine' "$REPO_ROOT/CONTRIBUTING.md" "$REPO_ROOT/.github" "$REPO_ROOT/tests/run"
}

@test "only GitHub Actions can satisfy corporate-checklist, so it can't be posted by hand" {
  [ "$(jq '.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[] | select(.context == "corporate-checklist") | .integration_id' "$RULESET")" = 15368 ]
}

@test "only GitHub Actions can satisfy tests, so it can't be posted by hand" {
  [ "$(jq '.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[] | select(.context == "tests") | .integration_id' "$RULESET")" = 15368 ]
}

@test "CONTRIBUTING.md forbids editing the gate or posting its checks by hand" {
  grep -q "Never edit the gate's own files" "$REPO_ROOT/CONTRIBUTING.md"
}
