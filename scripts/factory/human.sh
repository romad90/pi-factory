#!/usr/bin/env bash
# One-word human gates (D43). Each command writes the line a human used to
# type by hand, logs it to .scratch/<feature>/decisions.tsv, and checkpoints.
# The lead runs them through /factory-approve, /factory-decide, /factory-amend.
#
# Usage:
#   human.sh approve           <feature> [note]        G1: the contract
#   human.sh approve           <feature> tickets       the tickets the ticket writer proposed
#   human.sh approve           <feature> design [note] G1b: the program design (D94)
#   human.sh approve           <feature> conclusion    an investigation's conclusion (D99)
#   human.sh job               <name> <what you want>  a job for the architect (P22)
#   human.sh approve           <job> strategy          the architect's plan: writes each mission's spec
#   human.sh ask               <feature> <ticket|-> <question>      (lead, when relaying)
#   human.sh ask               <feature> <ticket|-> --stdin < question
#   human.sh decide            <feature> <answer> [why...]
#   human.sh decide            <feature> --stdin < answer-and-why
# --stdin reads the text verbatim (D68): the lead passes it in a quoted
# heredoc, so backticks, $ and quotes in a question or answer stay text.
#   human.sh amend             <feature> <change...>
#   human.sh accept-unverified <feature> <VAL-…,VAL-…|ALL> <why...>
#   human.sh accept-size       <feature> <ticket> <why...>   D256: a piece over the review limit, taken as it is
#   human.sh deps              <feature> [<commit>] <what you changed...>   D124: record a dependency change made by hand (or --stdin)
#   human.sh deliver           <feature> <ticket> [<commit>] <what you did...>   B3: record a person's commit as a ticket's integration (or --stdin)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

