#!/usr/bin/env bash
# The scripted lead (D91, proposal P2): runs a mission's loop without an LLM
# lead. It does what .pi/prompts/factory.md tells the lead to do, step by step,
# and decides nothing a script does not: next.sh picks the step, workflow.sh
# writes the wave, the runner runs it, integrate/collect/record-no-patch/human
# record the outcome. It stops where the lead stops: at a human step, a
# provider error, a script failure, or a step it does not know.
#
# Usage: scripts/factory/run.sh <feature> [--no-preflight] [--max-steps N]
#
# Runner (how a workflow file is run), FACTORY_RUNNER:
#   pi-json  (default) pi -p --mode json --approve, with the driver extension
#            as the "model" (scripts/factory/driver.mjs): one subagent call,
#            no LLM. --approve trusts the project's own .pi files for the run:
#            without it the factory guard does not load (P2, spike results).
#            FACTORY_PI_BIN: the pi executable (a path, spaces allowed);
#            FACTORY_PI_CMD: a command line split on spaces (default: pi).
#   fake     $FACTORY_FAKE_RUNNER <workflow-file> prints the workflow's return
#            value as JSON (tests).
#
# Exit: 0 stopped at a human step (the NEXT line says what to do)
#       3 paused on a provider error or hang (not a round; run again later)
#
# FACTORY_RUN_IDLE_SECONDS (environment or .factory/commands.env, default 600,
# 0 off): a wave in which no run has written anything for that long is stopped
# as a provider hang (D151).
#       2 a script or the runner failed, or an unknown step: read the output
#
# FACTORY_MAX_COST (environment or .factory/commands.env, default none, 0 off):
# dollars one mission may cost. At or above it no new wave starts, exit 2 (D248).
#
# FACTORY_REMOTE_CHECKPOINT (environment or .factory/commands.env, default 1,
# 0 off): after each step the mission's commits go to refs/factory/<feature>
# on origin, so the mission outlives this disk (D202, restore.sh).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

feature="${1:?usage: run.sh <feature> [--no-preflight] [--max-steps N]}"; shift
args=("$@"); preflight=1; max_steps=60
while [ $# -gt 0 ]; do case "$1" in
  --no-preflight) preflight=0 ;;
  --max-steps) max_steps="${2:?}"; shift ;;
  *) die "unknown option: $1" ;;
esac; shift; done
[ -d "$(mission_dir "$feature")" ] || die "no mission '$feature'"
runner="${FACTORY_RUNNER:-pi-json}"
[ -z "${factory_in_sandbox:-}" ] || die "factory_in_sandbox is set: run.sh starts the sandbox, it never runs inside it"
# Raw runner output (agent text, gateway errors, model ids) never goes in the
# mission folder, which checkpoint.sh commits: it stays in the git folder all
# worktrees share, next to the draft patches (D73).
logs="$(dirname "$(dirname "$(dirname "$(draft_patch "$feature" x)")")")/runs/$feature"; mkdir -p "$logs"   # <git-common-dir>/pi-factory/runs/<feature>
read -r -a pi_cmd <<<"${FACTORY_PI_CMD:-pi}"
[ -z "${FACTORY_PI_BIN:-}" ] || pi_cmd=("$FACTORY_PI_BIN")    # one path, spaces kept

say()  { printf 'run: %s\n' "$*"; }
# Every stop archives the runs so far (D103): pi-subagents keeps them in temp
# folders a reboot or a cleaner can empty before anyone runs archive.sh.
stop() {
  local code="$1"; shift
  [ "$runner" = fake ] || bash "$here/archive.sh" collect "$feature" >/dev/null 2>&1 || true
  printf 'run: STOP — %s\n' "$*"; exit "$code"
}

# D202: mr.sh pushes the branch once, at the end; until then a mission lived on
# one disk. After each step, and at every exit, its commits go to a hidden ref
# on origin: not a branch, so no pull request and no CI. restore.sh brings the
# mission back from it. Never a reason to stop: a failed push is said once.
# ponytail: no time limit on the push; add one if a forge ever hangs a run.
remote_keep="${FACTORY_REMOTE_CHECKPOINT:-}"
if [ -z "$remote_keep" ] && [ -f .factory/commands.env ]; then
  remote_keep="$(sed -n 's/^[[:space:]]*\(export[[:space:]]*\)\{0,1\}FACTORY_REMOTE_CHECKPOINT=["'"'"']\{0,1\}\([0-9][0-9]*\).*/\2/p' .factory/commands.env | tail -1)"
