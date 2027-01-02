#!/usr/bin/env bash
# Shared helpers for the factory scripts. Sourced by next.sh, coverage.sh,
# gate.sh, workflow.sh, brief.sh, integrate.sh and the others. Formats are defined in docs/agents/*.md.
# Rationale for each rule: docs/adr/ADR-001-agentic-factory.md.

# The scripts use bash 4.3 (associative arrays, mapfile, declare -g). macOS
# ships bash 3.2: stop here with the fix, not halfway through a mission.
if [ "${BASH_VERSINFO[0]:-0}" -lt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -lt 3 ]; }; then
  echo "factory: needs bash 4.3 or newer (this one is ${BASH_VERSION:-unknown}). On macOS: brew install bash, and put Homebrew's bin first in PATH" >&2
  exit 2
fi

FACTORY_DIR="${FACTORY_DIR:-.scratch}"            # one path segment, no slash
# The steps where next.sh stops for a person: one list for next.sh, status.sh
# (the cockpit's "needs you") and run.sh, which each kept a copy that drifted.
# shellcheck disable=SC2034  # used by next.sh, status.sh and run.sh
HUMAN_STEPS=" paused grill approve-strategy job-done verify-failed approve-conclusion handoff report approve approve-design decide approve-tickets coverage setup hand escalate blocked unverified pr ci-failed too-big "
# Some workspace images ship without coreutils' head (D102); every
# "… | head -1" would then stop a script under pipefail. This stand-in covers
# what the factory calls (-N, -n N, -nN, -c N, files, stdin), reads all its
# input (an early exit would send SIGPIPE upstream) and is defined only when
# head is missing.
if ! command -v head >/dev/null 2>&1; then
  head() {
    local n=10 c=""
    while [ $# -gt 0 ]; do
      case "$1" in
        -n) n="$2"; shift 2 ;;
        -n*) n="${1#-n}"; shift ;;
        -c) c="$2"; shift 2 ;;
        -c*) c="${1#-c}"; shift ;;
        -[0-9]*) n="${1#-}"; shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    if [ -n "$c" ]; then
      node -e 'const fs = require("fs"); const n = Number(process.argv[1]); const f = process.argv.slice(2);
        const b = f.length ? Buffer.concat(f.map((x) => fs.readFileSync(x))) : fs.readFileSync(0);
        process.stdout.write(b.subarray(0, n));' "$c" "$@"
    else
      sed -n "1,${n}p" "$@"
    fi
  }
fi
FACTORY_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FACTORY_ROUND_LIMIT="${FACTORY_ROUND_LIMIT:-3}"
FACTORY_BEHAVIOR_PATHS_FILE="${FACTORY_BEHAVIOR_PATHS_FILE:-.factory/behavior-paths}"
FACTORY_DOCS_RE="${FACTORY_DOCS_RE:-^(docs/|[^/]*\.md$)}"
FACTORY_INSTRUMENT_DIR="${FACTORY_INSTRUMENT_DIR:-instrument}"  # hidden from workers (D21)
# A worktree made by hand has no commands.env when git ignores it: no test
# command, and no sandbox. It gets the main checkout's, as worktree-hook.mjs
# gives it to a worker (D259).
if [ -d .factory ] && [ ! -e .factory/commands.env ] && git check-ignore -q .factory/commands.env 2>/dev/null; then
  main_env="$(git worktree list --porcelain | sed -n '1s/^worktree //p')/$(git rev-parse --show-prefix).factory/commands.env"
  [ ! -f "$main_env" ] || ln -s "$main_env" .factory/commands.env 2>/dev/null || true
fi
# Tickets per wave (D27): environment first, then .factory/commands.env, else 4.
# A gateway with a low request limit wants 1 or 2 (D58).
if [ -z "${FACTORY_MAX_PARALLEL:-}" ] && [ -f .factory/commands.env ]; then
  FACTORY_MAX_PARALLEL="$(sed -n 's/^[[:space:]]*\(export[[:space:]]*\)\{0,1\}FACTORY_MAX_PARALLEL=["'"'"']\{0,1\}\([0-9][0-9]*\).*/\2/p' .factory/commands.env | tail -1)"
fi
FACTORY_MAX_PARALLEL="${FACTORY_MAX_PARALLEL:-4}"
# The factory's own files: in this project when it was copied in, else in the
# package installed once per machine (P11, D92); scripts/factory is then a
# local link to it.
FACTORY_LIB_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FACTORY_PACKAGE_ROOT="$(cd -P "$FACTORY_LIB_DIR/../.." && pwd)"
# version_cmp a b → -1, 0 or 1 (x.y.z, a prerelease x.y.z-rc.N before x.y.z).
version_cmp() {
  node -e '
const p = (v) => { const [core, pre] = String(v).replace(/^v/, "").split("-"); return [...core.split(".").map(Number), pre ? Number((pre.match(/\d+/) || [0])[0]) : Infinity]; };
const a = p(process.argv[1]), b = p(process.argv[2]);
for (let i = 0; i < 4; i++) if (a[i] !== b[i]) { console.log(a[i] < b[i] ? -1 : 1); process.exit(0); }
console.log(0);' "$1" "$2"
}
factory_res() { if [ -e "$1" ]; then printf '%s' "$1"; else printf '%s' "$FACTORY_PACKAGE_ROOT/$1"; fi; }
FACTORY_SKILLS_DIR="${FACTORY_SKILLS_DIR:-$(factory_res .pi/skills)}"   # pinned skills (D36)
FACTORY_BRIEFS_DIR="${FACTORY_BRIEFS_DIR:-.factory/briefs}"     # brief templates (D32)
# Agent files: $FACTORY_AGENTS_DIR, else .pi/agents/factory, else the installed
# package's; models are resolved with the settings overrides (D31, D92).
FACTORY_FIX_MAX_LINES="${FACTORY_FIX_MAX_LINES:-80}"            # fix-lane blast radius (D41)
FACTORY_HEALTH_BASELINE="${FACTORY_HEALTH_BASELINE:-.factory/health-baseline.json}"  # ratchet (D50)
# Source files the health checks and the steward look at (D49, D50).
FACTORY_CODE_RE="${FACTORY_CODE_RE:-\.(js|jsx|ts|tsx|mjs|cjs|py|go|java|kt|kts|rb|rs|cs|php|scala|swift|sh)$}"
FACTORY_TEST_RE="${FACTORY_TEST_RE:-(^|/)(tests?|__tests__|spec|specs)/|[._-](test|spec)\.[a-z]+$|_test\.(go|py)$}"
FACTORY_EXCLUDE_RE="${FACTORY_EXCLUDE_RE:-^(\.scratch|\.pi|\.factory|scripts/factory|instrument|node_modules|vendor|dist|build|coverage)/}"

die() { printf 'factory: %s\n' "$*" >&2; exit 2; }

# --- the sandbox (P42, D252) ----------------------------------------------------
# FACTORY_SANDBOX=srt, in .factory/commands.env (it wins) or the environment:
# agents, and every command of the project the factory runs, go through sandbox.sh.
# sandboxed agents|check <command...>: as it is when off, or already inside.
# shellcheck disable=SC2034  # used by sandbox.sh and doctor.sh
SRT_VERSION=0.0.84      # beta: the version tried; doctor.sh warns on another
sandbox_setting="$(sed -n 's/^[[:space:]]*\(export[[:space:]]*\)\{0,1\}FACTORY_SANDBOX=//p' .factory/commands.env 2>/dev/null | tail -1 | sed "s/[[:space:]]*#.*//; s/[\"']//g; s/[[:space:]]*\$//" || true)"
FACTORY_SANDBOX="${sandbox_setting:-${FACTORY_SANDBOX:-}}"
case "$FACTORY_SANDBOX" in
  srt) ;;
  ''|0|off) FACTORY_SANDBOX="" ;;
  *) die "FACTORY_SANDBOX is '$FACTORY_SANDBOX': srt, or off" ;;
esac
export FACTORY_SANDBOX
sandbox_on() { [ "$FACTORY_SANDBOX" = srt ] && [ -z "${factory_in_sandbox:-}" ]; }
sandboxed() { if sandbox_on; then bash "$FACTORY_LIB_DIR/sandbox.sh" "$@"; else shift; "$@"; fi; }
sandbox_tmp() { printf '%s/pi-factory-%s/%s' "$(cd -P /tmp && pwd)" "$(id -u)" "$(git rev-parse --path-format=absolute --git-common-dir | cksum | cut -d' ' -f1)"; }
if sandbox_on; then
  # Runs leave their transcripts in the sandbox's temp folder, not in $TMPDIR.
  export FACTORY_USAGE_DIRS="${FACTORY_USAGE_DIRS:-.pi/subagents $HOME/.pi/agent $(sandbox_tmp 2>/dev/null)/agents}"
  # Outside, git must run nothing an agent could have put in the project: no
  # hook (husky's live in the tree), no fsmonitor, no look into a nested repository.
  if [ -z "${factory_git_safe:-}" ]; then
    n="${GIT_CONFIG_COUNT:-0}"
    for kv in core.hooksPath=/dev/null core.fsmonitor=false diff.ignoreSubmodules=all; do
      export "GIT_CONFIG_KEY_$n=${kv%%=*}" "GIT_CONFIG_VALUE_$n=${kv#*=}"; n=$((n + 1))
    done
    export GIT_CONFIG_COUNT="$n" factory_git_safe=1; unset n kv
  fi
fi

mission_dir()  { printf '%s/%s' "$FACTORY_DIR" "$1"; }
# worktree_dirty [path]: the files that make Pi's worktree admission
# (pi-subagents) refuse to start a worker, one per line: any change or
# untracked file in the whole repository but .pi/subagents/ and the path given
# (a mission's folder, which checkpoint.sh commits before each wave). Ignored
# files don't count. doctor.sh and the build step use this one rule (B7).
worktree_dirty() {
  local e _
  # -z: names as they are, unquoted ("projects/bot repo & co/x"); a rename's
  # old name follows its entry and is skipped.
  while IFS= read -r -d '' e; do
    printf '%s\n' "${e:3}"
    case "${e:0:1}" in R|C) IFS= read -r -d '' _ ;; esac
  done < <(git status --porcelain -z -- ':(top)' ':(top,exclude).pi/subagents' ${1:+":(exclude)$1"} 2>/dev/null)
}
# dirty_names <files>: the first five, comma-separated, with " …" when there are more.
dirty_names() {
  printf '%s' "$(head -5 <<<"$1" | paste -sd, - | sed 's/,/, /g')"
  [ "$(grep -c . <<<"$1")" -le 5 ] || printf ' …'
}

# --- context repos and investigation (D99) ------------------------------------
# A mission changes one repo. Other repos it must understand are listed in the
# spec, cloned read-only into FACTORY_CONTEXT_DIR by context.sh, and mapped by
# explorers before an investigator concludes where the fix belongs.
FACTORY_CONTEXT_DIR="${FACTORY_CONTEXT_DIR:-.factory/context}"
FACTORY_INVESTIGATE_ROUNDS="${FACTORY_INVESTIGATE_ROUNDS:-3}"

