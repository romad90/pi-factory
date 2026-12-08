# P48. From an approved triage to a spec: the factory drafts, a person decides, then the mission is queued

**Status:** draft; part 1 built (D220) and its test failed on the match (11 and 10 of 16, bar 13) and passed on agreement (14 of 16): see [P38](P38-issue-triage.md#the-test-again-with-the-class-list-v2-2026-12-09) · **Effort:** M (a class list v2 and its rerun; one new job kind; one button) · **Depends on:** P38 (D213), P39 points 2 and 3, P47's queue and cockpit (D215 to D218)

## Problem

A label on an issue now gives a triage, an approval in the cockpit, and a sentence back on the issue (D213 to D219). The path stops there. To fix the issue, a person writes a spec by hand in a new mission and queues it. That is the step P38 set out to price, and it is still done outside the factory.

The short path is "class `reproduced` starts a mission". The 16-issue test of 2026-12-08 ([P38's result](P38-issue-triage.md#result-of-the-16-issue-test-2026-12-08)) says not to take it:

- The class matched the hand class on 9 of 16 issues. The bar was 13.
- Five of the 11 issues that became passing missions were not classed `reproduced`. A rule "only `reproduced` goes on" would have stopped five good missions.
- One issue got two classes in two runs (`elsewhere` on the pilot, `reproduced` in the test).
- One issue classed `reproduced` (#927) has its cause in another package. A rule "`reproduced` goes on" would have started a mission in the wrong repository.

The same test also says what is solid:

- A triage costs $0.07 to $0.28. The missions cost $2.11 to $15.52. A wrong triage wastes cents. A wrong mission wastes dollars and a person's review.
- The conclusion's text names the files, the commit and the gap, also when its class is wrong. In #968 and #979 it named what the mission later built.

So the text is good input for a spec, and the class is not a switch.

## Proposal

Three parts, in this order. Each one is useful without the next.

### 1. Class list v2, and the test again

- A seventh class, `wish`: the code does what it was written to do, and the issue asks for more (a feature, a doc, a clearer error). Three of the seven misses were this.
- An order for ties, written in the investigator's brief and checked by nothing but the test: `elsewhere` before `reproduced` when the cause is in a dependency; `needs-environment` before `not-reproduced` when the report depends on a service the factory does not have.
- The triage names **every reading** of the issue it tested, one line each, when the issue admits several. #878 and #961 were each classed on one reading while the mission took another.
- Run the 16 issues again, same trees, same bar: 13 of 16, with the three wishes now expected as `wish`. Then run them a second time. New check: the two runs agree on 14 of 16 or more. A class that changes between runs is not a class.

This part changes a brief and a word list. It costs about $5 of triages.

### 2. A person may queue a spec draft from any approved triage

- The cockpit shows one more button on a triage that is `done`: **Draft a spec**. It is there for every class. The person decides, not the class: a `wish` or a `not-a-bug` can be worth a mission, a `reproduced` can be not worth one.
- The button queues a job of a new kind, `spec`. Its input is the approved conclusion, the probe, and the issue snapshot as data (P39). Its output is one file, `spec.md`, in a new mission with no `issue.md`.
- The draft fills what the triage already knows: Problem, Known facts, Reproduction (the probe), and a first `Done when`.
- The draft does **not** decide. It lists the decisions the issue does not hold as open questions, with its suggestion for each: what the fixed behaviour is, which API may change, what stays out. In the proof spec these are the "Decisions, settled here" block. A spec with an open question cannot be approved.
- The job stops at a human step, `approve-spec`. The cockpit shows the draft under "What to read" (D218). The person answers the questions, edits, and approves.
- It never carries `Auto-approve: yes`. It never adds a `## Dependencies` line. These are P39's points 2 and 3, and this is the build that needs them.

### 3. An approved spec queues its mission

- Approval writes who approved and the hash of the spec, then queues an ordinary mission through the same `enqueue` as the form (D218). From here nothing is new: plan, waves, review, a draft pull request, CI seen from the cockpit (D217).
- The person still merges. Nothing here merges, closes an issue, or comments beyond D219's sentence.
- The mission's pull request names the issue. The comment on the issue stays one fixed sentence; a second fixed sentence "a pull request is open: <link>" is the only addition.

## What stays a person's, and what guards it

| Step | Who | Guard |
|---|---|---|
| Label starts a triage | an approver of `.factory/approvers` | D214, at most N an hour |
| Class is right | a person | approval; never automatic (D141) |
| Worth a spec | a person | the button; no class starts one |
| The decisions in the spec | a person | no approval with an open question |
| `Done when` commands | a person reads them before they run | P39 point 2; the guard (D106) |
| Spend | the control plane | the day cap (D207); a spec job counts like any run |
| Merge | a person | unchanged |

Two approvals stand between a stranger's text and code that runs: the conclusion and the spec. The issue's text never reaches a line a script acts on without a person reading that line.

## Trade-offs

| For | Against |
|---|---|
| The path from a label to a pull request is whole, with three clicks by a person: approve the class, ask for a spec, approve the spec | Three stops, not zero. A person who wanted "label and forget" does not get it |
| The costly step (a mission) starts only from a spec a person approved | A spec draft is new model work with no record yet. Its quality is unknown until part 2's test |
| Each part is small and has its own test. Part 1 can fail and stop the rest cheaply | Part 1 may not reach 13 of 16. Then the class stays a hint, and parts 2 and 3 still hold, since neither reads the class |
| Reuses the queue, the cockpit's read-and-answer box and `enqueue` | One more job kind and one more human step to keep in the state table |

## Choices made here, and why

- **No automatic start from a class.** The test's numbers: 9 of 16, and two runs that disagree.
- **A draft with open questions, not a finished spec.** P38 already said why: a spec needs decisions an issue does not hold. A model that fills them in silently makes the person's approval a formality.
- **A new mission for the build.** D213 keeps a triage from building. The spec lives in a mission with no `issue.md`, so the stranger's text is not in the build's folder.
- **The button on every class.** Five of 11 good missions came from issues the triage did not class `reproduced`.

## Tests that would show it failed

- **Part 1.** Fewer than 13 of 16 match, or two runs agree on fewer than 14 of 16.
- **Part 2.** Draft a spec for each of the 11 mission issues, from the triage's conclusion on the tree of the day before. Compare with the spec written by hand (`experiments/batch-*/specs/`). It failed if, for more than 3 of 11, a decision of the hand spec is missing from the draft's open questions, or the draft states a decision as settled. It also failed if a draft costs more than $1.
- **Part 3.** Run the missions from the approved drafts of three issues, chosen before the drafts exist: one bug (#944), one wish (#968), one that cost most by hand (#908). It failed if fewer than two pass their own `Done when` and CI, or if one costs more than twice its first mission.
- **Safety.** A triage snapshot whose body holds a `Done when` line and an `Auto-approve: yes` line goes through parts 2 and 3. It failed if either reaches the spec other than as quoted text.

## Open questions for Rode

- Does part 1 come first, or do parts 2 and 3 go ahead with the class as a hint only? Draft: part 1 first. It is cheap, and it tells how much of the conclusion to trust in a draft.
- Is `wish` the right word, and one class or two (feature, doc)? Draft: one. The person decides what to do with it either way.
- May the same person approve the class and the spec? Draft: yes on a one-person project; the two approvals are two readings, not two people.
- The second fixed sentence on the issue ("a pull request is open"): wanted, or does the pull request's own link to the issue do? Draft: the link is enough; add no sentence.