cmd="${1:?usage: human.sh <job|approve|ask|decide|amend|accept-unverified|accept-size|deps|deliver|why> <feature> ...}"
text_arg_early() { if [ "${1:-}" = --stdin ]; then tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//'; else printf '%s' "$*"; fi; }
feature="${2:?usage: human.sh $cmd <feature> ...}"
shift 2
# D75: a fix-lane reviewer may ask too. A fix has no spec, only a request
# under light/<slug>; ask and decide work there, the contract gates don't.
light=""
if [ ! -f "$(mission_dir "$feature")/spec.md" ] && [ -f "$(mission_dir "light/${feature#light/}")/request.md" ]; then
  light="${feature#light/}"; feature="light/$light"
  case "$cmd" in ask|decide) ;; *) die "$cmd needs a mission; $light is a fix (fix lane: ask and decide only)" ;; esac
fi
dir="$(mission_dir "$feature")"; spec="$dir/spec.md"
# P32: a change made by hand before this command is recorded on its own.
[ -n "$light" ] || [ "$cmd" = job ] || note_hand_edits "$feature"
# P22, the architect step: a job is one line from a person; the factory
# measures, the architect plans, the person approves the plan once.
if [ "$cmd" = job ]; then
  text="$(text_arg_early "$@")"
  [ -n "$text" ] || die "usage: human.sh job <name> <what you want, in one line> (or --stdin)"
  [[ "$feature" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "a job's name is lowercase words and dashes: $feature"
  [ ! -e "$dir/job.md" ] && [ ! -e "$spec" ] || die "$dir already holds a job or a mission: pick another name"
  mkdir -p "$dir"
  printf '# Job: %s\n\n**Asked:** %s%s\n\n%s\n' "$feature" "$(date +%F)" "$(w="$(git config user.name 2>/dev/null || true)"; [ -n "$w" ] && printf ' by %s' "$w")" "$text" > "$dir/job.md"
  bash "$here/checkpoint.sh" "$feature" >/dev/null
  echo "Job $feature recorded. The factory measures the code, then the architect proposes a strategy: /factory $feature"
  exit 0
fi
if [ "$cmd" = approve ] && [ "${1:-}" = strategy ] && [ -f "$dir/job.md" ]; then
  shift
  st="$dir/strategy.md"
  [ -f "$st" ] || die "no strategy at $st yet: run /factory $feature"
  if approved_by_human "$st" Strategy approve-strategy; then echo "The strategy is already approved: nothing to do. /factory $feature continues."; exit 0; fi
  out="$(node "$here/strategy.mjs" check "$dir" "$FACTORY_DIR" "$feature" 2>&1)" || die "the strategy doesn't pass its check:"$'\n'"$out"
  who="$(approver)"; line="$(date +%F)${who:+ — by $who}${1:+ — $*}"
  tmp="$(mktemp)"
  awk -v line="**Strategy approved:** $line" 'index($0, "**Strategy approved:**") == 1 { next }
    { print } /^# / && !done { print ""; print line; done = 1 }' "$st" > "$tmp"
  mv "$tmp" "$st"
  decision_log "$feature" - approve-strategy "Approve the architect's strategy" "approved${who:+ by $who}" strategy
  echo "Strategy approved. Missions:"
  node "$here/strategy.mjs" create "$dir" "$FACTORY_DIR" "$feature" "strategy approved $line"
  while IFS=$'\t' read -r m _ _; do bash "$here/checkpoint.sh" "$m" >/dev/null; done < <(node "$here/strategy.mjs" list "$dir")
  bash "$here/checkpoint.sh" "$feature" >/dev/null
  echo "Each mission starts at its contract: /factory $feature continues with the first."
  exit 0
fi
[ -n "$light" ] || [ -f "$spec" ] || die "no spec at $spec"
# D141: an approval the factory gives itself (next.sh, FACTORY_AUTO=1) is
# logged as "factory (auto)", never as the person whose git config runs it.
auto_who=""; [ "${FACTORY_AUTO:-0}" != 1 ] || { auto_who="factory (auto)"; export FACTORY_APPROVER="$auto_who"; }
checkpoint() { if [ -n "$light" ]; then bash "$here/checkpoint.sh" --light "$light"; else bash "$here/checkpoint.sh" "$feature"; fi; }
q="$dir/state/open-question.md"

# The text argument(s), or stdin with --stdin; newlines become spaces.
text_arg() {                           # <args...>
  if [ "${1:-}" = --stdin ]; then tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//'
  else printf '%s' "$*"; fi
}

# Insert or replace a "**Label:** value" line right under the contract heading.
set_contract_line() {                  # <label> <value>
  local tmp; tmp="$(mktemp)"
  awk -v label="$1" -v value="$2" '
    index($0, "**" label ":**") == 1 { next }
    { print }
    /^## Validation contract/ && !done { print ""; print "**" label ":** " value; done = 1 }' "$spec" > "$tmp"
  mv "$tmp" "$spec"
}

case "$cmd" in
  approve)
    if [ "${1:-}" = tickets ]; then
      [ -f "$dir/state/tickets.pending" ] || die "no tickets waiting for approval"
      task="$(verdict_field "$dir/state/tickets.pending" Task)"
      rm -f "$dir/state/tickets.pending"
      shopt -s nullglob; list=("$dir"/issues/*.md)
      decision_log "$feature" - approve-tickets "Approve the tickets ($task)" "approved: ${#list[@]} ticket(s)${auto_who:+, their Covers equal the contract IDs}" tickets "$auto_who"
      # B3: a ticket that changes only paths the patch guard reserves for people
      # (CI, hooks, the factory) would go to a worker bound to be refused
      # (deps-node-22 ticket 03). It goes to the person instead.
      hand=()
      for t in "${list[@]}"; do
        name="$(ticket_name "$t")"
        [ ! -f "$dir/state/$name.integrated" ] && files="$(ticket_for_people "$t")" || continue
        mkdir -p "$dir/state"
        printf '**Files:** %s\n**Why:** only paths reserved for people (the patch guard refuses them to workers)\n' "$files" > "$dir/state/$name.by-hand"
        hand+=("$name: $files")
      done
      bash "$here/checkpoint.sh" "$feature" >/dev/null
      echo "Tickets approved (${#list[@]} in issues/). Coverage (G2) runs next."
      for h in ${hand[@]+"${hand[@]}"}; do
        echo "${h%%: *} changes only paths reserved for people (${h#*: }): no worker builds it. Make the change, commit it, then /factory-deliver $feature ${h%%: *} \"<what you did>\"."
      done
      exit 0
    fi
    if [ "${1:-}" = conclusion ]; then
      inv="$dir/investigation.md"
      grep -q '^## Conclusion' "$inv" 2>/dev/null || die "no '## Conclusion' in $inv yet"
      belongs="$(fix_belongs "$inv")"; what="the fix belongs ${belongs:-here}"
      ! is_triage "$dir/spec.md" || what="the issue's class is $(triage_class "$inv")"   # D213
      tmp="$(mktemp)"
      awk -v d="$(date +%F)" 'index($0, "**Conclusion approved:**") == 1 { next }
        { print } /^## Conclusion/ && !done { print ""; print "**Conclusion approved:** " d; done = 1 }' "$inv" > "$tmp"
      mv "$tmp" "$inv"
      decision_log "$feature" - approve-conclusion "Approve the investigation's conclusion" "approved: $what" investigation
      bash "$here/checkpoint.sh" "$feature" >/dev/null
      echo "Conclusion approved ($what)."
      exit 0
    fi
    if [ "${1:-}" = design ]; then
      shift
      design="$dir/design.md"
      [ -f "$design" ] || die "no design at $design yet: run scripts/factory/workflow.sh design $feature"
      if design_approved "$design"; then echo "G1b is already approved: nothing to do."; exit 0; fi
      who="$(approver)"; tmp="$(mktemp)"
      awk -v line="**Design approved:** $(date +%F)${who:+ — by $who}${1:+ — $*}" '
        index($0, "**Design approved:**") == 1 { next }
        { print }
        /^# / && !done { print line; done = 1 }' "$design" > "$tmp"
      grep -q '^\*\*Design approved:\*\*' "$tmp" || { printf '%s\n\n' "**Design approved:** $(date +%F)${who:+ — by $who}${1:+ — $*}" | cat - "$design" > "$tmp"; }
      mv "$tmp" "$design"
      decision_log "$feature" - approve-design "G1b: approve the program design" "approved${who:+ by $who}${auto_who:+${1:+: $*}}" design "$auto_who"
      bash "$here/checkpoint.sh" "$feature" >/dev/null
      echo "G1b approved: the ticket writer reads $design next."
      exit 0
    fi
    has_contract "$spec" || die "no validation contract in $spec yet"
    # An approval counts once: a second /factory-approve of an approved contract
    # (a lead relaying it again) logged a second decision and inflated the count.
    if contract_approved "$spec"; then
      echo "G1 is already approved (on $(approval_date "$spec" Contract)): nothing to do."; exit 0
    fi
    if [ -f "$dir/contract-critique.md" ] && [ "$(critique_blocking "$dir/contract-critique.md")" -gt 0 ]; then
      echo "Note: the critique still lists [blocking] findings. Approving means you accept them as they are."
    fi
    who="$(approver)"
    set_contract_line "Contract approved" "$(date +%F)${who:+ — by $who}${1:+ — $*}"
    decision_log "$feature" - approve "G1: approve the validation contract" "approved${auto_who:+${1:+: $*}}" contract "$auto_who"
    echo "G1 approved."
    ;;

  ask)
    ticket="${1:?usage: human.sh ask <feature> <ticket|-> <question>}"; shift
    question="$(text_arg "$@")"
    [ -n "$question" ] || die "usage: human.sh ask <feature> <ticket|-> <question> (or --stdin)"
    # D70: a settled question is answered here, logged as "auto", and the
    # ticket rebuilds with the answer in decisions.tsv; the human can overturn it.
    if [ "${FACTORY_RESOLVER:-1}" != 0 ] && settled="$(bash "$here/resolve.sh" "$feature" "$ticket" "$question")"; then
      rule="${settled%%$'\t'*}"; auto="${settled#*$'\t'}"
      decision_log "$feature" "$ticket" auto "$question" "$auto" ticket "factory ($rule)"
      checkpoint >/dev/null
      echo "AUTO-ANSWERED ($rule): $auto"
      echo "Logged in $(mission_dir "$feature")/decisions.tsv as auto, unreviewed. Continue: the ticket rebuilds with the answer."
      exit 0
    fi
    # D142: a ticket's question holds that ticket only; every other ticket
    # and step runs on, and next.sh asks the person once nothing else can run.
    held=""; [ -z "$light" ] && [ -f "$dir/issues/$ticket.md" ] && held="$dir/state/$ticket.asked"
    asked=0
    [ -f "$dir/decisions.tsv" ] && asked="$(awk -F'\t' -v t="$ticket" 'NR > 1 && $2 == t && ($3 == "decide" || $3 == "auto")' "$dir/decisions.tsv" | wc -l | tr -d ' ')"
    mkdir -p "$dir/state"
    { printf '**Ticket:** %s\n**Asked:** %s\n\n%s\n' "$ticket" "$(date '+%F %H:%M')" "$question"
      if [ "$asked" -ge 2 ]; then
        printf '\nQuestion %s on %s. Several questions on one ticket usually mean it is too big or underspecified: you can also answer by shrinking it (split it, or move assertions to another ticket), or reset it (scripts/factory/reset-ticket.sh %s %s).\n' \
          "$((asked + 1))" "$ticket" "$feature" "$ticket"
      fi; } > "${held:-$q}"
    if [ -n "$held" ]; then
      echo "HELD: $ticket waits for an answer (state/$ticket.asked); continue the loop: every ticket and step that doesn't need it runs on, and next.sh asks the person when nothing else can run."
    else
      notify "Factory: $feature needs a decision" "$question"
      echo "ASKED: question recorded in $q. Answer with: /factory-decide ${light:-$feature} <your answer, and why>"
    fi
    ;;

  decide)
    if [ "${1:-}" = --stdin ]; then answer="$(text_arg --stdin)"; set --
    else answer="${1:-}"; shift || true; fi
    [ -n "$answer" ] || die "usage: human.sh decide <feature> <answer> [why...] (or --stdin)"
    ticket="-"; question="(no recorded question)"
    if [ -f "$q" ]; then
      ticket="$(verdict_field "$q" Ticket)"
      question="$(awk 'NR > 3 && /^$/ { exit } NR > 3' "$q" | tr '\n' ' ' | sed 's/ *$//')"
      rm -f "$q"
    fi
    decision_log "$feature" "${ticket:--}" decide "$question" "$answer${1:+ — $*}" ticket
    echo "Decision logged in $dir/decisions.tsv. Briefs list that file, so the next run reads it."
    ;;

  amend)
    [ $# -gt 0 ] || die "usage: human.sh amend <feature> <change...>"
    mkdir -p "$dir/amendments"
    a="$dir/amendments/$(date +%Y%m%d-%H%M%S).md"
    printf '# Amendment request\n**Status:** pending\n**Requested:** %s\n\n%s\n' "$(date +%F)" "$*" > "$a"
    tmp="$(mktemp)"; grep -v '^\*\*Contract approved:\*\*' "$spec" > "$tmp"; mv "$tmp" "$spec"
    decision_log "$feature" - amend "Amend the contract" "$*" contract
    # D222: an amendment after the MR opened. Once the gates pass again, the MR gets the new commits (next.sh: mr-update).
    if [ -s "$dir/mr.url" ] && ! head -1 "$dir/mr.url" | grep -q '^local:'; then : > "$dir/mr.stale"; fi
    echo "Amendment recorded ($a). Approval removed: the contract wave rewrites, the critic re-reads, you approve again."
    ;;

  why)
    # P32: the reason for the changes made by hand that have none yet.
    [ $# -gt 0 ] || die "usage: human.sh why <feature> <reason...>"
    [ -n "$(hand_edits_open "$feature")" ] || { echo "No change made by hand waits for a reason."; exit 0; }
    reason="$(printf '%s' "$*" | tr '\t\n' '  ')"; tmp="$(mktemp)"
    awk -F'\t' -v OFS='\t' -v r="$reason" 'NR > 1 && $3 == "hand-edit" && $5 == "no reason given yet" { $5 = r } { print }' "$dir/decisions.tsv" > "$tmp" && mv "$tmp" "$dir/decisions.tsv"
    echo "Reason recorded in $dir/decisions.tsv."
    ;;

  accept-unverified)
    ids="${1:?usage: human.sh accept-unverified <feature> <VAL-…,…|ALL> <why...>}"; shift
    [ $# -gt 0 ] || die "say why these assertions can ship unverified"
    ids="$(printf '%s' "$ids" | tr ',' ' ' | xargs | sed 's/ /, /g')"
    set_contract_line "Accepted unverified" "$(date +%F) $ids — $*"
    decision_log "$feature" - accept-unverified "Ship with unverified assertions?" "$ids — $*" contract
    echo "Accepted unverified: $ids. The MR shows them as Known limits."
    ;;

  accept-size)
    usage_s="usage: human.sh accept-size <feature> <ticket> <why...> (or --stdin)"
    tk="${1:?$usage_s}"; tk="${tk%.md}"; shift
    [ -f "$dir/issues/$tk.md" ] || die "no ticket $tk in $dir/issues"
    what="$(text_arg "$@")"
    [ -n "$what" ] || die "say why a person can review it at this size: $usage_s"
    decision_log "$feature" "$tk" accept-size "Review the piece of $tk over the size limit?" "$what" ticket
    echo "Accepted: the piece of $tk stays as it is. The MR shows why."
    ;;

  deps)
    # D124: workers never install (D65, D100). A person makes the dependency
    # change in one commit; this records it, so the reviewer counts its files
    # as delivered, test-on-base skips a base that can't run with the new
    # packages, and an open question about it closes.
    commit=HEAD
    if [ $# -gt 1 ] && git cat-file -e "$1^{commit}" 2>/dev/null; then commit="$1"; shift; fi
    what="$(text_arg "$@")"
    [ -n "$what" ] || die "what you changed is required: human.sh deps <feature> [<commit>] <what you changed...> (or --stdin), e.g. human.sh deps $feature get-port 5.1.1 to 7.1.0, lockfile by npm 10"
    c="$(git rev-parse --short "$commit")"
    files="$(git show --name-only --relative --format= "$commit" | grep -E "$DEPS_FILES_RE|(^|/)\.gitignore$" | paste -sd, - | sed 's/,/, /g')"
    [ -n "$files" ] || die "commit $c changes no dependency manifest or lockfile: make the change, commit it, then run this (or name the commit)"
    decision_log "$feature" - deps "Dependencies changed by hand (D124)" "commit $c: $files — $what" mission
    q="$dir/state/open-question.md"
    if [ -f "$q" ] && grep -qiE 'install|dependenc|package\.json|lock ?file|package-lock' "$q"; then
      if git ls-files --error-unmatch -- "$q" >/dev/null 2>&1; then git rm -q -- "$q"; else rm -f -- "$q"; fi
    fi
    echo "Recorded: dependencies changed by hand in $c ($files). Reviewers count these files as delivered; test-on-base skips a base older than $c."
    # deps-node-22: npm wrote no lockfile because .npmrc said package-lock=false.
    if grep -q 'package\.json' <<<"$files" && ! grep -qE 'package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-lock\.yaml' <<<"$files" \
       && [ -z "$(git ls-files package-lock.json npm-shrinkwrap.json yarn.lock pnpm-lock.yaml)" ]; then
      echo "Note: package.json changed and no lockfile is tracked.$(grep -qs '^package-lock *= *false' .npmrc && echo ' .npmrc has package-lock=false, so npm writes none.')"
    fi
    ;;

  deliver)
    # B3: a ticket a person built (a path reserved for people, or by choice).
    # Its commit becomes the ticket's integration, as integrate.sh records one,
    # so the reviewer judges it; the ticket stays the person's in later rounds.
    usage_d="usage: human.sh deliver <feature> <ticket> [<commit>] <what you did...> (or --stdin)"
    tk="${1:?$usage_d}"; shift
    tf="$dir/issues/$tk.md"
    if [ ! -f "$tf" ]; then
      shopt -s nullglob; m=("$dir/issues/$tk"-*.md); shopt -u nullglob
      [ ${#m[@]} -eq 1 ] || die "no ticket $tk in $dir/issues"
      tf="${m[0]}"
    fi
    tk="$(ticket_name "$tf")"
    commit=HEAD
    if [ $# -gt 1 ] && git cat-file -e "$1^{commit}" 2>/dev/null; then commit="$1"; shift; fi
    what="$(text_arg "$@")"
    [ -n "$what" ] || die "$usage_d"
    c="$(git rev-parse --short "$commit")"
    named="$(ticket_files "$tf")"
    [ -n "$named" ] || die "$tk names no file in backticks, so no commit can be matched to it: name its files in the ticket, then run this again"
    hit="$(git show --name-only --relative --format= "$commit" | grep -Fx -f <(printf '%s\n' "$named") | paste -sd, - | sed 's/,/, /g' || true)"
    [ -n "$hit" ] || die "commit $c touches none of the files $tk names ($(paste -sd' ' - <<<"$named")): commit the ticket's change, then run this (or name that commit)"
    mkdir -p "$dir/state"
    git rev-parse "$commit" > "$dir/state/$tk.integrated"
    [ -f "$dir/state/$tk.by-hand" ] || printf '**Files:** %s\n**Why:** delivered by hand (human.sh deliver)\n' "$hit" > "$dir/state/$tk.by-hand"
    decision_log "$feature" "$tk" deliver "Ticket delivered by hand (B3)" "commit $c: $hit — $what" ticket
    for f in "$q" "$dir/state/$tk.asked"; do
      [ -f "$f" ] && [ "$(verdict_field "$f" Ticket)" = "$tk" ] || continue
      if git ls-files --error-unmatch -- "$f" >/dev/null 2>&1; then git rm -q -- "$f"; else rm -f -- "$f"; fi
    done
    echo "Recorded: $tk delivered by hand in $c ($hit). It goes to review on that commit; if the review fails, it comes back to you, never to a worker."
    ;;

  *) die "unknown command: $cmd" ;;
esac
checkpoint >/dev/null
# F10: the contract wave ends at a person's approve or amend; archive its runs
# now, while pi-subagents still has their files (nothing else collects them).
case "$cmd" in approve|amend) bash "$here/archive.sh" collect "$feature" >/dev/null 2>&1 || true ;; esac
# P25 (6): a person deciding for one mission of a job often edits a sibling's
# spec too (the same done condition); left uncommitted, it blocked the next wave.
if [ -z "$light" ] && [ -f "$spec" ] && sib_job="$(spec_job "$spec" 2>/dev/null)" && [ -n "$sib_job" ] && [ -d "$(mission_dir "$sib_job")" ]; then
  while IFS=$'\t' read -r m _ _; do
    [ "$m" = "$feature" ] || bash "$here/checkpoint.sh" "$m" >/dev/null 2>&1 || true
  done < <(node "$here/strategy.mjs" list "$(mission_dir "$sib_job")" 2>/dev/null)
fi
