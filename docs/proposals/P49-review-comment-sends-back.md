# P49. A comment on the merge request sends the mission back

**Status:** built (D222), not yet tried on a real pull request · **Effort:** S (one store column, one runner read, one next.sh step) · **Depends on:** P47's runner and store (D205, D217), D214's approvers, the amendment path (D43, B9)

## Problem

Once a mission's merge request is open, the factory is done with it. A reviewer who wants a change has two ways, both outside the forge:

- run `human.sh amend <mission> "<change>"` in the mission's worktree, then run the mission again, or
- make the change by hand.

The reviewer reads the merge request on GitHub or GitLab, and the factory does not read what is written there until after the merge (`retro.sh close`, which only learns from it). Port's webinar of December 2026 shows the same need: a reviewer writes `/port add unit tests` on the pull request, and the line picks the work up again with that note.

## Proposal

1. **The trigger.** A comment on the mission's merge request whose text starts with `/factory `, written by a login in `.factory/approvers`. The rest of the comment is the change, in the reviewer's words. Any other comment is ignored, as today.
2. **Who reads it.** The runner, in the read of open merge requests it already does every five minutes (D217). On GitHub with `gh`, on GitLab with `glab` (D221). It sends the change to the control plane.
3. **What it does.** The control plane queues the job again with the answer `amend <change>`. The runner runs `human.sh amend`, as for an answer from the cockpit. From there the mission follows the path an amendment already has: the contract author rewrites, the critic reads, G1 approves (a person, or itself under `Auto-approve: yes`, D141), then tickets, build, review and verify.
4. **Once per comment.** The store keeps the time of the last comment it acted on, per job. An older comment, or the same one read again, changes nothing.
5. **The merge request is updated.** When the mission's branch has commits that origin does not have and `mr.url` is set, next.sh gives a new step, `mr-update`, and run.sh runs `mr.sh` again: it pushes the branch and updates the description. Today the mission would stop at `mr-open` with the new commits on this disk only.
6. **One reply on the merge request.** The factory's fixed words, so the reviewer knows the note was taken: "The factory took this note: the mission runs again. The merge request is updated when it is done." No word of a model goes there.

Nothing here merges, closes or approves. A comment cannot skip a gate: it only starts the amendment path, which ends at the same gates as before.

## What stays a person's, and what guards it

| Step | Who | Guard |
|---|---|---|
| Asks for a change | a login in `.factory/approvers` | the same file as the label (D214) |
| The contract after the change | a person, or the critic under `Auto-approve: yes` | G1, unchanged (D141) |
| Spend | the control plane | the day cap (D207) counts the new runs |
| Merge | a person | unchanged |

## Trade-offs

| For | Against |
|---|---|
| The reviewer stays in the forge; the change goes through the contract, so the record says why the code changed | An amendment reruns the contract author and the critic: a one-line change costs a contract round |
| Reuses the amendment path, the runner's read, the approvers file | One more column in the store and one more step in next.sh |
| The mission keeps one merge request and one record | Comments on a line of the diff are not read, only comments on the merge request itself |

## Choices made here, and why

- **An amendment, not a fix round.** The contract is what the factory checks the code against (G1, G2). A change that skips it leaves code the contract does not cover.
- **Approvers only.** A comment is a person's instruction to spend money and change code. The label already has this rule.
- **No text from the model on the forge.** D219's rule, kept.

## Tests that would show it failed

- A `/factory` comment from an approver on an open pull request: the job is queued again within one read, and the mission's `amendments/` holds the comment's text. It failed if not.
- The same comment read twice, a comment from a login not in `.factory/approvers`, a comment without `/factory`, a comment on a merged pull request: nothing changes. It failed if any queues the job.
- After the amended mission ends, the pull request has the new commits. It failed if the branch on origin stays at its old commit.

## Open questions for Rode

- The word: `/factory`, or another? Draft: `/factory`, the name people already use.
- Should a reviewer's comment on a line of the diff count too? Draft: no, not in this step; it would need the file and line in the amendment.
