#!/usr/bin/env bash
# The review limit (P52, D256): the plan's pieces, the real code after each
# integration, and what a person decides. No model, no network.
# Usage: bash tests/pieces.test.sh   (needs bash 4.3 or later, git, node)
set -euo pipefail
root="$(cd -P "$(dirname "$0")/.." && pwd)"; s="$root/scripts/factory"
work="$(mktemp -d)"; work="$(cd -P "$work" && pwd)"; trap 'rm -rf "$work"' EXIT
n=0; bad=0
t() { n=$((n + 1)); printf '  ✓ %s\n' "$1"; }
fail() { bad=$((bad + 1)); printf '  ✗ %s\n%s\n' "$1" "${2:-}" | sed '2,$s/^/      /'; }
export HOME="$work/home" TMPDIR="$work/tmp" GIT_CONFIG_GLOBAL="$work/gitconfig" GIT_CONFIG_NOSYSTEM=1
export FACTORY_NOTIFY=0 FACTORY_MISSION_BRANCHES=0 FACTORY_COLLECT_WAIT=0
unset FACTORY_REVIEW_MAX_LINES FACTORY_GENERATED_RE FACTORY_SANDBOX
mkdir -p "$HOME" "$TMPDIR"; printf '[user]\n name = T\n email = t@example.com\n[init]\n defaultBranch = main\n' > "$GIT_CONFIG_GLOBAL"

# repo <name>: a project with the factory's record of a mission "m", approved and ready for tickets
repo() {
  mkdir -p "$work/$1/.factory" "$work/$1/src"; cd "$work/$1"; git init -q
  printf 'FACTORY_TEST_CMD=true\n' > .factory/commands.env
  echo one > src/a.txt; git add -A; git commit -qm start
  m=.scratch/m; mkdir -p $m/issues $m/state $m/verdicts
  printf '# M\n**Intent:** bugfix\n**Auto-approve:** yes\n\nText.\n\n## Validation contract\n\n### VAL-A-001: one\nGiven a, then b.\n' > $m/spec.md
  echo "No findings." > $m/contract-critique.md; commit_state; next >/dev/null   # the contract approves itself (D141)
}
ticket() { printf '# %s\n**Size:** S\n%s\nDo it.\n\n## Covers\nVAL-A-001\n\n## Blocked by\n%s\n' "$1" "${2:-}" "${3:-None}" > "$m/issues/$1.md"; }
next() { bash "$s/next.sh" m 2>&1 || true; }
commit_state() { git add -A; git commit -q --allow-empty -m "chore(m): state" -m "Factory-Script: checkpoint"; }
lines() { awk -v a="$1" -v n="$2" 'BEGIN { for (i = 1; i <= n; i++) print a, i }'; }
# land <ticket> <file> <lines>: the worker's patch for it, through the real integrate.sh
land() {
  lines "$1" "$3" > "$2"; git add -N "$2"; git diff --binary -- "$2" > "$work/p.diff"; git reset -q; git checkout -q -- "$2" 2>/dev/null || rm -f "$2"
  bash "$s/integrate.sh" m "$1" "$work/p.diff" > "$work/land.log" 2>&1 || { cat "$work/land.log"; return 1; }
}
piece() { sed -n 's/^\*\*Piece:\*\* //p' "$m/issues/$1.md"; }
p() { bash "$s/pieces.sh" "$@"; }

echo "The plan"
repo plan
ticket 01-a $'**Piece:** 1\n**Lines:** ~250'; ticket 02-b $'**Piece:** 1\n**Lines:** ~150' 01; ticket 03-c $'**Piece:** 2\n**Lines:** 399' 01
out="$(p plan m)" && grep -q '1 *~400 *01-a, 02-b' <<<"$out" && grep -q '2 *~399 *03-c' <<<"$out" && t "a plan whose pieces add up to the limit passes, and is shown piece by piece" || fail "good plan" "$out"
ticket 02-b $'**Piece:** 1\n**Lines:** ~151' 01
if out="$(p plan m)"; then fail "401 lines must be refused" "$out"; else grep -q 'VIOLATION  piece 1: about 401 changed lines.*at most 400.*(01-a, 02-b)' <<<"$out" && t "one line more is refused, with the piece, the size and its tickets" || fail "401 lines" "$out"; fi
out="$(FACTORY_REVIEW_MAX_LINES=500 p plan m)" && t "FACTORY_REVIEW_MAX_LINES moves the limit" || fail "limit setting" "$out"
out="$(FACTORY_REVIEW_MAX_LINES=0 p plan m)" && t "0 is no limit" || fail "no limit" "$out"
out="$(FACTORY_REVIEW_MAX_LINES=many p plan m 2>&1)" && fail "a limit that is no number must be refused" "$out" || t "a limit that is no number is refused"
ticket 02-b $'**Piece:** 1\n**Lines:** ~10' 03
if out="$(p plan m)"; then fail "blocked by a later piece" "$out"; else grep -q '02-b (piece 1) is blocked by 03-c, which comes later (piece 2)' <<<"$out" && t "a ticket blocked by one in a later piece is refused" || fail "later piece" "$out"; fi
ticket 02-b; out="$(p plan m)" && grep -q 'NOTE  no expected size.*02-b' <<<"$out" && grep -q '2 .*02-b, 03-c' <<<"$out" && t "a ticket with no piece is in the last one, and a missing size is said" || fail "no fields" "$out"
for i in $(seq 1 120); do ticket "$(printf '%03d' "$i")-x" "$(printf '**Piece:** %s\n**Lines:** 100' $(((i + 3) / 4)))" "$([ "$i" = 1 ] && echo None || printf '%03d' $((i - 1)))"; done; rm $m/issues/0[123]-?.md
out="$(p plan m)" && [ "$(grep -c '~400' <<<"$out")" = 30 ] && t "the goal decides the number: 120 tickets in 30 pieces pass" || fail "120 tickets" "$out"

