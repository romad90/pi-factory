#!/usr/bin/env bash
# The replay of P47's acceptance (test 10, #252): queue specs on a control
# plane, run them with one runner of N slots, and check what came out.
# It calls the models the project's Pi is set up with: it costs money.
#
# Usage: scripts/dev/scheduler-replay.sh <clone> <slots> <spec.md>...
#   FACTORY_SCHEDULER_PASSWORD, FACTORY_RUNNER_TOKEN   any two secrets, for this run only
#   FACTORY_SCHEDULER_PORT   default 7400
#   REPLAY_OUT               where the store and the logs go (default: a new temp folder)
#   REPLAY_MAX_MINUTES       default 120
# A mission is named after its spec's file. A job that waits for a person keeps
# the replay waiting: answer it with `factory jobs answer`, from another shell.
#
# Exit 0 when every job ended with an open pull request and no more than
# <slots> missions ever ran at once; 1 otherwise. The last lines give the
# minutes, the cost, and how many times a job waited for a person.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
clone="${1:?usage: scheduler-replay.sh <clone> <slots> <spec.md>...}"; slots="${2:?slots}"; shift 2
[ $# -gt 0 ] || { echo "replay: no spec" >&2; exit 2; }
: "${FACTORY_SCHEDULER_PASSWORD:?}" "${FACTORY_RUNNER_TOKEN:?}"
out="${REPLAY_OUT:-$(mktemp -d)}"; mkdir -p "$out"
port="${FACTORY_SCHEDULER_PORT:-7400}"
export FACTORY_SCHEDULER_URL="http://127.0.0.1:$port"

FACTORY_SCHEDULER_DB="$out/store.db" FACTORY_SCHEDULER_PORT="$port" FACTORY_SCHEDULER_RUNNERS="replay:$FACTORY_RUNNER_TOKEN" \
  node "$root/scripts/scheduler/server.mjs" >>"$out/control-plane.log" 2>&1 &
echo $! >"$out/control-plane.pid"
# The pid files, not $!: a kill test (scheduler-kill.sh) may have started others since.
trap 'cat "$out/control-plane.pid" "$out/runner.pid" 2>/dev/null | xargs kill 2>/dev/null || true' EXIT
for _ in $(seq 50); do curl -fs "$FACTORY_SCHEDULER_URL/healthz" >/dev/null 2>&1 && break; sleep 0.2; done
curl -fs "$FACTORY_SCHEDULER_URL/healthz" >/dev/null || { echo "replay: the control plane did not start: $out/control-plane.log" >&2; exit 2; }
node "$root/scripts/factory/runner.mjs" --slots "$slots" "$clone" >>"$out/runner.log" 2>&1 &
echo $! >"$out/runner.pid"

for spec in "$@"; do (spec="$(cd "$(dirname "$spec")" && pwd)/$(basename "$spec")"; cd "$clone" && bash "$root/scripts/factory/factory.sh" enqueue "$spec"); done

# One sample: "<running> <open> <waiting>", open being the jobs not yet at a pull request or a failure.
# Only this replay's missions: a new store also learns the project's older ones from the runner (D209).
# A job the store does not list is open too: a store made again is empty until the runner reports.
names=(); for spec in "$@"; do names+=("$(basename "$spec" .md)"); done
sample() {
  curl -fs -H "authorization: Bearer $FACTORY_SCHEDULER_PASSWORD" "$FACTORY_SCHEDULER_URL/api/jobs" |
    node -e 'let s="";process.stdin.on("data",(d)=>s+=d).on("end",()=>{const mine=process.argv.slice(1),j=JSON.parse(s).jobs.filter((x)=>mine.includes(x.mission)),n=(...st)=>j.filter((x)=>st.includes(x.state)).length;console.log(n("running"),mine.length-n("pr_open","ci_failed","failed","closed"),n("waiting"))})' "${names[@]}"
}
start="$(date +%s)"; most=0; waits=0; was=0
printf 'time\trunning\topen\twaiting\n' >"$out/samples.tsv"
while :; do
  read -r running open waiting < <(sample) || { sleep 5; continue; }
  printf '%s\t%s\t%s\t%s\n' "$(date '+%T')" "$running" "$open" "$waiting" >>"$out/samples.tsv"
  [ "$running" -le "$most" ] || most="$running"
  [ "$waiting" -le "$was" ] || { waits=$((waits + waiting - was)); echo "replay: a job waits for a person (factory jobs)"; }
  was="$waiting"
  [ "$open" -gt 0 ] || break
  [ $(( $(date +%s) - start )) -lt $(( ${REPLAY_MAX_MINUTES:-120} * 60 )) ] || { echo "replay: still not done after ${REPLAY_MAX_MINUTES:-120} minutes" >&2; break; }
  sleep 5
done

(cd "$clone" && bash "$root/scripts/factory/factory.sh" jobs) | tee "$out/jobs.txt"
prs=0; for m in "${names[@]}"; do if grep -q "  pr_open  .*  $m\$" "$out/jobs.txt"; then prs=$((prs + 1)); fi; done
cost="$(node -e 'import(process.argv[1]).then(({open})=>console.log(open(process.argv[2]).spent(0).toFixed(2)))' "$root/scripts/scheduler/store.mjs" "$out/store.db")"
echo "replay: $prs of $# jobs at an open pull request; at most $most ran at once ($slots slots); $(( ($(date +%s) - start + 30) / 60 )) minutes; \$$cost; a job waited for a person $waits time(s)"
echo "replay: store and logs in $out"
bad=0; [ "$prs" = "$#" ] && [ "$most" -le "$slots" ] || bad=1

# Each ticket was integrated once and kept its verdict, whatever was killed on
# the way (P47 tests 2 and 3). Read from the branch the pull request shows.
top="$(cd "$clone" && git rev-parse --show-toplevel)"
for spec in "$@"; do
  m="$(basename "$spec" .md)"
  git -C "$top" fetch -q origin "mission/$m" 2>/dev/null || { echo "replay: FAIL $m: origin has no branch mission/$m"; bad=1; continue; }
  tickets="$(git -C "$top" log --format='%s%x09%(trailers:key=Factory-Script,valueonly,separator=%x2C)' "$(git -C "$top" merge-base FETCH_HEAD refs/remotes/origin/HEAD)..FETCH_HEAD" | awk -F'\t' '$2 == "integrate" { sub(/^[^:]*: /, "", $1); print $1 }')"
  twice="$(echo "$tickets" | sort | uniq -d)"
  [ -z "$twice" ] || { echo "replay: FAIL $m: integrated more than once: $twice"; bad=1; }
  files="$(git -C "$top" ls-tree -r --name-only FETCH_HEAD)"; lost=""
  for t in $tickets; do grep -q "/$m/verdicts/$t-code.md$" <<<"$files" || lost="$lost $t"; done
  [ -z "$lost" ] || { echo "replay: FAIL $m: no verdict for$lost"; bad=1; }
  [ -n "$twice$lost" ] || echo "replay: $m: $(echo "$tickets" | grep -c . || true) ticket(s), each integrated once, each with its verdict"
done

# Looking changes nothing (D199, P47 test 8): what a person runs (factory jobs)
# and what a runner's heartbeat runs (status.sh) leave every mission as it was.
look() { for spec in "$@"; do m="$(basename "$spec" .md)"; [ -d "$top-$m" ] || continue; (cd "$top-$m" && git rev-parse HEAD && git status --porcelain && find . -path ./node_modules -prune -o -path "*/$m/*" -type f -exec cksum {} + | sort); done | cksum; }
before="$(look "$@")"
for _ in 1 2 3; do
  (cd "$clone" && bash "$root/scripts/factory/factory.sh" jobs >/dev/null)
  for spec in "$@"; do m="$(basename "$spec" .md)"; [ ! -d "$top-$m" ] || (cd "$top-$m/$(cd "$clone" && git rev-parse --show-prefix)" && bash "$root/scripts/factory/status.sh" "$m" --json >/dev/null) || true; done
done
[ "$(look "$@")" = "$before" ] && echo "replay: looking changed no mission (factory jobs and status.sh, three times each)" || { echo "replay: FAIL: looking at the jobs changed a mission"; bad=1; }
exit "$bad"
