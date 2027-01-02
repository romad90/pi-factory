#!/usr/bin/env bash
# A read-only snapshot of the factory for the cockpit (P10, D90): derived from
# the files the mission already has (next.sh's step, tickets, verdicts and
# their round copies, journals, decisions.tsv, runs.tsv, usage.tsv, the
# mission's commits). Nothing new to keep in sync: delete the snapshot and it
# comes back the same.
#
# Usage: scripts/factory/status.sh <mission> --json   one mission
#        scripts/factory/status.sh --all --json       every mission (the leads)
# Live workers are read, best effort, from pi-subagents' async run logs under
# $FACTORY_RUN_DIRS (space-separated; default: the temp folder's
# pi-subagents-uid-<uid>/async-subagent-runs).
# FACTORY_STATUS_CACHE=<folder> (cockpit.sh): keeps what a merged mission shows,
# so a repository with many missions is not read whole each time (D258).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

all=""; json=""; feature=""
for a in "$@"; do
  case "$a" in --all) all=1 ;; --json) json=1 ;; -*) die "unknown option: $a" ;; *) feature="$a" ;; esac
done
[ -n "$json" ] || die "usage: status.sh <mission>|--all --json (for the text view, run next.sh)"
[ -n "$all" ] || [ -n "$feature" ] || die "usage: status.sh <mission>|--all --json"


# One mission → tab-separated lines node turns into JSON:
#   S <step> / N <next> / H <1 if a human step> / O <branch holding the state>
#   R <doing> <since> <tickets> <folder>   a run is working on it now
#   P <limit> <stop> / p <piece> <lines>          the pieces a person reviews
#   K <file to keep it in> / C <file that has it>   a merged mission
#   T <name> <num> <state> <round> <blocked by,> <covers,> <integrated marker>
mission_lines() {
  local f="$1" dir out name why
  dir="$(mission_dir "$f")"
  if going "$f"; then [ -d "$dir" ] || { printf 'S\tother-branch\nO\tanother folder\n'; return 0; }
  elif merged "$f"; then
    printf 'S\tclosed\nN\tnothing left: its record is on %s\nH\t0\n' "$target"
    if [ -n "${FACTORY_STATUS_CACHE:-}" ]; then
      name="$FACTORY_STATUS_CACHE/$f.${here_tree[$f]}.$code.$({ find "$shared/archive/$f" -maxdepth 1 2>/dev/null || true; } | wc -l | tr -d ' ').json"
      if [ -f "$name" ]; then printf 'C\t%s\n' "$name"; return 0; fi
      rm -f "${FACTORY_STATUS_CACHE:?}/${f:?}".*.json; printf 'K\t%s\n' "$name"
    fi
    ticket_lines "$f"; return 0
  fi
  # A mission whose latest state is on another branch is not waiting for
  # anyone here (D67): say where it lives, without running its steps.
  if ! why="$(mission_guard "$f")" && [[ "$why" == *"is on branch '"* ]]; then
    printf 'S\tother-branch\nN\t%s\nH\t0\nO\t%s\n' "$why" "$(printf '%s' "$why" | sed -n "s/.*is on branch '\([^']*\)'.*/\1/p")"
    return 0
  fi
  # Read-only: showing a step never moves the checkout (D109, D116).
  out="$(FACTORY_LOOK_ONLY=1 FACTORY_NOTIFY=0 FACTORY_MISSION_BRANCHES=0 FACTORY_JOB_BRANCHES=0 bash "$here/next.sh" "$f" 2>/dev/null || true)"
  printf 'S\t%s\n' "$(printf '%s\n' "$out" | sed -n 's/^STEP: //p' | head -1)"
  printf 'N\t%s\n' "$(printf '%s\n' "$out" | sed -n 's/^NEXT → //p' | head -1)"
  printf 'H\t%s\n' "$([[ "$HUMAN_STEPS" == *" $(printf '%s\n' "$out" | sed -n 's/^STEP: //p' | head -1) "* ]] && echo 1 || echo 0)"
  ticket_lines "$f"
}