echo "The refused plan goes back to the writer"
repo back; ticket 01-a $'**Piece:** 1\n**Lines:** ~900'
printf '**Task:** all\n' > $m/state/tickets.pending; commit_state
out="$(FACTORY_LOOK_ONLY=1 next)"; [ -f $m/issues/01-a.md ] && t "a look at the state moves nothing" || fail "look only" "$out"
out="$(next)"; if [ "$(head -1 <<<"$out")" = "STEP: tickets" ] && [ ! -f $m/issues/01-a.md ] && grep -q '900 changed lines' $m/state/tickets-refused-1/why.txt; then t "a plan with a piece of 900 lines goes back to the ticket writer, before a person reads it"; else fail "refused plan" "$out"; fi
b="$(FACTORY_BRIEFS_DIR="$root/.factory/briefs" bash "$s/brief.sh" ticket-writer m all 2>&1 || true)"
grep -q 'tickets-refused-1/why.txt' <<<"$b" && grep -q 'add up to 400 at most' <<<"$b" && t "the writer's brief names the refused plan, and gives the limit" || fail "brief" "$b"
for i in 2 3; do ticket 01-a $'**Piece:** 1\n**Lines:** ~900'; printf '**Task:** all\n' > $m/state/tickets.pending; commit_state; out="$(next)"; done
[ "$(head -1 <<<"$out")" = "STEP: approve-tickets" ] && grep -q 'VIOLATION  piece 1' <<<"$out" && [ ! -d $m/state/tickets-refused-3 ] && t "after two refusals the person gets the plan, with what is wrong" || fail "third plan" "$out"

