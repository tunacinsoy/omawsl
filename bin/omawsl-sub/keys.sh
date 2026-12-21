#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${OMAWSL_ROOT_DIR:-}" ]]; then
  _d="${BASH_SOURCE[0]%/*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d="."
  OMAWSL_ROOT_DIR="$(cd "$_d/../.." && pwd)"; unset _d
fi
# shellcheck source=../../install/lib.sh
source "$OMAWSL_ROOT_DIR/install/lib.sh"

omawsl_keys_show() {
  if command -v batcat &>/dev/null; then
    batcat --style=plain --language=markdown
  else
    cat
  fi
}

_omawsl_keys_sections() {
  local doc="$1" line
  local -n _dest="$2"
  _dest=()
  while IFS= read -r line; do
    [[ "$line" == "## "* ]] && _dest+=("${line#\#\# }")
  done < "$doc"
  # The loop's status is its last `[[ ]]`, false for a non-heading last line;
  # without this, callers under `set -e` exit silently.
  return 0
}

omawsl_keys_command() {
  local doc="$OMAWSL_ROOT_DIR/docs/keys.md"
  local want="${1:-}"
  local -a sections=()

  if [[ -z "$want" ]]; then
    _omawsl_keys_sections "$doc" sections
    want="$(gum choose --header "Which keys?" "${sections[@]}")" || want=""
    [[ -n "$want" ]] || return 0
  fi

  local out
  out="$(awk -v want="$want" '
    function words(s) { s = tolower(s); gsub(/[^a-z0-9]+/, " ", s); gsub(/^ +| +$/, "", s); return " " s " " }
    BEGIN { want = words(want) }
    /^## / { show = index(words(substr($0, 4)), want) > 0 }
    show' "$doc")"

  if [[ -z "$out" ]]; then
    echo "omawsl: unknown section '$want' - try one of:" >&2
    ((${#sections[@]})) || _omawsl_keys_sections "$doc" sections
    printf '  %s\n' "${sections[@]}" >&2
    return 1
  fi

  printf '%s\n' "$out" | omawsl_keys_show
}
