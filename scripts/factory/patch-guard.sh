#!/usr/bin/env bash
# Deterministic safety check on a change, before it can be committed (D51).
# Runs on every worker patch in integrate.sh and on fix-lane diffs. Whatever
# an agent did in its worktree, nothing below lands in the repo.
#
# Usage: scripts/factory/patch-guard.sh <patch-file> [--human] [--mission <feature>]
#   --human    fix lane (a person made the change): protected paths are allowed
#              (they may be the point of the fix), every other rule applies.
#   --no-existing-tests  with --mission: leave out that one rule (bench.sh, for
#              a case whose spec was written before it).
#   --mission  also refuse the mission's frozen paths (D61); test files under
#              them stay allowed (characterization tests live next to code).
#              And its frozen tests (D93): no change at all, tests included.
# Exit: 0 clean, 1 blocked (reasons on stdout, one per line).
#
# Blocks:
#   frozen   paths the mission's contract freezes (## Frozen paths, or src/
#            for Intent: maintenance)
#   paths    instrument/, the factory itself (.factory/ scripts/factory/ .pi/),
#            CI and hooks (.gitlab-ci.yml .github/ .husky/ .pre-commit-config.yaml
#            lefthook.yml .git/)
#   tests    deleted test files
#   existing-tests  with --mission: a line of a test that was there before the
#            mission, removed or rewritten, or such a test renamed, unless
#            spec.md names the file under ## Tests to change (D232)
#   skips    added .skip( .only( xit( @pytest.mark.skip t.Skip( @Disabled @Ignore
#   silence  added eslint-disable, @ts-ignore, @ts-nocheck, # noqa, //nolint,
#            # type: ignore, # pragma: no cover, --no-verify
#   secrets  private keys, cloud and VCS tokens, hard-coded passwords/keys
#   generated a new file under a tool's output folder (reports/, coverage/,
#            .stryker-tmp/, .nyc_output/, htmlcov/, mutants.out/;
#            FACTORY_GENERATED_DIRS_RE replaces the list)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

usage="usage: patch-guard.sh <patch-file> [--human] [--mission <feature>] [--no-existing-tests]"
patch="${1:?$usage}"; shift
human=0; frozen=""; ftests=""; mission=""; existing=1; base=""; free=""; tmp=""
while [ $# -gt 0 ]; do
  case "$1" in
    --human) human=1 ;;
    --no-existing-tests) existing=0 ;;
    --mission) mission="${2:?$usage}"; shift
               frozen="$(frozen_paths "$(mission_dir "$mission")/spec.md")"
               ftests="$(frozen_tests "$(mission_dir "$mission")/spec.md")" ;;
    *) die "$usage" ;;
  esac
  shift
done
[ -f "$patch" ] || die "no patch at $patch"
if [ -z "$mission" ]; then existing=0; fi
if [ "$existing" = 1 ]; then
  base="$(mission_base "$mission")"
  free="$(tests_to_change "$(mission_dir "$mission")/spec.md")"
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
fi

reasons=()
block() { reasons+=("$1"); }

# Files touched, both sides (a rename moves a file out of somewhere too),
# with quoted paths decoded: status, old, new, new mode (separator \x1f,
# never whitespace, so an empty side stays an empty field).
touched="$(node "$here/patch-paths.mjs" list "$patch")"

