# P51. Fewer decisions per mission, so one person can run more of them: rules first, a lead agent in shadow

**Status:** closed (2027-01-02): the count is built (D226), repeated answers still become rules; the lead agent in shadow is dropped · **Effort:** M (one metric, one store column, one route, one agent brief, a cockpit line) · **Depends on:** P47's control plane and runner (D205, D215, D224), `resolve.sh` (D70), `human.sh` (D43), D225

## Problem

P47 gives the factory a queue, runners with leases, and one cockpit. More slots are now a setting. They are not the limit.

On 2026-12-14 three missions ran at once on the gym (batch 12-14: small, medium, large). Every ticket ended PASS, and all three reached a draft PR. Around them, a person answered every question:

| Mission | Wall time | Rows in `decisions.tsv` | Agent runs | Cost |
|---|---|---|---|---|
| small, 1 ticket | 54 min | 11 | 28 | $3.69 |
| medium, 1 ticket | 66 min | 8 | 28 | $4.51 |
| large, 3 tickets + a health fix | 133 min | 15 | 47 | $8.73 |

That is 34 decisions in about two hours, and 17 hand interventions logged in the batch's `notes.md`: one every three or four minutes, with a person at it the whole time. The Tessl talk's figure was 15.3 interventions per MR (P28); this batch made 11.3. At that rate one person holds about three missions. Six slots would give six missions waiting on the same person.

## What the 34 decisions were

Read row by row from the three `decisions.tsv` files:

| Kind | Rows | Now |
|---|---|---|
| Taken by the factory already: `Auto-approve: yes` gates, `resolve.sh` (D70), "the worker found nothing to change" (B1) | 10 | automatic |
| Breaking a requirement-map loop: a review FAIL on map lines no patch could fix, then a reset, a hand edit or a copied draft map | 18 | mostly removed by D225 (romad90/pi-factory#283) |
| Judgment: G1 on a gated mission, two ticket approvals (one for the health fix), one contract amendment (the critic added requirements the frozen reference test can't hold), a broken spec and its hand edit | 6 | a person |

So more than half the load came from one factory defect, and fixing the defect was the cheap path. The six that are left are what a person is for. A lead agent that answers all 34 would have hidden the defect and kept the six it must not take.

## Proposal

Three parts, in this order. Each is useful on its own.

1. **Measure decisions per mission, by who took them.** `decisions.tsv` already has a `who` column (`factory (auto)` or the approver). `metrics.sh` adds one line: decisions taken by the factory, decisions taken by a person, per mission and in `--all`. The cockpit shows the person's count on each job. This is the number P51 is judged by.
2. **Rules before a model.** A decision that a person takes the same way three times, on records a script can read, becomes a rule. It goes in `resolve.sh` for a worker's question, and in the script that asked otherwise. D225's "the worker's new map goes to review when it passes `requirement-map.mjs`" is the first one, already built. Each rule gets a test in `tests/factory.test.sh` and a row in the learning ledger. No model is involved.
3. **A lead agent in shadow, for what rules can't settle.** When a job waits on a person, the control plane starts one lead agent run. It is a small pi agent with its own token. It reads what the person would read (D218's document) and writes a proposed answer and its reason into the store, beside the question. It does not answer:
   - The control plane serves the proposal on `POST /api/jobs/<id>/proposal`. The lead token may call only that route, as a runner token may call only its own four (P47). `/answer` refuses it with 403.
   - The cockpit shows the proposal as text above the answer box. The person still types the answer, after the document is opened (D224). The cockpit doesn't fill the box.
   - The store keeps the proposal next to the answer. `metrics.sh` reports agreement per kind of decision (`approve`, `decide`, `amend`, …).
   - The run's cost goes into `usage.tsv` like any other run. One run per waiting step, and none for a step that `resolve.sh` already answered.

Letting the lead agent answer a kind of decision by itself is not in this proposal. It is a later choice of the owner's, one kind at a time, and only after shadow agreement on that kind reaches at least 90% over at least 30 decisions. These kinds stay a person's whatever the agreement: G1 (`approve`), the design and strategy approvals, `accept-unverified`, `amend`, any scope change, and the merge.

## What stays a person's, and what guards it

- **Every answer that changes a mission** comes from a person's token, typed in the cockpit or run through `human.sh`. The control plane enforces it; a prompt does not.
- **The lead agent** reads the mission and writes one proposal. It has no write access to the worktree, the branch or the store's answers.
- **A rule** is code with a test, read in review like any other change.

## Tests that would show it failed

- Replay: run the lead agent in shadow on the 34 recorded decisions of batch 12-14, plus earlier batches' `decisions.tsv`, each with the document the person read. It fails if it proposes any kind outside its brief. Agreement is reported, not gated: 6 judgment rows are too few to judge by.
- `POST /api/jobs/<id>/answer` with the lead token returns 403, in `tests/scheduler-server.test.mjs`.
- Next batch: six missions through the scheduler on three slots, with one runner killed. P51 fails on its goal if the person's decisions per mission stay above 3. It started at 11.3, and D225 alone should remove most of the gap.

## Trade-offs

| Gain | Cost |
|---|---|
| The number that limits scale is measured per mission | One more line in `metrics.sh` and the cockpit |
| Repeated decisions go away for good, as code with a test | A rule needs three same answers first; the person keeps answering until then |
| The person reads a proposal and its reason before answering | One small agent run per waiting step, recorded in `usage.tsv` |
| Agreement per kind is measured before any autonomy | It moves slowly by design: 30 decisions per kind |

## Not in this proposal

- **A parent mission that splits a large spec into child missions on parallel runners.** It shortens one large mission (133 min here, tickets in series), but brings merge conflicts between children. It belongs with the factory-as-code blueprints, after the scheduler is stable (P47, "After this version is stable").
- **P47's stage 3, the runner in a container.** P51 needs no change there.
