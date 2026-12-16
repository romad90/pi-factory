#!/usr/bin/env bash
# Puts a ticket back to "never built" (D63): removes its code verdict, the
# verdict's round copies (.rN) and its integration marker, logs the reset in
# decisions.tsv and commits, so next.sh rebuilds it from round 1. Code
# already integrated stays in git, and the reset says so.
#
# --revert (E103, E104): the ticket's integrated code goes too. Each of its
# integrate commits on the mission branch not reverted yet is reverted in one
# commit, then the ticket is reset. For a round whose patch must hold that
# code again: a contract amended to allow a test of a change already
# integrated, where a patch of the test alone fails test-on-base and the map.
# Also after a plain reset: the integrate commits are found in git, not in
# the marker.
#
# --review (F4, D118): the ticket's integrated code stands and only its
# review must run again (a contract amended after the review, a FAIL no patch
# can change). The verdict is set aside in state/, its round copies kept as
# history, an open question about the ticket closed; next.sh then sends the
# ticket to review, not to build. Refused for a ticket that isn't integrated.
#
# Usage: scripts/factory/reset-ticket.sh <mission> <ticket> [reason]
#        scripts/factory/reset-ticket.sh <mission> <ticket> --revert "<why>"
#        scripts/factory/reset-ticket.sh <mission> <ticket> --review "<why>"
#        scripts/factory/reset-ticket.sh <mission> <ticket> --review --stdin < why
# --stdin reads the reason verbatim, newlines become spaces (as human.sh does).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

usage="usage: reset-ticket.sh <mission> <ticket> [reason] | <mission> <ticket> --review|--revert \"<why>\""
feature="${1:?$usage}"
require_mission "$feature"
note_hand_edits "$feature"
ticket="${2:?$usage}"
ticket="${ticket%.md}"
dir="$(mission_dir "$feature")"
[ -f "$dir/issues/$ticket.md" ] || die "unknown ticket $ticket in $dir/issues"
shopt -s nullglob

if [ "${3:-}" = "--review" ]; then
  if [ "${4:-}" = --stdin ]; then why="$(tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//')"; else why="${4:-}"; fi
  [ -n "$why" ] || die "--review needs a reason: what changed since the review"
  [ -n "$(ticket_marker "$feature" "$ticket")" ] || die "$ticket isn't integrated: there is nothing to review again (reset-ticket.sh $feature $ticket rebuilds it)"
  v="$dir/verdicts/$ticket-code.md"
  # D158: a verdict set aside as not run leaves no verdict, but its stuck
  # marker still escalates the ticket: clear that too.
  [ -f "$v" ] || [ -f "$dir/state/$ticket.stuck" ] || [ -f "$dir/state/$ticket.not-run" ] \
    || { echo "No verdict for $ticket: next.sh already sends it to review."; exit 0; }
  mkdir -p "$dir/state"
  if [ ! -f "$v" ]; then :
  elif git ls-files --error-unmatch -- "$v" >/dev/null 2>&1; then git mv -f -- "$v" "$dir/state/$ticket.superseded-verdict.md"; else mv -f -- "$v" "$dir/state/$ticket.superseded-verdict.md"; fi
  rm -f "$dir/state/$ticket.stuck" "$dir/state/$ticket.not-run" "$dir/state/$ticket.sent-back"
  if [ -f "$dir/state/$ticket.asked" ]; then git rm -q --ignore-unmatch -- "$dir/state/$ticket.asked"; rm -f -- "$dir/state/$ticket.asked"; fi
  q="$dir/state/open-question.md"
  if [ -f "$q" ] && grep -q "^\*\*Ticket:\*\* $ticket\$" "$q"; then
    if git ls-files --error-unmatch -- "$q" >/dev/null 2>&1; then git rm -q -- "$q"; else rm -f -- "$q"; fi
  fi
  # FACTORY_DECISION_WHO: next.sh, when it sends a ticket back by itself after an amendment.
  decision_log "$feature" "$ticket" rereview "review the integrated ticket again, no rebuild" "$why" ticket "${FACTORY_DECISION_WHO:-}"
  git add -A -- "$dir"
  git commit -q -m "chore($feature): review $ticket again" -m "Factory-Script: reset-ticket" -- "$dir"
  echo "$ticket goes back to review, its integration kept: $(git rev-parse --short HEAD). The old verdict is in state/$ticket.superseded-verdict.md."
  exit 0