fi
kept=""; keep_warned=""
keep_remote() {
  [ "${remote_keep:-1}" != 0 ] || return 0
  git remote get-url origin >/dev/null 2>&1 || return 0
  local head; head="$(git rev-parse HEAD 2>/dev/null)" || return 0
  [ "$head" != "$kept" ] || return 0
  if GIT_TERMINAL_PROMPT=0 git push -q origin "HEAD:refs/factory/$feature" >/dev/null 2>&1; then kept="$head"
  elif [ -z "$keep_warned" ]; then keep_warned=1; say "could not push refs/factory/$feature to origin: the mission goes on, on this disk only"; fi
}
# D254: while a mission runs here, factory start does not change the scripts it runs.
mark="${PI_FACTORY_HOME:-$HOME/.pi-factory}/running/$$"
{ mkdir -p "${mark%/*}" && : > "$mark"; } 2>/dev/null || true
# D258: what this run is doing, for the cockpit: a mission's files are half done
# while a wave writes them, and nobody must be asked to tidy them.
now_file="$logs/now"; top="$(git rev-parse --show-toplevel)"
doing() { printf '%s\t%s\t%s\t%s\t%s\n' "$$" "$top" "$(date +%s)" "$1" "${2:-}" > "$now_file"; }
trap 'rm -f "$mark" "$now_file"; keep_remote' EXIT

# --- running one workflow file -----------------------------------------------
# run_workflow <file>: prints the workflow's return value as JSON; non-zero
# exit with the error text on stdout when the workflow (or the runner) failed.
run_workflow() {
  local wf="$1" raw
  case "$runner" in
    fake)
      [ -n "${FACTORY_FAKE_RUNNER:-}" ] || die "FACTORY_RUNNER=fake needs FACTORY_FAKE_RUNNER"
      "$FACTORY_FAKE_RUNNER" "$wf" ;;
    pi-json)
      raw="$logs/$(basename "$wf" .js).jsonl"; rm -f "$raw.hang"
      # stdin closed: pi -p waits on an open stdin. Its own process group
      # (set -m), so a hang stops pi and every run it started (B12).
      local pid wpid t0; t0="$(node -e 'console.log(Date.now() - 1000)')"; set -m
      FACTORY_DRIVE_WORKFLOW="$wf" sandboxed agents "${pi_cmd[@]}" -p --mode json --no-session --approve \
        -e "$here/driver.mjs" --model factory-driver/script "run the workflow" </dev/null >"$raw" 2>"$raw.err" &
      pid=$!; set +m
      idle_watch "$pid" "$raw" "$t0" >/dev/null 2>&1 & wpid=$!
      wait "$pid" || true
      kill "$wpid" 2>/dev/null || true; wait "$wpid" 2>/dev/null || true
      if [ -s "$raw.hang" ]; then cat "$raw.hang"; return 1; fi
      node -e '
        const fs = require("fs"); const lines = fs.readFileSync(process.argv[1], "utf8").split("\n").filter(Boolean);
        let end = null;
        for (const l of lines) { try { const e = JSON.parse(l); if (e.type === "tool_execution_end" && e.toolName === "subagent") end = e; } catch {} }
        if (!end) { const err = fs.existsSync(process.argv[1] + ".err") ? fs.readFileSync(process.argv[1] + ".err", "utf8").trim().split("\n").slice(-5).join("\n") : "";
          console.log("the runner never called the workflow" + (err ? ":\n" + err : "")); process.exit(1); }
        const text = (end.result?.content || []).map((c) => c.text || "").join("\n");
        if (end.isError || !end.result?.details?.workflow) { console.log(text || "workflow failed"); process.exit(1); }
        console.log(JSON.stringify(end.result.details.workflow.value ?? null));' "$raw" ;;
    *) die "unknown FACTORY_RUNNER: $runner (pi-json or fake)" ;;
  esac
}

