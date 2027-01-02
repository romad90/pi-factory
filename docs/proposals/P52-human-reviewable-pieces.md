# P52. Every piece of a mission is small enough for a person to review, and arrives when it is ready

**Status:** step 1 built (D256, D259); steps 2 and 3 are fourth after 1.4.0, with the next large mission (2027-01-02) · **Effort:** M to L, in four steps that are each useful alone · **Depends on:** the ticket commits (D34, D240), the cockpit's inbox (D119, D218, D224), a reviewer's comment (D222), `merge.sh` (D233)

## Problem

The factory can build more than a person can read. Nothing in it asks "can a person review this?" before the work is done:

- The plan gives a ticket a size letter (S, M, L), which decides which worker builds it, not whether a person can read the result.
- Agents review each ticket, but the person sees no code until the mission ends. Then it all arrives at once.

A mission that ends in a chunk nobody can review has not delivered anything. The person either approves it without reading it, or spends a day on it. This gets worse as missions grow and as more of them run at once.

So **reviewable by a person is a rule of the plan**, like the tests. A piece that is too big to review is a fault in the plan, however good the code is.

## Where it comes from

- **The owner's own prompt** for a migration: a table of human-reviewable PRs, each under about 400 changed lines, three or four related tasks in each, approved before any code is written.
- **Mitchell Hashimoto's factory** ([interview clip, December 2026](https://youtu.be/sz_d8Lw6_Sk)). An orchestrator spends most of its effort on a plan whose every task a person can review. About four tasks make a branch. Agents build in parallel, and finished work lands in an inbox. He accepts a task by its number. Only then does a second agent attack it, and the branch goes out if it passes. For some work he skips the review, but it is still broken down, so that he can follow it.

## What the factory has, and what it lacks

| Needed | Today |
|---|---|
| Each task is a commit that can be read alone | **Yes.** An integration commit holds one ticket's code, already tested |
| An inbox of what waits for the person | **Yes,** in the cockpit, for questions and approvals. Not for code |
| A limit on what a person is asked to read | **No** |
| Pieces that arrive while the rest is being built | **No.** One PR, at the end |
| Accept a piece, or send it back | **Only for the whole mission,** by a comment on its PR |
| An attack on the piece after the person accepts it | **No.** Agents review before the person, never after |

## What the gym's records say

Measured on 2026-12-31 and 2027-01-01, with no model run.

| Question | Answer |
|---|---|
| How big is a ticket? | 55 tickets: median 89 lines, 12 over 200, 2 over 400 |
| Does the size letter predict it? | **No.** The largest M has 435 lines, the largest L 304. So lines must be counted |
| How big is a mission's PR? | 33 PRs: median 141 lines, 4 over 400, the largest 572 |
| Can a mission's tickets become separate PRs? | **Yes, in 8 missions of 8** (21 tickets): no conflict, and `npm test` passes after each ticket |
| What happens to PR 2 when PR 1 is squash-merged? | Updating it the usual way **conflicts in 6 of 8**. The method in step 2 conflicts in none |

These missions have four tickets at most. They show that the mechanism works. They don't show how it behaves with thirty.

## Proposal

A **piece** is a group of related tickets that a person reviews together. It becomes one PR.

**The goal decides how many tickets and pieces a mission has; no number is fixed.** The only limit is the size of a piece, because that is what a person reads. Three or four tickets often make a good piece, but that is a habit, not a rule.

1. **The plan is made of pieces.** The ticket writer groups the tickets and writes one row per piece: what it delivers, what the person should look at, its tickets, the expected lines, the piece it builds on, its risk. A plan with a piece over the limit is refused and goes back to the writer, before anything is built. The person approves the plan once, with the tickets.

2. **The limit is checked again on the real code.** `FACTORY_REVIEW_MAX_LINES`, 400 by default: added plus removed lines, tests included, without lockfiles, generated files and the mission's record. When a ticket's patch takes its piece over the limit, the piece does not go to the person. The ticket moves to a piece of its own, or goes back to the writer to be split. Only a person can let a larger piece through, with a reason that the PR shows.

3. **A piece reaches the person when it is ready.** That is when its tickets have passed their agent review, and lint and the tests pass on its own branch. The factory opens it as a draft PR on the branch of the piece below, and puts a card in the inbox: "Piece 2 of 5, 210 lines, look at …". The diff is read on the forge, which is good at showing diffs.

4. **The build goes on, up to a limit.** Agents build the next pieces while the person reads. With three pieces waiting (`FACTORY_REVIEW_QUEUE`), the mission starts nothing new. Without this, the pile comes back in another form.

