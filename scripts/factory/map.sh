#!/usr/bin/env bash
# The worker's requirement map (B17, D210): one line per requirement its
# ticket lists, each id under ## Covers and each line under ## Acceptance
# (A1, A2, … in order), with the test that proves it and the line of the
# change that satisfies it. Run from the worker's worktree; the map goes next
# to the draft patch, self-check checks it before PASS, and integration moves
# it into .scratch/<mission>/maps/ for the reviewer.
#
# Usage: scripts/factory/map.sh <feature> <<'FACTORY_TEXT_END'
#        VAL-AREA-001 | <test name, as the test file writes it> | <file>:<line>
#        A1 | <test name> | <file>:<line>
#        A2 | $ <command> | -     (no test can show it: lint, counts, files changed; D225)
#                                  the command must fail when the requirement is not met:
#                                  grep -q, test, git diff --exit-code; one that only prints is refused (D237)
#        FACTORY_TEXT_END
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

feature="${1:?usage: map.sh <feature> < map}"
ticket="$(worker_ticket "$feature")" || die "run it from your worktree (a pi-subagents/<ticket>-… branch)"
f="$(draft_patch "$feature" "$ticket").map"
mkdir -p "$(dirname "$f")"
text="$(cat)"
n="$(printf '%s\n' "$text" | grep -c '|' || true)"
[ "$n" -gt 0 ] || die "empty map: one line per requirement, <requirement> | <test name> | <file>:<line>"
printf '%s\n' "$text" > "$f"
echo "Requirement map saved for $ticket ($n lines). scripts/factory/self-check.sh $feature checks it."