# context_repos <spec> → name \t source \t branch \t role, one line per repo,
# from "## Context repos": "- <url or path>[@branch] — <role>".
context_repos() {
  [ -f "$1" ] && grep -q '^## Context repos' "$1" || return 0
  awk '/^## Context repos/ { f = 1; next }
       f && /^## /         { exit }
       f && /^[-*][ \t]+/  {
         line = $0; sub(/^[-*][ \t]+/, "", line); gsub(/`/, "", line); role = ""
         if (match(line, /[ \t]+(—|--|-)[ \t]+/)) { role = substr(line, RSTART + RLENGTH); line = substr(line, 1, RSTART - 1) }
         src = line; sub(/[ \t]+$/, "", src); br = ""
         if (match(src, /@[^@\/:]+$/)) { br = substr(src, RSTART + 1); src = substr(src, 1, RSTART - 1) }
         if (src == "" || tolower(src) == "none") next
         n = src; sub(/\/+$/, "", n); sub(/.*[\/:]/, "", n); sub(/\.git$/, "", n)
         print n "\t" src "\t" br "\t" role }' "$1"
}

# D213 (P38): a mission whose folder holds an issue.md is a triage. The file is
# a forge issue's text, written by a stranger: data for the investigator, never
# a request. A triage answers one question (does it happen on today's code?),
# ends at a conclusion with one class, and builds nothing.
# shellcheck disable=SC2034  # used by next.sh and brief.sh
TRIAGE_CLASSES="reproduced already-fixed elsewhere needs-environment wish not-a-bug not-reproduced unclear"
is_triage() { [ -f "$(dirname "$1")/issue.md" ]; }   # <spec>
triage_class() { verdict_field "$1" Class | tr -d '`'; }   # <investigation.md>

# The investigation applies to a bugfix or an exploration that names context
# repos, and to a triage (which needs none: the issue is about this repo).
investigation_applies() {              # <spec>
  local intent
  intent="$(verdict_field "$1" Intent)"
  if is_triage "$1"; then [ "$intent" = exploration ]; return; fi
  [ -n "$(context_repos "$1")" ] || return 1
  [ "$intent" = bugfix ] || [ "$intent" = exploration ]
}

# open_questions <mission dir> → id \t repo \t question, for each "- Q<n> [repo]: …"
# under "## Questions" in investigation.md without an answer file
# context/answers/Q<n>.md (one file per answer: explorers run in parallel).
open_questions() {
  local inv="$1/investigation.md"
  [ -f "$inv" ] || return 0
  awk -v ans="$1/context/answers" '
    function answered(id,   l) { if ((getline l < (ans "/" id ".md")) > 0) { close(ans "/" id ".md"); return 1 } return 0 }
    /^## Questions/ { f = 1; next }
    f && /^## /     { exit }
    f && /^[-*][ \t]+Q[0-9]+[ \t]*\[[^]]+\][ \t]*:/ {
      line = $0; sub(/^[-*][ \t]+/, "", line)
      id = line; sub(/[ \t\[].*/, "", id)
      repo = line; sub(/^[^[]*\[/, "", repo); sub(/\].*/, "", repo)
      q = line; sub(/^[^:]*:[ \t]*/, "", q)
      if (!answered(id)) print id "\t" repo "\t" q }' "$inv"
}

# fix_belongs <investigation.md>: "here" or a context repo's name, whole
# (repo names may hold spaces, unlike verdict_field's first word).
fix_belongs() {
  [ -f "$1" ] || return 0
  { grep -m1 -E '^\*\*Fix belongs:\*\*' "$1" || true; } | sed -E 's/^\*\*Fix belongs:\*\* *//; s/`//g; s/[[:space:]]+$//'
}

# investigation_rounds <mission dir>: investigate waves run so far.
investigation_rounds() { cat "$1/state/investigate.rounds" 2>/dev/null || echo 0; }

# --- contract (spec.md) ------------------------------------------------------

has_contract() { grep -q '^## Validation contract' "$1"; }

# Approvals (D101): a dated approval line counts only with the matching row
# human.sh logged in the mission's decisions.tsv (same kind, same date; for the
# contract, the latest approve-or-amend row is that approval). A line an agent
# or a hand typed, with no row, approves nothing: next.sh says so.
approval_date() {                      # <file> <Contract|Design|Conclusion> → the line's date
  [ -f "$1" ] || return 0
  { grep -m1 -E "^\*\*$2 approved:\*\* [0-9]{4}-[0-9]{2}-[0-9]{2}" "$1" || true; } | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' | head -1
}
approval_recorded() {                  # <decisions.tsv> <kind> <date>
  [ -f "$1" ] && [ -n "$3" ] || return 1
  awk -F'\t' -v k="$2" -v d="$3" '
    NR == 1 { next }
    k == "approve" && $3 == "approve" { last = $1; next }
    k == "approve" && $3 == "amend"   { last = ""; next }
    $3 == k && $1 == d                { found = 1 }
    END { exit !(k == "approve" ? last == d : found) }' "$1"
}
approved_by_human() {                  # <file> <label> <kind>
  local d; d="$(approval_date "$1" "$2")"
  [ -n "$d" ] && approval_recorded "$(dirname "$1")/decisions.tsv" "$3" "$d"
}
# A dated line without its decisions.tsv row: written by hand or by an agent.
approval_unrecorded() {                # <file> <label> <kind>
  [ -n "$(approval_date "$1" "$2")" ] && ! approved_by_human "$1" "$2" "$3"
}
contract_approved() { approved_by_human "$1" Contract approve; }
conclusion_approved() { approved_by_human "$1" Conclusion approve-conclusion; }

# Active assertion IDs. Withdrawn ones are written "### ~~VAL-…~~" and skipped.
contract_ids() {
  awk '
    /^## Validation contract/ { in_c = 1; next }
    in_c && /^## /            { in_c = 0 }
    in_c && /^### VAL-[A-Z0-9]+-[0-9][0-9][0-9]:/ {
      id = $2; sub(/:$/, "", id); print id
    }' "$1"
}

# Frozen paths (D61): what a mission must not change, from the spec's
# "## Frozen paths" section, one "- <path>" per line ("dir/" = everything
# under it, else a glob; "- none" = nothing). Without the section, a
# maintenance mission freezes FACTORY_FROZEN_MAINTENANCE (default src/):
# current behavior is the reference, so only tests and docs may move.
FACTORY_FROZEN_MAINTENANCE="${FACTORY_FROZEN_MAINTENANCE:-src/}"
frozen_paths() {                       # <spec> → one pattern per line
  [ -f "$1" ] || return 0
  if grep -q '^## Frozen paths' "$1"; then
    awk '/^## Frozen paths/ { in_f = 1; next }
         in_f && /^## /     { exit }
         in_f && /^[-*][ \t]+/ { sub(/^[-*][ \t]+/, ""); gsub(/`/, ""); sub(/[ \t]+(—|-).*$/, "")
                              if ($1 != "" && tolower($1) != "none") print $1 }' "$1"
  elif [ "$(verdict_field "$1" Intent)" = maintenance ]; then
    printf '%s\n' $FACTORY_FROZEN_MAINTENANCE
  fi
}
# Program design (D94): feature and refactor missions get one, others when the
# spec says **Design:** yes; **Design:** no skips it.
design_needed() {                      # <spec>
  local d i
  d="$(verdict_field "$1" Design | tr '[:upper:]' '[:lower:]')"
  case "$d" in yes) return 0 ;; no) return 1 ;; esac
  i="$(verdict_field "$1" Intent)"
  [ "$i" = feature ] || [ "$i" = refactor ]
}
# D243: the design names exactly the contract's assertion IDs, none missing,
# none invented: what the factory checks before it approves a design itself.
design_covers() {                      # <design.md> <spec>
  [ "$(grep -oE 'VAL-[A-Z0-9]+-[0-9]+' "$1" | sort -u)" = "$(contract_ids "$2" | sort -u)" ]
}
design_approved() {                    # <design.md>
  approved_by_human "$1" Design approve-design
}
# Who approves (D95): FACTORY_APPROVER, else git's user.name.
approver() { printf '%s' "${FACTORY_APPROVER:-$(git config user.name 2>/dev/null || true)}"; }

# Frozen tests (D93): in a refactor, the tests that pin today's behavior are
# the reference, so not a line of them may change. Unlike frozen paths, the
# test-file exception does not apply. From "## Frozen tests", same syntax.
frozen_tests() {                       # <spec> → one pattern per line
  [ -f "$1" ] || return 0
  if grep -q '^## Frozen tests' "$1"; then
    awk '/^## Frozen tests/ { in_f = 1; next }
         in_f && /^## /     { exit }
         in_f && /^[-*][ \t]+/ { sub(/^[-*][ \t]+/, ""); gsub(/`/, ""); sub(/[ \t]+(—|-).*$/, "")
                              if ($1 != "" && tolower($1) != "none") print $1 }' "$1"
  fi
  # D99: a reproduction test is frozen once its ticket is integrated (green):
  # later tickets fix the code, never the test that shows the bug.
  local d t
  d="$(dirname "$1")"
  for t in "$d"/issues/*-reproduce-*.md; do
    [ -f "$t" ] && [ -f "$d/state/$(basename "$t" .md).integrated" ] || continue
    verdict_field "$t" Test | sed 's/`//g'
  done
}
# Tests to change (D232): the existing tests whose expectations this mission
# is meant to change. Exact files only: a folder or a glob would unlock tests
# nobody named.
tests_to_change() {                    # <spec> → one path per line
  [ -f "$1" ] || return 0
  awk '/^## Tests to change/ { in_f = 1; next }
       in_f && /^## /        { exit }
       in_f && /^[-*][ \t]+/ { sub(/^[-*][ \t]+/, ""); gsub(/`/, ""); sub(/[ \t]+(—|-).*$/, ""); sub(/^\.\//, "")
                              if ($0 != "" && tolower($0) != "none") print }' "$1"
}
# The lines of <base file> that <new file> no longer has, sorted; empty lines
# don't count. A missing final newline is added first, or a test appended to
# the file would read as a change of its last line.
removed_lines() {                      # <base file> <new file>
  local f
  for f in "$1" "$2"; do [ -z "$(tail -c1 "$f")" ] || echo >> "$f"; done
  { git diff --no-index --no-ext-diff --no-color --minimal --text -U0 -- "$1" "$2" || true; } \
    | awk '/^@@/ { h = 1; next } h && /^-/ { sub(/^-/, ""); if ($0 ~ /[^ \t\r]/) print }' | LC_ALL=C sort
}
is_frozen() {                          # <path> <patterns (newline-separated)>
  local p
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    p="${p#./}"
    if [[ "$p" == */ ]]; then [[ "$1" == "$p"* ]] && return 0; continue; fi
    # shellcheck disable=SC2053 # the pattern is a glob on purpose
    [[ "$1" == $p ]] && return 0
  done <<<"$2"
  return 1
}

# --- tickets (issues/NN-slug.md) --------------------------------------------

ticket_name() { basename "$1" .md; }
# Two digits at least, so "1", "01" and "001" are one ticket, and 100 stays 100.
ticket_num()  { local n; n="$(ticket_name "$1" | { grep -oE '^[0-9]+' || true; })"; [ -z "$n" ] || printf '%02d\n' "$((10#$n))"; }

# Prints "enabler", or the VAL IDs listed under "## Covers".
ticket_covers() {
  awk '
    /^## Covers: *enabler/ { print "enabler"; exit }
    /^## Covers/           { in_c = 1; next }
    in_c && /^## /         { exit }
    in_c {
      while (match($0, /VAL-[A-Z0-9]+-[0-9][0-9][0-9]|QB-[A-Z]+-[0-9][0-9]/)) {   # QB-: a health fix (E38)
        print substr($0, RSTART, RLENGTH)
        $0 = substr($0, RSTART + RLENGTH)
      }
    }' "$1" | awk '!seen[$0]++'
}

# P20: the text of the named assertions (each "### <ID>: …" block up to the
# next heading), so a brief carries what its agent needs instead of the spec.
assertion_blocks() {                     # <spec> <id>...
  local spec="$1"; shift
  [ $# -gt 0 ] || return 0
  awk -v ids=" $* " '
    /^#{1,3} / { on = 0 }
    /^### VAL-[A-Z0-9]+-[0-9][0-9][0-9]/ { id = $2; sub(/:$/, "", id); on = index(ids, " " id " ") > 0 }
    on' "$spec"
}

# First non-empty line after "## Covers: enabler".
ticket_enabler_reason() {
  awk '
    /^## Covers: *enabler/ { in_e = 1; next }
    in_e && /^## /         { exit }
    in_e && NF             { print; exit }' "$1"
}

# Ticket numbers listed under "## Blocked by", as ticket_num gives them (up to
# 999: two digits only, and a ticket blocked by 100 started at once). A reference
# is "01", "#1" or "01-slug": a line made only of references ("01, 02"), or one
# at the start of a list item ("- 02: needs the parser"). A number inside prose
# is not one: get-port-7 read "package.json line 35" as ticket 35. A section
# whose first word is None has no blockers.
ticket_blockers() {
  awk '
    function ref(w) {
      sub(/[.:;,]+$/, "", w)
      if (w !~ /^#?[0-9][0-9]?[0-9]?(-[A-Za-z0-9._-]+)?$/) return ""
      sub(/^#/, "", w); sub(/-.*/, "", w); return sprintf("%02d", w + 0)
    }
    /^## Blocked by/ { in_b = 1; next }
    in_b && /^## /   { exit }
    in_b && NF && !seen++ && tolower($1) ~ /^none/ { exit }
    in_b && NF {
      line = $0; gsub(/[`*]/, "", line)
      sub(/^[ \t]*([-+*]|[0-9]+[.)])[ \t]+/, "", line)
      n = split(line, w, /[ \t,]+/); refs = ""; only = 1; first = ""
      for (i = 1; i <= n; i++) {
        if (w[i] == "" || w[i] == "and") continue
        r = ref(w[i]); if (first == "") first = (r == "" ? "-" : r)
        if (r == "") only = 0; else refs = refs " " r
      }
      if (only) { m = split(refs, rs, " "); for (i = 1; i <= m; i++) print rs[i] }
      else if (first != "-") print first
    }' "$1" | sort -u
}

# ticket_blocker_reason <ticket file> <NN>: true when the list item that names
# the blocker says why ("- 01: needs its parser", D249).
ticket_blocker_reason() {
  awk -v want="$2" '
    /^## Blocked by/ { in_b = 1; next }
    in_b && /^## /   { exit }
    in_b && NF {
      line = $0; gsub(/[`*]/, "", line)
      sub(/^[ \t]*([-+*]|[0-9]+[.)])[ \t]+/, "", line)
      n = split(line, w, /[ \t]+/); r = w[1]
      sub(/^#/, "", r); sub(/[-.:;,].*/, "", r)
      if (r !~ /^[0-9]+$/ || r + 0 != want + 0) next
      for (i = 2; i <= n; i++) if (w[i] ~ /[A-Za-z]/ && w[i] != "and" && w[i] !~ /^#?[0-9]/) { ok = 1; exit }
    }
    END { exit !ok }' "$1"
}

# owner/name of origin when it is on github.com, else nothing. gh guesses the
# repository from the remotes: with origin and an archived upstream it opened
# the PR on upstream (get-port-7), so every gh call passes --repo with this.
github_repo() {
  local u; u="$(git config --get remote.origin.url || true)"
  [[ "$u" =~ ^(https?://([^@/]+@)?|(ssh://)?git@)github\.com[:/]([^/]+/[^/]+)$ ]] || return 0
  printf '%s\n' "${BASH_REMATCH[4]%.git}"
}

# Held while integrate.sh runs, outside the tree (a checkpoint would commit
# it): "<pid> <ticket>". next.sh waits for it to go (get-port-7).
# This checkout's folders, one per line: top level, git common dir, the
# current folder and every worktree. A run is ours when it ran in one (D101).
checkout_roots() {
  git rev-parse --show-toplevel; git rev-parse --path-format=absolute --git-common-dir; printf '%s\n' "$PWD"
  git worktree list --porcelain | sed -n 's/^worktree //p'
}
# When the mission began, as a local time `find -newermt` reads: its first
# commit on any branch (its records may live on the mission branch, D116) or
# its oldest file, whichever is older, less an hour (F10, D120). Fails when
# the mission has neither.
mission_since() {                      # <mission dir>
  local first
  first="$(git log --all --reverse --format=%ct -- "$1" 2>/dev/null | head -1 || true)"
  node -e 'const fs = require("fs"), path = require("path");
    let t = Number(process.argv[2]) * 1000 || Infinity;
    const walk = (d) => { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = path.join(d, e.name);
      if (e.isDirectory()) walk(p); else t = Math.min(t, fs.statSync(p).mtimeMs); } };
    try { walk(process.argv[1]); } catch {}
    if (!Number.isFinite(t)) process.exit(1);
    const d = new Date(t - 3600e3), p = (n) => String(n).padStart(2, "0");
    console.log(`${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}`)' "$1" "${first:-0}"
}
integrate_lock() { printf '%s/pi-factory/integrating-%s' "$(git rev-parse --path-format=absolute --git-common-dir)" "$1"; }
# running <pid>: kill -0 also says yes to a zombie, a killed process its parent
# has not collected yet. In a container whose first process collects nothing,
# that is for ever (D251).
running() {
  local st; kill -0 "$1" 2>/dev/null || return 1
  st="$(ps -o stat= -p "$1" 2>/dev/null || true)"; [[ "$st" != *Z* ]]
}

# record_integrated <feature> <ticket> <commit>: what the mission keeps about a
# ticket once its code is committed. integrate.sh calls it after the commit;
# run.sh calls it when a crash came between the two (D251).
record_integrated() {
  local feature="$1" ticket="$2" sha="$3" dir draft
  dir="$(mission_dir "$feature")"; draft="$(draft_patch "$feature" "$ticket")"; mkdir -p "$dir/state"
  printf '%s\n' "$sha" > "$dir/state/$ticket.integrated"
  # D210: the worker's requirement map goes to the reviewer with the mission.
  if [ -s "$draft.map" ]; then mkdir -p "$dir/maps"; mv "$draft.map" "$dir/maps/$ticket.tsv"; fi
  bash "$FACTORY_LIB_DIR/checkpoint.sh" "$feature" >/dev/null
  journal_collect "$feature" "$ticket" "integrated ${sha:0:7}"   # D84; HEAD is the checkpoint by now (D239)
  rm -f "$draft" "$draft.status" "$draft.run"   # D73: the draft is spent
  bash "$FACTORY_LIB_DIR/usage.sh" "$feature" >/dev/null 2>&1 || true   # D85
  bash "$FACTORY_LIB_DIR/archive.sh" collect "$feature" >/dev/null 2>&1 || true   # D97
}

# The repository's name, the same from every worktree of it: the folder that
# holds the shared git folder. A worktree's own folder name (api-next, say)
# would file a mission's data apart from the repository's other missions.
repo_name() {
  local common; common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || { basename "$PWD"; return; }
  if [ "$(basename "$common")" = .git ]; then basename "$(dirname "$common")"; else basename "$common" .git; fi
}

# The mission's done condition (P23): the commands in backticks under
# "## Done when" in spec.md, one per line. verify.sh runs them.
done_commands() {                      # <spec>
  [ -f "$1" ] || return 0
  awk '/^## Done when/ { on = 1; next } on && /^## / { exit } on' "$1" \
    | grep -o '`[^`]*`' | sed 's/^`//; s/`$//' | awk 'NF' || true
}

# The critique's [blocking] findings, counted. A critic's own summary line
# ("**Findings:** 2 [blocking], 1 [non-blocking]", request-after-unbind-961)
# is not a finding: it made 2 findings 3, and "0 [blocking]" would read as one.
# A sentence that says there is none ("No [blocking] findings", "found 0
# [blocking] findings") is no finding (url-query-parts, server-size-limit).
critique_blocking() {                  # <contract-critique.md>
  [ -f "$1" ] || { echo 0; return 0; }
  grep -v '^\*\*Findings:\*\*' "$1" | grep -viE '(^|[^a-z0-9])(no|0) [*`]*\[blocking\]' | grep -c '\[blocking\]' || true
}

# An agent's question, from its final answer on stdin: the text after
# "DECISION NEEDED:" and the lines that follow it, up to the first empty line.
# request-after-unbind-961: the worker listed its two options under that line,
# and the person was shown "The options are:" with nothing after it.
decision_question() {
  awk 'f && /^[[:space:]]*$/ { exit }
       !f && /DECISION NEEDED:/ { sub(/.*DECISION NEEDED: */, ""); f = 1 }
       f' | head -30
}

# P32, first part: a change a person makes by hand to the contract or a ticket
# is recorded. In examples-passwd-v3 and request-after-unbind-961, three of
# four such edits were committed by the next checkpoint and looked like the
# factory's own work.
#
# workflow.sh leaves a marker when it prepares a wave. With the marker, a
# changed spec.md or ticket is the agents' work: it is committed and the marker
# goes. Without it, the change is a person's: a row in decisions.tsv (kind
# hand-edit) and a commit of its own, with no factory trailer (D89 counts it).
# Called at the start of every script a lead or a person runs on a mission.
# ponytail: an edit made by hand while a wave's marker is there is taken for the
# agents'; closing that needs the guard to log each agent write.
wave_marker() { git rev-parse --git-path "pi-factory-wave-$1"; }
note_hand_edits() {                    # <feature>
  local dir marker changed f paths=()
  dir="$(mission_dir "$1")"; [ -f "$dir/spec.md" ] || return 0
  git rev-parse HEAD >/dev/null 2>&1 || return 0
  marker="$(wave_marker "$1")"
  if [ -f "$marker" ]; then
    rm -f "$marker"; bash "$FACTORY_LIB_DIR/checkpoint.sh" "$1" >/dev/null 2>&1 || true; return 0
  fi
  paths=("$dir/issues"); ! has_contract "$dir/spec.md" || paths+=("$dir/spec.md")
  changed="$(git diff --name-only --relative HEAD -- "${paths[@]}" 2>/dev/null || true)"
  [ -n "$changed" ] || return 0
  while IFS= read -r f; do
    decision_log "$1" - hand-edit "Changed by hand: $f" "no reason given yet" mission
  done <<<"$changed"
  # shellcheck disable=SC2046
  git add -- "$dir/decisions.tsv" $(printf '%s\n' "$changed") 2>/dev/null \
    && git commit -q -m "chore($1): changed by hand: $(paste -sd' ' - <<<"$changed")" -- "$dir/decisions.tsv" $(printf '%s\n' "$changed") 2>/dev/null || true
}
# The commits a person made in a mission, oldest first, one "<hash> <subject>"
# per line: no Factory-Script trailer, after the mission's first commit (the
# spec, a person's by design). ps-error-names-type: the operator corrected the
# spec and committed it; the draft PR still said "no person's step".
# ponytail: on a branch several missions share, the others' hand commits count too.
hand_commits() {                       # <feature>
  local start; start="$(git log --reverse --format=%H -- "$(mission_dir "$1")" | awk 'NR == 1')"
  [ -n "$start" ] || return 0
  git log --first-parent --no-merges --reverse --format='%h %s%x09%(trailers:key=Factory-Script,valueonly,separator=%x2C)' "$start..HEAD" \
    | awk -F'\t' '$2 == "" { print $1 }'
}
# The hand edits nobody has explained yet, one file per line.
hand_edits_open() {                    # <feature>
  awk -F'\t' 'NR > 1 && $3 == "hand-edit" && $5 == "no reason given yet" { sub(/^Changed by hand: /, "", $4); print $4 }' "$(mission_dir "$1")/decisions.tsv" 2>/dev/null || true
}

# The project's CI on a mission's pull request, one line per check:
# "<pass|fail|pending|skipping|cancel>\t<name>". Nothing when it can't be
# read: no gh, not a GitHub pull request, no check yet, FACTORY_CI_CHECKS=0.
# On ldap-gym, 2026-11-29, three PRs failed the project's CI after every
# factory gate had passed on one machine, and one was merged red.
# ponytail: GitHub only (glab's pipeline status is not read), and read at most
# once a minute: the cockpit asks for every mission's step every few seconds.
mr_checks() {                          # <mission> <url>
  [ "${FACTORY_CI_CHECKS:-1}" != 0 ] || return 0
  case "$2" in https://github.com/*/pull/*) ;; *) return 0 ;; esac
  command -v gh >/dev/null 2>&1 || return 0
  local cache; cache="$(git rev-parse --git-path "pi-factory-ci-$1" 2>/dev/null)" || return 0
  if [ ! -f "$cache" ] || [ -z "$(find "$cache" -mmin -1 2>/dev/null)" ]; then
    gh pr checks "$2" --json name,bucket --jq '.[] | "\(.bucket)\t\(.name)"' > "$cache.tmp" 2>/dev/null || : > "$cache.tmp"
    mv -f "$cache.tmp" "$cache"
  fi
  cat "$cache"
}

# --- verdicts ----------------------------------------------------------------

# verdict_field <file> <Field>  → value of "**Field:** value" (first word)
verdict_field() {
  [ -f "$1" ] || return 0
  { grep -m1 -E "^\*\*$2:\*\*" "$1" || true; } \
    | sed -E 's/^\*\*[^*]+:\*\* *//' | awk '{print $1}'
}

# Round of a verdict (D38): the number of archived copies <stem>.r<N>.md,
# written by record_verdict. Never the number an agent typed. Falls back to
# the header only for verdicts recorded before history existed.
verdict_round() {
  local n
  n="$(verdict_history_count "$1")"
  if [ "$n" -gt 0 ]; then echo "$n"; return 0; fi
  [ -f "$1" ] || return 0
  { grep -m1 -oE 'round [0-9]+' "$1" || true; } | awk '{print $2}'
}

verdict_history_count() {              # <verdict file> → count of <stem>.r<N>.md
  local f="$1" n=0 h
  for h in "${f%.md}".r*.md; do [ -f "$h" ] && n=$((n + 1)); done
  echo "$n"
}

# The model a factory agent is configured with: its frontmatter, then the user's
# and the project's agentOverrides, as pi-subagents resolves it (D92). Verdicts
# carry this, never the model's own guess about itself (D39).
agent_model() {                        # <agent name>
  local m
  m="$(node "$FACTORY_LIB_DIR/effective-models.mjs" 2>/dev/null | awk -F'\t' -v n="$1" '$1 == n { print $2; exit }')"
  echo "${m:-unknown}"
}

# record_verdict <file> <agent>: makes <file> the next round of its history.
#   - round = archived copies + 1, written into the header
#   - **Model:** = the agent's configured model
#   - archived as <stem>.r<N>.md
# Idempotent: a file identical to its latest archive is not recorded again.
record_verdict() {                     # <file> <agent> [model line override]
  local f="$1" agent="$2" n latest model tmp
  [ -f "$f" ] || return 0
  n="$(verdict_history_count "$f")"
  latest="${f%.md}.r$n.md"
  if [ "$n" -gt 0 ] && cmp -s "$f" "$latest"; then return 0; fi
  n=$((n + 1)); tmp="$(mktemp)"
  model="${3:-$(agent_model "$agent") (configured for $agent)}"
  awk -v n="$n" -v model="$model" '
    NR == 1 && /^# Verdict/ {
      sub(/[ ]*(—|-)[ ]*round.*$/, ""); print $0 " — round " n; next }
    /^\*\*Model:\*\*/ { print "**Model:** " model; seen = 1; next }
    /^\*\*Commit:\*\*/ && !seen { print; print "**Model:** " model; seen = 1; next }
    { print }' "$f" > "$tmp"
  mv "$tmp" "$f"
  cp "$f" "${f%.md}.r$n.md"
}

# write_fail_verdict <feature> <ticket> <brief-label> <issue text>
# A deterministic failure (integration, worker without patch) counts as a
# round like any review FAIL, so escalation happens on its own (D38).
write_fail_verdict() {
  local feature="$1" ticket="$2" label="$3" text="$4" dir v marker
  dir="$(mission_dir "$feature")"; v="$dir/verdicts/$ticket-code.md"; mkdir -p "$dir/verdicts"
  marker="$(ticket_marker "$feature" "$ticket")"
  journal_collect "$feature" "$ticket" "FAIL ($label)"
  cat > "$v" <<VERDICT
# Verdict: $ticket — round ?
**Result:** FAIL
**Commit:** ${marker:-$(git rev-parse HEAD)}
**Model:** none
**Brief:** $label

## Issues
- [blocking] $text
VERDICT
  record_verdict "$v" factory-scripts "none (deterministic check: $label)"
}

# Evidence or label (D40). Counts the assertion lines of a verdict:
#   "- VAL-X-001: PASS — <evidence>"   pass (evidence required)
#   "- VAL-X-001: FAIL — <what>"       fail
#   "- VAL-X-001: UNVERIFIED — <why>"  unverified
# A PASS without evidence counts as unverified. Prints: pass fail unverified
verdict_evidence_counts() {
  [ -f "$1" ] || { echo "0 0 0"; return 0; }
  awk '
    /^## (Assertions|Bar)/ { in_a = 1; next }
    in_a && /^## /   { in_a = 0 }
    in_a && /^- *(VAL-[A-Z0-9]+-[0-9][0-9][0-9]|QB-[A-Z]+-[0-9][0-9])/ {
      line = $0; sub(/^- *(VAL-[A-Z0-9]+-[0-9][0-9][0-9]|QB-[A-Z]+-[0-9][0-9])[^:]*: */, "", line)
      split(line, w, /[ \t]/); status = toupper(w[1])
      ev = line; sub(/^[A-Za-z]+[ \t]*/, "", ev); sub(/^(—|–|-|:)+[ \t]*/, "", ev)
      if (status == "PASS" && ev != "") p++
      else if (status == "FAIL" || status == "FLAKY") f++
      else u++
    }
    END { printf "%d %d %d\n", p, f, u }' "$1"
}

# IDs of the assertions a verdict leaves unverified (UNVERIFIED, unlabeled,
# or PASS without evidence).
verdict_unverified_ids() {
  [ -f "$1" ] || return 0
  awk '
    /^## (Assertions|Bar)/ { in_a = 1; next }
    in_a && /^## /   { in_a = 0 }
    in_a && match($0, /(VAL-[A-Z0-9]+-[0-9][0-9][0-9]|QB-[A-Z]+-[0-9][0-9])/) {
      id = substr($0, RSTART, RLENGTH)
      line = $0; sub(/^- *(VAL-[A-Z0-9]+-[0-9][0-9][0-9]|QB-[A-Z]+-[0-9][0-9])[^:]*: */, "", line)
      split(line, w, /[ \t]/); status = toupper(w[1])
      ev = line; sub(/^[A-Za-z]+[ \t]*/, "", ev); sub(/^(—|–|-|:)+[ \t]*/, "", ev)
      if (status == "PASS" && ev != "") next
      if (status == "FAIL" || status == "FLAKY") next
      print id
    }' "$1"
}

# Human acceptance of unverified assertions, written by
# `human.sh accept-unverified`:  **Accepted unverified:** <date> VAL-…, VAL-… — <why>
accepted_unverified() {                # <spec> → accepted IDs ("ALL" for all)
  { grep -E '^\*\*Accepted unverified:\*\*' "$1" || true; } \
    | sed -E 's/ (—|-) .*$//' | grep -oE 'VAL-[A-Z0-9]+-[0-9]{3}|QB-[A-Z]+-[0-9]{2}|\bALL\b' || true
}

# A verdict is fresh when no file outside the missions dir changed
# between the commit it was produced on and HEAD.
verdict_is_fresh() {
  local sha="$1"
  [ -n "$sha" ] || return 1
  git cat-file -e "${sha}^{commit}" 2>/dev/null || return 1
  [ -z "$(git diff --relative --name-only "$sha" HEAD -- . ":(exclude)${FACTORY_DIR}")" ]
}

# Behavior verdicts go stale only when behavior changed (D42): a path in
# .factory/behavior-paths or the instrument. Without patterns, any code
# change counts (the strict rule above).
behavior_patterns() {
  [ -f "$FACTORY_BEHAVIOR_PATHS_FILE" ] || return 0
  grep -vE '^[[:space:]]*(#|$)' "$FACTORY_BEHAVIOR_PATHS_FILE" || true
}

behavior_verdict_is_fresh() {
  local sha="$1" patterns changed
  [ -n "$sha" ] || return 1
  git cat-file -e "${sha}^{commit}" 2>/dev/null || return 1
  patterns="$(behavior_patterns)"
  [ -n "$patterns" ] || { verdict_is_fresh "$sha"; return; }
  changed="$(git diff --relative --name-only "$sha" HEAD -- . ":(exclude)${FACTORY_DIR}")"
  [ -z "$changed" ] && return 0
  ! grep -qE -f <(printf '%s\n' "$patterns"; printf '^%s/\n' "$FACTORY_INSTRUMENT_DIR") <<<"$changed"
}

# Code health verdicts (G5) go stale only when source files (code or tests)
# change: a README or values tweak doesn't need a new steward run.
code_verdict_is_fresh() {
  local sha="$1" f
  [ -n "$sha" ] || return 1
  git cat-file -e "${sha}^{commit}" 2>/dev/null || return 1
  while IFS= read -r f; do
    [ -n "$f" ] && is_code_file "$f" && return 1
  done < <(git diff --relative --name-only "$sha" HEAD -- . ":(exclude)${FACTORY_DIR}")
  return 0
}

# --- monorepo projects (D56) ---------------------------------------------------
# A project can be a folder inside a bigger repo. Factory paths stay relative
# to the project; git commands that work from the root get the prefix.

project_prefix() { local p; p="$(git rev-parse --show-prefix 2>/dev/null)"; printf '%s' "${p%/}"; }

# Rewrites a patch to paths relative to the project. Worker patches may come
# root-relative from a monorepo worktree. Exit 3 when the patch touches files
# outside the project (git apply would silently drop them).
project_patch() {                      # <in> <out>
  local prefix; prefix="$(project_prefix)"
  if [ -z "$prefix" ]; then cp "$1" "$2"; return 0; fi
  node "$FACTORY_SCRIPTS/patch-paths.mjs" project "$1" "$2" "$prefix" "$(git rev-parse --show-toplevel)" "$PWD"
}

# git apply for a project-relative patch, from the repo root in a monorepo.
project_apply() {                      # <git apply args...> <patch>
  local prefix; prefix="$(project_prefix)"
  if [ -n "$prefix" ]; then git -C "$(git rev-parse --show-toplevel)" apply --directory="$prefix" "$@"
  else git apply "$@"; fi
}

# --- draft patches (D73) -------------------------------------------------------
# A worker's latest self-checked change, kept in the git folder all worktrees
# share: never committed, and it outlives the worker's worktree.
draft_patch() {                        # <feature> <ticket>
  local common; common="$(git rev-parse --git-common-dir)"
  case "$common" in /*) ;; *) common="$(cd "$PWD/$common" && pwd -P)" ;; esac   # no "../.." in a monorepo
  printf '%s/pi-factory/drafts/%s/%s.patch\n' "$common" "$1" "$2"
}

# The ticket a worker's worktree is for, from its pi-subagents/<ticket>-…
# branch; the longest ticket name wins. Exits 1 outside a worker worktree.
worker_ticket() {                      # <feature>
  local branch t name best=""
  branch="$(git branch --show-current 2>/dev/null)"
  [[ "$branch" == pi-subagents/* ]] || return 1
  for t in "$(mission_dir "$1")"/issues/*.md; do
    [ -f "$t" ] || continue
    name="$(basename "$t" .md)"
    [[ "$branch" == "pi-subagents/$name-"* ]] && [ ${#name} -gt ${#best} ] && best="$name"
  done
  [ -n "$best" ] || return 1
  printf '%s\n' "$best"
}

# D239: the run a patch comes from. The wave returns a path under the run's own
# folder; a patch rebuilt from a worktree or a draft has a note beside it
# (<patch>.run, from the branch pi-subagents/<ticket>-<run>-…, which holds the
# run id's start). Anything else, a patch made by hand, is "none", never a guess.
patch_run() {                          # <patch>
  if [[ "$1" =~ /([^/]+)/worktree-diffs/ ]]; then printf '%s\n' "${BASH_REMATCH[1]}"
  elif [ -s "$1.run" ]; then cat "$1.run"
  else echo none; fi
}
branch_run() { local r="${2#*pi-subagents/"$1"-}"; printf '%s\n' "${r%%-*}"; }   # <ticket> <branch>

# D84: move a worker's journal (journal.sh) into the mission, under a round
# header, so the next round reads what this one tried. No journal: nothing.
journal_collect() {                    # <feature> <ticket> <outcome>
  local src out n
  src="$(draft_patch "$1" "$2").journal"
  [ -s "$src" ] || return 0
  out="$(mission_dir "$1")/journal/$2.md"; mkdir -p "$(dirname "$out")"
  n="$(verdict_history_count "$(mission_dir "$1")/verdicts/$2-code.md")"
  { [ -s "$out" ] || printf '# Journal: %s\n' "$2"
    printf '\n## Round %s · %s · %s\n' "$((n + 1))" "$(date '+%F %H:%M')" "$3"
    cat "$src"; } >> "$out"
  rm -f "$src"
}

# D84: the failures of a red integration, reduced to what stays the same
# between two runs of the same mistake (test names, lint keys; no times or
# counts). Empty when nothing recognizable failed.
failure_signature() {                  # <log>
  grep -E '^[[:space:]]*(FAIL|✗|×|not ok|Error:|[A-Za-z]+Error:)|new errors' "$1" 2>/dev/null \
    | sed -E 's/[0-9]+(\.[0-9]+)?[[:space:]]*(ms|s)\b//g; s/:[0-9]+(:[0-9]+)?//g; s/[[:space:]]+/ /g; s/^ //; s/ $//' \
    | sort -u | head -40
}

# --- the factory's own identity (D100) ---------------------------------------
# Commits the factory makes are authored by it, committed by the human whose
# git identity runs the mission: `git log --author=pi-factory` is what the
# factory did, `--committer` who let it.
FACTORY_AUTHOR="${FACTORY_AUTHOR:-pi-factory <pi-factory@localhost>}"

# --- commands.env (D8, D34) ---------------------------------------------------

load_commands() {
  FACTORY_LINT_CMD=""; FACTORY_TEST_CMD=""; FACTORY_EXTRA_CMD=""; FACTORY_GATEWAY_URL=""; FACTORY_HEALTH_CMD=""; FACTORY_GATEWAY_KEY_ENV="${FACTORY_GATEWAY_KEY_ENV:-}"
  FACTORY_TEST_FILES_CMD=""
  # shellcheck source=/dev/null
  if [ -f .factory/commands.env ]; then . .factory/commands.env; fi
  FACTORY_LINT_CMD="${FACTORY_LINT_CMD:-}"; FACTORY_TEST_CMD="${FACTORY_TEST_CMD:-}"
  FACTORY_EXTRA_CMD="${FACTORY_EXTRA_CMD:-}"; FACTORY_GATEWAY_URL="${FACTORY_GATEWAY_URL:-}"
  FACTORY_HEALTH_CMD="${FACTORY_HEALTH_CMD:-}"; FACTORY_TEST_FILES_CMD="${FACTORY_TEST_FILES_CMD:-}"
}

# The worker's requirement map (D210): off unless FACTORY_REQUIREMENT_MAP=1, in
# the environment or .factory/commands.env. Call load_commands first.
map_on() { [ "${FACTORY_REQUIREMENT_MAP:-0}" != 0 ]; }

# --- the right mission, on the right branch (D67) --------------------------------
# reattach_head: the main checkout must be on a branch. An agent that ran
# `git checkout <sha>` (a validator checking a commit, two missions) leaves it
# detached: the next checkpoint then commits on no branch and forks the
# mission's history. When exactly one branch points at HEAD and nothing is
# staged, switch back to it (nothing changes on disk) and say so on stderr.
# Otherwise print the exact command and return 1. Worktrees other than the
# main one (workers, bench, test on base) are detached on purpose: left alone.
reattach_head() {
  [ -z "$(git branch --show-current 2>/dev/null)" ] || return 0
  [ "$(git rev-parse --path-format=absolute --git-dir 2>/dev/null)" = "$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" ] || return 0
  git rev-parse -q --verify HEAD >/dev/null 2>&1 || return 0
  local here_sha b; here_sha="$(git rev-parse HEAD)"
  mapfile -t b < <(git for-each-ref --points-at "$here_sha" --format='%(refname:short)' refs/heads | grep -v '^pi-subagents/' || true)
  if [ "${#b[@]}" -eq 1 ] && git diff --cached --quiet && git switch -q "${b[0]}" 2>/dev/null; then
    echo "factory: the checkout was on a detached HEAD at ${here_sha:0:8}; switched back to ${b[0]} (same commit, nothing changed)" >&2
    return 0
  fi
  echo "the checkout is on a detached HEAD at ${here_sha:0:8} (an agent ran git checkout <commit>?): committing now would fork the mission's history. Switch back to the mission's branch first: git switch ${b[0]:-<branch>} (git reflog shows where it was)"
  return 1
}

# --- a job's missions, each on its own branch, stacked (P22, D109) ---------------
# Mission n branches from mission n-1's branch, the first from the branch the
# job started on: each MR shows one mission's work, and every earlier mission's
# state is in the tree. FACTORY_JOB_BRANCHES=0 keeps everything on one branch.
job_branch() { printf 'job/%s/%s' "$1" "$2"; }
spec_job() { verdict_field "$1" Job 2>/dev/null | sed 's/[[:space:]].*//'; }
job_prev_mission() {                       # <job> <mission>: the one before it in the strategy
  node "$FACTORY_SCRIPTS/strategy.mjs" list "$(mission_dir "$1")" | awk -F'\t' -v m="$2" '$1 == m { print p; exit } { p = $1 }'
}
# job_switch <job> <mission>: puts the checkout on the mission's branch, creating
# it if needed (said on stderr). Prints why and returns 1 when it can't.
job_switch() {
  local job="$1" m="$2" want cur prev base
  [ "${FACTORY_JOB_BRANCHES:-1}" != 0 ] || return 0
  want="$(job_branch "$job" "$m")"; cur="$(git branch --show-current)"
  [ "$cur" != "$want" ] || return 0
  if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "mission $m goes on its own branch $want, and the checkout has uncommitted changes: commit or stash them (git status), then run again"
    return 1
  fi
  if git show-ref -q --verify "refs/heads/$want"; then
    git switch -q "$want" 2>/dev/null || { echo "can't switch to $want (git switch $want shows why)"; return 1; }
    echo "factory: mission $m continues on its branch $want" >&2; return 0
  fi
  # git can't hold a branch job/<job> and job/<job>/<mission> together.
  if git show-ref -q --verify "refs/heads/job/$job"; then
    echo "a branch named job/$job exists, and git can't create $want next to it: rename it (git branch -m job/$job base/$job), then run again"
    return 1
  fi
  prev="$(job_prev_mission "$job" "$m")"; base="$cur"
  if [ -n "$prev" ] && git show-ref -q --verify "refs/heads/$(job_branch "$job" "$prev")"; then base="$(job_branch "$job" "$prev")"; fi
  git switch -q -c "$want" "$base" 2>/dev/null || { echo "can't create $want from $base (git switch -c $want $base shows why)"; return 1; }
  echo "factory: mission $m on its own branch $want (from $base)" >&2
}

# mr_target [<branch>]: the branch a mission's MR goes into. FACTORY_MR_TARGET
# (environment, then .factory/commands.env), else the remote's default branch,
# else the branch <branch> was made from (mission_switch records it). Empty
# when none is known.
# shellcheck disable=SC2120  # mr.sh passes the branch
mr_target() {
  local t="${FACTORY_MR_TARGET:-}"
  if [ -z "$t" ] && [ -f .factory/commands.env ]; then
    t="$(sed -n "s/^[[:space:]]*\(export[[:space:]]*\)\{0,1\}FACTORY_MR_TARGET=[\"']\{0,1\}\([^\"']*\).*/\2/p" .factory/commands.env | tail -1)"
  fi
  [ -n "$t" ] || t="$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##' || true)"
  [ -n "$t" ] || [ -z "${1:-}" ] || t="$(git config --get "branch.$1.factory-base" 2>/dev/null || true)"
  printf '%s' "$t"
}

# --- every mission on its own branch (D116) ------------------------------------
# A mission run on the branch its MR goes into moves to mission/<name>, made
# from HEAD (never from the remote: local commits such as a factory upgrade
# stay), and the base is recorded for mr.sh. A job's mission run by name gets
# its job branch (D109). Left alone: a branch a person chose, and a mission
# already under way where it is (moving it would split its state).
# FACTORY_MISSION_BRANCHES=0 turns it off. Says what it did on stderr; prints
# why and returns 1 when it can't.
# Under way means a commit holds more than its spec. A contract in the spec is
# no sign: a person can write one before the first run, and the mission then
# ran on the branch its MR goes into (D243).
mission_started() {                          # <feature>
  local dir; dir="$(mission_dir "$1")"
  [ -n "$(git log -1 --format=%h -- "$dir" ":(exclude)$dir/spec.md" 2>/dev/null)" ]
}
mission_switch() {                           # <feature> <spec>
  local feature="$1" spec="$2" job want cur target behind
  [ "${FACTORY_MISSION_BRANCHES:-1}" != 0 ] || return 0
  cur="$(git branch --show-current)"; [ -n "$cur" ] || return 0
  job="$(spec_job "$spec" || true)"
  if [ -n "$job" ]; then
    [ "$cur" != "$(job_branch "$job" "$feature")" ] || return 0
    mission_started "$feature" && return 0
    job_switch "$job" "$feature"; return
  fi
  want="mission/$feature"
  [ "$cur" != "$want" ] || return 0
  target="$(mr_target)"
  if [ -z "$target" ]; then case "$cur" in main|master|develop|trunk) target="$cur" ;; esac; fi
  [ "$cur" = "$target" ] || return 0
  if git show-ref -q --verify "refs/heads/$want"; then
    if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
      echo "mission $feature has its branch $want, and the checkout has uncommitted changes: commit or stash them (git status), then run again"; return 1
    fi
    git switch -q "$want" 2>/dev/null || { echo "can't switch to $want (git switch $want shows why)"; return 1; }
    echo "factory: mission $feature continues on its branch $want" >&2; return 0
  fi
  mission_started "$feature" && return 0
  git switch -q -c "$want" 2>/dev/null || { echo "can't create $want here (git switch -c $want shows why)"; return 1; }
  git config "branch.$want.factory-base" "$cur"
  echo "factory: mission $feature on its own branch $want (from $cur)" >&2
  if git show-ref -q --verify "refs/remotes/origin/$cur"; then
    behind="$(git rev-list --count "$cur..origin/$cur" 2>/dev/null || echo 0)"
    [ "${behind:-0}" = 0 ] || echo "factory: $cur is $behind commit(s) behind origin/$cur at the last fetch: the MR may conflict (git pull on $cur, then git rebase $cur)" >&2
  fi
  return 0
}

# mission_guard <feature>: prints why the factory must not run this mission
# here and returns 1; silent and 0 when it may. Catches a misspelled name (it
# would start a new mission) and a checkout switched to another branch (by a
# person or another agent) while the mission's state lives elsewhere.
mission_guard() {
  local feature="$1" dir latest branch near
  dir="$(mission_dir "$feature")"
  if [ ! -d "$dir" ]; then
    near="$(ls -d "$FACTORY_DIR"/*/ 2>/dev/null | sed "s|^$FACTORY_DIR/||; s|/$||" | grep -vx light \
      | node -e '
        const want = process.argv[1], names = require("fs").readFileSync(0, "utf8").split("\n").filter(Boolean);
        const d = (a, b) => { const m = Array.from({ length: a.length + 1 }, (_, i) => [i]);
          for (let j = 1; j <= b.length; j++) m[0][j] = j;
          for (let i = 1; i <= a.length; i++) for (let j = 1; j <= b.length; j++)
            m[i][j] = Math.min(m[i-1][j] + 1, m[i][j-1] + 1, m[i-1][j-1] + (a[i-1] === b[j-1] ? 0 : 1));
          return m[a.length][b.length]; };
        const best = names.map((n) => [d(want.toLowerCase(), n.toLowerCase()), n]).sort((x, y) => x[0] - y[0])[0];
        if (best && best[0] <= Math.max(3, Math.floor(want.length / 4))) console.log(best[1]);' "$feature" 2>/dev/null || true)"
    if [ -n "$near" ]; then
      echo "no mission '$feature' in $FACTORY_DIR/. Did you mean '$near'? (a new mission with this name: mkdir -p $dir, then run again)"
      return 1
    fi
  fi
  reattach_head || return 1
  latest="$(git log --exclude='pi-subagents/*' --branches -1 --format=%H -- "$dir" 2>/dev/null || true)"
  if [ -n "$latest" ] && ! git merge-base --is-ancestor "$latest" HEAD 2>/dev/null; then
    branch="$(git branch --contains "$latest" --format='%(refname:short)' 2>/dev/null | grep -v '^pi-subagents/' | head -1)"
    echo "the latest state of mission '$feature' ($(git rev-parse --short "$latest")) is on branch '${branch:-?}', not on '$(git branch --show-current)'. Switch back (git switch ${branch:-<branch>}); if another agent switched it, stash its changes first"
    return 1
  fi
  return 0
}

# require_mission <feature>: dies unless the mission exists here; a
# misspelled name gets the closest existing one (D67).
require_mission() {
  local why
  [ -f "$(mission_dir "$1")/spec.md" ] && return 0
  why="$(mission_guard "$1")" || die "$why"
  die "no mission '$1' in $FACTORY_DIR/ (no $(mission_dir "$1")/spec.md)"
}

# --- what the worktree hook adds (D65) ------------------------------------------
# Dependency links and .env.factory exist only in a worker's worktree. They
# never belong in a patch, and a link escapes a "node_modules/" ignore rule
# (that pattern matches directories, a link is a file). Pathspecs to exclude
# them; call after load_commands.
hook_excludes() {
  local n
  printf '%s\n' ':(exclude,glob)**/.env.factory'
  for n in ${FACTORY_DEPS_LINKS:-node_modules .venv}; do
    printf '%s\n' ":(exclude,glob)**/$n" ":(exclude,glob)**/$n/**"
  done
}

# --- lint against the baseline (D62) -------------------------------------------
# Legacy code often fails the team lint. The baseline, written by
# `health.sh baseline`, keeps the errors the code had then (one key per error,
# see lint-keys.mjs); a run passes when it adds none, whatever was there before.
FACTORY_LINT_BASELINE="${FACTORY_LINT_BASELINE:-.factory/lint-baseline.txt}"

lint_keys() {                          # <lint output file> → sorted keys
  node "$FACTORY_SCRIPTS/lint-keys.mjs" "$PWD" < "$1" | LC_ALL=C sort
}

# lint_new_errors <lint output file>: prints the errors not in the baseline.
lint_new_errors() {
  local base; base="$(mktemp)"
  if [ -f "$FACTORY_LINT_BASELINE" ]; then LC_ALL=C sort "$FACTORY_LINT_BASELINE" > "$base"; fi
  LC_ALL=C comm -23 <(lint_keys "$1") "$base"
  rm -f "$base"
}

# run_lint <output file>: 0 when FACTORY_LINT_CMD passes, or fails only on
# errors the baseline already has. A failing run with no recognizable error
# (a crash, a config error) fails: nothing proves it is old.
run_lint() {
  local out="$1" new
  sandboxed check bash -c "$FACTORY_LINT_CMD" > "$out" 2>&1 && return 0
  # shellcheck disable=SC2034  # read by integrate.sh
  lint_rc=$?
  [ -f "$FACTORY_LINT_BASELINE" ] || { echo "lint failed and there is no $FACTORY_LINT_BASELINE (health.sh baseline writes it)" >> "$out"; return 1; }
  [ -n "$(lint_keys "$out")" ] || { echo "lint failed without a recognizable error line (FACTORY_LINT_ERROR_RE)" >> "$out"; return 1; }
  new="$(lint_new_errors "$out")"
  if [ -z "$new" ]; then echo "lint: only errors already in $FACTORY_LINT_BASELINE; passing (D62)" >> "$out"; return 0; fi
  { echo "lint: new errors (not in $FACTORY_LINT_BASELINE):"; printf '  %s\n' "$new"; } | tee -a "$out" >&2
  return 1
}

# --- humans: decisions, notifications (D43, D45) --------------------------------

# decision_log <feature> <ticket|-> <kind> <question> <answer> [scope] [who]
# One row per human decision in .scratch/<feature>/decisions.tsv. Status
# starts "unreviewed": only a human promotes a row into the spec or an ADR.
# D124: the dependency lane. Workers never install or touch a manifest (D65,
# D100); a mission whose scope names one gets its dependency changes from a
# person, recorded with `human.sh deps` (kind "deps", "commit <hash>: <files>").
# shellcheck disable=SC2034  # used by human.sh
DEPS_FILES_RE='(^|/)(package\.json|package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-lock\.yaml|\.npmrc|requirements[^/]*\.txt|pyproject\.toml|poetry\.lock|uv\.lock|Pipfile(\.lock)?|go\.(mod|sum)|Cargo\.(toml|lock)|Gemfile(\.lock)?)$'
deps_in_scope() {                              # <feature> <ticket|->: the ticket or the spec's ## Scope names a manifest
  local d t text; d="$(mission_dir "$1")"; t="$d/issues/${2%.md}.md"
  # Read first, then grep: grep -q quits on a match, and under pipefail the
  # writer's SIGPIPE would make a match read as false.
  text="$( { [ ! -f "$t" ] || cat "$t"; sed -n '/^## Scope/,/^## /p' "$d/spec.md" 2>/dev/null; } )"
  grep -qE '(package\.json|package-lock\.json|yarn\.lock|pnpm-lock\.yaml|requirements[^ ]*\.txt|pyproject\.toml|poetry\.lock|go\.mod|Cargo\.toml|Gemfile)' <<<"$text"
}
deps_commits() {                               # <feature> [<base>]: "<hash>\t<files>" per recorded change, after <base> when given
  local f c files; f="$(mission_dir "$1")/decisions.tsv"
  [ -f "$f" ] || return 0
  awk -F'\t' 'NR > 1 && $3 == "deps" { print $5 }' "$f" | while IFS= read -r a; do
    c="$(sed -n 's/^commit \([0-9a-f]\{7,40\}\):.*/\1/p' <<<"$a")"; [ -n "$c" ] || continue
    git cat-file -e "$c^{commit}" 2>/dev/null || continue
    if [ -n "${2:-}" ]; then git merge-base --is-ancestor "$2" "$c" 2>/dev/null && [ "$(git rev-parse "$2")" != "$(git rev-parse "$c")" ] || continue; fi
    files="${a#*: }"; files="${files%% — *}"
    printf '%s\t%s\n' "$c" "$files"
  done
}

# D140 (P31): the npm install commands a spec's "## Dependencies" section
# names in backticks, one per line. install.sh runs them before the contract.
install_commands() {                           # <spec>
  [ -f "$1" ] || return 0
  sed -n '/^## Dependencies/,/^## /p' "$1" | { grep -oE '`npm (i|install|add)( [^`]*)?`' || true; } | tr -d '`'
}

# B3: the commits a person recorded as a ticket's delivery (human.sh deliver).
delivered_commits() {                          # <feature> <ticket>
  local f; f="$(mission_dir "$1")/decisions.tsv"
  [ -f "$f" ] || return 0
  awk -F'\t' -v t="$2" 'NR > 1 && $3 == "deliver" && $2 == t { print $5 }' "$f" \
    | sed -n 's/^commit \([0-9a-f]\{7,40\}\):.*/\1/p' | while read -r c; do git rev-parse -q --verify "$c^{commit}" 2>/dev/null || true; done
}

# B3: paths the patch guard reserves for people (D51): the factory, CI and
# hooks. A ticket that changes only these is a person's, not a worker's.
PEOPLE_PATHS_RE='^(\.factory/|scripts/factory/|\.pi/|\.github/|\.gitlab-ci\.yml$|\.husky/|\.pre-commit-config\.yaml$|lefthook\.yml$|\.git/)'

# The files a ticket names in backticks (as G2 reads them, D125), outside its
# Covers and Blocked by sections, once each.
ticket_files() {                               # <ticket file>
  awk '/^## (Covers|Blocked by)/ { skip = 1; next } /^## / { skip = 0 } !skip' "$1" \
    | grep -oE '`([A-Za-z0-9_.][A-Za-z0-9_./-]*/[A-Za-z0-9_.-]+\.[A-Za-z0-9]+|\.gitlab-ci\.yml|lefthook\.yml|\.pre-commit-config\.yaml)`' \
    | tr -d '`' | sed 's#^\./##' | sort -u || true
}

# Its files, comma-separated, when a ticket names some and every one is
# reserved for people; fails otherwise.
ticket_for_people() {                          # <ticket file>
  local files f; files="$(ticket_files "$1")"
  [ -n "$files" ] || return 1
  while IFS= read -r f; do [[ "$f" =~ $PEOPLE_PATHS_RE ]] || return 1; done <<<"$files"
  paste -sd, - <<<"$files" | sed 's/,/, /g'
}

# B2: the commits that built a ticket up to <commit>, oldest first: its
# integrations (integrate.sh's "<type>(<feature>): <ticket>" with the
# Factory-Script trailer) and the dependency commits a person recorded (D124).
ticket_commits() {                             # <feature> <ticket> <commit>
  local mb own c; mb="$(mission_base "$1")"
  own="$( { git log --format='%H%x09%s' --grep='^Factory-Script: integrate$' "$mb..$3" -- 2>/dev/null \
              | awk -F'\t' -v t="): $2" 'length($2) >= length(t) && substr($2, length($2) - length(t) + 1) == t { print $1 }'
            { deps_commits "$1" "$mb" | cut -f1; delivered_commits "$1" "$2"; } | while read -r c; do
              git merge-base --is-ancestor "$c" "$3" 2>/dev/null && git rev-parse "$c"; done; } | sort -u)"
  [ -n "$own" ] || return 0
  git rev-list --reverse "$mb..$3" | grep -Fx -f <(printf '%s\n' "$own") || true
}

conf() { # conf NAME: environment first, then .factory/commands.env
  local v="${!1:-}"
  if [ -z "$v" ] && [ -f .factory/commands.env ]; then
    v="$(sed -n "s/^[[:space:]]*\(export[[:space:]]*\)\{0,1\}$1=[\"']\{0,1\}\([^\"']*\).*/\2/p" .factory/commands.env | tail -1)"
  fi
  printf '%s' "$v"
}

# The most changed lines a person is asked to review at once (D256); 0 is no limit.
review_limit() { local l; l="$(conf FACTORY_REVIEW_MAX_LINES)"; printf '%s' "${l:-400}"; }
# A plan aims for the limit; real code may go a fifth over it before a person is asked (D259).
review_stop() { printf '%s' "$(($(review_limit) * 6 / 5))"; }

# size_accepted <feature> <ticket>: why a person takes this ticket's piece over
# the review limit (human.sh accept-size, D256); 1 when nobody did.
size_accepted() {
  awk -F'\t' -v t="$2" '$2 == t && $3 == "accept-size" { why = $5; ok = 1 } END { if (ok) print why; exit !ok }' \
    "$(mission_dir "$1")/decisions.tsv" 2>/dev/null
}

decision_log() {
  local f t who
  f="$(mission_dir "$1")/decisions.tsv"; mkdir -p "$(dirname "$f")"
  [ -f "$f" ] || printf 'date\tticket\tkind\tquestion\tanswer\tscope\twho\tstatus\n' > "$f"
  who="${7:-$(git config user.name 2>/dev/null || echo human)}"
  t() { printf '%s' "$1" | tr '\t\n' '  '; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\tunreviewed\n' "$(date +%F)" "$(t "$2")" "$(t "$3")" \
    "$(t "$4")" "$(t "$5")" "$(t "${6:-ticket}")" "$(t "$who")" >> "$f"
}

notify() {                             # <title> <message>
  [ "${FACTORY_NOTIFY:-1}" = "0" ] && return 0
  if [ -n "${FACTORY_NOTIFY_CMD:-}" ]; then
    FACTORY_TITLE="$1" FACTORY_MESSAGE="$2" bash -c "$FACTORY_NOTIFY_CMD" >/dev/null 2>&1 || true
  elif command -v osascript >/dev/null 2>&1; then
    local t m; t="$(printf '%s' "$1" | tr -d '"\\')"; m="$(printf '%s' "$2" | tr -d '"\\')"
    osascript -e "display notification \"$m\" with title \"$t\"" >/dev/null 2>&1 || true
  elif command -v notify-send >/dev/null 2>&1; then
    notify-send "$1" "$2" >/dev/null 2>&1 || true
  else
    printf '\a' >&2
  fi
}


# --- hashing and briefs (D32) -------------------------------------------------

sha256() {                  # sha256 [file] — stdin when no file
  if command -v sha256sum >/dev/null; then sha256sum ${1:+"$1"}; else shasum -a 256 ${1:+"$1"}; fi
}

# brief_id <role> <scope> <ticket|-> <commit>: stable id recorded in verdicts.
brief_id() { printf '%s|%s|%s|%s' "$1" "$2" "$3" "$4" | sha256 "" | cut -c1-12; }

# B9: an amendment (human.sh amend) is open until spec.md changes after it was
# sent. workflow.sh contract records the contract's hash when it sends one;
# eslint-10 round 4: the author stopped with a question, spec.md stayed as it
# was, and next.sh offered G1 on a contract without the change. The approval
# line isn't part of the hash: approving changes nothing the author wrote.
contract_sha() { grep -v '^\*\*Contract approved:\*\*' "$1" | sha256 | cut -c1-12; }
# D140: the contract's author+critic rounds, counted from the contract waves
# workflow.sh wrote (workflows/<date>-contract.js, one per wave). The author
# applies the critic's [blocking] findings in the next round with no person
# between; after FACTORY_CONTRACT_ROUNDS critic rounds the contract goes to G1.
# Environment first, then .factory/commands.env, else 2 (next.sh needs it
# before load_commands runs).
if [ -z "${FACTORY_CONTRACT_ROUNDS:-}" ] && [ -f .factory/commands.env ]; then
  FACTORY_CONTRACT_ROUNDS="$(sed -n 's/^[[:space:]]*\(export[[:space:]]*\)\{0,1\}FACTORY_CONTRACT_ROUNDS=["'"'"']\{0,1\}\([0-9][0-9]*\).*/\2/p' .factory/commands.env | tail -1)"
fi
FACTORY_CONTRACT_ROUNDS="${FACTORY_CONTRACT_ROUNDS:-2}"
contract_rounds() {         # contract_rounds <mission dir>
  local f n=0
  for f in "$1"/workflows/*-contract.js "$1"/workflows/*-contract-[0-9]*.js; do [ -f "$f" ] && n=$((n + 1)); done
  echo "$n"
}
# D144: a critique counts once it is newer than the latest contract wave. A
# round is counted when its wave starts, so a next.sh call while the wave runs
# read the round before's critique (search-attrs-case-replay: G1 approved
# itself on round 1's 4 [blocking] findings, 15 s before round 2's critique).
# ponytail: file times; a fresh clone can make a current critique look old,
# which only sends G1 to the person.
# B6: an empty critique is no critique (the critic's run can end before it
# writes; eslint-10's summary came back empty twice).
critique_written() {        # critique_written <critique>
  [ -f "$1" ] && grep -q '[^[:space:]]' "$1"
}
critique_current() {        # critique_current <mission dir> <critique>
  local f last=""
  critique_written "$2" || return 1
  for f in "$1"/workflows/*-contract.js "$1"/workflows/*-contract-[0-9]*.js; do [ -f "$f" ] && [[ "$f" > "$last" ]] && last="$f"; done
  [ -z "$last" ] || [ "$2" -nt "$last" ]
}

# The type of a mission's commits and of its MR's title, from its intent.
commit_type() {             # commit_type <spec> <when the intent has none>
  case "$(verdict_field "$1" Intent)" in
    feature) echo feat ;; bugfix) echo fix ;; refactor) echo refactor ;; maintenance) echo "test" ;; *) echo "$2" ;;
  esac
}

# D141: the factory approves G1, the design (D243) and the tickets itself when they are clean.
# FACTORY_AUTO_APPROVE in .factory/commands.env (else the environment): off,
# on, or flag (the default): only a mission whose spec says
# **Auto-approve:** yes, the line a trigger writes (or a person, as a flag).
auto_approve_on() {         # auto_approve_on <spec>
  local mode=""
  [ ! -f .factory/commands.env ] || mode="$(sed -n 's/^[[:space:]]*\(export[[:space:]]*\)\{0,1\}FACTORY_AUTO_APPROVE=["'"'"']\{0,1\}\([a-z]*\).*/\2/p' .factory/commands.env | tail -1)"
  case "${mode:-${FACTORY_AUTO_APPROVE:-flag}}" in
    on) ! is_triage "$1" ;;      # P39: the machine's setting never covers a mission born from an issue
    off) return 1 ;;
    *) [ "$(verdict_field "$1" Auto-approve | tr '[:upper:]' '[:lower:]')" = yes ] ;;
  esac
}

# D245: how critical a flagged mission is, from facts a script reads. low goes
# on alone; normal also waits when [blocking] findings are left after the
# critic's rounds; high waits at the contract and the design. The merge is a
# person's at every level. FACTORY_CRITICAL_PATHS in .factory/commands.env
# (else the environment) replaces the default list of critical paths.
CRITICAL_PATHS_RE='(^|/)(auth|security|crypto|payments?|billing|migrations?|secrets?)([/._-]|$)'
# The spec as the person gave it: the first commit that holds it. The contract
# wave commits it before the author runs, so what an agent wrote is not in it.
spec_given() {              # spec_given <spec>
  local c; c="$(git log --diff-filter=A --format=%h -- "$1" | head -1)"
  if [ -n "$c" ]; then git show "$c:./$1"; else cat "$1"; fi
}
spec_level() { sed -n 's/^\*\*Criticality:\*\* *\([A-Za-z]*\).*/\1/p' | head -1 | tr '[:upper:]' '[:lower:]'; }   # stdin: a spec
# The critical paths named in backticks in the spec or the files after it.
# Not the spec's frozen paths (the guard refuses changes there) nor tests.
# None when the person gave the spec as low.
# ponytail: a path named only to say "leave it" counts too; freeze it, or give the spec as low.
critical_paths() {          # critical_paths <spec> [file...]
  local re frozen p
  [ "$(spec_given "$1" | spec_level)" != low ] || return 0
  re="$(load_commands; printf '%s' "${FACTORY_CRITICAL_PATHS:-$CRITICAL_PATHS_RE}")"
  frozen="$(frozen_paths "$1")"
  { cat "$@" | grep -oE '`[^`]+`' | sed -E 's#[a-z]+://[^ `]*##g' | grep -oE '[A-Za-z0-9_.@/-]+' \
      | grep -E '/|\.[a-z0-9]+$' | sed 's#^\./##' | grep -iE -- "$re" | sort -u || true; } \
    | while IFS= read -r p; do is_frozen "$p" "$frozen" || is_test_file "$p" || echo "$p"; done
}
criticality() {             # criticality <spec> [file...] → level \t why
  local given asked now added paths intent why=""
  given="$(spec_given "$1")"; asked="$(spec_level <<<"$given")"; now="$(spec_level < "$1")"
  breaking() { awk '/^## / { on = ($0 ~ /^## Breaking[[:space:]]*$/); next } on && NF'; }
  added="$(breaking < "$1" | grep -vxF -f <(breaking <<<"$given") | head -1 || true)"
  paths="$(critical_paths "$@" | paste -sd, - | sed 's/,/, /g')"
  if [ "$asked" = high ] || [ "$now" = high ]; then why="the spec says high"; fi
  if [ -n "$added" ]; then why="${why:+$why; }it breaks something for callers that the spec you gave didn't say: $added"; fi
  if [ -n "$paths" ]; then why="${why:+$why; }it names $paths"; fi
  if [ -n "$why" ]; then printf 'high\t%s\n' "$why"; return; fi
  case "$asked" in low|normal) printf '%s\tthe spec you gave says so\n' "$asked"; return ;; esac
  intent="$(verdict_field "$1" Intent)"
  case "$intent" in bugfix|maintenance) printf 'low\ta %s\n' "$intent" ;; *) printf 'normal\ta %s\n' "${intent:-mission with no intent}" ;; esac
}
amendment_open() {          # amendment_open <amendment.md> <spec.md>
  grep -q '^\*\*Status:\*\* pending' "$1" && return 0
  local s; s="$(sed -n 's/^\*\*Spec at send:\*\* //p' "$1" | head -1)"
  [ -n "$s" ] && [ "$s" = "$(contract_sha "$2")" ]
}