# idle_watch <pid> <runner log> <wave start, ms> (D151, B12): a model call that never returns
# leaves no error, only silence; the workflow's own limit is 2 hours. When
# neither the runner's log nor any run's transcript (where archive.sh finds
# runs, FACTORY_USAGE_DIRS) has changed for FACTORY_RUN_IDLE_SECONDS (default
# 600; 0: off), the runner's process group is stopped and <log>.hang says why.
# A wave's runs in parallel share one clock: a hung worker is stopped once the
# others are done and the limit has passed with no event.
idle_watch() {
  local pid="$1" raw="$2" start="$3" limit="$idle_limit" poll now last at roots
  [ "$limit" -gt 0 ] 2>/dev/null || return 0
  poll=30; [ "$limit" -ge 120 ] || poll=1
  read -r -a roots <<<"${FACTORY_USAGE_DIRS:-.pi/subagents $HOME/.pi/agent ${TMPDIR:-/tmp}}"
  while kill -0 "$pid" 2>/dev/null; do
    sleep "$poll"
    read -r last at < <(node "$here/idle.mjs" "$start" "$raw" "${roots[@]}")
    [ -n "$last" ] || continue
    now="$(node -e 'console.log(Date.now())')"
    [ $(((now - last) / 1000)) -ge "$limit" ] || continue
    printf 'provider hang: no event from any run for %ss (last event %s in %s); the wave was stopped\n' "$limit" \
      "$(node -e 'console.log(new Date(Number(process.argv[1])).toISOString().replace(/\.\d+Z$/, "Z"))' "$last")" \
      "$([ "$at" = - ] && echo "no run: none started" || basename "$at")" > "$raw.hang"
    kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
    sleep 2; kill -KILL -- "-$pid" 2>/dev/null || true
    return 0
  done
}
# FACTORY_RUN_IDLE_SECONDS: environment first, then .factory/commands.env, else 600.
idle_limit="${FACTORY_RUN_IDLE_SECONDS:-}"
if [ -z "$idle_limit" ] && [ -f .factory/commands.env ]; then
  idle_limit="$(sed -n 's/^[[:space:]]*\(export[[:space:]]*\)\{0,1\}FACTORY_RUN_IDLE_SECONDS=["'"'"']\{0,1\}\([0-9][0-9]*\).*/\2/p' .factory/commands.env | tail -1)"
fi
idle_limit="${idle_limit:-600}"

# FACTORY_MAX_COST: environment first, then .factory/commands.env, else no cap.
max_cost="${FACTORY_MAX_COST:-}"
if [ -z "$max_cost" ] && [ -f .factory/commands.env ]; then
  max_cost="$(sed -n 's/^[[:space:]]*\(export[[:space:]]*\)\{0,1\}FACTORY_MAX_COST=//p' .factory/commands.env | tail -1 | sed "s/[[:space:]]*#.*//; s/[\"']//g; s/[[:space:]]*\$//")"
