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

omawsl_keys_command() {
  local doc="$OMAWSL_ROOT_DIR/docs/keys.md"
  local want="${1:-}"

  if [[ -z "$want" ]]; then
    local -a sections=()
    local line
    while IFS= read -r line; do
      [[ "$line" == "## "* ]] && sections+=("${line#\#\# }")
    done < "$doc"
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
    local line
    while IFS= read -r line; do
      [[ "$line" == "## "* ]] && printf '  %s\n' "${line#\#\# }" >&2
    done < "$doc"
    return 1
  fi

  printf '%s\n' "$out" | omawsl_keys_show
}
