#!/usr/bin/env bash
# The merge train (P36, D233): merges pull requests one at a time, each only
# after the project's CI passes on the target branch as it is at that moment.
# Two missions green alone can break master together (ldap-gym #32 and #35).
# A person runs it; the guard refuses it to every agent.
#
# Usage: scripts/factory/merge.sh              lists the open mission PRs, merges nothing
#        scripts/factory/merge.sh --all        every open mission PR, oldest first
#        scripts/factory/merge.sh <pr>...      these PRs, in this order
#
# For each PR: a draft, a PR to another branch or one with a red check is left
# alone, with the reason. A PR behind the target is updated (a merge commit,
# never a force push) and its CI runs again. Every check green: squash-merged,
# at exactly the commit CI read. A check red: the PR stays open with a comment
# that names the checks, the test files and what was merged just before.
# No check at all is not green. Exit 1 when a PR was left open.
#
# FACTORY_MERGE_WAIT   minutes to wait for one PR's CI (default 30)
# ponytail: GitHub only, through gh; GitLab when a project there needs it.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"
case "${1:-}" in -h|--help|help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
repo="$(github_repo)"; [ -n "$repo" ] || die "merge.sh reads GitHub only, and origin is not on github.com"
command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1 || die "gh isn't installed or logged in (gh auth login)"
target="$(mr_target)"; [ -n "$target" ] || die "no target branch: set FACTORY_MR_TARGET in .factory/commands.env"
FACTORY_TEST_RE="$FACTORY_TEST_RE" exec node "$here/merge.mjs" "$repo" "$target" "$@"