# --- mission diff (D49) -------------------------------------------------------

# The commit before the mission started: parent of the first commit that
# touched the mission directory. The steward and health check judge
# mission_base..HEAD, i.e. everything the mission changed.
mission_base() {
  local first
  first="$(git log --reverse --format=%H -- "$(mission_dir "$1")" | awk 'NR == 1')"
  [ -n "$first" ] || { git rev-parse HEAD; return 0; }
  git rev-parse -q --verify "${first}^" || git rev-parse "$first"
}

is_code_file()  { [[ "$1" =~ $FACTORY_CODE_RE ]] && ! [[ "$1" =~ $FACTORY_EXCLUDE_RE ]]; }
is_test_file()  { [[ "$1" =~ $FACTORY_TEST_RE ]]; }
# A test the runner can run: a file under a test folder whose name starts with
# a dot (test/.eslintrc.js, test/.mocharc.yml) is a tool's config, not a test
# (eslint-10 round 1: the guard refused a deletion the ticket required).
is_test_case()  { local name="${1##*/}"; [ "${name#.}" = "$name" ] && is_test_file "$1"; }

# Changed source files (not tests) between two commits, existing at the second.
changed_code_files() {                 # <base> <commit>
  local f
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    is_code_file "$f" && ! is_test_file "$f" && echo "$f"
  done < <(git diff --relative --name-only --diff-filter=ACMR "$1" "$2" -- . ":(exclude)${FACTORY_DIR}")
  return 0     # the last file being a test must not fail the caller under set -e
}

