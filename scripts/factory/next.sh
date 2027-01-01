#!/usr/bin/env bash
# Reads a mission's files and prints its state and the next step.
# The first output line is machine-readable for the lead (/factory):
#   STEP: <code>
# Codes (human steps marked *, they notify you):
#   measure architect strategy-critic approve-strategy* mission job-done*   (a job, P22)
#   paused* grill* install context-sync investigate approve-conclusion* handoff* report*
#   contract approve* design approve-design* decide* tickets approve-tickets* coverage*
#   setup* build hand* review escalate* blocked* validate behavior-fix
#   behavior-stale health health-fix steward unverified* verify verify-failed* pr* pr-draft mr-update too-big*
#
# Usage: scripts/factory/next.sh <feature>
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

feature="${1:?usage: next.sh <feature>}"
dir="$(mission_dir "$feature")"
spec="$dir/spec.md"
critique="$dir/contract-critique.md"
# D101: an approval line with no human.sh row in decisions.tsv approves nothing.
UNRECORDED="The approval line has no /factory-approve record in decisions.tsv (written by hand or by an agent): it does not count. Approve with /factory-approve."
STATUS=""; HAND=""
shopt -s nullglob


step() {                                  # <code> <human explanation>
  local code="$1" cost=""; shift
  # B18, D211: the step where the person decides the merge carries what the
  # mission cost, from the run archive.
  if [ "$code" = pr ] && [ "${FACTORY_NOTIFY:-1}" != 0 ]; then
    cost=" · $(node "$here/mission-cost.mjs" "$(dirname "$(dirname "$(dirname "$(draft_patch "$feature" x)")")")/archive" "$feature" 2>/dev/null || true)"
  fi
  [[ "$HUMAN_STEPS" == *" $code "* ]] && notify "Factory: $feature waits for you" "$code: $*$cost"
  printf 'STEP: %s\n' "$code"
  printf 'Mission: %s (%s)\n' "$feature" "$dir"
  [ -n "$STATUS" ] && printf '%s' "$STATUS"
  [ -n "$HAND" ] && printf '%s' "$HAND"       # its own variable: several steps set STATUS anew
  printf '\nNEXT → %s\n' "$*"
  exit 0
}

# D67: a misspelled name or a switched branch stops here, before any step.
if ! why="$(mission_guard "$feature")"; then step blocked "$why"; fi
# P32: a change made by hand since the last step is recorded before anything commits over it.
# The cockpit and `factory status` only look (FACTORY_LOOK_ONLY, set by
# status.sh): they must not take a wave's marker or commit anything. Batch
# 2026-12-01: a cockpit open on three running missions removed each marker
# within two minutes, mid-wave.
[ -n "${FACTORY_LOOK_ONLY:-}" ] || note_hand_edits "$feature"
he="$(hand_edits_open "$feature")"
[ -z "$he" ] || HAND="Changed by hand, no reason given yet: $(paste -sd' ' - <<<"$he"). Give it: scripts/factory/human.sh why $feature \"<reason>\"."$'\n'
# get-port-7: run beside integrate.sh, next.sh read the state before its
# commit and said build again. Wait for it (a dead process's lock is ignored).
lock="$(integrate_lock "$feature")"; waited=""
while [ -f "$lock" ] && running "$(cut -d' ' -f1 "$lock" 2>/dev/null)"; do
  [ -n "$waited" ] || { echo "waiting for integrate.sh ($(cut -d' ' -f2- "$lock" 2>/dev/null)) to finish" >&2; waited=1; }
  sleep 1
done
# D111: plain writing, a warning on every step until its numbers say block.
pn="$(bash "$here/prose.sh" "$feature" --count 2>/dev/null || echo 0)"
[ "${pn:-0}" = 0 ] || STATUS+="Plain writing: $pn finding(s) by docs/agents/writing.md (scripts/factory/prose.sh $feature lists them)."$'\n'
# D88: a misspelled "## Frozen paths" heading would silently unfreeze the code
# the mission must not touch; stop before any step builds on it.
if [ -f "$spec" ] && bad="$(grep -nE '^#{1,6}[[:space:]]*[Ff]rozen' "$spec" | grep -vE ':## Frozen (paths|tests)[[:space:]]*$' | head -1)" && [ -n "$bad" ]; then
  step blocked "spec.md line ${bad%%:*} reads \"${bad#*:}\": the heading must be exactly \"## Frozen paths\" or \"## Frozen tests\", or the patch guard freezes nothing. Fix it, then next.sh again"
fi
# D232: the same for the tests a mission may change; each must be a file that is here.
if [ -f "$spec" ]; then
  if bad="$(grep -niE '^#{1,6}[[:space:]]*tests? to change' "$spec" | grep -vE ':## Tests to change[[:space:]]*$' | head -1)" && [ -n "$bad" ]; then
    step blocked "spec.md line ${bad%%:*} reads \"${bad#*:}\": the heading must be exactly \"## Tests to change\", or the patch guard reads no list. Fix it, then next.sh again"
  fi
  missing=""; while IFS= read -r p; do [ -z "$p" ] || git cat-file -e "$(mission_base "$feature"):./$p" 2>/dev/null || missing="$missing $p"; done < <(tests_to_change "$spec")
  [ -z "$missing" ] || step blocked "## Tests to change names what was not there before the mission:$missing. Name each existing test file by its exact path (no folder, no *); a new test needs no line. Fix it, then next.sh again"
