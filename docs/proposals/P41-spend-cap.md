# P41. A spend cap per mission, checked between waves

**Status:** step 1 built (D248: exit 2, not 3); steps 2 and 3 dropped (2027-01-02): the scheduler's day cap (D207) covers them · **Effort:** S · **Depends on:** `usage.tsv` (D168), `run.sh` (D91)

## Problem

Nothing stops a mission for its cost. `run.sh` stops on a human step, a provider error, a failed script, an unknown step, or more than 60 steps (`--max-steps`). It reads no cost. A search of `scripts/factory/` on 2026-11-30 finds no cost limit in `run.sh` or `next.sh`.

The records show the range a cap must allow:

| Mission | Cost | Source |
|---|---|---|
| ps-error-names-type (easy, 2026-11-30) | $1.37 | D195 |
| server-error-text-878 (easy) | $2.11 | batch 2026-11-29b |
| examples-passwd-v3 (medium) | $4.03 | batch 2026-11-29b |
| request-after-unbind-961 (hard) | $11.12 | batch 2026-11-29b |
| five missions of batch 2026-11-28 | $33.96, about $7 each | its README; predicted ≤ $12 |

The 2026-11-28 prediction missed by almost three times. A person watched each of these missions. A trigger means nobody watches. machinist also has no spend cap ("does not enforce a spend cap", its README); its only limit is jobs per hour.

## Proposal

1. `FACTORY_MAX_COST` (environment or `.factory/commands.env`; default empty, so nothing changes for missions run by hand). `run.sh` sums the mission's `usage.tsv` before each wave. At or above the cap, it stops with exit 3 and `STEP: paused`, the line saying the cost and the cap. A person runs it again with a higher cap or stops it.
2. `intake.sh` (P40) sets the cap for the missions it starts. Draft values from the table: $3 for a triage, $8 for a build.
3. `FACTORY_MAX_COST_DAY` for the machine: the sum of every mission's `usage.tsv` since midnight. Intake starts nothing above it.

The check runs between waves. A wave already running finishes. So a mission can pass the cap by one wave's cost (the hard mission's contract author alone cost $5.43 over its three runs).

## Trade-offs

| For | Against |
|---|---|
| A runaway mission costs at most the cap plus one wave | `usage.tsv` lags a run that dies before it writes; D182's case. The day cap catches what one mission misses |
| Reuses the record the committee page already reads (D192) | A paused mission is one more step for a person. A cap set too low turns hard missions into stops |

## Test that would show it failed

Two fixtures with the fake runner: a `usage.tsv` at $2.90 and a cap of $3, then a wave that adds $0.50. `run.sh` must run that wave, then stop before the next one with exit 3. A cap of empty must change nothing in the existing suite. Then on the gym: replay request-after-unbind-961's spec with a cap of $5. It must pause before $5 plus one wave, and the record must show the pause. If it passes $10, the proposal failed.