ticket_lines() {
  local f="$1" dir t name num state; dir="$(mission_dir "$f")"
  shopt -s nullglob
  local tickets=("$dir"/issues/*.md)
  [ ${#tickets[@]} -gt 0 ] || return 0
  compute_ticket_state "$f"
  local -A st=()
  for name in "${T_REVIEW[@]}"; do st[$name]=review; done
  for name in "${T_ESCALATE[@]}"; do st[$name]=escalate; done
  for name in "${T_BLOCKED[@]}"; do st[$name]=blocked; done
  for name in "${T_BUILD[@]}"; do st[$name]=build; done
  for name in "${T_HAND[@]}"; do st[$name]=hand; done
  for t in "${tickets[@]}"; do
    name="$(ticket_name "$t")"; num="$(ticket_num "$t")"
    state="${st[$name]:-build}"; [ -n "${T_PASSED[$num]:-}" ] && state=pass
    printf 'T\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$num" "$state" "${T_ROUND[$name]:-0}" \
      "$(ticket_blockers "$t" | paste -sd, -)" "$(ticket_covers "$t" | paste -sd, -)" "$(ticket_marker "$f" "$name")"
  done
  if grep -qs '^\*\*Piece:\*\*' "${tickets[@]}"; then
    # Measuring takes as long as the rest: kept until the next commit.
    local at kept="${FACTORY_STATUS_CACHE:+$FACTORY_STATUS_CACHE/$f.sizes}" sizes=""
    at="$(git rev-parse HEAD)"; [ ! -f "$kept" ] || sizes="$(cat "$kept")"
    if [ "${sizes%%$'\n'*}" != "$at" ]; then
      sizes="$at"$'\n'"$(bash "$here/pieces.sh" sizes "$f" 2>/dev/null || true)"
      [ -z "$kept" ] || printf '%s\n' "$sizes" > "$kept"
    fi
    printf 'P\t%s\t%s\n' "$(review_limit)" "$(review_stop)"; awk 'NR > 1 && NF { print "p\t" $0 }' <<<"$sizes"
  fi
}

# going <mission> (D258): a run.sh works on it now, in any folder of this
# repository, or integrate.sh does. A file left by a killed run names a dead process.
shared="$(git rev-parse --path-format=absolute --git-common-dir)/pi-factory"; top="$(git rev-parse --show-toplevel)"
going() {
  local pid="" folder since what="" tickets lock
  if [ -f "$shared/runs/$1/now" ]; then IFS=$'\t' read -r pid folder since what tickets < "$shared/runs/$1/now" || true; fi
  if [ -n "$what" ] && running "$pid"; then
    [ "$folder" != "$top" ] || folder=""
    printf 'R\t%s\t%s\t%s\t%s\n' "$what" "$since" "$tickets" "$folder"; return 0
  fi
  lock="$(integrate_lock "$1")"; [ -f "$lock" ] && read -r pid tickets _ < "$lock" && running "$pid" || return 1
  printf 'R\tintegrate\t\t%s\t\n' "$tickets"
}

# merged <mission> (D258): its whole record is on the branch its MR goes into,
# every ticket integrated. mr.url is not in git, so a clone or a colleague's
# machine has no other sign that the mission is over.
# shellcheck disable=SC2119  # no branch to pass: the target of this checkout
target="$(mr_target)"; code="$(cat "$here/status.sh" "$here/status.mjs" "$here/run-detail.mjs" | git hash-object --stdin | cut -c1-8)"
declare -A here_tree=() target_tree=() touched=()
trees() { git ls-tree --full-tree "$1" 2>/dev/null | awk '$2 == "tree" { print $3, $4 }' || true; }
pre="$(git rev-parse --show-prefix)$FACTORY_DIR"
if [ -n "$target" ]; then
  while read -r h n; do here_tree[$n]="$h"; done < <(trees "HEAD:$pre")
  while read -r h n; do target_tree[$n]="$h"; done < <(trees "refs/remotes/origin/$target:$pre")
  while read -r n; do [ -z "$n" ] || touched[$n]=1; done < <(git status --porcelain -- "$FACTORY_DIR" | cut -c4- | sed "s#^\"\{0,1\}$pre/##; s#/.*##" | sort -u)
fi
merged() {
  local t any=""
  [ -n "${here_tree[$1]:-}" ] && [ "${here_tree[$1]}" = "${target_tree[$1]:-}" ] && [ -z "${touched[$1]:-}" ] || return 1
  for t in "$(mission_dir "$1")"/issues/*.md; do
    [ -f "$t" ] && [ -n "$(ticket_marker "$1" "$(ticket_name "$t")")" ] || return 1
    any=1
  done
  [ -n "$any" ]
}

missions=()
if [ -n "$all" ]; then
  shopt -s nullglob
  for s in "$FACTORY_DIR"/*/spec.md "$FACTORY_DIR"/*/issues; do missions+=("$(basename "$(dirname "$s")")"); done
  for s in "$shared"/runs/*/now; do missions+=("$(basename "$(dirname "$s")")"); done      # also one started in another folder
  [ ${#missions[@]} -eq 0 ] || mapfile -t missions < <(printf '%s\n' "${missions[@]}" | sort -u)
else
  [ -d "$(mission_dir "$feature")" ] || die "no mission '$feature' in $FACTORY_DIR/"
  missions=("$feature")
fi

runs="${FACTORY_RUN_DIRS:-${TMPDIR:-/tmp}/pi-subagents-uid-$(id -u)/async-subagent-runs}"
# D97: the leads level carries the factory's totals across missions (cost per
# MR, interventions per MR, first pass, scores), for the factory engineer.
# FACTORY_STATUS_METRICS=0 leaves them out; a file name takes them from there.
metrics=""
if [[ "${FACTORY_STATUS_METRICS:-}" == /* ]]; then metrics="$FACTORY_STATUS_METRICS"
elif [ -n "$all" ] && [ "${FACTORY_STATUS_METRICS:-1}" != 0 ] && [ ${#missions[@]} -gt 0 ]; then
  metrics="$(mktemp)"; trap 'rm -f "$metrics"' EXIT
  bash "$here/metrics.sh" --all --json > "$metrics" 2>/dev/null || : > "$metrics"
fi
{
  for f in "${missions[@]}"; do printf 'M\t%s\n' "$f"; mission_lines "$f"; done
} | FACTORY_DIR="$FACTORY_DIR" FACTORY_TEST_RE="$FACTORY_TEST_RE" FACTORY_CODE_RE="$FACTORY_CODE_RE" RUN_DIRS="$runs" ALL="$all" METRICS="$metrics" QUIET_MIN="${FACTORY_QUIET_MIN:-10}" node "$here/status.mjs"
