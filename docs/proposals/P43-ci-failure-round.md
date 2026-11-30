# P43. A red CI check on the draft PR becomes one fix round, at most twice

**Status:** draft, later · **Effort:** S · **Depends on:** D189 (`STEP: ci-failed`), the fix lane (D41)

## Problem

D189 reads the PR's CI and stops at `STEP: ci-failed` for a person. On the gym, three PRs passed every factory gate and failed the project's CI (ledger rows 27 to 29). Two failed on Windows line endings, one on a test two missions broke together. A person fixed each by hand (ldap-gym#38). For a triggered mission, that stop comes after the person has left.

machinist has a "PR steward". When CI fails or the PR conflicts, it runs an agent on the PR again. It does so twice by default, five times at most (`internal/engine/pulls.go`, `stewardPrompt`; `internal/ship/watch.go`; its PR #719).

## Proposal

Take a mission with the auto-approval flag (D141) at `STEP: ci-failed`. `run.sh` writes one fix ticket from the failed jobs. It holds the job names, the last 40 lines of each log (through `redact.mjs`), and the files the PR changed. It runs the fix lane on it, then pushes through `mr.sh` as today. At most `FACTORY_CI_ROUNDS` rounds (default 2). Then it stops at `ci-failed` for a person, as now.

Out of scope: a red check that is also red on the target branch (P36's rule), and a conflict. A conflict is a person's.

## Trade-offs

| For | Against |
|---|---|
| The Windows line-ending case is the kind a worker fixes in one round | The CI log is written by the project's tests, which a mission changed: text an agent then reads. It stays data in the ticket |
| Two rounds cap the cost | A fix to make CI green can weaken a test. The patch guard already refuses deleted, skipped or focused tests (D51) |

## Test that would show it failed

Replay examples-passwd-v3 at its PR head before the hand fix of #36: CI red on Windows, Node 22. With this proposal, the mission must end with CI green after at most two rounds. The patch guard's record must show no refused test change. If it ends red, or green through a change to a test's expectation, the proposal failed.