fi
# D93: a refactor is only safe against tests that pin today's behavior.
if [ -f "$spec" ] && [ "$(verdict_field "$spec" Intent)" = refactor ]; then
  ft="$(frozen_tests "$spec")"
  [ -n "$ft" ] || step blocked "a refactor needs the tests that pin today's behavior: list them under \"## Frozen tests\" in spec.md (e.g. - test/characterization/), then next.sh again"
  missing=""; while IFS= read -r p; do case "$p" in *[*?]*) continue ;; esac; [ -e "$p" ] || missing="$missing $p"; done <<<"$ft"
  [ -z "$missing" ] || step blocked "## Frozen tests names what doesn't exist here:$missing. Run the refactor on a branch that has the characterization tests"
fi
if [ -f "$dir/state/PAUSED.md" ]; then
  ra="$(sed -n 's/^\*\*Resume after:\*\* //p' "$dir/state/PAUSED.md")"
  [ -z "$ra" ] || [ ! "$(date '+%F %H:%M')" \< "$ra" ] || step paused "a quota window: wait until $ra, then /factory $feature (nothing to do before; a run now fails the same way)"
  step paused "resume: scripts/factory/pause.sh resume $feature (shows where it stopped), then next.sh again"
fi
if [ -f "$dir/state/open-question.md" ]; then
  STATUS="$(cat "$dir/state/open-question.md")"$'\n'
  qt="$(sed -n 's/^\*\*Ticket:\*\* //p' "$dir/state/open-question.md" | head -1)"
  rr=""; [ -n "$qt" ] && [ -n "$(ticket_marker "$feature" "$qt" 2>/dev/null)" ] \
    && rr=" $qt is integrated: if its code is right and only its review must run again (a contract you amended, a FAIL no patch can change), /factory-rereview $feature $qt <why> sends it to review instead of build (F4)."
  step decide "human: answer with /factory-decide $feature <your answer, and why>. Irreversible choices never default (D47).$rr"