protected="^${FACTORY_INSTRUMENT_DIR}/|$PEOPLE_PATHS_RE"   # the list lives in lib.sh (B3 routes tickets by it)
check_path() {                          # <path>
  local f="$1"
  [ -n "$f" ] || return 0
  if [[ "$f" =~ ^${FACTORY_INSTRUMENT_DIR}/ ]]; then
    block "paths: $f is in the instrument, hidden from workers (D21)"
  elif [ "$human" -eq 0 ] && [[ "$f" =~ $protected ]]; then
    block "paths: $f belongs to the factory, CI or hooks; agents never change them (a human does, through the fix lane)"
  elif [ -n "$ftests" ] && is_frozen "$f" "$ftests"; then
    block "frozen-tests: $f pins today's behavior for $mission (## Frozen tests in spec.md); a refactor never changes it. If it must change, this is not a refactor: stop and ask for an amendment"
  elif [ -n "$frozen" ] && ! is_test_file "$f" && is_frozen "$f" "$frozen"; then
    block "frozen: $f is frozen by the contract of $mission (## Frozen paths in spec.md); change tests or docs only, or ask for an amendment"
  fi
}
# D232: a test that was there before the mission is the reference. The "fails
# on base" gate (D96) can't protect it: a rewritten assertion fails there too.
# Lines are compared with the mission's base, so a fix round may rework the
# tests the mission wrote; only lines this patch newly takes away count.
existing_test() {                       # <status> <old> <new>
  local st="$1" f="$2" new="$3" gone what
  [[ "$st" =~ ^[MR]$ ]] && is_test_case "$f" || return 0
  ! grep -qxF -- "$f" <<<"$free" || return 0
  [ -z "$ftests" ] || ! is_frozen "$f" "$ftests" || return 0      # said by frozen-tests
  git show "$base:./$f" > "$tmp/base" 2>/dev/null || return 0      # the mission's own test
  if [ "$st" = R ]; then
    what="renamed to $new"
  elif patched_index && git show "HEAD:./$f" > "$tmp/head" 2>/dev/null; then
    GIT_INDEX_FILE="$tmp/index" git show ":./$f" > "$tmp/new"
    removed_lines "$tmp/base" "$tmp/head" > "$tmp/gone-before"
    removed_lines "$tmp/base" "$tmp/new" > "$tmp/gone-now"
    gone="$(LC_ALL=C comm -13 "$tmp/gone-before" "$tmp/gone-now")"
    [ -n "$gone" ] || return 0
    what="$(grep -c '' <<<"$gone") of its lines removed or rewritten, e.g. \"$(sed -n '1s/^[[:space:]]*//p' <<<"$gone" | cut -c1-100)\""
  else                                  # made on an older HEAD: the patch's own count decides
    gone="$(git apply --numstat -z < "$patch" 2>/dev/null | tr '\0' '\n' | awk -F'\t' -v f="$f" '$3 == f { print $2 }')"
    [ "$gone" != 0 ] || return 0
    what="lines removed or rewritten"
  fi
  block "existing-tests: $f was there before $mission: $what. Fix the code, not the test; put new cases on new lines or in a new file. If the mission is meant to change what this test expects, stop and ask: spec.md must name the file under ## Tests to change (D232)"
}
# The index HEAD would have with the patch applied, built once; fails when it doesn't apply.
patched_index() {
  [ ! -f "$tmp/unapplied" ] || return 1
  [ ! -f "$tmp/index" ] || return 0
  local prefix dirarg=(); prefix="$(project_prefix)"; [ -z "$prefix" ] || dirarg=(--directory="$prefix")
  GIT_INDEX_FILE="$tmp/index" git read-tree HEAD
  GIT_INDEX_FILE="$tmp/index" git -C "$(git rev-parse --show-toplevel)" apply --cached "${dirarg[@]}" < "$patch" 2>/dev/null \
    || { touch "$tmp/unapplied"; return 1; }
}
while IFS=$'\x1f' read -r st old new mode; do
  [ -n "${st:-}" ] || continue
  [ "$existing" = 0 ] || existing_test "$st" "$old" "$new"
  check_path "$old"; [ "$new" = "$old" ] || check_path "$new"
  if is_test_case "$old" && { [ "$st" = D ] || { [ "$st" = R ] && ! is_test_case "$new"; }; }; then
    block "tests: $old deleted; tests are never removed to make a change pass"
  fi
  [ "$mode" != 120000 ] || block "paths: ${new:-$old} is a symbolic link; a link can point at the instrument or outside the project"
  # P25 (5): a tool's output is not the change. A worker committed a Stryker
  # report; it would have gone into the MR and dirtied every later run.
  if [ "$st" = A ] && [[ "$new" =~ ${FACTORY_GENERATED_DIRS_RE:-(^|/)(reports|coverage|\.stryker-tmp|\.nyc_output|htmlcov|mutants\.out)/} ]]; then
    block "generated: $new is a tool's output (reports, coverage, mutation runs), not part of the change; leave it out of the commit"
  fi
done <<<"$touched"

# Added lines only (not the +++ header).
added="$(grep -E '^\+' "$patch" | grep -vE '^\+\+\+ ' || true)"
check_added() {                        # <rule> <ERE> <message>
  local hit
  hit="$(grep -nE -- "$2" <<<"$added" | awk 'NR == 1' || true)"
  [ -z "$hit" ] || block "$1: $3 (${hit:0:120})"
}
check_added skips   '\.(skip|only)\(|(^|[^A-Za-z_])x(it|describe|test)\(|@pytest\.mark\.skip|t\.Skip\(|@Disabled|@Ignore' \
  "a test was skipped or focused"
check_added silence 'eslint-disable|@ts-ignore|@ts-nocheck|#[[:space:]]*noqa|//[[:space:]]*nolint|#[[:space:]]*type:[[:space:]]*ignore|pragma:[[:space:]]*no cover|--no-verify' \
  "a check was silenced"
check_added secrets '-----BEGIN ([A-Z]+ )?PRIVATE KEY-----|AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{36}|glpat-[A-Za-z0-9_-]{20}|xox[baprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9]{32,}|(password|passwd|secret|api_?key|token)["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"'][^"'"'"'$<{ ]{8,}["'"'"']' \
  "something that looks like a secret was added"

if [ ${#reasons[@]} -eq 0 ]; then echo "patch-guard: clean"; exit 0; fi
printf 'BLOCKED %s\n' "${reasons[@]}"
exit 1
