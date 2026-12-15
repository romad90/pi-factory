#!/usr/bin/env bash
# Per-mission metrics, from the mission's files and git history (D26).
# Paste the output into the MR's Evidence section via /pr. Across missions,
# these are the numbers that show whether Step 2 is real (ADR-001 §10).
#
# Usage: scripts/factory/metrics.sh <feature> [--json]
#        scripts/factory/metrics.sh --all [--json]   every mission in the repo, and the total (D97)
#        scripts/factory/metrics.sh <feature> --committee   the seven committee numbers, as JSON (D192)
#        scripts/factory/metrics.sh --all --tsv             the same, one row per mission
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

# D97 (P14): across missions. Each mission's numbers come from this same
# script in JSON; the totals and cost per MR are computed from them.
if [ "${1:-}" = --all ]; then
  shopt -s nullglob
  if [ "${2:-}" = --tsv ]; then
    dirs=(); for s in "$FACTORY_DIR"/*/spec.md; do dirs+=("$(dirname "$s")"); done
    FACTORY_TEST_RE="$FACTORY_TEST_RE" FACTORY_CODE_RE="$FACTORY_CODE_RE" exec node "$here/committee.mjs" --tsv ${dirs[@]+"${dirs[@]}"}
  fi
  rows=()
  for s in "$FACTORY_DIR"/*/spec.md; do
    m="$(basename "$(dirname "$s")")"
    rows+=("$(bash "$0" "$m" --json)")
  done
  printf '%s\n' "${rows[@]}" | node "$here/metrics-all.mjs" "${2:-}"
  exit 0
fi

feature="${1:?usage: metrics.sh <feature> [--json] | --all [--json]}"
json="${2:-}"
dir="$(mission_dir "$feature")"
spec="$dir/spec.md"
[ -f "$spec" ] || die "no spec at $spec"
if [ "$json" = --committee ]; then FACTORY_TEST_RE="$FACTORY_TEST_RE" FACTORY_CODE_RE="$FACTORY_CODE_RE" exec node "$here/committee.mjs" "$dir"; fi

intent="$(verdict_field "$spec" Intent)"
assertions="$(contract_ids "$spec" | grep -c . || true)"
amendments="$(grep -cE '^\s*- \*\*(Amended|Withdrawn):\*\*' "$spec" || true)"

