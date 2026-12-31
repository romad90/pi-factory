#!/usr/bin/env bash
# How often does a reviewer fail a ticket twice in a row on the same
# assertions? A failed integration that repeats stops the ticket at once (D84);
# a review that repeats uses all its rounds. This counts, and changes nothing,
# so that the choice to stop early rests on the record (D250).
#
# Usage: scripts/dev/repeat-findings.sh [project folder, default .]
# Reads .scratch/<mission>/verdicts/*-code.rN.md, not the copies of the repo
# that reviewers leave deeper, under tmp/: those hold older missions again.
# Same assertions is a sign of the same problem, not a proof: read the rows
# before you believe the total.
set -euo pipefail
root="${1:-.}"
[ -d "$root/.scratch" ] || { echo "no .scratch folder in $root" >&2; exit 2; }
failed_ids() {        # the assertions a review FAIL names, "ID ID", or nothing
  grep -qE '^\*\*Result:\*\* *FAIL' "$1" || return 0
  grep -qE '^\*\*Brief:\*\* *(integrate|worker-no-patch|patch-guard)' "$1" && return 0
  { grep -oE '^- *VAL-[A-Z0-9]+-[0-9]{3}[^:]*: *(FAIL|FLAKY)' "$1" || true; } | grep -oE 'VAL-[A-Z0-9]+-[0-9]{3}' | sort -u | paste -sd' ' - || true
}
fails=0; pairs=0; same=0
while IFS= read -r first; do
  stem="${first%.r1.md}"; prev=""; n=1
  while [ -f "$stem.r$n.md" ]; do
    now="$(failed_ids "$stem.r$n.md")"
    if [ -n "$now" ]; then
      fails=$((fails + 1))
      if [ -n "$prev" ]; then
        pairs=$((pairs + 1))
        if [ "$now" = "$prev" ]; then
          same=$((same + 1)); m="${stem#"$root"/.scratch/}"
          printf 'same  %s  rounds %d and %d  %s\n' "${m/\/verdicts\//  }" "$((n - 1))" "$n" "$now"
        fi
      fi
    fi
    prev="$now"; n=$((n + 1))
  done
done < <(find "$root/.scratch" -mindepth 3 -maxdepth 3 -path '*/verdicts/*-code.r1.md' -type f | sort)
printf 'review FAILs that name an assertion: %d; two in a row: %d; on the same assertions: %d\n' "$fails" "$pairs" "$same"
