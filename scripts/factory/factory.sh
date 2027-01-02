#!/usr/bin/env bash
# One entry point to the factory (P11, D92), run from a project folder.
#
#   blit start [<mode>] [--login]              up to date, this mode's models, a working key, this project onboarded (D254)
#   blit onboard [--ci mr|child] [--migrate]   onboard this project on the installed factory
#   blit link [--check]                        (re)create this machine's links to the package
#   blit models apply --user [profile]         this machine's models, for every project
#   blit models lint | probe                   the same as models-lint, models-probe
#   blit version                               the installed factory and what this project expects
#   blit setup [--write]                       find and rehearse this project's commands (D102)
#   blit report [--full]                       one redacted text with what a diagnosis needs (D102)
#   blit tokens <mission> [--budget N|--run-budget role=N,...|--shape] request sizes per run, what fills them, input per run against its role's budget, cache share per run and per model (P20, B13)
#   blit frictions <mission> [--json]          failed, repeated and refused tool calls, by cause (P23)
#   blit measure <job>                         a job's measurements: shape, tests, churn, mutation, risks (D105)
#   blit verify <mission>                      run the done condition's commands, no model (D106)
#   blit restore <mission> [<folder>]          a mission back from origin's hidden ref, in a new worktree (D202)
#   blit enqueue <spec> [--repo <url>] [--mission <name>]   queue a mission on the scheduler's control plane; twice makes one job (D206)
#   blit intake [--every <seconds>]            one poll of the forge: each open issue an approver labelled factory:triage becomes a triage job (D214);
#                                                 with --every, a poll every N seconds until stopped (D216)
#   blit jobs                                  the control plane's jobs and their states
#   blit jobs answer <id> <words...>           answer a job that waits for a person: approve, decide <text>, amend <text>, go
#   blit runner [--slots N] [<clone>...]      take queued missions from the scheduler's control plane and run them (D205)
#   blit learn [--raw]                         every project's retros, recurring findings first, scrubbed to share
#   blit learn-loop <project-dir>...           raw records → events.tsv, and every recorded guard refusal replayed (P26)
#   blit learn-export [--source x] <dir>...    the same, as a lesson file with only the factory's words, for a machine whose records stay there (P27)
#   factory <script> [args]                       any scripts/factory/<script>.sh or .mjs
#                                                 (next, status, doctor, integrate, mr, metrics …)
#
# Put it on your PATH once per machine, e.g.
#   alias blit="<package>/scripts/factory/factory.sh"
# The old name, factory, still works: an alias factory= you already have needs no change (D265).
set -euo pipefail
here="$(cd -P "$(dirname "$0")" && pwd)"
cmd="${1:-help}"; [ $# -gt 0 ] && shift

case "$cmd" in
  help|-h|--help) awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; exit 0 ;;
  version)
    printf 'installed: %s (%s)\n' "$(cat "$here/../../.factory/VERSION")" "$(cd -P "$here/../.." && pwd)"
    if [ -f .factory/VERSION ]; then printf 'project expects: %s\n' "$(cat .factory/VERSION)"; fi
    exit 0 ;;
  models)
    case "${1:-}" in             # "blit models lint|probe" is what people type
      lint) shift; exec bash "$here/factory.sh" models-lint "$@" ;;
      probe) shift; exec bash "$here/factory.sh" models-probe "$@" ;;
    esac
    exec node "$here/models-profile.mjs" "$@" ;;
  enqueue) exec node "$here/jobs.mjs" enqueue "$@" ;;
  intake)
    [ "${1:-}" = "--every" ] || exec node "$here/jobs.mjs" intake "$@"
    # D216: one poll every N seconds, each in its own process: a poll that fails
    # (the forge or the control plane is away) says why and the next one tries again.
    case "${2:-}" in ''|*[!0-9]*) echo "blit: usage: blit intake --every <seconds>   (60 or more)" >&2; exit 2 ;; esac
    [ "$2" -ge 60 ] && [ $# -eq 2 ] || { echo "blit: usage: blit intake --every <seconds>   (60 or more)" >&2; exit 2; }
    echo "blit: an intake poll every $2 seconds, in $(pwd) (Ctrl+C to stop)"
    trap 'kill $! 2>/dev/null; exit 0' INT TERM
    while :; do node "$here/jobs.mjs" intake || true; sleep "$2" & wait $!; done ;;
esac
case "$cmd" in */*|.*) echo "blit: unknown command: $cmd" >&2; exit 2 ;; esac
if [ -f "$here/$cmd.sh" ]; then exec bash "$here/$cmd.sh" "$@"; fi
for ext in mjs cjs; do
  if [ -f "$here/$cmd.$ext" ]; then exec node "$here/$cmd.$ext" "$@"; fi
done
echo "blit: unknown command: $cmd (blit help)" >&2; exit 2
