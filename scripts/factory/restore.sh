#!/usr/bin/env bash
# Brings a mission back from the project's remote into a new worktree (D202).
# run.sh pushes a mission's commits to refs/factory/<feature> after each step;
# when the disk that ran it is gone, any clone of the project takes it up here.
#
# Usage: scripts/factory/restore.sh <feature> [<folder>]
#        (default folder: ../<project>-<feature>)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

feature="${1:?usage: restore.sh <feature> [<folder>]}"
dir="${2:-$(dirname "$(git rev-parse --show-toplevel)")/$(basename "$(git rev-parse --show-toplevel)")-$feature}"
[ ! -e "$dir" ] || die "$dir exists: name another folder"
! git show-ref -q --verify "refs/heads/mission/$feature" || die "this clone already has the branch mission/$feature (git worktree list)"
GIT_TERMINAL_PROMPT=0 git fetch -q origin "refs/factory/$feature" 2>/dev/null || die "origin has no refs/factory/$feature: no run of this mission pushed its steps"
git worktree add -q -b "mission/$feature" "$dir" FETCH_HEAD
prefix="$(git rev-parse --show-prefix)"
echo "Restored mission '$feature' at $(git rev-parse --short FETCH_HEAD) in $dir"
echo "NEXT: cd $dir${prefix:+/${prefix%/}} && factory link && factory run $feature"
