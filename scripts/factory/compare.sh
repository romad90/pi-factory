#!/usr/bin/env bash
# The whole test suite before and after a mission, compared by a script (P35,
# D234): FACTORY_TEST_CMD runs on the mission's fork commit and on its head,
# and .scratch/<mission>/compare.md lists only the tests whose result changed.
# The mission's new test files are added to the fork's side.
# No model is involved. It reports and never blocks.
#
# Usage: scripts/factory/compare.sh <mission> [--at <commit>]
#   --at: the "after" side (default HEAD)
#
# Results are read per test from TAP. The command runs with TAP=1, which makes
# node-tap print it whatever its reporter; a suite that prints no TAP gets its
# exit codes and last lines only, said as such. When a result changed, both
# sides run once more: a test that disagrees with itself is listed as
# unstable, not as changed.
# Exit: 0 compared, or not comparable and compare.md says why; 2 error.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

usage="usage: compare.sh <mission> [--at <commit>]"
feature="${1:?$usage}"; at=HEAD
case "${2:-}" in "") ;; --at) at="${3:?$usage}" ;; *) die "$usage" ;; esac
dir="$(mission_dir "$feature")"
[ -f "$dir/spec.md" ] || die "no mission '$feature'"
load_commands
[ -n "$FACTORY_TEST_CMD" ] || die "FACTORY_TEST_CMD is empty in .factory/commands.env: nothing to compare"
head="$(git rev-parse --verify -q "$at^{commit}")" || die "unknown commit $at"
base="$(mission_base "$feature")"
out="$dir/compare.md"; prefix="$(project_prefix)"; tmp="$(mktemp -d)"

cleanup() {
  local s
  for s in base head; do git worktree remove --force --force "$tmp/$s" >/dev/null 2>&1 || true; done
  rm -rf "$tmp"; git worktree prune >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

write() {                              # <body>
  { printf '# Compare: %s\n**Before:** %s\n**After:** %s\n**Run:** %s\n\n' "$feature" "$base" "$head" "$(date '+%F %H:%M')"
    printf '`%s` on the code before the mission (with its new test files added) and after it, by scripts/factory/compare.sh.\n\n%s\n' "$FACTORY_TEST_CMD" "$1"; } > "$out"
  echo "compare: $(sed -n 's/^\*\*Changed:\*\* //p' "$out" | head -1) ($out)"
}

# The packages installed now were changed by hand after the base (D124): its
# tests can't run with them.
if dc="$(deps_commits "$feature" "$base" | head -1)" && [ -n "$dc" ]; then
  write "**Changed:** not compared: dependencies changed in ${dc%%$'\t'*}, and the code before can't run with today's packages"
  exit 0
fi

run_side() {                           # <base|head> <run number>
  local rc=0
  (cd "$tmp/$1/$prefix" && TAP=1 sandboxed check bash -c "$FACTORY_TEST_CMD") > "$tmp/$1.$2" 2> "$tmp/$1.$2.err" </dev/null || rc=$?
  if [ "$rc" -eq 126 ] || [ "$rc" -eq 127 ]; then die "the test command can't start on ${!1} (exit $rc): $(tail -1 "$tmp/$1.$2.err")"; fi
  echo "$rc" > "$tmp/$1.$2.rc"
}
for s in base head; do
  git worktree add -q --detach "$tmp/$s" "${!s}" || die "no temporary worktree at ${!s}"
  link_deps "$tmp/$s"
done
# The mission's new test files run on the code before it too: "failed → passed"
# shows the change made them pass, "passed → passed" that it didn't. A test
# file that was already there keeps its old content.
mapfile -d '' -t added < <(git -C "$tmp/head" diff -z --name-only --no-renames --diff-filter=A "$base" "$head" | while IFS= read -r -d '' f; do
  if is_test_file "$f"; then printf '%s\0' "$f"; fi; done)
[ ${#added[@]} -eq 0 ] || git -C "$tmp/base" checkout -q "$head" -- "${added[@]}"
run_side base 1; run_side head 1

exits="**Exit codes:** before $(cat "$tmp/base.1.rc"), after $(cat "$tmp/head.1.rc")"
rc=0; body="$(node "$here/compare.mjs" "$tmp/base.1" "$tmp/head.1")" || rc=$?
if [ "$rc" -eq 3 ]; then
  run_side base 2; run_side head 2
  rc=0; body="$(node "$here/compare.mjs" "$tmp/base.1" "$tmp/head.1" "$tmp/base.2" "$tmp/head.2")" || rc=$?
fi
case "$rc" in
  0) write "$exits"$'\n'"$body" ;;
  4) last() { node -e 'import(process.argv[1]).then(({ redact }) => { const l = redact(process.argv.slice(2).map((f) => require("fs").readFileSync(f, "utf8")).join("\n")).split("\n").filter((x) => x.trim()); console.log(l.slice(-12).map((x) => "    " + x.slice(0, 200)).join("\n")); })' "$here/redact.mjs" "$tmp/$1.1" "$tmp/$1.1.err"; }
     write "$exits"$'\n'"**Changed:** unknown per test: the suite prints no TAP, so only its exit codes and last lines are compared"$'\n\n'"Before:"$'\n\n'"$(last base)"$'\n\n'"After:"$'\n\n'"$(last head)" ;;
  *) die "can't compare the two runs (exit $rc)" ;;
esac
