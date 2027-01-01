#!/usr/bin/env bash
# The pieces a person reviews (P52, D256). A piece is the tickets with the same
# "**Piece:** n"; it must stay small enough to read. No model.
#
# Usage: scripts/factory/pieces.sh plan  <mission>            the tickets as planned: a table, and a
#                                                             VIOLATION line per fault (exit 1)
#        scripts/factory/pieces.sh built <mission> <ticket>   after an integration: measures the real
#                                                             code; regroups a piece that grew too big
#        scripts/factory/pieces.sh over  <mission>            the pieces over the limit that no person
#                                                             accepted: piece, lines, ticket (TSV)
#        scripts/factory/pieces.sh sizes <mission>            piece, lines (TSV)
#        scripts/factory/pieces.sh members <mission>          piece, ticket (TSV)
#
# Lines are added plus removed, tests included, without the mission's record,
# lockfiles and generated files (FACTORY_GENERATED_RE, or marked generated in
# .gitattributes). The limit is FACTORY_REVIEW_MAX_LINES (400; 0 is no limit). A
# plan keeps to it; real code may go a fifth over (D259).
# A ticket without the field is in the last piece. With no field at all, the
# mission is one piece: its PR.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

usage="usage: pieces.sh <plan|built|over|sizes|members> <mission> [ticket]"
cmd="${1:?$usage}"; feature="${2:?$usage}"
dir="$(mission_dir "$feature")"
shopt -s nullglob
limit="$(review_limit)"
[[ "$limit" =~ ^[0-9]+$ ]] || die "FACTORY_REVIEW_MAX_LINES must be a number of lines: $limit"
stop="$(review_stop)"
LOCK_RE='(^|/)(package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-lock\.yaml|bun\.lockb?|poetry\.lock|uv\.lock|Pipfile\.lock|Cargo\.lock|go\.sum|composer\.lock|Gemfile\.lock)$'

number() { sed -n "s/^\*\*$2:\*\*[^0-9]*\([0-9][0-9]*\).*/\1/p" "$1" | head -1; }
declare -A PIECE=()          # ticket name → its piece
names=(); top=0
load_tickets() {
  local t name p
  PIECE=(); names=(); top=0
  for t in "$dir"/issues/*.md; do
    name="$(ticket_name "$t")"; names+=("$name"); p="$(number "$t" Piece)"; PIECE[$name]="${p:+$((10#$p))}"
    [ -z "$p" ] || [ "$((10#$p))" -le "$top" ] || top="$((10#$p))"
  done
  [ "$top" -gt 0 ] || top=1
  for name in "${names[@]}"; do PIECE[$name]="${PIECE[$name]:-$top}"; done
}
accepted() {                 # <piece>: a person took one of its tickets as it is
  local name
  for name in "${names[@]}"; do
    [ "${PIECE[$name]}" != "$1" ] || ! size_accepted "$feature" "$name" >/dev/null || return 0
  done
  return 1
}

# --- the real code --------------------------------------------------------------
root="$(git rev-parse --show-toplevel)"; pre="$(git rev-parse --show-prefix)"
only=("${pre:-.}" ":(exclude)${pre}${FACTORY_DIR}")
count() {                    # <tree> <tree>: changed lines a person reads
  local rows; rows="$(git -C "$root" diff --numstat --no-renames "$1" "$2" -- "${only[@]}" | grep -v $'^-\t' \
    | LOCK_RE="$LOCK_RE" GEN_RE="${FACTORY_GENERATED_RE:-}" awk -F'\t' '$3 !~ ENVIRON["LOCK_RE"] && (ENVIRON["GEN_RE"] == "" || $3 !~ ENVIRON["GEN_RE"])' || true)"
  [ -n "$rows" ] || { echo 0; return 0; }
  awk -F'\t' 'NR == FNR { if (sub(/: (linguist|gitlab)-generated: (set|true)$/, "")) skip[$0] = 1; next }
    !($3 in skip) { n += $1 + $2 } END { print n + 0 }' \
    <(cut -f3 <<<"$rows" | git -C "$root" check-attr --stdin linguist-generated gitlab-generated) - <<<"$rows"
}

# A ticket's commits still in force, oldest first.
live() {
  local gone; gone="$(git log --format=%B "$(mission_base "$feature")..HEAD" | sed -n 's/^This reverts commit \([0-9a-f]\{40\}\).*/\1/p')"
  ticket_commits "$feature" "$1" HEAD | { grep -vxF "${gone:-none}" || true; }
}