# The installed dependencies in a temporary checkout, as the worktree hook
# links them (D65): for the project's folder and the repo's root. The links lead
# back to this checkout, which the sandbox of a check in the copy doesn't know
# (D257): a mission in a worktree of its own could read none of its packages.
link_deps() {                          # <worktree>
  local top prefix d n; top="$(git rev-parse --show-toplevel)"; prefix="$(project_prefix)"
  export factory_deps_from="$top"
  for d in ${prefix:+"$prefix"} ""; do
    for n in ${FACTORY_DEPS_LINKS:-node_modules .venv}; do
      if [ -e "$top/${d:+$d/}$n" ] && [ ! -e "$1/${d:+$d/}$n" ]; then ln -s "$top/${d:+$d/}$n" "$1/${d:+$d/}$n"; fi
    done
  done
}

# --- test on base (D96) ---------------------------------------------------------
# A new test proves something only if it disagrees with the code before the
# change: in a feature or bugfix mission it must fail there (it tests what the
# ticket adds); in a maintenance or refactor mission it must pass there (it
# pins today's behavior). The patch's test files alone are applied to a
# temporary checkout of HEAD, the tests run, and the result is compared with
# what the intent expects. Call after load_commands, from the project folder.
#
# What runs (D101): with FACTORY_TEST_FILES_CMD (a command template holding
# {files}), only the patch's test files, so "must fail" is about them alone.
# Without it, a feature or bugfix first runs the whole suite on the base
# without the tests: if the base is already red, the new tests' failure proves
# nothing, so the check is inconclusive and the round fails ("base already
# red: set FACTORY_TEST_FILES_CMD"). Costs one or two extra test runs per
# ticket with tests.
#
# test_on_base <feature> <ticket> <project-relative patch> <log file> [base]
#   base: the commit the tests run on (default HEAD, the ticket's base at
#   integration and in a worker's worktree). Prints one line; returns 0 (as
#   expected, or not checked: off, no test command, no test files, another
#   intent), 1 (mismatch), 2 (error or inconclusive: the tests don't apply on
#   the base, the base is already red), 3 (the setup: the temporary worktree
#   can't be made, the test command can't start). Callers fail the round on 1
#   and 2. 3 says nothing about the code, so it is no round (D257).
#   A ticket opts out with "## Test on base: skip — <reason>": the line then
#   reads "test on base: skipped by the ticket (<reason>)".
# A subshell: its trap removes the temporary worktree on any exit or signal.
#   D148: without a base, a fix round (the ticket integrated before) runs on
#   the commit before the ticket's first integration, with the test files as
#   the round leaves them: on HEAD, round 1's fix makes a tests-only round
#   pass, so it could never fail as a bugfix needs (error-codes-970).
test_on_base() (
  feature="$1" ticket="$2" patch="$3" log="$4" base="${5:-}" fixround=""
  dir="$(mission_dir "$feature")"
  if [ "${FACTORY_TEST_ON_BASE:-1}" = 0 ]; then echo "test on base: off (FACTORY_TEST_ON_BASE=0)"; exit 0; fi
  if [ -z "${FACTORY_TEST_CMD:-}" ]; then echo "test on base: no test command"; exit 0; fi
  intent="$(verdict_field "$dir/spec.md" Intent)"
  case "$intent" in
    feature|bugfix) want=fail ;;
    maintenance|refactor) want=pass ;;
    *) echo "test on base: not checked for intent '${intent:-none}'"; exit 0 ;;
  esac
  issue="$dir/issues/$ticket.md"
  if [ -f "$issue" ] && opt="$(grep -m1 -iE '^## Test on base: *skip' "$issue")"; then
    why="$(printf '%s' "$opt" | sed -E 's/^## [Tt]est on base: *[Ss]kip *(—|-|:)? *//')"
    echo "test on base: skipped by the ticket (${why:-no reason given})"; exit 0
  fi
  if [ -z "$base" ]; then
    base=HEAD
    while read -r c; do
      [ "$(git log -1 --format='%(trailers:key=Factory-Script,valueonly)' "$c")" = integrate ] || continue
      base="$(git rev-parse "$c^")"; fixround=1; break
    done < <(ticket_commits "$feature" "$ticket" HEAD)
  fi
  ticketbase="$base"
  # D124: the packages installed now were changed by hand after the base: the
  # base's tests can't run with them (deps-node-22: tap 21 rejects tap 16 options).
  if dc="$(deps_commits "$feature" "$base" | head -1)" && [ -n "$dc" ]; then
    echo "test on base: skipped by a dependency change (commit ${dc%%$'\t'*}, changed by hand after the base: the base can't run with today's packages)"; exit 0
  fi
  tmp="$(mktemp -d)"; wt="$tmp/wt"
  cleanup() {
    # Twice --force: an interrupt during `worktree add` leaves the worktree
    # locked ("initializing"), and one --force refuses a locked worktree (CI, D101).
    if [ -d "$wt" ] || git worktree list --porcelain | grep -qxF "worktree $wt"; then
      git worktree remove --force --force "$wt" >/dev/null 2>&1 || true
    fi
    git worktree prune >/dev/null 2>&1 || true; rm -rf "$tmp"
  }
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  while IFS=$'\x1f' read -r _ f n _; do
    for d in "$f" "$n"; do [ -n "$d" ] && is_test_file "$d" && printf '%s\n' "$d"; done
  done < <(node "$FACTORY_SCRIPTS/patch-paths.mjs" list "$patch") | sort -u > "$tmp/tests"
  if [ ! -s "$tmp/tests" ]; then echo "test on base: the change has no test files"; exit 0; fi
  # D161: a tests-only ticket in a feature or bugfix mission tests the change
  # other tickets made: its tests run on the code before the mission's first
  # integration (event-routing-945: ticket 02 came after ticket 01's fix).
  if [ "$want" = fail ] && [ -z "$fixround" ] && [ "$ticketbase" = HEAD ] && [ -z "${5:-}" ]; then
    other=""
    while IFS=$'\x1f' read -r _ f n _; do
      # dn-unescape-968: a docs file beside the tests is no code of the ticket's own.
      for d in "$f" "$n"; do [ -n "$d" ] && [ "$d" != /dev/null ] && ! is_test_file "$d" && ! [[ "$d" =~ \.(md|mdx|rst|adoc)$ ]] && other=1; done
    done < <(node "$FACTORY_SCRIPTS/patch-paths.mjs" list "$patch")
    if [ -z "$other" ] && first="$(git log --reverse --format=%H --grep='^Factory-Script: integrate$' "$(mission_base "$feature")..HEAD" | head -1)" && [ -n "$first" ]; then
      base="$(git rev-parse "$first^")"; fixround=1
    fi
  fi
  node "$FACTORY_SCRIPTS/patch-paths.mjs" keep "$patch" "$tmp/tests.patch" "$tmp/tests"
  top="$(git rev-parse --show-toplevel)"; prefix="$(project_prefix)"
  dirarg=(); rel=(); [ -z "$prefix" ] || { dirarg=(--directory="$prefix"); rel=(--relative="$prefix/"); }
  if [ -n "$fixround" ]; then   # D148: the test files from the base to HEAD plus this round (paths: the project's, as the patch's)
    specs=(); while IFS= read -r f; do specs+=("${prefix:+$prefix/}$f"); done < "$tmp/tests"   # no sed: a folder may hold "&"
    if ! { GIT_INDEX_FILE="$tmp/index" git -C "$top" read-tree HEAD \
         && GIT_INDEX_FILE="$tmp/index" git -C "$top" apply --cached "${dirarg[@]}" "$tmp/tests.patch" \
         && GIT_INDEX_FILE="$tmp/index" git -C "$top" diff --cached "${rel[@]}" "$base" -- "${specs[@]}" > "$tmp/tests.full"; } >"$log" 2>&1 \
       || [ ! -s "$tmp/tests.full" ]; then
      echo "test on base: error: the tests don't apply on HEAD ($(tail -1 "$log"))"; exit 2
    fi
    mv "$tmp/tests.full" "$tmp/tests.patch"
  fi
  # The instrument stays hidden, as in a worker's worktree (D21).
  if ! git worktree add -q --detach --no-checkout "$wt" "$base" >"$log" 2>&1; then
    echo "test on base: setup: no temporary worktree at $base ($(tail -1 "$log"))"; exit 3
  fi
  git -C "$wt" sparse-checkout set --no-cone '/*' "!/${prefix:+$prefix/}${FACTORY_INSTRUMENT_DIR}/" >/dev/null 2>&1 || true
  if ! git -C "$wt" checkout -q --detach "$base" >"$log" 2>&1; then
    echo "test on base: setup: can't check out $base in the temporary worktree ($(tail -1 "$log"))"; exit 3
  fi
  link_deps "$wt"
  # The command: the test files alone (FACTORY_TEST_FILES_CMD), else the suite.
  cmd="$FACTORY_TEST_CMD"
  if [ -n "${FACTORY_TEST_FILES_CMD:-}" ]; then
    files="$(while IFS= read -r f; do printf '%q ' "${f#"${prefix:+$prefix/}"}"; done < "$tmp/tests")"
    cmd="${FACTORY_TEST_FILES_CMD//\{files\}/${files% }}"
  elif [ "$want" = fail ]; then
    # Without the new tests, the base must be green, or their failure proves nothing.
    (cd "$wt/$prefix" && sandboxed check bash -c "$FACTORY_TEST_CMD") >"$log" 2>&1; rc=$?
    if [ "$rc" -eq 126 ] || [ "$rc" -eq 127 ]; then echo "test on base: setup: the test command can't start on $base (exit $rc: $(tail -1 "$log"))"; exit 3; fi
    if [ "$rc" -ne 0 ]; then
      echo "test on base: inconclusive: base already red: set FACTORY_TEST_FILES_CMD (the suite fails on $base without the new tests, so their failure proves nothing)"
      exit 2
    fi
  fi
  if ! git -C "$wt" apply "${dirarg[@]}" "$tmp/tests.patch" >"$log" 2>&1; then
    echo "test on base: error: the tests don't apply on $base alone ($(tail -1 "$log"))"; exit 2
  fi
  (cd "$wt/$prefix" && sandboxed check bash -c "$cmd") >"$log" 2>&1; rc=$?
  if [ "$rc" -eq 126 ] || [ "$rc" -eq 127 ]; then echo "test on base: setup: the test command can't start on $base (exit $rc: $(tail -1 "$log"))"; exit 3; fi
  if [ "$want" = fail ] && [ "$rc" -eq 0 ]; then
    echo "test on base: the new tests pass on the code before the change ($intent mission): they don't test the ticket. Write a test that fails without the change, then make it pass"
    exit 1
  fi
  if [ "$want" = pass ] && [ "$rc" -ne 0 ]; then
    echo "test on base: the new tests fail on today's code ($intent mission): a characterization test must describe current behavior. Pin what the code does now$(grep -qvE '^(> .*)?$' "$log" || echo ". The test command printed nothing (exit $rc): check that it ran a test at all")"
    exit 1
  fi
  echo "test on base: as expected ($( [ "$want" = fail ] && echo "fails before the change" || echo "passes on today's code"))"
  exit 0
)