fi
max_cost="${max_cost:-0}"
[[ "$max_cost" =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "FACTORY_MAX_COST is not a number of dollars: $max_cost (0 for no cap)"

# cost_cap <wave> (P41, D248): checked before each wave, never during one, so a
# mission can pass its cap by one wave. Exit 2, not 3: a paused job is retried
# by the scheduler, and a mission at its cap would only stop again.
cap_told=""
cost_cap() {
  local f runs free spent
  awk -v c="$max_cost" 'BEGIN { exit !(c > 0) }' || return 0
  bash "$here/usage.sh" "$feature" >/dev/null 2>&1 || true      # a run that died may not have recorded its last wave
  f="$(mission_dir "$feature")/usage.tsv"; [ -f "$f" ] || return 0
  read -r runs free spent < <(awk -F'\t' 'NR > 1 && NF { n++; s += $9; if ($9 + 0 == 0 && $5 + $6 + $7 + $8 > 0) z++ } END { printf "%d %d %.4f\n", n, z, s }' "$f")
  if [ "$free" -gt 0 ] && [ -z "$cap_told" ]; then
    cap_told=1; say "the cost cap can't see $free of $runs runs: they used tokens and report no cost"
  fi
  awk -v s="$spent" -v c="$max_cost" 'BEGIN { exit !(s >= c) }' || return 0
  stop 2 "the mission's cost cap is reached: $runs runs cost \$$(LC_ALL=C printf '%.2f' "$spent"), FACTORY_MAX_COST is \$$max_cost. The $1 wave did not start and nothing is lost. To go on, raise the cap and run again"
}

# key_refused <text> <where> (D253): a run died because its key was refused, as
# one that changes every day does. No agent did bad work, so it is no round. The
# mission pauses, the key is renewed, and once a gateway accepts it the mission
# goes on by itself; after three renewals, or with no way to renew, exit 3.
key_refused() {
  local line n="${FACTORY_KEY_RENEWED:-0}"; line="$(key_error_line "$1")"
  [ -n "$line" ] || return 0
  bash "$here/pause.sh" "$feature" "the key was refused in $2, no round recorded: $line" >/dev/null
  if [ "$n" -lt 3 ] && renew_key && node "$here/key-check.mjs" >/dev/null 2>&1; then
    say "the key was refused in $2 and is renewed: going on, no round recorded"
    FACTORY_KEY_RENEWED=$((n + 1)) exec bash "$here/run.sh" "$feature" ${args[@]+"${args[@]}"}
  fi
  stop 3 "the key was refused in $2, mission paused (no round). Renew it (factory start), then run again: $line"
}

# failed <wave>: a wave that failed. A provider error or hang pauses the
# mission (no round, exit 3, D58); anything else stops for a person (exit 2).
failed() {
  key_refused "$RESULT" "the $1 wave"
  local line; line="$(provider_error_line "$RESULT")"
  if [ -n "$line" ]; then
    bash "$here/pause.sh" "$feature" "provider error in the $1 wave, no round recorded: $line" >/dev/null
    stop 3 "provider error in the $1 wave, mission paused (no round): $line"
  fi
  stop 2 "the $1 wave failed: $RESULT"
}

# judged_tree (D246): reviewers, validators and the steward run in the mission's
# own checkout, and the guard can't see every way to write a file (sed -i, a
# script). A verdict reached on code no ticket integrated says nothing about the
# MR: each verdict not recorded yet is set aside, and a person looks. Nothing is
# reverted: the change may be theirs. Before a build wave, next.sh checks (B7).
judged_tree() {
  local d dirty v n s aside=""
  d="$(mission_dir "$feature")"; dirty="$(worktree_dirty "$d")"
  [ -n "$dirty" ] || return 0
  for v in "$d"/verdicts/*-code.md "$d"/verdicts/behavior.md "$d"/verdicts/health.md; do
    [ -f "$v" ] || continue
    n="$(verdict_history_count "$v")"
    if [ "$n" -gt 0 ] && cmp -s "$v" "${v%.md}.r$n.md"; then continue; fi
    s="$d/state/$(basename "$v" .md).dirty-tree-verdict.md"; mkdir -p "$d/state"; mv "$v" "$s"; aside+=" $s"
    if [ "$n" -gt 0 ]; then cp "${v%.md}.r$n.md" "$v"; fi
  done
  stop 2 "the checkout has changes no ticket made: $(dirty_names "$dirty"). A verdict on them would not be about the code in the MR.${aside:+ Set aside, not a round:$aside.} Look at them (git status, git diff), commit or remove them, then run again"
}

# wave <workflow.sh args...>: generates the wave, runs it; result in $RESULT.
wave() {
  local out wf judges=""
  cost_cap "$1"
  case "$1" in review-wave|validate|steward) judges=1; judged_tree ;; esac
  out="$(bash "$here/workflow.sh" "$@")" || stop 2 "workflow.sh $* failed: $out"
  wf="$(sed -n 's/^WORKFLOW_FILE: //p' <<<"$out")"
  [ -n "$wf" ] || stop 2 "workflow.sh $* printed no WORKFLOW_FILE"
  WAVE_FILE="$wf"
  say "wave $1: $wf ($runner)"
  case "$1" in build-wave|review-wave) doing "$1" "$(sed -n 's/^ *"key": "\([^"]*\)".*/\1/p' "$wf" | paste -sd' ' -)" ;; *) doing "$1" ;; esac
  local sp=""; if [ -t 2 ]; then spin "$1" & sp=$!; fi
  if RESULT="$(run_workflow "$wf")"; then WAVE_OK=1; else WAVE_OK=0; fi
  [ -z "$sp" ] || { kill "$sp" 2>/dev/null; wait "$sp" 2>/dev/null || true; printf '\r\033[K' >&2; }
  printf '%s\n' "$RESULT" > "$logs/$(basename "$wf" .js).result.json"
  # D85: what the wave cost, now. collect.sh and integrate.sh record it too, but a
  # mission that waits for a person before any build (a contract, an investigation,
  # a triage) showed $0 until then, and the day's cap (D207) did not count it.
  bash "$here/usage.sh" "$feature" >/dev/null 2>&1 || true
  # D258: and its runs, so the cockpit's timeline and cost are never a wave behind.
  [ "$runner" = fake ] || bash "$here/archive.sh" collect "$feature" >/dev/null 2>&1 || true
  [ -z "$judges" ] || judged_tree
}
# spin <wave>: a wave runs for minutes with no output; on a terminal only,
# show that it is alive and for how long (stderr: RESULT captures stdout).
spin() {
  local start=$SECONDS i=0 c='|/-\'
  while :; do
    printf '\r%s wave %s running %dm%02ds ' "${c:i++%4:1}" "$1" $(((SECONDS - start) / 60)) $(((SECONDS - start) % 60)) >&2
    sleep 1
  done
}

must() { # must <name> <args...>: a factory script that must succeed
  local out; out="$(bash "$here/$1" "${@:2}" 2>&1)" || stop 2 "$1 ${*:2} failed:
$out"
  [ -z "$out" ] || printf '%s\n' "$out"
}


# integrate <ticket> <patch> <what to say when it fails>. A broken setup is no
# round (D257): the wave's other tickets go on, then setup_stop ends the run.
SETUP=""
integrate() {
  local rc=0 out; out="$(mktemp)"; doing integrate "$1"
  bash "$here/integrate.sh" "$feature" "$1" "$2" 2>&1 | tee "$out" || rc="${PIPESTATUS[0]}"
  if [ "$rc" = 4 ]; then SETUP+="${SETUP:+$'\n'}$1: $(grep -m1 '✗' "$out" | sed 's/^ *✗ //')"$'\n'"  $(sed -n 's/^  No round recorded.*works: /then run: bash /p' "$out")"
  elif [ "$rc" != 0 ]; then say "$1: $3"; fi
  rm -f "$out"
}
setup_stop() {
  [ -z "$SETUP" ] || stop 2 "the setup, not the code, stopped the integration of $(grep -oE '^[^ :]+:' <<<"$SETUP" | tr -d : | paste -sd' ' -) (no round recorded). Repair it, then integrate the work already done, or it is built and paid for again:
$SETUP"
}

# --- one build wave: what the lead does per ticket ----------------------------
# Sets ASKED=1 when a worker's question waits for a human. Runs under set -e:
# every step that may fail on purpose says so.
build() {
  ASKED=0
  wave build-wave "$feature"
  local tickets t patch ok out q line rows
  tickets="$(node -e '
    const s = require("fs").readFileSync(process.argv[1], "utf8"); const m = s.match(/const ITEMS = (\[[\s\S]*?\n\]);/);
    if (!m) process.exit(1);
    for (const it of JSON.parse(m[1])) console.log(it.key);' "$WAVE_FILE")" || stop 2 "cannot read the tickets of $WAVE_FILE"
  [ -n "$tickets" ] || stop 2 "no ticket in $WAVE_FILE"
  if [ "$WAVE_OK" = 0 ]; then
    key_refused "$RESULT" "the build wave"
    line="$(provider_error_line "$RESULT")"
    if [ -n "$line" ]; then
      # A hang stops the wave after the other workers are done: their patches
      # are on disk and integrate; the rest wait for the provider (B12).
      for t in $tickets; do
        patch=""; [[ "$line" != "provider hang"* ]] || patch="$(bash "$here/locate-patch.sh" "$feature" "$t" 2>/dev/null)" || patch=""
        if [ -n "$patch" ]; then integrate "$t" "$patch" "integration failed, recorded as a round"
        else must record-no-patch.sh "$feature" "$t" --provider "$line"; fi
      done
      setup_stop
      stop 3 "provider error, mission paused (no round): $line"
    fi
    if grep -qi 'timed out' <<<"$RESULT"; then
      say "wave timed out: salvaging the workers' worktrees"
      for t in $tickets; do integrate "$t" null "salvage failed, recorded as a round"; done
      setup_stop
      return 0
    fi
    stop 2 "the build wave failed: $RESULT"
  fi
  # One row per ticket: ticket, patch, ok, then its output and error as base64.
  rows="$(node -e '
    let res; try { res = JSON.parse(process.argv[1]); } catch { process.exit(1); }
    if (!Array.isArray(res)) process.exit(1);
    for (const t of process.argv.slice(2)) {
      const r = res.find((x) => x && x.ticket === t) || {};
      const text = String(r.output || "") + "\n" + String(r.error || "");
      console.log([t, r.patch || "-", r.ok === false ? "no" : "yes", Buffer.from(text).toString("base64")].join(" "));
    }' "$RESULT" $tickets)" || stop 2 "cannot read the build wave's result: $RESULT"
  local dead="" starved="" why=""     # starved: the tickets a provider error stopped
  while read -r t patch ok out; do
    [ "$patch" != - ] || patch=""
    out="$(printf '%s' "$out" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>process.stdout.write(Buffer.from(s,"base64").toString()))')"
    if [ "$ok" = no ]; then
      # The other tickets of the wave may be done: they integrate first.
      if [ -n "$(key_error_line "$out")" ]; then dead="$out"; continue; fi
      line="$(provider_error_line "$out")"
      if [ -n "$line" ]; then
        starved+="${starved:+ }$t"; why="$line"; continue
      fi
    fi
    # dn-unescape-968: Pi refused to start the worker (a tree that isn't clean).
    # No worker ran, so it is no round: two were recorded as "no patch" in 6 seconds.
    if [ "$ok" = no ] && grep -q 'Worktree admission failed' <<<"$out"; then
      stop 2 "Pi refused to start the worker for $t (no round recorded): $(grep -m1 'Worktree admission failed' <<<"$out")
Files that make the tree dirty: $(dirty_names "$(worktree_dirty)")"
    fi
    if grep -q 'DECISION NEEDED:' <<<"$out"; then
      q="$(decision_question <<<"$out")"
      printf '%s\n' "$q" | bash "$here/human.sh" ask "$feature" "$t" --stdin > "$logs/ask-$t.log" 2>&1 \
        || stop 2 "human.sh ask failed for $t: $(cat "$logs/ask-$t.log")"
      cat "$logs/ask-$t.log"
      if grep -q 'AUTO-ANSWERED' "$logs/ask-$t.log"; then :
      elif grep -q '^HELD' "$logs/ask-$t.log"; then :      # D142: only that ticket waits
      elif grep -q 'ASKED' "$logs/ask-$t.log"; then ASKED=1
      else stop 2 "human.sh ask for $t said neither ASKED, HELD nor AUTO-ANSWERED"; fi
      continue
    fi
    [ -n "$patch" ] || patch="$(bash "$here/locate-patch.sh" "$feature" "$t" 2>/dev/null)" || patch=""
    if [ -n "$patch" ]; then
      integrate "$t" "$patch" "integration failed, recorded as a round"
    else
      must record-no-patch.sh "$feature" "$t"
    fi
  done <<<"$rows"
  for t in $starved; do must record-no-patch.sh "$feature" "$t" --provider "$why"; done
  setup_stop
  [ -z "$dead" ] || key_refused "$dead" "the build wave"
  [ -z "$starved" ] || stop 3 "provider error on $starved, mission paused (no round): $why"
}

# B6: the contract wave's critic must have written contract-critique.md in this
# wave. Its summary in the workflow result came back empty (eslint-10 twice,
# search-attrs-case once) and nobody could tell whether the critique was new.
critique_check() {
  local d c spec when nb sum
  d="$(mission_dir "$feature")"; c="$d/contract-critique.md"; spec="$d/spec.md"
  [ -f "$c" ] || stop 2 "the contract wave ended without $c: the critic did not write its critique. Run the contract wave again (B6)"
  critique_written "$c" || stop 2 "$c is empty: the critic's run ended before writing it. Run the contract wave again (B6)"
  when="$(date -r "$c" '+%H:%M:%S' 2>/dev/null || echo '?')"
  if [ ! "$c" -nt "$WAVE_FILE" ] || [ "$spec" -nt "$c" ]; then
    stop 2 "$c was not rewritten in this wave (last written $when, before the contract it should critique). Run the contract wave again (B6)"
  fi
  nb="$(critique_blocking "$c")"
  sum="$(node -e 'let j; try { j = JSON.parse(process.argv[1]); } catch { process.exit(0); }
    const v = (j && (j.value || j)) || []; const it = (Array.isArray(v) ? v : []).find((x) => x && x.key === "contract-critic");
    if (it && !String(it.output ?? "").trim()) console.log(" (the critic\x27s summary in the workflow result was empty)");' "$RESULT" 2>/dev/null || true)"
  say "contract critique rewritten at $when: ${nb:-0} [blocking] finding(s)$sum"
}

# ci_wait (D247): the mission's PR is open, and its CI is the only check that did
# not run on this machine. A run that ends before it does calls a red PR done
# (starttls-holds-requests). Reads next.sh again until no check is running, at
# most FACTORY_MERGE_WAIT minutes; a red check is then its ci-failed step.
# A push's checks take a moment to appear: up to a minute, when this run pushed.
pushed=""
ci_wait() {
  local limit="${FACTORY_MERGE_WAIT:-30}" t0=$SECONDS told="" waited
  [[ "$limit" =~ ^[0-9]+$ ]] || limit=30
  while [ "$step" = mr-open ]; do
    waited=$((SECONDS - t0)); [ "$waited" -lt $((limit * 60)) ] || return 0
    if ! grep -q '^Project CI on the MR: .* still running' <<<"$nxt"; then
      { [ -n "$pushed" ] && [ "$waited" -lt 60 ] && grep -q '^Project CI on the MR: not read' <<<"$nxt" \
        && grep -q '^https://github.com/' "$(mission_dir "$feature")/mr.url" && [ -d "$(git rev-parse --show-toplevel)/.github/workflows" ]; } || return 0
    fi
    [ -n "$told" ] || { told=1; say "waiting for the project's CI on the open PR (up to $limit min; stopping here loses nothing)"; }
    sleep "${FACTORY_MERGE_POLL:-15}"
    rm -f "$(git rev-parse --git-path "pi-factory-ci-$feature")"      # mr_checks keeps an answer for a minute
    nxt="$(bash "$here/next.sh" "$feature")" || stop 2 "next.sh failed: $nxt"
    step="$(sed -n '1s/^STEP: //p' <<<"$nxt")"
  done
}

# recover_integration (D251): integrate.sh died between the patch and its record.
# Its lock is still there and names a dead process, the ticket and the commit it
# started from. If that ticket's commit exists, only the record is missing: write
# it, or the ticket is built again and the mission stops on "no progress". If it
# doesn't, the half-applied patch goes to git stash and the ticket is built again.
recover_integration() {
  local lock pid t from rest c sha=""
  lock="$(integrate_lock "$feature")"; [ -f "$lock" ] || return 0
  read -r pid t from rest < "$lock" || true
  [ -n "${from:-}" ] || return 0
  if running "$pid"; then return 0; fi
  for c in $(git log --format=%H --grep='^Factory-Script: integrate' "$from..HEAD" 2>/dev/null || true); do
    [[ "$(git log -1 --format=%s "$c")" != *"($feature): $t" ]] || { sha="$c"; break; }
  done
  if [ -n "$sha" ]; then
    record_integrated "$feature" "$t" "$sha"; say "recovered $t: its commit ${sha:0:7} was made before the crash, and is now recorded"
  elif ! git diff --quiet HEAD -- . ":(exclude)$FACTORY_DIR"; then
    git stash push -q -m "factory: $feature/$t, integration killed" -- . ":(exclude)$FACTORY_DIR" || stop 2 "could not set aside the half-integrated patch of $t: look at git status, then run again"
    say "recovered $t: its half-integrated patch is in git stash, and the ticket is built again"
  fi
  rm -f "$lock"
}

# --- the loop -----------------------------------------------------------------
recover_integration
if [ "$preflight" = 1 ]; then must doctor.sh --quick "$feature"; fi
steps=0; last=""
while :; do
  keep_remote
  steps=$((steps + 1))
  [ "$steps" -le "$max_steps" ] || stop 2 "more than $max_steps steps: check the mission (next.sh $feature)"
  nxt="$(bash "$here/next.sh" "$feature")" || stop 2 "next.sh failed: $nxt"
  step="$(sed -n '1s/^STEP: //p' <<<"$nxt")"
  # Watchdog: the same state twice in a row means the last action changed nothing.
  # The state is next.sh's text and the mission's state files: a review set
  # aside (process failure, no verdict, bad format) leaves the same STEP: review
  # with a new marker in state/, and is run again; collect.sh escalates the
  # second one in a row, so this can't loop (3 of 5 missions, batch 2026-11-28).
  now="$nxt
$(sd="$(mission_dir "$feature")/state"; find "$sd" -type f 2>/dev/null | sort; cat "$sd"/*.not-run 2>/dev/null || true)"
  [ "$now" != "$last" ] || stop 2 "no progress at STEP: $step (the last action changed nothing)
$nxt"
  last="$now"
  say "step $steps: $step"; doing "$step"
  [ "$step" != mr-open ] || ci_wait
  case "$step" in
    paused)
      if [ "$steps" = 1 ]; then must pause.sh resume "$feature"; continue; fi
      printf '%s\n' "$nxt"; stop 3 "the mission paused itself" ;;
    install)
      must install.sh "$feature" ;;
    context-sync)
      must context.sh sync "$feature" ;;
    investigate)
      wave investigate "$feature"; [ "$WAVE_OK" = 1 ] || failed investigate ;;
    contract|design|validate|steward)
      wave "$step" "$feature"; [ "$WAVE_OK" = 1 ] || failed "$step"
      [ "$step" != contract ] || critique_check
      case "$step" in contract|design) ;; *) must collect.sh "$feature" ;; esac ;;
    behavior-stale)
      wave validate "$feature"; [ "$WAVE_OK" = 1 ] || failed validate
      must collect.sh "$feature" ;;
    tickets|behavior-fix|health-fix)
      task=all; [ "$step" = behavior-fix ] && task=fix-behavior; [ "$step" = health-fix ] && task=fix-health
      wave tickets "$feature" "$task"; [ "$WAVE_OK" = 1 ] || failed tickets ;;
    health)
      bash "$here/health.sh" check "$feature" || say "health check failed (recorded; the loop continues)" ;;
    verify)
      bash "$here/verify.sh" "$feature" || say "done condition failed (recorded; the loop continues)" ;;
    build)
      build
      if [ "$ASKED" = 1 ]; then
        printf '%s\n' "$(bash "$here/next.sh" "$feature")"; echo "WAITING: human (a worker asked a question)"; exit 0
      fi ;;
    review)
      wave review-wave "$feature"; [ "$WAVE_OK" = 1 ] || failed review
      must collect.sh "$feature" ;;
    # request-after-unbind-961: the run died between a review wave and its
    # collect. The next run met STEP: collect and stopped on "unknown step".
    collect)
      judged_tree
      must collect.sh "$feature" ;;
    pr)
      must metrics.sh "$feature"
      printf '%s\n' "$nxt"; echo "WAITING: human (pr)"; exit 0 ;;
    pr-draft)
      must metrics.sh "$feature"; must mr.sh "$feature" --draft; pushed=1 ;;
    mr-update)
      # D222: the same MR, the new commits. Its body from pr.md when a person wrote one, else from the record.
      must metrics.sh "$feature"
      if [ -s "$(mission_dir "$feature")/pr.md" ]; then must mr.sh "$feature"; else must mr.sh "$feature" --draft; fi
      pushed=1; rm -f "$(git rev-parse --git-path "pi-factory-ci-$feature")" ;;
    mr-open|closed)
      printf '%s\n' "$nxt"; exit 0 ;;
    *)
      printf '%s\n' "$nxt"
      if [[ "$HUMAN_STEPS" == *" $step "* ]]; then echo "WAITING: human ($step)"; exit 0; fi
      stop 2 "unknown step '$step'" ;;
  esac
done