5. **The person accepts a piece or sends it back.** From the cockpit, or with a `/factory` comment on its PR.
   - **Accept:** a fresh agent of another family attacks the piece. If it finds nothing blocking, the PR leaves draft. If it finds something, the piece is fixed and comes back with the finding.
   - **Send back:** the comment becomes a fix ticket in that piece, or an amendment when it changes the contract. The pieces above it are updated by a merge. One that the person had already accepted comes back only if its own code changed, and shows only that difference.

6. **The person merges, in order.** The checks on the whole mission (validation, code steward, done condition) run at the end, as today. Nothing merges by itself.

**A small mission doesn't change.** When everything fits in one piece, there is one PR, as now. That is most of the gym's missions.

**When the person doesn't want to review along the way,** the spec says `**Review pieces:** at the end`. The work is still cut into pieces under the limit; only the waiting goes away.

## Steps

1. **The limit, in the plan and on the real code.** From then on, the factory says when a piece is too big instead of handing it over. *Effort S.*
2. **`merge.sh` updates a stacked PR without the false conflict.** It merges the target as it was just before the squash commit, then the squash commit with `-s ours`, then the rest. No force push. Today's jobs (D109) are stacked too and can use it. *Effort S.*
3. **Pieces:** their branches, a draft PR for each when it is ready, the inbox card, accept and send back, the queue limit. *Effort M.*
4. **The attack after the person accepts.** *Effort S.*

## Counts the factory fixes today

Three places would get in the way of a large goal:

- **Ticket numbers stop at 99 in `## Blocked by`.** `ticket_blockers` in `lib.sh` reads two digits at most, so a ticket blocked by 100 would start too early, with no word. Fixed in step 1.
- **`factory run` stops after 60 steps** (`--max-steps`). Nothing is lost and the next run goes on, but a large mission would stop several times. It should count steps without progress instead. Step 3.
- **A job's strategy gives each mission a number, `Max tickets`.** No script enforces it, but it is written into the spec, where an agent can take it as a rule. It becomes an estimate. Step 1.

## Details that the tests settled

- **Where a late fix goes:** into the last piece whose lines it changes, found with `git blame`. In the three missions with a late fix, it conflicted on the first piece it touched and applied cleanly on the last.
- **Merge, not rebase,** to update the pieces above. A rebase needs a force push, and the reviewer loses their place.
- **Branch names** are `mission/<name>-piece-<n>`. Git can't hold `mission/<name>` and `mission/<name>/piece-1` together.
- **A commit made by hand has no ticket.** The script asks which piece it belongs to. Two of the eight missions had such commits.
- **The project's CI may not run on a stacked PR.** The gym's runs only on PRs to its main branch. Until a piece's turn comes, its evidence is the run on the factory's machine, and the PR says so.

## What stays a person's

The plan, accepting each piece, any piece over the limit, and every merge.

## Tests that would show it failed

- **Free:** replay the gym's 33 mission PRs through the limit. It must stop the four over 400 lines and no other.
- **Free:** cut the eight missions into pieces, one per ticket, then squash-merge the first and update the second. It fails on a conflict, a red test, or code that differs from the mission's.
- **One paid mission of 800 lines or more,** its budget agreed first. It fails if:
  - a piece over the limit reaches the person without a recorded reason,
  - the first piece arrives only when the mission is nearly done,
  - the person has to repair the stack by hand,
  - or the person accepts pieces without reading them. They say so themselves; the record adds the time from a piece's arrival to its answer, and how many were sent back.

## Trade-offs

| Gain | Cost |
|---|---|
| The person can really review everything the factory delivers | One answer per piece. P51 found that a person's decisions are what limits the number of missions |
| A wrong direction shows in piece 1, not at the end | The mission can wait for the person, when three pieces are waiting |
| A fault sent back is fixed in a small piece | Work already built on top may have to change |
| The attack comes after the person, who may have missed something | One more agent run per piece, about $0.30 at the gym's review prices |

P51 and this proposal pull in the same direction: fewer questions about the factory's own problems, so that the person's time goes to reading code.

## Open questions for the owner

1. **May a piece merge before the whole mission is checked?** *Recommended:* not at first. The final checks can still change an early piece. For a mission of thirty tickets this will have to change, or the stack gets too long.
2. **Is 400 lines right, with tests counted?** In the gym, most of a mission's lines are tests. *Recommended:* start with your prompt's 400, tests included, and change it after the first real mission.
3. **Who pins today's behavior before a refactor?** Your prompt makes it the first PR. The factory refuses a refactor unless those tests already exist. *Recommended:* a small mission writes them first, as now.

## Not in this proposal

- **Pieces merged in any order.** Each one builds on the one before. Independent pieces were not tried.
- **Agents on several machines.** That is the scheduler's work (P47).
- **The prompt's security list.** A scanner that gates every mission is P21.