shopt -s nullglob
tickets=0; fixes=0; first_pass=0; rounds=0; reviewed=0; tokens=0; det_fail=0; unchecked=0
for t in "$dir"/issues/*.md; do
  tickets=$((tickets + 1))
  name="$(ticket_name "$t")"
  [[ "$name" == *-fix-* ]] && fixes=$((fixes + 1))
  v="$dir/verdicts/${name}-code.md"
  [ -f "$v" ] || continue
  reviewed=$((reviewed + 1))
  n="$(verdict_round "$v")"; n="${n:-1}"
  rounds=$((rounds + n))
  # D38: first pass = the first recorded round passed (history, not the agent's word).
  r1="${v%.md}.r1.md"; [ -f "$r1" ] || r1="$v"
  [ "$(verdict_field "$r1" Result)" = "PASS" ] && first_pass=$((first_pass + 1))
  for h in "${v%.md}".r*.md; do
    case "$(verdict_field "$h" Brief)" in integrate|worker-no-patch|patch-guard) det_fail=$((det_fail + 1)) ;; esac
    grep -qE "worker's last self-check: (never run|FAIL)" "$h" 2>/dev/null && unchecked=$((unchecked + 1))
  done
done

models=(); behavior_rounds="-"; evidence="-"
for v in "$dir"/verdicts/*.md; do
  [[ "$v" =~ \.r[0-9]+\.md$ ]] && continue
  m="$(verdict_field "$v" Model)"; [ -n "$m" ] && [ "$m" != none ] && models+=("$m")
  k="$(verdict_field "$v" Tokens)"; [[ "$k" =~ ^[0-9]+$ ]] && tokens=$((tokens + k))
done
b="$dir/verdicts/behavior.md"
if [ -f "$b" ]; then
  behavior_rounds="$(verdict_round "$b")"
  read -r ep ef eu < <(verdict_evidence_counts "$b")
  evidence="$ep proven, $ef failed, $eu unverified"
fi
health="-"; steward="-"
[ -f "$dir/health/report.md" ] && health="$(verdict_field "$dir/health/report.md" Result)"
if [ -f "$dir/verdicts/health.md" ]; then
  read -r hp hf hu < <(verdict_evidence_counts "$dir/verdicts/health.md")
  steward="$(verdict_field "$dir/verdicts/health.md" Result) (round $(verdict_round "$dir/verdicts/health.md")): $hp met, $hf failed, $hu unverified"
fi
guard=0
for h in "$dir"/verdicts/*-code.r*.md; do [ "$(verdict_field "$h" Brief)" = patch-guard ] && guard=$((guard + 1)); done
decisions=0; auto=0; by_factory=0
if [ -f "$dir/decisions.tsv" ]; then      # P8: human interventions vs questions the resolver settled (D70)
  auto="$(awk -F'\t' 'NR > 1 && $3 == "auto"' "$dir/decisions.tsv" | wc -l | tr -d ' ')"
  # D226: a row the factory wrote itself (auto gates, the resolver, its own
  # re-reviews, the issue file) is not a person's decision.
  by_factory="$(awk -F'\t' 'NR > 1 && ($3 == "auto" || $7 ~ /^factory \(/ || $7 == "issue file")' "$dir/decisions.tsv" | wc -l | tr -d ' ')"
  decisions=$(( $(wc -l < "$dir/decisions.tsv") - 1 - by_factory ))
fi
usage_line="-"
if [ -s "$dir/usage.tsv" ]; then      # D85: tokens per run, from pi-subagents' metadata
  # No cached token at all is a gateway that doesn't report it, not a 0% hit
  # rate (a gateway that caches may still return no cache fields). Input
  # ($5) leaves out cache reads and writes ($7, $8): the tokens sent are
  # their sum, and the cached share is of that sum (get-port-7 printed 640%).
  usage_line="$(awk -F'\t' 'NR > 1 { r++; i += $5 + $7 + $8; o += $6; c += $7; t += $10; if ($3 ~ /worker/) w += $5 + $6 }
    END { cached = c ? sprintf("%.0f%% cached", 100 * c / i) : "cache not reported"
          printf "%d runs · %.1fM in (%s), %.1fk out · %d turns · workers %.1fM", r, i / 1e6, cached, o / 1e3, t, w / 1e6 }' "$dir/usage.tsv")"
fi
models_list=""
[ ${#models[@]} -gt 0 ] && models_list="$(printf '%s\n' "${models[@]}" | sort -u | paste -sd, - | sed 's/,/, /g')"
# D77: every role's models, from the runs workflow.sh recorded (judges only before).
if [ -s "$dir/runs.tsv" ]; then
  models_list="$(awk -F'\t' 'NR > 1 && $5 != "" { k = $4 ": " $5 ($6 != "" ? " (" $6 ")" : ""); if (!(k in seen)) { seen[k] = 1; n[$4]++ } c[k]++ }
    END { for (k in c) print k " ×" c[k] }' "$dir/runs.tsv" | sort | paste -sd';' - | sed 's/;/; /g')"
fi

first="$(git log --reverse --format=%ct -- "$dir" | awk 'NR == 1')"
last="$(git log -1 --format=%ct -- "$dir")"
cycle="-"
# D89: P8 counts a hand commit as an intervention. Every commit a factory
# script makes carries a Factory-Script trailer; the others, from the
# mission's first commit on, were made by hand (repairs, resets, merges).
# They end at the mission's last factory commit once a later factory commit
# (another mission on this branch) follows it: --all counted every later
# mission's commits into the earlier ones (86 hand commits on the gym, 20 real).
hand="-"
start="$(git log --reverse --format=%H -- "$dir" | awk 'NR == 1')"
own="$(git log --format='%H %(trailers:key=Factory-Script,valueonly,separator=%x2C)' HEAD -- "$dir" | awk 'NF > 1 && !f { print $1; f = 1 }')"
if [ -z "$own" ]; then
  # squash-merged: the count mr.sh archived when the PR opened, on the mission's branch
  archived="$(node -e 'try { const h = require(process.argv[1]).handCommits; if (Number.isInteger(h)) console.log(h) } catch {}' \
    "$(dirname "$(dirname "$(dirname "$(draft_patch "$feature" x)")")")/archive/$feature/metrics.json")"
  if [ -n "$archived" ]; then hand="$archived"
  elif [ -n "$start" ]; then hand="not measured (no factory commit of this mission on this branch: squash-merged, or started before D89)"; fi
else                                     # after the spec commit, which is the human's by design
  end=HEAD
  [ "$(git log --first-parent --format='%(trailers:key=Factory-Script,valueonly)' "$own..HEAD" | grep -c . || true)" = 0 ] || end="$own"
  # first parent only: commits a merge from main brings in are nobody's repair
  marked="$(git log --first-parent --no-merges --format='%(trailers:key=Factory-Script,valueonly)' "$start..$end" | grep -c . || true)"
  total="$(git log --first-parent --no-merges --format=%H "$start..$end" | wc -l | tr -d ' ')"
  hand=$(( total - marked ))
fi
if [ -n "$first" ] && [ -n "$last" ]; then
  h=$(( (last - first) / 3600 ))
  cycle="$((h / 24))d $((h % 24))h"
fi

pct() { [ "$2" -gt 0 ] && echo "$(( 100 * $1 / $2 ))%" || echo "-"; }

# D97: what scoring found (scores.tsv), and the mission's numbers as JSON.
scores_line="-"
if [ -s "$dir/scores.tsv" ]; then
  scores_line="$(awk -F'\t' 'NR > 1 { n++; if ($7 == "fail") { f++; d[$6]++ } }
    END { printf "%d judged, %d fail", n, f; s = ""; for (k in d) s = s (s ? ", " : "") k " " d[k]; if (s) printf " (%s)", s }' "$dir/scores.tsv")"
fi
if [ "$json" = --json ]; then
  hours=null; [ -n "$first" ] && [ -n "$last" ] && hours=$(( (last - first) / 3600 ))
  FEATURE="$feature" INTENT="$intent" TICKETS="$tickets" REVIEWED="$reviewed" FIRST="$first_pass" ROUNDS="$rounds" DET="$det_fail" \
  DECISIONS="$decisions" BYFACTORY="$by_factory" AUTO="$auto" HAND="$hand" HOURS="$hours" GUARD="$guard" MODELS="$models_list" \
  FACTORY_VERSION="$(node -p 'require(process.argv[1]).version' "$FACTORY_PACKAGE_ROOT/package.json" 2>/dev/null || cat .factory/VERSION 2>/dev/null || true)" \
  USAGE="$dir/usage.tsv" SCORES="$dir/scores.tsv" MRURL="$dir/mr.url" node -e '
    const fs = require("fs"), e = process.env, num = (v) => (/^\d+$/.test(v || "") ? Number(v) : null);
    const rd = (f) => { try { return fs.readFileSync(f, "utf8"); } catch { return ""; } };
    const u = rd(e.USAGE).split("\n").slice(1).filter(Boolean).map((l) => l.split("\t"));
    const sc = rd(e.SCORES).split("\n").slice(1).filter(Boolean).map((l) => l.split("\t"));
    console.log(JSON.stringify({ mission: e.FEATURE, intent: e.INTENT || null, tickets: num(e.TICKETS), reviewed: num(e.REVIEWED),
      firstPass: num(e.FIRST), rounds: num(e.ROUNDS), deterministicFails: num(e.DET), guardBlocks: num(e.GUARD),
      decisions: num(e.DECISIONS), factoryDecisions: num(e.BYFACTORY), autoAnswered: num(e.AUTO), handCommits: num(e.HAND), cycleHours: e.HOURS === "null" ? null : Number(e.HOURS),
      runs: u.length, tokensIn: u.reduce((a, c) => a + Number(c[4] || 0), 0), tokensOut: u.reduce((a, c) => a + Number(c[5] || 0), 0),
      cost: Math.round(u.reduce((a, c) => a + Number(c[8] || 0), 0) * 100) / 100,
      scored: sc.length, scoreFails: sc.filter((c) => c[6] === "fail").length,
      mr: rd(e.MRURL).trim() || null,
      // What the mission ran with, so a comparison can say what differed.
      factory: e.FACTORY_VERSION || null, models: e.MODELS || null }));'
  exit 0
fi

cat <<EOF
### Factory metrics: $feature

| Metric | Value |
|---|---|
| Intent | ${intent:-not set} |
| Assertions in contract | $assertions |
| Contract amendments after drafting | $amendments |
| Tickets (of which fix tickets) | $tickets ($fixes) |
| First-pass review rate | $(pct "$first_pass" "$reviewed") ($first_pass/$reviewed) |
| Rounds, total (of which deterministic fails: integration, no patch) | $rounds ($det_fail) |
| Failed integrations handed over without a passing self-check (D78) | $unchecked |
| Behavior validation rounds | ${behavior_rounds:--} |
| Behavior assertions (evidence or label) | $evidence |
| Code health: ratchet and repo tool (G5) | $health |
| Code steward, quality bar items (G5) | $steward |
| Patches blocked by the patch guard | $guard |
| Human decisions logged (target: 5 or fewer, P8) | $decisions |
| Decisions the factory logged itself (auto gates, resolver, its re-reviews, D226) | $by_factory |
| Hand commits in the mission (each one an intervention, P8) | $hand |
| Questions answered by the resolver (auto, unreviewed until a human reads them) | $auto |
| Cycle time (first → last mission commit) | $cycle |
| Tokens reported in verdicts | $( [ "$tokens" -gt 0 ] && echo "$tokens" || echo "not reported" ) |
| Models used (role: model ×runs) | ${models_list:--} |
| Tokens (usage.tsv, D85) | $usage_line |
| Scored runs (scores.tsv, D97) | $scores_line |
EOF