# Each piece's own change, as its PR would show it: the ticket commits are laid
# on the mission's base piece by piece, in an index of their own, so a line that
# a second round rewrites counts once. The checkout is never touched.
# ponytail: a commit that doesn't apply in that order counts its own lines,
# which can only make the piece look bigger.
sizes() {
  local base idx p c name prev tree n extra
  local -A owner=()
  base="$(mission_base "$feature")"; idx="$(mktemp -u)"
  for name in "${names[@]}"; do
    while read -r c; do [ -z "$c" ] || owner[$c]="$name"; done < <(live "$name")
  done
  ix() { GIT_INDEX_FILE="$idx" git -C "$root" "$@"; }
  ix read-tree "$base"; prev="$(ix write-tree)"
  for p in $(printf '%s\n' "${PIECE[@]}" | sort -nu); do
    extra=0
    for c in $(git rev-list --reverse "$base..HEAD"); do
      name="${owner[$c]:-}"
      [ -n "$name" ] && [ "${PIECE[$name]}" = "$p" ] || continue
      tree="$(ix write-tree)"
      if ! git -C "$root" diff --binary --full-index "$c^" "$c" -- "${only[@]}" | ix apply --cached --3way --allow-empty - 2>/dev/null; then
        ix read-tree "$tree"; extra=$((extra + $(count "$c^" "$c")))
      fi
    done
    tree="$(ix write-tree)"; n="$(count "$prev" "$tree")"; prev="$tree"
    printf '%s\t%s\n' "$p" "$((n + extra))"
  done
  rm -f "$idx"
}
over() {
  local p n name big most k
  while IFS=$'\t' read -r p n; do
    [ "$n" -gt "$stop" ] && ! accepted "$p" || continue
    # the ticket to accept or split: the one that changed most
    big=""; most=-1
    for name in "${names[@]}"; do
      [ "${PIECE[$name]}" = "$p" ] && [ -n "$(ticket_marker "$feature" "$name")" ] || continue
      k=0; while read -r c; do [ -z "$c" ] || k=$((k + $(count "$c^" "$c"))); done < <(live "$name")
      if [ "$k" -gt "$most" ]; then most="$k"; big="$name"; fi
    done
    [ -z "$big" ] || printf '%s\t%s\t%s\n' "$p" "$n" "$big"
  done < <(sizes)
}

# The ticket that took its piece over the limit starts a piece of its own, with
# the tickets of that piece not built yet; the later pieces move up by one.
set_piece() {                # <ticket> <n>
  local f="$dir/issues/$1.md" tmp; tmp="$(mktemp)"
  awk -v line="**Piece:** $2" '/^\*\*Piece:\*\*/ { if (!done) print line; done = 1; next }
    { print } /^# / && !done && !has { print line; done = 1 }' has="$(grep -c '^\*\*Piece:\*\*' "$f" || true)" "$f" > "$tmp"
  cat "$tmp" > "$f"; rm -f "$tmp"
}
regroup() {                  # <ticket>; 1 when it can't help
  local ticket="$1" p="${PIECE[$1]}" name q others=0
  [[ "$ticket" != *-fix-* ]] || return 1                       # a fix belongs with the code it repairs
  # a later round: other tickets may already build on it
  [ "$(git log --format=%s --grep='^Factory-Script: integrate$' "$(mission_base "$feature")..HEAD" | grep -cE "^[a-z]+\($feature\): $ticket\$")" = 1 ] || return 1
  for name in "${names[@]}"; do
    [ "$name" != "$ticket" ] && [ "${PIECE[$name]}" = "$p" ] && [ -n "$(ticket_marker "$feature" "$name")" ] && others=1
  done
  [ "$others" = 1 ] || return 1
  for name in "${names[@]}"; do
    q="${PIECE[$name]}"
    if [ "$q" -gt "$p" ] || [ "$name" = "$ticket" ] || { [ "$q" = "$p" ] && [ -z "$(ticket_marker "$feature" "$name")" ]; }; then q=$((q + 1)); fi
    set_piece "$name" "$q"
  done
}

