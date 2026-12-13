# P50. A triage may say the issue does not say enough, and the author is asked

**Status:** built (D223); 16-issue test: `unclear` never used; the match (8 of 16) is no worse than develop's on the same day · **Effort:** S (one class, one comment, one re-triage) · **Depends on:** P38 (D213), D219, D220

## Problem

A triage must pick one class, even when the issue does not say enough to check it. Then it guesses. In P38's 16-issue test (2026-12-08, and again 2026-12-09 with the class list v2):

- #878 and #961 were each classed on one reading of the issue while the mission that fixed them took another (D220 added "name each reading you tested" for this).
- #961 and #908 got a different class in each of the two v2 runs.

A guess costs little at the triage. It costs a mission later, if a person trusts the class. Port's webinar of December 2026 makes the same point from its own factory: check an issue has enough in it, ask its author, and only then go on.

## Proposal

1. **An eighth class, `unclear`.** The issue lacks something needed to check any reading of it (a version, an input, the result the reporter expected), or its readings lead to different classes and the issue's own words do not say which one is meant. The conclusion names what is missing, one line each, under **Cause:**.
2. **Its place in the tie order.** Every other class comes first when it fits on the reporter's own reading. `unclear` is for when no reading is the reporter's.
3. **The comment back, in fixed words.** When a person approves `unclear`, the intake writes the factory's sentence on the issue: "The issue does not say enough to check it. Please add what is missing: the version, the steps, and what you expected to happen. A maintainer then adds the label again." The model's list of what is missing stays in the cockpit for the person; D219's rule holds, no word of a model goes to the forge. The person can write the precise questions in a comment of their own.
4. **The label again gives a new triage.** Today an issue gives one triage job, ever. When an issue whose triage is done and answered gets the label again, later than its last triage, the intake queues a second triage, with the issue as it reads then (the author's answer included). Its mission is `triage-<n>-r<round>-<slug>`, so it does not reuse the first one's folder.

This holds for every class, not only `unclear`: an approver who adds the label again asks for a new look.

## What stays a person's

| Step | Who | Guard |
|---|---|---|
| The class is `unclear` | a person | the approval, unchanged |
| Ask the author | the factory's fixed sentence, after the approval | D219 |
| Triage again | an approver adds the label again | D214: approvers, at most N an hour |

## Trade-offs

| For | Against |
|---|---|
| The triage can say "I cannot tell" instead of guessing | One more class to keep in the brief, the words and the test |
| The question goes where the author reads it, before any mission | The fixed sentence is generic; precise questions need the person to write them |
| A second look at an issue needs no new command: the label again | An issue can now cost two triages or more |

## Tests that would show it failed

- **The class.** Run the 16 issues of P38 again with the eight classes. It failed if more than 2 of the 11 issues that became passing missions get `unclear` (the class would stop good work), or if the match falls below the v2 runs (11 and 10 of 16).
- **The loop.** An issue with an approved `unclear` gets the comment and loses the label; the label added again queues a second triage with a new mission name; the old job is unchanged. It failed if the second label does nothing, or queues a job twice.

## Result of the 16-issue test (2026-12-13)

Two runs of the 16 issues with the eight classes, on the same trees as P38's, with the P50 scripts:

- **`unclear` was never used**, in 32 triages. The first bar is met: no passing mission was stopped by it.
- **The match fell to 8 of 16 in both runs**, below the v2 runs (11 and 10). The second bar is missed.
- **The two runs agree on 15 of 16** (#961 only changes).
- **Three issues moved to `wish` in both runs:** #908, #944 and #927. The v2 runs classed #944 and #927 right both times, and #908 right once.
- **#961's reason starts "the issue has two readings"**, yet both runs pick a class: the tie rule "every other class before unclear" wins.
- **Cost:** run 1, $4.58 for 16 triages. Run 2's costs count part of run 1 again (`usage.sh`, ledger row 65), so they are not used.

**Control run, same day, with the brief of `develop` (seven classes) on the same trees: 8 of 16 too.** #908 and #927 are `wish` there as well, and #944 is `elsewhere`. It agrees with the P50 runs on 14 and 15 of 16. So P50's sentences do not cause the drop: something outside the brief changed since 8 December, with the model settings unchanged. P50's class itself was never chosen, so as tested it adds nothing.

## Open questions for Rode

- The word: `unclear`, or `needs-information`? Draft: `unclear`, short.
- Should the comment carry the person's own note from the approval? Draft: not in this step; the person comments themself.