fi
# P22, the architect step: a job (one line from a person) is measured by
# scripts, planned by the architect, approved once, then run mission by mission.
if [ ! -f "$spec" ] && [ -f "$dir/job.md" ]; then
  st="$dir/strategy.md"
  if [ ! -f "$dir/measures.md" ] || [ "$dir/job.md" -nt "$dir/measures.md" ]; then
    step measure "scripts/factory/measure.sh $feature (tests, history, nesting, churn, importers, mutation scores from the last report; no model)"
  fi
  [ -f "$st" ] || step architect "scripts/factory/workflow.sh architect $feature (architect, fresh: options, choice and missions from the measurements, per docs/agents/strategy-format.md)"
  if ! problems="$(node "$here/strategy.mjs" check "$dir" "$FACTORY_DIR" "$feature" 2>&1)"; then
    STATUS="Strategy refused by its check:"$'\n'"$problems"$'\n'
    rejected=("$dir"/state/strategy.rejected-*.md)
    [ ${#rejected[@]} -lt 2 ] || step blocked "the architect's strategy failed its check three times: read $st and the problems above; fix job.md (a clearer job) or write the strategy yourself"
    step architect "scripts/factory/workflow.sh architect $feature (the strategy goes back to the architect with these problems)"
  fi
  # Doubt before a person reads it (D107): a critic of another family attacks
  # the plan; a [blocking] finding sends it back to the architect.
  sh12="$(sha256 "$st" | cut -c1-12)"; crit="$dir/strategy-critique.md"
  if ! approved_by_human "$st" Strategy approve-strategy; then
    if [ ! -f "$crit" ] || ! grep -q "^\*\*Strategy:\*\* $sh12" "$crit"; then
      step strategy-critic "scripts/factory/workflow.sh strategy-critic $feature (another family, fresh: attacks the plan before you read it)"
    fi
    if grep -q '^\[blocking\]\|^- \[blocking\]' "$crit"; then
      STATUS="The critic's blocking findings:"$'\n'"$(grep -E '^(- )?\[blocking\]' "$crit")"$'\n'
      rejected=("$dir"/state/strategy.rejected-*.md)
      [ ${#rejected[@]} -lt 2 ] || step blocked "the critic blocked the strategy after two rewrites: read $st and $crit, then decide (fix job.md, edit the strategy, or approve it as it is with /factory-approve $feature strategy)"
      step architect "scripts/factory/workflow.sh architect $feature (the strategy goes back to the architect with the critic's findings)"
    fi
  fi
  if ! approved_by_human "$st" Strategy approve-strategy; then
    hint=""; approval_unrecorded "$st" Strategy approve-strategy && hint=" $UNRECORDED"
    STATUS="$(sed -n '/^## Choice/,/^## Missions/p' "$st" | sed '$d')"$'\n'
    nb="$(grep -cE '^(- )?\[non-blocking\]' "$crit" 2>/dev/null || true)"; [ "${nb:-0}" -eq 0 ] || STATUS+="The critic left $nb non-blocking finding(s) in $crit."$'\n'
    step approve-strategy "human, once: read $st (options, choice, missions, decisions for the team) and $crit, then /factory-approve $feature strategy. To change it: edit it, or delete it and run /factory $feature (the architect writes it again).$hint"
  fi
  STATUS="Missions of job $feature:"$'\n'
  next_m=""
  while IFS=$'\t' read -r m intent after; do
    b="$(mission_dir "$m")/verdicts/behavior.md"; mr="$(mission_dir "$m")/mr.url"
    state="not started"; [ -f "$(mission_dir "$m")/spec.md" ] && [ -n "$(git log -1 --format=%h -- "$(mission_dir "$m")/issues" 2>/dev/null)" ] && state="in progress"
    [ "$(verdict_field "$b" Result)" = PASS ] && state="validated"
    [ -s "$mr" ] && state="MR opened"
    STATUS+="  $m ($intent${after:+, after $after}): $state"$'\n'
    if [ -z "$next_m" ] && [ "$state" != "MR opened" ]; then next_m="$m"; fi
  done < <(node "$here/strategy.mjs" list "$dir")
  [ -n "$next_m" ] || step job-done "every mission of $feature has its MR, each on top of the one before: merge them in order (each deletes its branch, and GitLab moves the next MR onto the target), then scripts/factory/retro.sh close <mission> after each merge"
  err="$(mktemp)"
  if ! out="$(job_switch "$feature" "$next_m" 2>"$err")"; then rm -f "$err"; step blocked "$out"; fi
  sw="$(cat "$err")"; rm -f "$err"; [ -z "$sw" ] || STATUS+="${sw#factory: }"$'\n'
  step mission "continue with mission $next_m on branch $(git branch --show-current): run the loop for $next_m (next.sh $next_m) in this session"
fi
# A mission written from a strategy starts after the one it builds on (P22).
after="$(verdict_field "$spec" After)"
if [ -n "$after" ] && [ "$after" != "-" ] && [ "$(verdict_field "$(mission_dir "$after")/verdicts/behavior.md" Result)" != PASS ]; then
  step blocked "$feature builds on $after, which isn't validated yet: finish $after first (/factory $after), then /factory $feature on a branch that has its work"
fi
[ -f "$spec" ] || step grill "human, main session: /grill-with-docs, then /to-spec → $spec. Or give the factory a job instead: /factory-job <name> \"<what you want>\" (the architect plans it)"
# D116: the mission on its own branch before any step writes its state.
err="$(mktemp)"
if ! out="$(mission_switch "$feature" "$spec" 2>"$err")"; then rm -f "$err"; step blocked "$out"; fi
sw="$(cat "$err")"; rm -f "$err"; [ -z "$sw" ] || STATUS+="${sw#factory: }"$'\n'

# D140 (P31): a dependency mission's install runs before the contract, by a
# script, so the author can run the new version. A person's hand commit
# recorded with /factory-deps (D124) does the same and skips this step.
if [ -n "$(install_commands "$spec")" ] && ! grep -q $'\tdeps\t' "$dir/decisions.tsv" 2>/dev/null; then
  step install "scripts/factory/install.sh $feature (the npm commands under ## Dependencies, install scripts off; commits the manifest and lockfile; no model)"
fi
# D99: a bug between services is investigated before any contract. Context
# repos are cloned read-only; explorers map one repo each, fresh; the
# investigator concludes where the fix belongs and how to reproduce it.
# D213: a mission with an issue.md is a triage. Its spec is the factory's fixed
# text; any other spec beside an issue's text stops here, before a script acts
# on a line of it (P39).
triage=""; is_triage "$spec" && triage=1
if [ -n "$triage" ] && [ "$(verdict_field "$spec" Intent)" != exploration ]; then
  step blocked "$dir holds issue.md, so this mission is a triage: it classes the issue and builds nothing (D213). Its spec must say **Intent:** exploration. To build from it, write the spec in a new mission, with no issue.md"
fi
if investigation_applies "$spec"; then
  inv="$dir/investigation.md"; intent="$(verdict_field "$spec" Intent)"
  if [ -z "$triage" ] && ! out="$(bash "$here/context.sh" check "$feature" 2>&1)"; then
    STATUS="$out"$'\n'
    step context-sync "scripts/factory/context.sh sync $feature (clone the context repos read-only, record the commits read)"
  fi
  rounds="$(investigation_rounds "$dir")"; limit="$FACTORY_INVESTIGATE_ROUNDS"
  need=""
  maps=""; while IFS= read -r n; do [ -s "$dir/context/$n.md" ] || maps+=" $n"; done < <(context_repos "$spec" | cut -f1; [ -n "$triage" ] || echo home)
  [ -z "$maps" ] || need="briefs for$maps"
  [ -n "$need" ] || [ -f "$inv" ] || need="the investigator's first pass"
  open="$(open_questions "$dir")"
  [ -n "$need" ] || [ -z "$open" ] || [ "$rounds" -ge "$limit" ] || need="answers to $(cut -f1 <<<"$open" | tr '\n' ' ' | sed 's/ $//')"
  if [ -z "$need" ] && ! grep -q '^## Conclusion' "$inv"; then need="a conclusion"; fi
  belongs="$(fix_belongs "$inv")"
  if [ -n "$triage" ]; then
    # A triage's conclusion names a class, not where a fix belongs; a class that
    # rests on a probe names the probe, and the file is in the record.
    belongs=here; class="$(triage_class "$inv")"; probe="$(verdict_field "$inv" Probe | tr -d '`')"
    if [ -z "$need" ]; then
      case " $TRIAGE_CLASSES " in *" ${class:-?} "*) ;; *) need="**Class:** in the conclusion, one of: $TRIAGE_CLASSES (it says ${class:-nothing})" ;; esac
    fi
    if [ -z "$need" ]; then
      case "$class" in reproduced|already-fixed)
        case "$probe" in *..*) need="a **Probe:** path with no .. in it (it says $probe)" ;; "$dir"/probes/*) [ -f "$probe" ] || need="the probe the conclusion names ($probe is not a file)" ;;
          *) need="**Probe:** in the conclusion, a file under $dir/probes/ (class $class rests on one; it says ${probe:-nothing})" ;; esac ;;
      esac
    fi
  fi
  if [ -z "$need" ] && [ -z "$belongs" ]; then need="**Fix belongs:** in the conclusion (here, or a context repo)"; fi
  if [ -z "$need" ] && [ "$belongs" != here ] && ! context_repos "$spec" | cut -f1 | grep -qxF "$belongs"; then
    need="a **Fix belongs:** that names here or a context repo (it says $belongs)"
  fi
  if [ -z "$need" ] && [ "$belongs" != here ] && [ ! -s "$dir/finding-for-$belongs.md" ]; then
    need="the finding for $belongs (finding-for-$belongs.md)"
  fi
  if [ -z "$need" ] && [ "$belongs" = here ] && [ "$intent" = bugfix ]; then
    repro=""; for t in "$dir"/issues/*-reproduce-*.md; do [ -f "$t" ] && [ -n "$(verdict_field "$t" Test)" ] && repro="$t"; done
    [ -n "$repro" ] || need="a reproduction ticket (issues/01-reproduce-<slug>.md with a **Test:** line)"
  fi
  if [ -n "$need" ]; then
    STATUS="Investigation round $rounds of $limit"$'\n'
    if [ "$rounds" -lt "$limit" ]; then
      step investigate "scripts/factory/workflow.sh investigate $feature (missing: $need; explorers fresh, one repo each, then the investigator)"
    fi
    step escalate "human: the investigation used its $limit rounds and still lacks $need. Read $inv; add context to the spec, or raise FACTORY_INVESTIGATE_ROUNDS and run next.sh again"
  fi
  if ! conclusion_approved "$inv"; then
    hint=""; approval_unrecorded "$inv" Conclusion approve-conclusion && hint=" $UNRECORDED"
    [ -z "$triage" ] || step approve-conclusion "human: the triage classes the issue as $class. Read $inv and $dir/issue.md${probe:+, and run $probe}, then /factory-approve $feature conclusion.$hint"
    step approve-conclusion "human: read $inv (and the reproduction ticket, if any), then /factory-approve $feature conclusion, or edit the spec and next.sh again.$hint"
  fi
  if [ "$belongs" != here ]; then
    step handoff "human: the fix belongs in $belongs. Send $dir/finding-for-$belongs.md to that repo's team. This mission changes nothing here; it ends at this step"
  fi
  [ -z "$triage" ] || step report "human: the issue's class is $class, approved: $inv. A triage builds nothing and writes no spec; the mission ends here. To fix it, write a spec in a new mission${probe:+ (the probe $probe is its reproduction)}"
  if [ "$intent" = exploration ]; then
    step report "human: the approved investigation is the deliverable: $inv. Nothing is built; the mission ends here"
  fi
fi
# B9: an amendment stays open until spec.md changes after it was sent, so a
# contract author that stopped (a question, an error) never leads to G1.
open_amendments=()
for a in "$dir"/amendments/*.md; do
  [ -f "$a" ] && amendment_open "$a" "$spec" && open_amendments+=("$a")
done
# D140: the critic's [blocking] findings go back to the author in the next
# round, with no person between, until the critic has had its rounds.
crounds="$(contract_rounds "$dir")"; reround=""
if has_contract "$spec" && critique_written "$critique" && [ ${#open_amendments[@]} -eq 0 ] && ! contract_approved "$spec" \
   && [ "$(critique_blocking "$critique")" -gt 0 ] && [ "$crounds" -lt "$FACTORY_CONTRACT_ROUNDS" ] && critique_current "$dir" "$critique"; then
  reround=1
  STATUS="Critic round $crounds of $FACTORY_CONTRACT_ROUNDS left [blocking] findings: the author applies them in round $((crounds + 1)), no person needed."$'\n'
fi
if ! has_contract "$spec" || ! critique_written "$critique" || [ ${#open_amendments[@]} -gt 0 ] || [ -n "$reround" ]; then
  [ -f "$critique" ] && ! critique_written "$critique" && STATUS+="contract-critique.md is empty: the critic's run ended before writing it (B6). The contract wave runs again."$'\n'
  unsent=""
  for a in "${open_amendments[@]}"; do
    grep -q '^\*\*Status:\*\* pending' "$a" && continue
    unsent="${unsent:+$unsent, }$(basename "$a") ($(sed -n 's/^\*\*Status:\*\* //p' "$a" | head -1))"
  done
  [ -n "$unsent" ] && STATUS="Amendment not in the contract yet: $unsent. spec.md hasn't changed since it was sent; the author runs again with it."$'\n'
  step contract "scripts/factory/workflow.sh contract $feature (author, then critic, fresh, other families)"
fi
# D245: what a flagged mission still asks a person depends on how critical it is.
level=""; level_why=""
if auto_approve_on "$spec"; then IFS=$'\t' read -r level level_why < <(criticality "$spec"); fi
if ! contract_approved "$spec"; then
  # D141: G1 approves itself when the critic's last round blocks nothing, or
  # the critic used its rounds (D140); an open question stopped us above.
  critique_current "$dir" "$critique" || STATUS+="The critic of round $crounds hasn't written its critique yet: its wave still runs, or stopped before the critic. Wait for it, or run the contract wave again. G1 doesn't approve itself on the older critique (D144)."$'\n'
  # D229: only run.sh approves. A look (status.sh, the runner's heartbeat) that
  # approved mid-wave made the contract newer than its critique, and B6 stopped
  # a mission whose critic had passed it (request-queue-class, batch 2026-12-15).
  if [ -z "${FACTORY_LOOK_ONLY:-}" ] && [ -n "$level" ] && [ "$level" != high ] && critique_current "$dir" "$critique"; then
    nb="$(critique_blocking "$critique")"; cr="$(contract_rounds "$dir")"
    if [ "${nb:-0}" -eq 0 ] || { [ "$cr" -ge "$FACTORY_CONTRACT_ROUNDS" ] && [ "$level" = low ]; }; then
      why="critic round $cr: no [blocking] finding"
      [ "${nb:-0}" -eq 0 ] || why="critic rounds used ($cr of $FACTORY_CONTRACT_ROUNDS), $nb [blocking] finding(s) left open in contract-critique.md"
      FACTORY_AUTO=1 bash "$here/human.sh" approve "$feature" "$why" >/dev/null
      exec bash "$0" "$feature"
    fi
  fi
  hint=""
  case "$level" in high|normal) hint=" Criticality $level: $level_why." ;; esac
  [ "$(critique_blocking "$critique")" -gt 0 ] && hint="$hint The critic used its $FACTORY_CONTRACT_ROUNDS rounds and still lists [blocking] findings (D140): approve with them on the record, or /factory-amend $feature \"<change>\" for another round."
  # D126: from the third round on, say which blocking findings name a wrong
  # change that would pass (deps-node-22: 6 critiques, 5 amendments, 63 min).
  shopt -s nullglob; am=("$(dirname "$spec")"/amendments/*.md); shopt -u nullglob
  if [ ${#am[@]} -ge 2 ] && [ "$(critique_blocking "$critique")" -gt 0 ]; then
    nb="$(grep -cE '^(### .*|(- )?)\[blocking\]' "$critique" || true)"; np="$(grep -cE '^(- )?Passes wrongly:' "$critique" || true)"
    hint="$hint Contract round $(( ${#am[@]} + 1 )): $np of $nb blocking finding(s) name a wrong change that would pass. Approving accepts the others; it is recorded."
  fi
  approval_unrecorded "$spec" Contract approve && hint="$hint $UNRECORDED"
  who="$(verdict_field "$spec" Reviewer)"
  step approve "G1, human${who:+ (and $who, who will review the MR)}: read the contract and $critique, then /factory-approve $feature (or /factory-amend $feature \"<change>\").$hint"
fi

# D94: the shape of the code, approved before any ticket (feature, refactor).
if design_needed "$spec"; then
  design="$dir/design.md"
  [ -f "$design" ] || step design "scripts/factory/workflow.sh design $feature (designer, fresh: call stacks, files, types and slices, per docs/agents/design-format.md)"
  if ! design_approved "$design"; then
    [ -z "$level" ] || IFS=$'\t' read -r level level_why < <(criticality "$spec" "$design")
    if [ -z "${FACTORY_LOOK_ONLY:-}" ] && [ -n "$level" ] && [ "$level" != high ] && design_covers "$design" "$spec"; then
      FACTORY_AUTO=1 bash "$here/human.sh" approve "$feature" design "it names every contract ID" >/dev/null
      exec bash "$0" "$feature"
    fi
    who="$(verdict_field "$spec" Reviewer)"; hint=""
    [ "$level" != high ] || hint=" Criticality high: $level_why."
    approval_unrecorded "$design" Design approve-design && hint="$hint $UNRECORDED"
    step approve-design "G1b, human${who:+ (and $who, who will review the MR)}: read $design, then /factory-approve $feature design. To change it, edit it or delete it and run next.sh (the designer writes it again).$hint"
  fi
fi

tickets=("$dir"/issues/*.md)
# D52: tickets come from the ticket writer (or by hand), and wait for a human.
if [ -f "$dir/state/tickets.pending" ]; then
  # D141: the tickets approve themselves when the writer wrote some and their
  # ## Covers together are exactly the contract's assertion IDs, and they name
  # no critical path that the spec and the design didn't (D245).
  # D256: a plan with a piece no person could review goes back to the writer
  # before anyone reads it, twice at most; then the person sees why.
  plan_ok=1; plan="$(bash "$here/pieces.sh" plan "$feature" 2>&1)" || plan_ok=0
  refused=("$dir"/state/tickets-refused-*/)
  if [ "$plan_ok" = 0 ] && [ -z "${FACTORY_LOOK_ONLY:-}" ] && [ ${#refused[@]} -lt 2 ] && grep -q '^\*\*Task:\*\* all' "$dir/state/tickets.pending"; then
    old="$dir/state/tickets-refused-$((${#refused[@]} + 1))"; mkdir -p "$old"
    for t in "${tickets[@]}"; do [[ "$(basename "$t")" == *-reproduce-* ]] || mv -- "$t" "$old/"; done
    grep '^VIOLATION' <<<"$plan" > "$old/why.txt"
    bash "$here/checkpoint.sh" "$feature" >/dev/null
    STATUS="The ticket plan was refused:"$'\n'"$(cat "$old/why.txt")"$'\n'
    step tickets "scripts/factory/workflow.sh tickets $feature all (the plan goes back to the ticket writer: a piece is too big to review, $old/why.txt)"
  fi
  pieces="$(sed -n 's/^\*\*Piece:\*\*[^0-9]*\([0-9][0-9]*\).*/\1/p' ${tickets[@]+"${tickets[@]}"} /dev/null | sort -u | grep -c . || true)"
  shown=("$spec"); [ ! -f "$dir/design.md" ] || shown+=("$dir/design.md")
  rise=""; [ -z "$level" ] || rise="$(comm -23 <(critical_paths "$spec" ${tickets[@]+"${tickets[@]}"}) <(critical_paths "${shown[@]}") | paste -sd, - | sed 's/,/, /g')"
  if [ -z "${FACTORY_LOOK_ONLY:-}" ] && [ -n "$level" ] && [ -z "$rise" ] && [ "$plan_ok" = 1 ] && [ "$pieces" -le 1 ] && [ -n "$(find "$dir/issues" -name '*.md' -newer "$dir/state/tickets.pending" 2>/dev/null | head -1)" ] \
     && [ "$(for t in "${tickets[@]}"; do ticket_covers "$t"; done | grep '^VAL-' | sort -u)" = "$(contract_ids "$spec" | sort -u)" ]; then
    FACTORY_AUTO=1 bash "$here/human.sh" approve "$feature" tickets >/dev/null
    exec bash "$0" "$feature"
  fi
  STATUS="$(cat "$dir/state/tickets.pending")"$'\n'"Tickets now: $(ls "$dir/issues" 2>/dev/null | tr '\n' ' ')"$'\n'"$plan"$'\n'
  step approve-tickets "human: review .scratch/$feature/issues/ (edit, split or delete freely), then /factory-approve $feature tickets${rise:+. Criticality high: they name $rise, new since the contract}"
fi
# D99: an investigation's reproduction ticket alone doesn't replace the ticket writer.
only_repro=1; for t in "${tickets[@]}"; do [[ "$(basename "$t")" == *-reproduce-* ]] || only_repro=0; done
if [ ${#tickets[@]} -eq 0 ] || { [ "$only_repro" = 1 ] && ! grep -q $'\tapprove-tickets\t' "$dir/decisions.tsv" 2>/dev/null; }; then
  step tickets "scripts/factory/workflow.sh tickets $feature all (ticket writer, fresh; you approve the result). Or write them by hand per docs/agents/ticket-format.md."
fi

if ! out="$(bash "$here/coverage.sh" "$feature" 2>&1)"; then
  STATUS="$out"$'\n'
  step coverage "fix what the VIOLATION lines say: '## Covers' or the pieces in the tickets, or amend the contract (G2)"
fi

load_commands
if [ -z "$FACTORY_TEST_CMD" ] && [ "${FACTORY_ALLOW_NO_TESTS:-0}" != "1" ]; then
  step setup "human: factory setup --write (finds and rehearses the test and lint commands, D102), or set FACTORY_TEST_CMD in .factory/commands.env yourself; then commit it. The factory never integrates without tests (D44)."
fi

# A review's verdict counts only once collect.sh records it (round, model,
# D38): before that, nothing builds on it. A lead that skipped collect froze the
# round counter, so escalation never came (learning loop E11).
unrecorded=()
for v in "$dir"/verdicts/*-code.md; do
  [ -f "$v" ] || continue
  head -1 "$v" | grep -Eq '— round [0-9]+' || unrecorded+=("$(basename "$v")")
done
if [ ${#unrecorded[@]} -gt 0 ]; then
  STATUS="Written, not recorded yet: ${unrecorded[*]}"$'\n'
  step collect "scripts/factory/collect.sh $feature (records each verdict as a round; then next.sh again)"
fi

compute_ticket_state "$feature"
in_list() { local x="$1"; shift; local y; for y in "$@"; do [ "$x" = "$y" ] && return 0; done; return 1; }
STATUS="Tickets"$'\n'
for t in "${tickets[@]}"; do
  name="$(ticket_name "$t")"; num="$(ticket_num "$t")"; state="build"
  [ -n "${T_PASSED[$num]:-}" ] && state="PASS"
  in_list "$name" "${T_REVIEW[@]}"   && state="review"
  in_list "$name" "${T_ESCALATE[@]}" && state="ESCALATE"
  in_list "$name" "${T_BLOCKED[@]}"  && state="blocked"
  in_list "$name" "${T_HAND[@]}"     && state="by hand"
  in_list "$name" "${T_ASKED[@]}"    && state="asked"
  STATUS+="$(printf '  %-36s %-9s round %s' "$name" "$state" "${T_ROUND[$name]:-0}")"$'\n'
done

# D256: a piece grew past what a person can review, and regrouping didn't help.
if [ -f "$dir/state/too-big" ]; then
  big="$(bash "$here/pieces.sh" over "$feature" | head -1)"
  if [ -n "$big" ]; then
    IFS=$'\t' read -r bp bn bt <<<"$big"
    step too-big "human: piece $bp has $bn changed lines, more than a person reviews at once; most of them come from $bt. Split it: scripts/factory/reset-ticket.sh $feature $bt --revert \"<why>\" takes its code back, then cut $dir/issues/$bt.md into smaller tickets before the next run. Or take it as it is: /factory-accept-size $feature $bt \"<why>\" (the PR shows your reason)."
  fi
  [ -n "${FACTORY_LOOK_ONLY:-}" ] || rm -f "$dir/state/too-big"
fi

if [ ${#T_REVIEW[@]} -gt 0 ]; then
  later=""; [ ${#T_ESCALATE[@]} -gt 0 ] && later="; ${T_ESCALATE[*]} wait for the human afterwards, run this step now"
  step review "scripts/factory/workflow.sh review-wave $feature (${#T_REVIEW[@]} ticket(s); fresh reviewers, other family$later)"
fi
if [ ${#T_BUILD[@]} -gt 0 ]; then
  extra=""
  [ ${#T_BUILD[@]} -gt "$FACTORY_MAX_PARALLEL" ] && extra=", first $FACTORY_MAX_PARALLEL of ${#T_BUILD[@]}"
  # The table may show ESCALATE or blocked tickets: they wait for the human
  # after this step, they don't stop it.
  [ ${#T_ESCALATE[@]} -gt 0 ] && extra+="; ${T_ESCALATE[*]} wait for the human afterwards, run this step now"
  [ ${#T_HAND[@]} -gt 0 ] && extra+="; ${T_HAND[*]} wait for a person's commit (by hand), run this step now"
  [ ${#T_ASKED[@]} -gt 0 ] && extra+="; ${T_ASKED[*]} wait for an answer, asked once nothing else can run (D142)"
  # B7: Pi's worktree admission refuses the whole wave on any change or
  # untracked file; say so before the wave starts, naming the files.
  dirty="$(worktree_dirty "$dir")"
  [ -z "$dirty" ] || step blocked "human: Pi's worktrees refuse a tree with changes or untracked files, and the build wave would fail at its start: $(dirty_names "$dirty"). Commit, remove or git-ignore them, then next.sh again"
  step build "scripts/factory/workflow.sh build-wave $feature (${#T_BUILD[@]} ticket(s)$extra), then integrate.sh per patch"
fi
# D142: nothing else can build or review: the oldest held question goes to the
# person, as open-question.md (one at a time: /factory-decide answers it).
if [ ${#T_ASKED[@]} -gt 0 ]; then
  first="$(for n in "${T_ASKED[@]}"; do printf '%s\t%s\n' "$(sed -n 's/^\*\*Asked:\*\* //p' "$dir/state/$n.asked" | head -1)" "$n"; done | sort | head -1 | cut -f2)"
  if git ls-files --error-unmatch -- "$dir/state/$first.asked" >/dev/null 2>&1; then git mv -f -- "$dir/state/$first.asked" "$dir/state/open-question.md"
  else mv -f -- "$dir/state/$first.asked" "$dir/state/open-question.md"; fi
  bash "$here/checkpoint.sh" "$feature" >/dev/null
  notify "Factory: $feature needs a decision" "$(awk 'NR > 3' "$dir/state/open-question.md" | head -3)"
  exec bash "$0" "$feature"
fi
# B3: a ticket only a person may change (CI, hooks, the factory): never a worker.
if [ ${#T_HAND[@]} -gt 0 ]; then
  cmds="$(for n in "${T_HAND[@]}"; do printf '/factory-deliver %s %s "<what you did>"; ' "$feature" "$n"; done)"
  step hand "human: ${T_HAND[*]} change(s) only paths reserved for people ($(for n in "${T_HAND[@]}"; do sed -n 's/^\*\*Files:\*\* //p' "$dir/state/$n.by-hand"; done | paste -sd';' - | sed 's/;/; /g')). Make the change, commit it, then ${cmds%; }."
fi
if [ ${#T_ESCALATE[@]} -gt 0 ]; then
  # examples-passwd-v3: the reviewer asked for an amendment, the person
  # amended, the contract wave applied it, and the lead stopped again for the
  # /factory-rereview the stuck file itself names. An amendment written after
  # that stuck file is the person's answer: the review runs again by itself.
  # Once: the next stuck file would be newer than the amendment.
  for n in "${T_ESCALATE[@]}"; do
    grep -qs '^the reviewer says the contract must change' "$dir/state/$n.stuck" || continue
    for a in "$dir"/amendments/*.md; do
      [ -f "$a" ] && [ "$a" -nt "$dir/state/$n.stuck" ] || continue
      FACTORY_DECISION_WHO="factory (amended contract)" bash "$here/reset-ticket.sh" "$feature" "$n" --review \
        "the contract was amended after this review asked for it (amendments/$(basename "$a"))" >/dev/null 2>&1 \
        && exec bash "$0" "$feature"
    done
  done
  # D158: a stuck ticket didn't fail its rounds (it may be at round 0); its file says why.
  # server-split: when a review could not finish, the contract is not the cause.
  why=""; advice=""; contract=""; for n in "${T_ESCALATE[@]}"; do
    if grep -qsE '^two review(s| runs) ' "$dir/state/$n.stuck"; then
      p="$(grep -m1 '^- \[process\]' "$dir/state/$n.stuck" | cut -c3-400 || true)"
      why+="$n: two reviews could not finish${p:+. The reviewer: $p} (state/$n.stuck). "
      advice+=" For $n, repair what stopped the review, then /factory-rereview $feature $n <what you changed>."; continue
    fi
    contract=1
    if [ -f "$dir/state/$n.stuck" ]; then why+="$n is stuck: $(head -1 "$dir/state/$n.stuck") (state/$n.stuck). "
    else why+="$n failed $FACTORY_ROUND_LIMIT rounds. "; fi
  done
  [ -z "$contract" ] || advice="Usually the contract or spec is wrong: /factory-amend $feature \"<change>\", then /factory-rereview $feature <ticket> <why> for integrated code that stands.$advice"
  step escalate "human: $why${advice# }"
fi
if [ ${#T_BLOCKED[@]} -gt 0 ]; then
  missing=""
  for name in "${T_BLOCKED[@]}"; do [ -z "${T_MISSING[$name]:-}" ] || missing+="${missing:+; }$name names ticket ${T_MISSING[$name]}, which doesn't exist"; done
  [ -z "$missing" ] || step blocked "human: $missing. Fix its '## Blocked by' (None when nothing blocks it)."
  step blocked "human: ${T_BLOCKED[*]} can't start. Check '## Blocked by' for cycles."
fi

b="$dir/verdicts/behavior.md"
[ -f "$b" ] || step validate "scripts/factory/workflow.sh validate $feature (fresh, main checkout, holds the instrument)"
r="$(verdict_field "$b" Result)"; n="$(verdict_round "$b")"
if [ "$r" != "PASS" ]; then
  # Code changed since the failing verdict (fix tickets built): validate again.
  verdict_is_fresh "$(verdict_field "$b" Commit)" \
    || step validate "fix tickets are built since the failing behavior verdict: scripts/factory/workflow.sh validate $feature"
  if [ -n "$n" ] && [ "$n" -ge "$FACTORY_ROUND_LIMIT" ]; then
    step escalate "human: behavior still failing at round $n. Review the contract (/factory-amend)."
  fi
  step behavior-fix "scripts/factory/workflow.sh tickets $feature fix-behavior (one fix ticket per finding in $b; you approve them, D25, D52)"
fi
behavior_verdict_is_fresh "$(verdict_field "$b" Commit)" \
  || step behavior-stale "behavior paths changed since the behavior verdict: scripts/factory/workflow.sh validate $feature"

# D40: unverified assertions are not passes. Ship them only on a human's word.
unverified_step() {                    # <verdict> <label>
  local accepted id missing=""
  accepted=" $(accepted_unverified "$spec" | tr '\n' ' ') "
  for id in $(verdict_unverified_ids "$1"); do
    [[ "$accepted" == *" ALL "* || "$accepted" == *" $id "* ]] || missing+=" $id"
  done
  if [ -n "$missing" ]; then
    step unverified "human: $2 PASS leaves${missing} unverified. Prove them, or /factory-accept-unverified $feature <ids|ALL> <why> to ship them as Known limits."
  fi
}
unverified_step "$b" behavior

# G5, code health (D49, D50): the deterministic ratchet first, then the steward.
report="$dir/health/report.md"; h="$dir/verdicts/health.md"
if [ ! -f "$report" ] || ! code_verdict_is_fresh "$(verdict_field "$report" Commit)"; then
  step health "scripts/factory/health.sh check $feature (ratchet + repo tool; no model involved)"
fi
if [ "$(verdict_field "$report" Result)" != "PASS" ]; then
  STATUS="$(sed -n '/^## Ratchet/,/^## Changed/p' "$report")"$'\n'
  step health-fix "scripts/factory/workflow.sh tickets $feature fix-health (the health report fails; one fix ticket per cause). If a worse metric is justified, a human runs health.sh baseline and commits it with the reason."
fi
if [ ! -f "$h" ] || ! code_verdict_is_fresh "$(verdict_field "$h" Commit)"; then
  step steward "scripts/factory/workflow.sh steward $feature (code steward, fresh, other family; judges the whole mission diff against docs/agents/quality-bar.md)"
fi
if [ "$(verdict_field "$h" Result)" != "PASS" ]; then
  n="$(verdict_round "$h")"
  if [ -n "$n" ] && [ "$n" -ge "$FACTORY_ROUND_LIMIT" ]; then
    step escalate "human: code health still failing at round $n. Discuss the quality bar or the design."
  fi
  step health-fix "scripts/factory/workflow.sh tickets $feature fix-health (one fix ticket per finding in $h; you approve them)"
fi
unverified_step "$h" "code steward"

# P23: the done condition, as commands a script runs; no model judges it.
if [ -n "$(done_commands "$spec")" ]; then
  vf="$dir/verify.md"
  if [ ! -f "$vf" ] || ! code_verdict_is_fresh "$(verdict_field "$vf" Commit)"; then
    step verify "scripts/factory/verify.sh $feature (runs each command under \"## Done when\"; a non-zero exit is expected when it fails: continue the loop)"
  fi
  if [ "$(verdict_field "$vf" Result)" != PASS ]; then
    STATUS="$(sed -n '/^- `/,$p' "$vf")"$'\n'
    step verify-failed "human: the done condition fails (above, and $vf). Either the work isn't done (fix tickets: scripts/factory/workflow.sh tickets $feature fix-health after adding the failure to verdicts/health.md as a finding), or the condition is wrong (/factory-amend $feature \"<new done condition>\"). Then next.sh again"
  fi
fi

# F7: once the MR is open, or the mission closed without one, /pr is done.
if [ -s "$dir/mr.url" ]; then
  mr_line="$(head -1 "$dir/mr.url")"
  case "$mr_line" in
    local:*) step closed "nothing left: closed without an MR (${mr_line#local: }). If the retro isn't saved yet: /skill:mission-retro" ;;
    *)
      # D222: the mission was amended after its MR opened, and every gate above passes again.
      [ ! -e "$dir/mr.stale" ] || step mr-update "scripts/factory/mr.sh $feature (a person amended the mission after its MR opened: push the new commits and update $mr_line; no person needed)"
      # The project's own CI: the gates above all ran on this machine.
      ci="$(mr_checks "$feature" "$mr_line")"
      if [ -n "$ci" ]; then
        ci_bad="$(awk -F'\t' '$1 == "fail" || $1 == "cancel" { print $2 }' <<<"$ci" | paste -sd';' - | sed 's/;/; /g')"   # a job's name may hold a comma
        ci_run="$(awk -F'\t' '$1 == "pending"' <<<"$ci" | grep -c . || true)"; ci_all="$(grep -c . <<<"$ci")"
        [ -z "$ci_bad" ] || step ci-failed "human: the project's CI fails on the MR ($mr_line): $ci_bad. Every factory gate ran on this machine only. Read the failing job, fix it (by hand, or scripts/factory/fix.sh), push; next.sh reads the checks again within a minute. Don't merge it red."
        if [ "$ci_run" -gt 0 ]; then STATUS+="Project CI on the MR: $ci_run of $ci_all checks still running."$'\n'
        else STATUS+="Project CI on the MR: all $ci_all checks pass."$'\n'; fi
      else
        STATUS+="Project CI on the MR: not read (needs gh and a GitHub pull request with checks)."$'\n'
      fi
      step mr-open "the MR is open: $mr_line. After it merges: scripts/factory/retro.sh close $feature (its review comments join the retro). Edited pr.md? scripts/factory/mr.sh $feature updates the MR" ;;
  esac
fi
# D141: no person before the PR: the factory opens it as a draft, with a body
# from the record; /pr can rewrite it, the merge stays a person's.
if auto_approve_on "$spec"; then
  step pr-draft "scripts/factory/metrics.sh $feature, then scripts/factory/mr.sh $feature --draft (a draft PR, its body from the record; no person needed)"
fi
step pr "scripts/factory/metrics.sh $feature → /pr (Evidence, written to $dir/pr.md) → scripts/factory/mr.sh $feature opens the MR → /skill:mission-retro (private: retro.sh save)"