# --- ticket state (D33, D34) --------------------------------------------------
# Per ticket: built and integrated by integrate.sh (marker = integration
# commit), then reviewed. A verdict reviews one integration commit.
#   no marker, not passed          → build (if blockers passed)
#   marker, verdict missing/older  → review
#   verdict PASS                   → passed
#   verdict FAIL on that commit    → build again (fix round), or escalate

ticket_marker() {
  local f
  f="$(mission_dir "$1")/state/$2.integrated"
  if [ -f "$f" ]; then cat "$f"; fi
}

# Fills globals: T_PASSED (assoc num→1), T_BUILD, T_HAND, T_REVIEW, T_ESCALATE,
# T_BLOCKED (arrays of ticket names), T_ROUND (assoc name→last verdict round),
# T_MISSING (assoc name→blockers it names that no ticket file has).
# T_HAND: tickets a person builds (state/<ticket>.by-hand, B3), never a worker.
# T_ASKED: tickets held on their own question (state/<ticket>.asked, D142).
compute_ticket_state() {
  local feature="$1" dir t name num v r n marker vc b ready
  dir="$(mission_dir "$feature")"
  declare -gA T_PASSED=() T_ROUND=() T_MISSING=()
  local -A exists=()
  T_BUILD=(); T_HAND=(); T_REVIEW=(); T_ESCALATE=(); T_BLOCKED=(); T_ASKED=()
  shopt -s nullglob
  for t in "$dir"/issues/*.md; do
    name="$(ticket_name "$t")"; num="$(ticket_num "$t")"; v="$dir/verdicts/${name}-code.md"
    r="$(verdict_field "$v" Result)"; n="$(verdict_round "$v")"; T_ROUND[$name]="${n:-0}"
    [ "$r" = "PASS" ] && T_PASSED[$num]=1
    exists[$num]=1
  done
  for t in "$dir"/issues/*.md; do
    name="$(ticket_name "$t")"; num="$(ticket_num "$t")"
    [ -n "${T_PASSED[$num]:-}" ] && continue
    v="$dir/verdicts/${name}-code.md"; marker="$(ticket_marker "$feature" "$name")"
    vc="$(verdict_field "$v" Commit)"; n="${T_ROUND[$name]}"
    # A stuck ticket escalates even when it waits for review (P25: two review runs without a file).
    if [ -f "$dir/state/$name.stuck" ]; then T_ESCALATE+=("$name"); continue; fi
    if [ -f "$dir/state/$name.asked" ]; then T_ASKED+=("$name"); continue; fi
    if [ -n "$marker" ] && [ "$vc" != "$marker" ]; then T_REVIEW+=("$name"); continue; fi
    if [ "$n" -ge "$FACTORY_ROUND_LIMIT" ] || [ -f "$dir/state/$name.stuck" ]; then T_ESCALATE+=("$name"); continue; fi
    ready=1
    for b in $(ticket_blockers "$t"); do
      [ "$b" = "$num" ] && continue
      [ -n "${exists[$b]:-}" ] || T_MISSING[$name]+="${T_MISSING[$name]:+, }$b"
      [ -n "${T_PASSED[$b]:-}" ] || ready=0
    done
    if [ "$ready" -eq 0 ]; then T_BLOCKED+=("$name")
    elif [ -f "$dir/state/$name.by-hand" ]; then T_HAND+=("$name")
    else T_BUILD+=("$name"); fi
  done
}

# --- provider errors (D58, D91) ------------------------------------------------
# A provider error, by its shape: an HTTP status next to a word that says so,
# or the providers' own wording. A "500" in a test name or a count is not one.
# 402 is one too: credits ran short at the provider, and no agent worked.
# So is a connection the client could not make, in the client's own words
# ("Connection error.: getaddrinfo ENOTFOUND <host>"): a bare ECONNREFUSED is
# not one, a project's own tests print it.
provider_error_line() {             # <text>: the line that shows a provider error, or nothing
  grep -Eio '(HTTP|status|error|code)[^0-9a-z]{0,3}(402|429|5[0-9][0-9])\b.*|\b(402|429|5[0-9][0-9]) (Payment Required|Too Many Requests|Internal Server Error|Bad Gateway|Service Unavailable|Gateway Timeout).*|provider hang: .*|rate.?limit(ed| exceeded| reached).*|(quota|insufficient_quota) (exceeded|reached).*|(exceed your available|insufficient) credits.*|Connection error\.?: (getaddrinfo|connect|read|write|socket hang up|fetch failed)\b.*|\boverloaded(_error)?\b.*' <<<"$1" | head -1 || true
}

# --- the key (D253) -------------------------------------------------------------
# key_error_line <text>: the line of a run that shows its key was refused, or
# nothing. A project's own tests print such lines too, so the gateway decides:
# a key it takes, when it refuses a made-up one, was not refused. When it can't
# tell, words about an API key count, and a 401 alone does not.
key_error_line() {
  local l rc=0
  l="$(grep -Eio '(invalid|incorrect|expired|revoked|missing)[ _-](proxy server token|api[ _-]?key|virtual key).*|\b(api[ _-]?key|virtual key)( provided)?( is| has)? (invalid|expired|revoked|disabled).*' <<<"$1" | head -1 || true)"
  if [ -z "$l" ]; then
    l="$(grep -Ei '\b(401|403)\b|unauthori[sz]ed|authentication[ _]?error|expired.{0,20}(token|key)|(token|key).{0,20}expired' <<<"$1" | head -1 || true)"
    [ -n "$l" ] || return 0
    node "$FACTORY_LIB_DIR/key-check.mjs" >/dev/null 2>&1 || rc=$?
    [ "$rc" = 1 ] || return 0
  else
    node "$FACTORY_LIB_DIR/key-check.mjs" --prove >/dev/null 2>&1 || rc=$?
    [ "$rc" != 0 ] || return 0
  fi
  printf '%s\n' "${l:0:300}"
}
# renew_key: runs the mode's key script (start.sh keeps its path). False when
# there is none or it fails. Its output may hold the key: never shown or kept.
renew_key() {
  local f="${PI_FACTORY_HOME:-$HOME/.pi-factory}/key-command" k
  [ -f "$f" ] || return 1
  k="$(cat "$f")"; [ -f "$k" ] || return 1
  bash "$k" >/dev/null 2>&1 </dev/null
}
