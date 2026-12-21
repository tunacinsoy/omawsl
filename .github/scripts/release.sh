#!/usr/bin/env bash
set -euo pipefail

# Releases from PR titles (Conventional Commits), see CONTRIBUTING.md.
# Every merge to master is a release when its title says it changes what
# users get: feat bumps the minor, fix/perf/revert the patch, a ! the
# major. The release notes are the PR's "## Release notes" section.
#
# Sourced by .github/workflows/release.yml and tests/release_test.bats.
# Run as a script, it's the `pr-title` check: .github/workflows/pr-title.yml
# runs it with PR_TITLE and PR_BODY in the environment. Both are untrusted
# input, so they're only ever read from variables, never pasted into a
# command.

OMAWSL_RELEASE_TYPES='feat|fix|perf|revert|docs|test|chore|ci|refactor|build|style'
OMAWSL_RELEASE_HELP="A PR title starts with its type: feat: (new), fix:, perf:, revert: (a release), or docs:, test:, chore:, ci:, refactor:, build:, style: (no release). A leading [n/m] is fine. Example: feat: omawsl keys"

# omawsl_release_bump <title>
# Prints major, minor, patch or none. A leading "[n/m] " (a PR series
# number) is ignored. A title without a known type prints the help text
# and returns 1.
omawsl_release_bump() {
  local title=$1
  local series='^\[[0-9]+[a-z]?/[0-9]+\] '
  local re="^(${OMAWSL_RELEASE_TYPES})(\\([a-z0-9-]+\\))?(!)?: [^ ]"
  if [[ $title =~ $series ]]; then
    title=${title:${#BASH_REMATCH[0]}}
  fi
  if ! [[ $title =~ $re ]]; then
    echo "$OMAWSL_RELEASE_HELP"
    return 1
  fi
  if [[ -n ${BASH_REMATCH[3]} ]]; then
    echo major
    return 0
  fi
  case ${BASH_REMATCH[1]} in
    feat) echo minor ;;
    fix | perf | revert) echo patch ;;
    *) echo none ;;
  esac
}

# omawsl_release_next <tag> <major|minor|patch>
# Prints the tag after <tag>, e.g. v1.2.3 minor -> v1.3.0.
omawsl_release_next() {
  local re='^v([0-9]+)\.([0-9]+)\.([0-9]+)$' major minor patch
  [[ $1 =~ $re ]] || { echo "Not a vX.Y.Z tag: $1" >&2; return 1; }
  major=${BASH_REMATCH[1]} minor=${BASH_REMATCH[2]} patch=${BASH_REMATCH[3]}
  case $2 in
    major) major=$((major + 1)) minor=0 patch=0 ;;
    minor) minor=$((minor + 1)) patch=0 ;;
    patch) patch=$((patch + 1)) ;;
    *) echo "Not a bump: $2" >&2; return 1 ;;
  esac
  echo "v$major.$minor.$patch"
}

# omawsl_release_notes <body>
# Prints the text under the PR body's "## Release notes" heading (any
# case), up to the next "## " heading; "### " sub-headings stay in. Strips
# CR first (GitHub's web editor saves CRLF) and HTML comments (the
# template's writing hint lives in one; an unclosed one drops everything
# after it, which GitHub would hide anyway), then the blank lines around
# the text. Prints nothing if there's no such section or it's empty.
omawsl_release_notes() {
  printf '%s\n' "$1" |
    perl -0pe 's/\r//g; s/<!--.*?-->//gs; s/<!--.*//s' |
    awk '
      /^## / {
        h = tolower($0); sub(/[ \t]+$/, "", h)
        if (in_section) exit
        if (h == "## release notes") in_section = 1
        next
      }
      !in_section { next }
      /^[ \t]*$/ { if (started) blanks++; next }
      {
        while (blanks > 0) { print ""; blanks-- }
        started = 1
        print
      }
    '
}

# omawsl_release_check <title> <body>
# The pr-title check: the title has a known type, and a PR whose merge
# makes a release says what changed in "## Release notes".
omawsl_release_check() {
  local bump
  if ! bump=$(omawsl_release_bump "$1"); then
    echo "FAIL: $bump"
    return 1
  fi
  if [[ $bump == none ]]; then
    echo "OK: merging makes no release."
    return 0
  fi
  if [[ -z $(omawsl_release_notes "$2") ]]; then
    echo "FAIL: merging makes a $bump release, so the PR needs a '## Release notes' section saying what changed for users."
    return 1
  fi
  echo "OK: merging makes a $bump release."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  omawsl_release_check "${PR_TITLE:-}" "${PR_BODY:-}"
fi
