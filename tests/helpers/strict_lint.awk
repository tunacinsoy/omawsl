# strict_lint.awk FILE... - reports functions that can exit silently under
# `set -e` (issue #69). Prints "FILE:LINE NAME" (LINE = the function's
# opening line) for each function whose last statement is an `&&` list of
# separate commands, or is a while/for/until loop whose body's last command
# is one: when the first command is false, that's the function's status.
#
# Not hits: `&&` inside [[ ]], (( )) or quotes; endings with a later `||`;
# if/case branches (out of scope). Opt-out: `# predicate` on the opening
# line or the line just above it. A file whose top-level `set -<opts>`
# lacks `e` is skipped: there, a non-zero status can't stop the script.
#
# Heuristic, built on this repo's layout: `name() {` opens a function at
# the start of a line and `}` alone at column 0 closes it. Exits 0.

# clean(s): s with quoted text, comments, [[ ]] and (( )) removed, trimmed.
function clean(s,    out, i, n, c, q, prev) {
  out = ""; q = ""; n = length(s); prev = " "
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1)
    if (q == "'") { if (c == "'") q = ""; continue }
    if (q == "\"") {
      if (c == "\\") { i++; continue }
      if (c == "\"") q = ""
      continue
    }
    if (c == "\\") {
      if (i == n) { out = out c; break }  # a line continuation: keep it
      i++; prev = "x"; continue
    }
    if (c == "'" || c == "\"") { q = c; out = out "Q"; prev = c; continue }
    if (c == "#" && prev ~ /[ \t;]/) break
    out = out c; prev = c
  }
  out = strip_pair(out, "[[", "]]")
  out = strip_pair(out, "((", "))")
  sub(/^[ \t]+/, "", out); sub(/[ \t]+$/, "", out)
  return out
}

# strip_pair(s, op, cl): each op...cl span replaced by "T".
function strip_pair(s, op, cl,    a, b, rest) {
  while ((a = index(s, op)) > 0) {
    rest = substr(s, a + length(op))
    b = index(rest, cl)
    if (b == 0) break
    s = substr(s, 1, a - 1) "T" substr(rest, b + length(cl))
  }
  return s
}

# last_and_after_or(s): 1 when s's last `&&` comes after its last `||`.
function last_and_after_or(s,    t, ia, io, p) {
  ia = 0; io = 0; t = s
  while ((p = index(t, "&&")) > 0) { ia += p; t = substr(t, p + 2); ia += 1 }
  t = s
  while ((p = index(t, "||")) > 0) { io += p; t = substr(t, p + 2); io += 1 }
  return ia > 0 && ia > io
}

# is_hit(stmt): the statement (after unwrapping loops) is an && list.
function is_hit(s) {
  while (s ~ /^LOOP:/) s = substr(s, 6)
  return last_and_after_or(s)
}

# last_segment(s): the text after the last `;` that has something in it.
function last_segment(s,    n, parts, i, seg) {
  n = split(s, parts, ";")
  for (i = n; i >= 1; i--) {
    seg = parts[i]; sub(/^[ \t]+/, "", seg); sub(/[ \t]+$/, "", seg)
    if (seg != "") return seg
  }
  return ""
}

function report() {
  if (!optout && is_hit(last)) print FILENAME ":" fline " " fname
}

FNR == 1 { skip = 0; infn = 0; heredoc = ""; prevraw = "" }

skip { next }

# A here-document body is data, not code: skip to its terminator.
heredoc != "" {
  t = $0; sub(/^[ \t]+/, "", t)
  if (t == heredoc) heredoc = ""
  prevraw = $0; next
}

!infn && /^set -[a-zA-Z]+/ {
  opts = $2; sub(/^-/, "", opts)
  if (opts !~ /e/) { skip = 1; next }
}

!infn && /^[ \t]*[A-Za-z_][A-Za-z0-9_]*\(\)[ \t]*\{/ {
  fname = $0; sub(/^[ \t]*/, "", fname); sub(/\(\).*/, "", fname)
  fline = FNR
  optout = ($0 ~ /#[ \t]*predicate/ || prevraw ~ /^[ \t]*#[ \t]*predicate/)
  body = $0; sub(/^[^{]*\{/, "", body)
  c = clean(body)
  if (c ~ /\}$/) {
    # One-line function: `name() { ...; }`.
    sub(/\}$/, "", c)
    last = last_segment(c)
    report()
  } else {
    infn = 1; last = ""; pending = ""
  }
  prevraw = $0; next
}

infn && /^\}/ {
  if (pending != "") last = pending
  report()
  infn = 0; prevraw = $0; next
}

infn {
  c = clean($0)
  # A here-document starts here when `<<` survives clean() (so it isn't in
  # quotes or (( ))) and isn't `<<<`. The delimiter is read from the raw
  # line, since clean() replaced a quoted one with Q.
  if (c ~ /<<-?[ \t]*(Q|[A-Za-z0-9_])/ && c !~ /<<</) {
    heredoc = $0; sub(/^[^<]*<<-?[ \t]*['"]?/, "", heredoc); sub(/[^A-Za-z0-9_-].*/, "", heredoc)
  }
  if (c == "") { prevraw = $0; next }

  stmt = (pending != "" ? pending " " : "") c
  if (c ~ /(&&|\|\||\||\\)$/) { pending = stmt; prevraw = $0; next }
  pending = ""

  if (stmt ~ /^done([ \t;<>|&)]|$)/) {
    last = "LOOP:" last
  } else if (stmt ~ /^(for|while|until)[ \t].*[; \t]do[ \t].*[; \t]done([ \t;<>|&)]|$)/) {
    # One-line loop: `for x in ...; do body; done`.
    inner = stmt; sub(/[; \t]done([ \t;<>|&)].*)?$/, "", inner); sub(/^.*[; \t]do[ \t]/, "", inner)
    last = "LOOP:" last_segment(inner)
  } else if (stmt ~ /;;$/) {
    last = ";;"
  } else {
    last = last_segment(stmt)
  }
  prevraw = $0
}

# Any other top-level line: remember it for the next opening line's opt-out.
!infn { prevraw = $0 }
