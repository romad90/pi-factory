#!/usr/bin/env bash
# P47's kill tests (#252), on a replay in progress: run it from another shell
# with the replay's REPLAY_OUT, port and two secrets (scheduler-replay.sh).
#
# Usage: scripts/dev/scheduler-kill.sh control-plane <clone>
#          kill -9 the control plane, start it again after KILL_AWAY seconds
#          (default 60). Fails when a run.sh stopped or a job got a second run.
#        scripts/dev/scheduler-kill.sh store <clone>
#          the same, and the store's file is deleted while it is down. Fails
#          when the jobs and their states are not the same afterwards.
#        scripts/dev/scheduler-kill.sh runner <clone>
#          kill -9 the runner and start another on the same clone. Fails when
#          the new runner leaves a run.sh of the first one working.
#        scripts/dev/scheduler-kill.sh disk <clone> <new folder>
#          kill -9 the runner and its runs, remove every mission worktree of
#          <clone>, and start a runner on a new clone of origin in <new folder>.
# After runner and disk a job comes back when its lease ends (10 minutes); the
# replay's own checks then say whether each mission ended well.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
what="${1:?usage: scheduler-kill.sh <control-plane|store|runner|disk> <clone> [<new folder>]}"; clone="$(cd "${2:?clone}" && pwd)"
: "${REPLAY_OUT:?}" "${FACTORY_SCHEDULER_PASSWORD:?}" "${FACTORY_RUNNER_TOKEN:?}"
out="$REPLAY_OUT"; port="${FACTORY_SCHEDULER_PORT:-7400}"
export FACTORY_SCHEDULER_URL="http://127.0.0.1:$port"
runs_dir="$(cd "$clone" && git rev-parse --path-format=absolute --git-common-dir)/pi-factory/runs"

say() { echo "kill $what: $*"; }
jobs() { curl -fs -H "authorization: Bearer $FACTORY_SCHEDULER_PASSWORD" "$FACTORY_SCHEDULER_URL/api/jobs" | node -e 'let s="";process.stdin.on("data",(d)=>s+=d).on("end",()=>{for(const j of JSON.parse(s).jobs)console.log(j.mission,j.state)})' | sort; }
# "<mission> <runs> <outcomes>" for every job, read from the store's file.
runs() { node -e 'import(process.argv[1]).then(({open})=>{const s=open(process.argv[2]);for(const j of s.jobs()){const r=s.runs(j.id);console.log(j.mission,r.length,r.map((x)=>x.outcome||"live").join(","))}})' "$root/scripts/scheduler/store.mjs" "$out/store.db" | sort; }
live() { for f in "$runs_dir"/*/runner.pid; do [ -f "$f" ] || continue; p="$(cat "$f")"; kill -0 "$p" 2>/dev/null && echo "$(basename "$(dirname "$f")") $p"; done | sort; }
start_cp() {
  FACTORY_SCHEDULER_DB="$out/store.db" FACTORY_SCHEDULER_PORT="$port" FACTORY_SCHEDULER_RUNNERS="replay:$FACTORY_RUNNER_TOKEN" \
    nohup node "$root/scripts/scheduler/server.mjs" >>"$out/control-plane.log" 2>&1 &
  echo $! >"$out/control-plane.pid"
  for _ in $(seq 50); do curl -fs "$FACTORY_SCHEDULER_URL/healthz" >/dev/null 2>&1 && return; sleep 0.2; done
  say "the control plane did not start again"; exit 1
}
start_runner() { nohup node "$root/scripts/factory/runner.mjs" --slots "${KILL_SLOTS:-2}" "$1" >>"$out/runner.log" 2>&1 & echo $! >"$out/runner.pid"; }
# run.sh and everything it started: a wave has its own process group, so the walk is by parent.
stop_tree() { local p; for p in $(pgrep -P "$1" || true); do stop_tree "$p"; done; kill -9 "$1" 2>/dev/null || true; }

case "$what" in
  control-plane|store)
    jobs_before="$(jobs)"; runs_before="$(runs)"; live_before="$(live)"
    say "before: $(echo "$live_before" | grep -c . || true) run.sh working; jobs: $(echo "$jobs_before" | tr '\n' ';')"
    kill -9 "$(cat "$out/control-plane.pid")"
    [ "$what" != store ] || rm -f "$out/store.db" "$out/store.db-wal" "$out/store.db-shm"
    sleep "${KILL_AWAY:-60}"; start_cp
    sleep "${KILL_SETTLE:-90}"      # every runner's heartbeat is 60 seconds: each run has been heard once
    bad=0
    while read -r mission pid; do
      [ -n "$mission" ] || continue
      kill -0 "$pid" 2>/dev/null && continue
      state="$(jobs | awk -v m="$mission" '$1 == m { print $2 }')"
      case "$state" in pr_open|waiting) ;; *) say "FAIL: run.sh of $mission (pid $pid) stopped, and its job is '${state:-gone}'"; bad=1 ;; esac
    done <<<"$live_before"
    if [ "$what" = store ]; then
      [ "$(jobs)" = "$jobs_before" ] || { say "FAIL: the jobs are not the same after the store was lost"; diff <(echo "$jobs_before") <(jobs) || true; bad=1; }
    else
      # A job may have ended and another started since; none may have a run it did not have, unless its first.
      while read -r mission n outcomes; do
        was="$(echo "$runs_before" | awk -v m="$mission" '$1 == m { print $2 }')"
        [ "${was:-0}" = 0 ] || [ "$n" = "$was" ] || { say "FAIL: $mission had $was run(s), now $n ($outcomes)"; bad=1; }
        case ",$outcomes," in *,lost,*) say "FAIL: a run of $mission was lost"; bad=1 ;; esac
      done <<<"$(runs)"
    fi
    [ "$bad" = 0 ] && say "ok: no mission stopped; $(runs | tr '\n' ';')"
    exit "$bad" ;;
  runner)
    live_before="$(live)"
    kill -9 "$(cat "$out/runner.pid")"; say "runner killed with $(echo "$live_before" | grep -c . || true) run.sh working"
    start_runner "$clone"; sleep 10
    left="$(live)"
    [ -z "$left" ] || { say "FAIL: the new runner left these working: $left"; exit 1; }
    say "ok: the new runner stopped what the first one left; each job comes back when its lease ends" ;;
  disk)
    new="${3:?disk needs a new folder for the clone}"; [ ! -e "$new" ] || { say "$new exists"; exit 2; }
    kill -9 "$(cat "$out/runner.pid")" 2>/dev/null || true
    while read -r mission pid; do [ -z "$mission" ] || stop_tree "$pid"; done <<<"$(live)"
    top="$(cd "$clone" && git rev-parse --show-toplevel)"
    while read -r mission state; do
      case "$state" in queued|running|waiting) [ ! -d "$top-$mission" ] || { git -C "$top" worktree remove --force "$top-$mission"; say "removed $top-$mission"; } ;; esac
    done <<<"$(jobs)"
    git clone -q "$(git -C "$clone" remote get-url origin)" "$new"
    [ ! -f "$clone/.factory/commands.env" ] || { mkdir -p "$new/.factory"; cp "$clone/.factory/commands.env" "$new/.factory/commands.env"; }
    [ ! -d "$top/node_modules" ] || ln -s "$top/node_modules" "$new/node_modules"
    start_runner "$new"
    say "ok: a runner works from the new clone $new; each job comes back when its lease ends" ;;
  *) echo "unknown: $what" >&2; exit 2 ;;
esac