fi

# The ticket's integrate commits since the mission began that no later commit
# reverts, newest first (integrate.sh: subject "<type>(<mission>): <ticket>",
# trailer "Factory-Script: integrate").
integrations() {
  local base h s
  base="$(mission_base "$feature")"
  while IFS=$'\t' read -r h s; do
    [ -n "$h" ] || continue
    [[ "$s" =~ ^[a-z]+\("$feature"\):\ "$ticket"$ ]] || continue
    [ -z "$(git log --format=%H -F --grep="This reverts commit $h" "$base..HEAD")" ] || continue
    echo "$h"
  done < <(git log --format='%H%x09%s' -F --grep='Factory-Script: integrate' "$base..HEAD")
}

kind=reset; question="reset the ticket to round 1"; reason="${3:-reset by hand}"
if [ "${3:-}" = "--revert" ]; then
  reason="${4:-}"
  [ -n "$reason" ] || die "--revert needs a reason: why the integrated code must go"
  mapfile -t revs < <(integrations)
  if [ "${#revs[@]}" -eq 0 ]; then echo "$ticket: nothing integrated to revert on $(git rev-parse --abbrev-ref HEAD)."; exit 1; fi
  for h in "${revs[@]}"; do
    git revert --no-commit "$h" >/dev/null 2>&1 || { git revert --abort >/dev/null 2>&1 || true; die "reverting $(git rev-parse --short "$h") conflicts with a later commit: revert it by hand"; }
  done
  body="$(for h in "${revs[@]}"; do echo "This reverts commit $h."; done)"
  git commit -q -m "revert($feature): take back $ticket so its next round holds its code" -m "$reason" -m "$body" -m "Factory-Script: reset-ticket"
  echo "  - reverted $(for h in "${revs[@]}"; do git rev-parse --short "$h"; done | paste -sd' ' -): $(git rev-parse --short HEAD)"
  question="reset the ticket to round 1, its integrated code reverted"
fi

files=("$dir/verdicts/$ticket-code.md" "$dir/verdicts/$ticket-code".r*.md "$dir/state/$ticket.integrated"
       "$dir/state/$ticket.stuck" "$dir/state/$ticket.signature" "$dir/state/$ticket.stale-verdict.md")
removed=0
for f in "${files[@]}"; do
  [ -e "$f" ] || continue
  if git ls-files --error-unmatch -- "$f" >/dev/null 2>&1; then git rm -q -- "$f"; else rm -f -- "$f"; fi
  echo "  - removed $f"; removed=$((removed + 1))
done
kept="$(integrations | while read -r h; do git rev-parse --short "$h"; done | paste -sd' ' -)"
note() {
  [ -z "$kept" ] || echo "  ! $ticket's integrated code stays ($kept): the next round's patch cannot hold it again. To take it back too: scripts/factory/reset-ticket.sh $feature $ticket --revert \"<why>\""
}
[ "$removed" -gt 0 ] || [ "$question" != "reset the ticket to round 1" ] || { echo "Nothing to reset for $ticket."; note; exit 0; }

decision_log "$feature" "$ticket" "$kind" "$question" "$reason"
git add -- "$dir"
git commit -q -m "chore($feature): reset $ticket" -m "Factory-Script: reset-ticket" -- "$dir"
echo "Reset $ticket ($removed files): $(git rev-parse --short HEAD). Next build starts at round 1."
note
