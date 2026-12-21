#!/usr/bin/env bats

# bats `run` turns `set -e` off, so a function that returns non-zero by
# accident still passes its tests while the real CLI (`set -euo pipefail`)
# exits silently - #68's `omawsl keys`. The pattern: a function whose last
# statement is `test && action`, alone or as the last command of a loop
# that ends the function; when the test is false, that's the function's
# status. tests/helpers/strict_lint.awk finds it. The fix is an `if`, a
# trailing `return 0`, or `# predicate` when returning the test is the
# function's job.

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

# lint_snippet <text> - the scanner's report for <text> as a file.
lint_snippet() {
  printf '%s\n' "$1" > "$BATS_TEST_TMPDIR/snippet.sh"
  awk -f "$REPO_ROOT/tests/helpers/strict_lint.awk" "$BATS_TEST_TMPDIR/snippet.sh"
}

flagged() { [[ "$output" =~ ^.*/snippet\.sh:[0-9]+\ f$ ]] || { echo "not flagged: $output"; return 1; }; }
clean() { [ -z "$output" ] || { echo "flagged: $output"; return 1; }; }

# --- flagged ---------------------------------------------------------------

@test "a function ending in [[ test ]] && action is flagged" {
  run lint_snippet $'f() {\n  [[ -n "$x" ]] && echo hi\n}'
  flagged
}

@test "a function ending in cmd && other is flagged" {
  run lint_snippet $'f() {\n  cmd && other\n}'
  flagged
}

@test "a function ending in (( test )) && action is flagged" {
  run lint_snippet $'f() {\n  (( a > b )) && printf x\n}'
  flagged
}

@test "a function ending in a while loop whose body ends in && is flagged (the #68 shape)" {
  run lint_snippet $'f() {\n  local line\n  while IFS= read -r line; do\n    [[ "$line" == "## "* ]] && arr+=(x)\n  done < "$doc"\n}'
  flagged
}

@test "a loop closed by done < <(cmd) is recognised" {
  run lint_snippet $'f() {\n  while read -r ts; do\n    [[ -n "$ts" ]] || continue\n    (( ts > last )) && printf "%s\\n" "$ts"\n  done < <(list)\n}'
  flagged
}

@test "a loop closed by done <<< \"\$x\" is recognised" {
  run lint_snippet $'f() {\n  while read -r a; do\n    [[ $a == x ]] && echo hit\n  done <<< "$x"\n}'
  flagged
}

@test "a for loop whose body ends in && is flagged" {
  run lint_snippet $'f() {\n  for a in "$@"; do\n    [[ $a == x ]] && echo hit\n  done\n}'
  flagged
}

@test "a two-line && chain as the last statement is flagged" {
  run lint_snippet $'f() {\n  [[ -n "$x" ]] &&\n    echo hi\n}'
  flagged
}

@test "a one-line function ending in && is flagged" {
  run lint_snippet 'f() { a && b; }'
  flagged
}

@test "a file with set -euo pipefail is checked" {
  run lint_snippet $'#!/usr/bin/env bash\nset -euo pipefail\nf() {\n  a && b\n}'
  flagged
}

@test "a hit is reported as file:opening-line name" {
  run lint_snippet $'# comment\n\nf() {\n  a && b\n}'
  [ "$output" = "$BATS_TEST_TMPDIR/snippet.sh:3 f" ]
}

# --- not flagged -----------------------------------------------------------

@test "an && ending followed by return 0 is fine" {
  run lint_snippet $'f() {\n  a && b\n  return 0\n}'
  clean
}

@test "an && ending followed by true is fine" {
  run lint_snippet $'f() {\n  a && b\n  true\n}'
  clean
}

@test "a loop followed by return 0 is fine" {
  run lint_snippet $'f() {\n  for a in "$@"; do\n    [[ $a == x ]] && echo hit\n  done\n  return 0\n}'
  clean
}

@test "the if form is fine" {
  run lint_snippet $'f() {\n  if [[ -n "$x" ]]; then\n    echo hi\n  fi\n}'
  clean
}

