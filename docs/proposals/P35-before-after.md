# P35. Before and after, by a script: every agent reads one comparison instead of building its own

**Status:** steps 1 and 2 built (D234, D238), step 3 a draft · **Effort:** M · **Depends on:** test-on-base (D96, `lib.sh`), the mission's fork commit (`mission_base`), the validator's raw results (D145)

## Problem

The agents already compare the code before a change with the code after it. Each one builds that comparison by hand, and every copy is thrown away.

From the gym's run archive (16 missions, about 290 runs, counted on 2026-11-29 over the tool calls in `transcript.jsonl`: `git show <commit>:file`, `git worktree add`, `git stash`, a checkout of master or an older commit):

| Role | Runs that compared by hand | Runs |
|---|---|---|
| reviewer | 26 | 50 |
| review-axis | 21 | 46 |
| worker | 21 | 43 |
| validator | 7 | 15 |

In page-event-921 the reviewer, the second review and the validator each wrote their own `master-events.tap`, `fixed-events.tap` and `mission.diff` under `.scratch/page-event-921/tmp/`. That is three copies of the same comparison, paid for three times. In 11 of the 16 missions, files like these end up in `tmp/`, and 6 of them hold a before-side result (a `-master-`, `-base-` or `base-` file). The comparisons a person can't see are probably more numerous still: most of them only print to the run's output.

Test-on-base (D96) checks only one thing: a ticket's new tests fail on the code before the ticket. Nothing compares the whole suite, or the probes the agents write, between before and after. A test the fix broke elsewhere is found only if an agent thinks to look.

The validator's checks are meant to grow and never shrink (D23, `bot-harness.md`). But that set is written for bots, and in a library like the gym it is empty: `instrument/scenarios/` holds 0 files. The validator's probes are written, run once and deleted with `tmp/`.

## Source

Two talks, read on 2026-11-29:

- **The verify skill (Claude Code).** Any check a person keeps doing after the agent finishes is written down as something the agent can run, with a result it can measure. A check that can't fail proves nothing.
- **Anthropic's API rewrite from Python to Rust (Pragmatic Engineer podcast).** Every request ran through both systems. The team measured the share of requests whose outputs differed and drove it down day after day, until it was low enough to switch.

Our version: the old system is the mission's fork commit, the new one is the mission's head, and the requests are the test suite and the agents' probes.

## Design

### 1. `compare.sh <mission> [--at <commit>]`

- Runs `FACTORY_TEST_CMD` in two worktrees under `~/.cache/pi-factory/compare/`: the mission's fork (`mission_base`), and the head (or `--at`).
- Reads each test's result per test name:
  - TAP when the output is TAP (the gym's `tap`);
  - JUnit XML when the project writes it;
  - otherwise, the exit code and the failing lines only, said as such.
- Writes `.scratch/<mission>/compare.md` with the commit pair it ran on, and a table of only the tests whose result changed: passed→failed, failed→passed, new, gone. An unchanged test is a count, not a row.
- A test that is red on both sides, or whose result changes when the same side is run twice, is marked `unstable` and kept out of the counts (D15's rule for nondeterminism).
- No model is involved, as with `verify.sh`.

As built (D234), five things differ. The worktrees are temporary, not under `~/.cache`. JUnit XML is not read, since no project here writes it. The fork's side also gets the mission's new test files. A test red on both sides is listed as that, not as unstable. The second run of each side happens only when something changed.

### 2. Probes become checks

- A probe is a script the validator writes under `instrument/results/<mission>/`. When its output differs between before and after, the validator may promote it to `instrument/checks/<id>.*`, with one line stating the behavior it proves.
- `compare.sh` runs every check in `instrument/checks/` on both sides, next to the suite.
- Workers never see this folder (D21's wall stays).
- A check is never deleted by an agent. Removing one is a person's decision, recorded in `decisions.tsv` (D23).

### 3. Who reads it

- **next.sh** runs `compare.sh` after each integration, and again before `verify.sh`.
- **Reviewer, review axes and validator:** their briefs point to `compare.md` and ask them not to rebuild it. A fresh comparison is still allowed when `compare.md` doesn't answer their question, and the brief asks them to say why.
- **The reviewer:** a passed→failed row on a test the ticket doesn't name is a finding by default. The reviewer can clear it only by naming the reason, for example a test the contract changes on purpose.
- **The worker:** gets only the rows for its own ticket, without any check from `instrument/checks/`.

As built (D238): `workflow.sh` runs the comparison before a review or validate wave, not `next.sh` after each integration, so tickets integrated together share one. The worker gets no rows: a row does not say which ticket it belongs to.

## Steps

1. Write `compare.sh` and its TAP reader. Test it on page-event-921's fork and its merge: the changed rows are exactly the tests that mission's fix turned from failing to passing. Re-running the same side marks no test as unstable.
2. Point the review and validator briefs to it.
3. Promote probes to checks, after two missions with step 2.

## Outside check

- **Step 1:** on the six missions whose `tmp/` holds a before-side result (abandon-timeout, event-routing-945, get-port-7, page-event-921, pin-persistent-search, request-origin-979), `compare.md` contains every difference those hand-made files show, and no row that a hand diff of the two TAP outputs doesn't confirm.
- **Step 2:** over the next three missions, the share of reviewer and review-axis runs that compare by hand falls from about half (47 of 96 today) to under 15%, counted with the same pattern over `transcript.jsonl`. A transcript that still compares by hand states why `compare.md` wasn't enough. Reviewer cost per ticket doesn't go up.
- **Step 3:** a mission that breaks a promoted check's behavior on purpose (a seeded fault, as in P23) is stopped by `compare.sh`.

## Open questions for Rode

- Should a passed→failed row outside the ticket stop integration (as test-on-base does), or only be a finding for the reviewer? (Draft: only a finding at first. A stop once two missions show how noisy it is.)
- Should `instrument/checks/` live in the project's repo, where CI can run it, or under `.git/pi-factory/`, out of everyone's sight? (Draft: in the repo, as bot scenarios are.)

## Not doing

- No comparison of performance (time, memory): the gym has no load, and the suite's timings are too noisy for it.
- No run in a sandbox or a deployed service: that is P7's launch gate.
- No model judging the difference: the table is the evidence, and the reviewer judges.