bash "$s/human.sh" approve m tickets > "$work/h.log" 2>&1; out="$(next)"
[ "$(head -1 <<<"$out")" = "STEP: coverage" ] && grep -q '/factory-accept-size m 01-a' <<<"$out" && t "approving it is not enough: the coverage gate still holds it, and says how to take it" || fail "approved big plan" "$(cat "$work/h.log"; echo "$out")"
bash "$s/human.sh" accept-size m 01-a "a generated table" > "$work/h.log" 2>&1; out="$(next)"
[ "$(head -1 <<<"$out")" = "STEP: build" ] && t "accept-size lets a planned piece through too" || fail "accepted plan" "$(cat "$work/h.log"; echo "$out")"
printf '**Task:** all\n' > $m/state/tickets.pending; rm $m/issues/*; sed -i.bak '/accept-size/d' $m/decisions.tsv; rm $m/decisions.tsv.bak; commit_state
ticket 01-a $'**Piece:** 1\n**Lines:** 300'; ticket 02-b $'**Piece:** 2\n**Lines:** 300'; out="$(next)"
[ "$(head -1 <<<"$out")" = "STEP: approve-tickets" ] && grep -q 'Pieces a person reviews' <<<"$out" && t "a plan with several pieces waits for a person, even on a mission that approves itself" || fail "two pieces" "$out"
rm $m/issues/02-b.md; out="$(next)"; [ "$(head -1 <<<"$out")" = "STEP: build" ] && t "a mission of one piece goes on as before" || fail "one piece" "$out"

echo "The real code"
repo real
ticket 01-a $'**Piece:** 1\n**Lines:** ~100'; ticket 02-b $'**Piece:** 1\n**Lines:** ~100'; ticket 03-c $'**Piece:** 1\n**Lines:** ~10' 02; ticket 04-d $'**Piece:** 2\n**Lines:** ~10' 02
commit_state
land 01-a src/one.txt 250 && [ "$(p sizes m | head -1)" = $'1\t250' ] && [ ! -e $m/state/too-big ] && t "an integration under the limit changes nothing" || fail "under" "$(cat "$work/land.log"; p sizes m)"
land 02-b src/two.txt 300
if [ "$(piece 01-a),$(piece 02-b),$(piece 03-c),$(piece 04-d)" = 1,2,2,3 ] && [ ! -e $m/state/too-big ] && grep -q $'02-b\tregroup.*factory (D256)' $m/decisions.tsv; then t "550 real lines: the second ticket starts a piece of its own with what is not built, later pieces move up, and it is logged"; else fail "regroup" "$(cat "$work/land.log"; grep -H Piece $m/issues/*)"; fi
[ -z "$(git status --porcelain)" ] && p plan m >/dev/null && t "the regrouped plan is committed and still passes" || fail "regrouped plan" "$(git status --short; p plan m)"
land 04-d src/four.txt 500
[ -z "$(FACTORY_REVIEW_MAX_LINES=417 p over m)" ] && [ -n "$(FACTORY_REVIEW_MAX_LINES=416 p over m)" ] && t "real code may go a fifth over the limit, and not one line more (D259)" || fail "a fifth over" "$(FACTORY_REVIEW_MAX_LINES=417 p over m)"
[ "$(cat $m/state/too-big)" = $'3\t500\t04-d' ] && out="$(next)" && [ "$(head -1 <<<"$out")" = "STEP: too-big" ] && grep -q '500 changed lines.*04-d' <<<"$out" && t "a ticket that is too big alone stops the mission for a person" || fail "too big" "$(cat "$work/land.log"; next)"
# D258: the cockpit shows them, and measures them once per commit.
mkdir "$work/kept"; look() { FACTORY_STATUS_METRICS=0 FACTORY_STATUS_CACHE="$work/kept" bash "$s/status.sh" m --json | node -p 'JSON.parse(require("fs").readFileSync(0)).missions[0].pieces.list.map((p) => `${p.n}:${p.built ? "" : "~"}${p.lines}`).join()'; }
a="$(look)"; sed -i.x $'s/^1\t/1\t9/' "$work/kept/m.sizes"; b="$(look)"; git commit -q --allow-empty -m "test: next"; c="$(look)"
[[ "$a" == 1:250,* ]] && [[ "$b" == 1:9250,* ]] && [ "$c" = "$a" ] && t "status.sh shows the size of each piece, measured once per commit (D258)" || fail "status pieces" "$a / $b / $c"
cp -R "$work/real" "$work/split"
bash "$s/human.sh" accept-size m 04-d "one table of test cases" > "$work/h.log" 2>&1 && out="$(next)" && [ "$(head -1 <<<"$out")" = "STEP: review" ] && [ ! -e $m/state/too-big ] && t "accept-size with a reason lets it go on" || fail "accept" "$(cat "$work/h.log"; next)"
bash "$s/human.sh" accept-size m 04-d > "$work/h.log" 2>&1 && fail "no reason" || t "accept-size without a reason is refused"
body="$(git remote add origin "$work/none.git"; printf '# feat(m): m\n\nText.\n' > $m/pr.md; git switch -qc work; git branch -f main "$(git rev-list --max-parents=0 HEAD)"; FACTORY_MR_TARGET=main bash -x "$s/mr.sh" m --dry-run 2>&1 || true)"
grep -q 'Review it piece by piece' <<<"$body" && grep -q '04-d: one table of test cases' <<<"$body" && t "the PR lists the pieces, and the reason for the one over the limit" || fail "pr body" "$(tail -20 <<<"$body")"
cd "$work/split"; bash "$s/reset-ticket.sh" m 04-d --revert "split it" > "$work/r.log" 2>&1; out="$(next)"
[ "$(head -1 <<<"$out")" != "STEP: too-big" ] && [ ! -e $m/state/too-big ] && [ -z "$(p over m)" ] && t "taking the code back to split the ticket clears the stop" || fail "split" "$(cat "$work/r.log"; echo "$out")"

echo "What counts as a line"
repo count; printf 'gen.txt linguist-generated\n' > .gitattributes; git add -A; git commit -qm attrs; ticket 01-a; commit_state
mkdir -p web; for f in package-lock.json web/yarn.lock gen.txt src/schema.out src/real.txt; do lines "$f" 300 > "$f"; done
git add -A; git diff --cached --binary > "$work/p.diff"; git reset -q --hard
FACTORY_GENERATED_RE='\.out$' bash "$s/integrate.sh" m 01-a "$work/p.diff" > "$work/land.log" 2>&1 || cat "$work/land.log"
[ "$(FACTORY_GENERATED_RE='\.out$' p sizes m)" = $'1\t300' ] && t "lockfiles and generated files don't count; the mission's record doesn't either" || fail "count" "$(p sizes m)"
land 01-a src/real.txt 300 || true; lines again 300 > src/real.txt; git diff --binary > "$work/p.diff"; git checkout -q -- src/real.txt; FACTORY_GENERATED_RE='\.out$' bash "$s/integrate.sh" m 01-a "$work/p.diff" > "$work/land.log" 2>&1 || cat "$work/land.log"
[ "$(FACTORY_GENERATED_RE='\.out$' p sizes m)" = $'1\t300' ] && t "a second round that rewrites the same lines counts them once" || fail "rounds" "$(p sizes m; cat "$work/land.log")"

echo; [ "$bad" = 0 ] && echo "ALL $n CHECKS PASSED" || { echo "$bad CHECK(S) FAILED, $n passed"; exit 1; }