load_tickets
case "$cmd" in
  sizes) sizes ;;
  members) for name in "${names[@]}"; do printf '%s\t%s\n' "${PIECE[$name]}" "$name"; done | sort -n -s -k1,1 ;;
  over)  [ "$limit" = 0 ] || over ;;

  plan)
    bad=0; blank=""; out=""
    for p in $(printf '%s\n' "${PIECE[@]}" | sort -nu); do
      sum=0; list=""
      for name in "${names[@]}"; do
        [ "${PIECE[$name]}" = "$p" ] || continue
        list+="${list:+, }$name"; [[ "$name" != *-fix-* ]] || continue
        n="$(number "$dir/issues/$name.md" Lines)"; if [ -n "$n" ]; then sum=$((sum + 10#$n)); else blank+="${blank:+, }$name"; fi
      done
      out+="$(printf '  %-6s %-6s %s' "$p" "~$sum" "$list")"$'\n'
      if [ "$limit" != 0 ] && [ "$sum" -gt "$limit" ] && ! accepted "$p"; then
        echo "VIOLATION  piece $p: about $sum changed lines, and a person reviews at most $limit (FACTORY_REVIEW_MAX_LINES): split it ($list), or a person takes it as it is: /factory-accept-size $feature ${list%%,*} \"<why>\""; bad=1
      fi
    done
    for name in "${names[@]}"; do
      for b in $(ticket_blockers "$dir/issues/$name.md"); do
        for other in "${names[@]}"; do
          [ "$(ticket_num "$other")" = "$b" ] && [ "${PIECE[$other]}" -gt "${PIECE[$name]}" ] || continue
          echo "VIOLATION  $name (piece ${PIECE[$name]}) is blocked by $other, which comes later (piece ${PIECE[$other]}): a piece builds only on the ones before it"; bad=1
        done
      done
    done
    [ -z "$blank" ] || echo "NOTE  no expected size (\`**Lines:**\`): $blank; only the real code will be measured"
    printf '\nPieces a person reviews (expected lines, limit %s)\n%s' "$limit" "$out"
    exit "$bad" ;;

  built)
    ticket="${3:?$usage}"; [ "$limit" != 0 ] || exit 0
    flag="$dir/state/too-big"; mkdir -p "$dir/state"; changed=""
    found="$(over)"
    if [ -n "$found" ] && grep -q "^${PIECE[$ticket]}"$'\t' <<<"$found" && regroup "$ticket"; then
      decision_log "$feature" "$ticket" regroup "Piece $(cut -f1,2 <<<"$found" | head -1 | sed 's/\t/ has /') changed lines, limit $limit, at most $stop" \
        "$ticket starts a piece of its own; later pieces move up by one" mission "factory (D256)"
      echo "  - over $stop lines: $ticket starts a new piece, so each stays small enough to review"
      load_tickets; found="$(over)"; changed=1
    fi
    if [ -n "$found" ]; then
      changed=1; printf '%s\n' "$found" > "$flag"
      awk -F'\t' -v l="$stop" '{ printf "  ! piece %s has %s changed lines, over the %s a person reviews at most: a person decides (%s)\n", $1, $2, l, $3 }' "$flag"
    elif [ -f "$flag" ]; then rm -f "$flag"; changed=1; fi
    # the ticket's own commit stays the last one when there is nothing to record
    [ -z "$changed" ] || bash "$here/checkpoint.sh" "$feature" >/dev/null ;;
  *) die "$usage" ;;
esac