@test "an || fallback ending is fine" {
  run lint_snippet $'f() {\n  cmd || echo fallback\n}'
  clean
}

@test "a bare [[ a && b ]] is a deliberate predicate, not a hit" {
  run lint_snippet $'f() {\n  [[ -n "$a" && -n "$b" ]]\n}'
  clean
}

@test "a bare (( a && b )) is a deliberate predicate, not a hit" {
  run lint_snippet $'f() {\n  (( a && b ))\n}'
  clean
}

@test "&& inside a quoted string is not a hit" {
  run lint_snippet $'f() {\n  echo "a && b"\n}'
  clean
}

@test "&& inside single quotes is not a hit" {
  run lint_snippet $'f() {\n  echo \'a && b\'\n}'
  clean
}

@test "# predicate on the line above opts out" {
  run lint_snippet $'# predicate\nf() {\n  a && b\n}'
  clean
}

@test "# predicate on the opening line opts out" {
  run lint_snippet $'f() { # predicate\n  a && b\n}'
  clean
}

@test "an && in the last case arm is out of scope" {
  run lint_snippet $'f() {\n  case "$1" in\n    x) a && b ;;\n  esac\n}'
  clean
}

@test "an && statement that isn't last is fine" {
  run lint_snippet $'f() {\n  a && b\n  echo done\n}'
  clean
}

@test "a file that sets options without -e is skipped" {
  run lint_snippet $'#!/usr/bin/env bash\nset -uo pipefail\nf() {\n  a && b\n}'
  clean
}

@test "a trailing comment after the last statement doesn't hide it" {
  run lint_snippet $'f() {\n  a && b # why\n}'
  flagged
}

@test "a trailing comment line after the last statement doesn't hide it" {
  run lint_snippet $'f() {\n  a && b\n  # done\n}'
  flagged
}

@test "an && ending followed by ; return 0 on the same line is fine" {
  run lint_snippet $'f() {\n  a && b; return 0\n}'
  clean
}

@test "an && ending after another statement on the same line is flagged" {
  run lint_snippet $'f() {\n  echo x; a && b\n}'
  flagged
}

@test "a one-line if as the last statement is fine" {
  run lint_snippet $'f() {\n  if [[ -n "$x" ]] && y; then z; fi\n}'
  clean
}

@test "an && ending continued with a backslash is flagged" {
  run lint_snippet $'f() {\n  [[ -n "$x" ]] && gum style \\\n    --bold hi\n}'
  flagged
}

@test "a heredoc body can't close the function early" {
  run lint_snippet $'f() {\n  cat <<EOF\n}\ng() {\nEOF\n  a && b\n}'
  flagged
}

@test "an && line inside a heredoc body is data, not the last statement" {
  run lint_snippet $'f() {\n  cat <<EOF\nx && y\nEOF\n}'
  clean
}

@test "a heredoc delimiter with digits ends where it should" {
  run lint_snippet $'g() {\n  cat <<EOF2\ntext\nEOF2\n}\nf() {\n  a && b\n}'
  flagged
}

@test "a << shift inside (( )) isn't taken for a heredoc" {
  run lint_snippet $'g() {\n  echo $(( 1 << n ))\n}\nf() {\n  a && b\n}'
  flagged
}

# --- the repo --------------------------------------------------------------

@test "no function in boot.sh, install.sh, bin/ install/ uninstall/ themes/ migrations/ ends in an accidental && (fix: if, return 0, or # predicate)" {
  local -a files=()
  local f
  while IFS= read -r f; do
    case "$f" in
      *.sh) files+=("$f") ;;
      *) [[ "$(head -1 "$f")" == "#!"*bash* ]] && files+=("$f") ;;
    esac
  done < <(find "$REPO_ROOT"/{bin,install,uninstall,themes,migrations} -type f | sort; printf '%s\n' "$REPO_ROOT/boot.sh" "$REPO_ROOT/install.sh")
  [ "${#files[@]}" -gt 40 ]
  run awk -f "$REPO_ROOT/tests/helpers/strict_lint.awk" "${files[@]}"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; return 1; }
}
