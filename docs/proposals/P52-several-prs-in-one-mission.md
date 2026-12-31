# P52. Several PRs in one mission: one contract, a PR plan approved once, each PR small enough to review

**Status:** draft · **Effort:** M (one script, one table in the ticket writer's brief, one step in `next.sh`, `mr.sh` and `merge.sh` taught to read a list) · **Depends on:** the ticket commits (D34, D240), `merge.sh` (D233), a reviewer's comment (D222)

## Problem

A mission ends in one PR. A large change then has two ways through the factory, and neither is good:

- **One mission, one large PR.** Nobody reviews 1,500 lines well.
- **A job of up to four missions (D105, D109).** Each mission has its own PR, but also its own contract, critic, tickets, validation and code steward.

The owner works another way by hand, with a prompt used for a migration: discover first; write a table of PRs, each under about 400 lines; approve that table once; then build and review PR by PR. When a review finds a fault, the fix goes into the PR that holds it, never into a new "fix-up" PR. This proposal brings that way of working to a mission.

## What the records say

Measured on the gym on 2026-12-31, with no model run.

| Question | Answer |
|---|---|
| Are today's PRs too large? | **Rarely.** Of 33 merged mission PRs that change code, 4 pass 400 lines (424 to 572), and at least 80% of those lines are tests. The median is 141. Lockfiles and the mission's record are left out |
| What does planning cost? | Contract, critic, design and tickets are 54% of the model cost in the archive ($134 of $246), a median of $1.36 per mission |
| What does one more mission add? | About $2.40 at the medians: planning, one validation ($0.65) and one code steward ($0.35) |
| Can a finished mission be cut into PRs? | **Yes, in 8 missions of 8.** Their 21 tickets were replayed one after the other on the mission's base: no conflict, and `npm test` passed after each |
| Does the cut hold the same code as the mission? | In 6 of 8. The other two differ by commits a person made by hand, which carry no ticket |
| Where does a late fix belong? | Three missions had a late fix ticket. All three conflict on the first PR and apply cleanly after the second, the last one whose lines they change |
| What happens to PR 2 when PR 1 is squash-merged? | Updating it from the target **conflicts in 6 of 8**. The method below conflicts in none |

The first row matters most. **The gym gives little reason to build this:** its largest mission PR has 572 lines. The reason is larger work, such as the owner's migration, and the gym can only show that the mechanism is sound.

## Options

| | What it is | For | Against |
|---|---|---|---|
| **A. Leave it to jobs** | Nothing to build | Works today; each mission is validated alone | Every PR pays for planning again. No size limit. Four PRs at most |
| **B. Cut a mission into PRs** (chosen) | One contract and one build, as today. A script groups the ticket commits into a stack of PRs | One plan, one approval. The cut needs no model | All the PRs open at the end, not one by one |
| **C. One worktree and one build per PR** | Each PR is built and reviewed alone, some in parallel | Closest to the prompt; the first PR arrives early | A second scheduler inside the mission. Tickets that don't block each other already build in parallel, each in its own worktree |

B gives most of the value for the least code, because the pieces already exist: a ticket's commit holds only its code, and it was tested and reviewed on its own.

## Proposal

It is off unless the spec says `**PRs:** several`. Every other mission keeps its one PR.

1. **The plan.** The ticket writer also writes `.scratch/<mission>/prs.md`: one row per PR, then the cutover and rollback in a few lines.

   | PR | Scope | Tickets | Risk | Tests | Docs |
   |---|---|---|---|---|---|
   | 1 | … | 01, 02 | … | … | … |

   A new script, `prs.mjs check`, refuses a plan where a ticket is missing or listed twice, or where a ticket is blocked by one in a later PR.

2. **One approval.** The person approves the plan with the tickets, in the step that exists (`approve-tickets`). With a `prs.md`, that step never approves itself.

3. **The build doesn't change.** Same tickets, waves, reviews, validation, steward and done condition, on the mission's branch.

4. **The cut.** Once every gate passes, `prs.mjs cut` makes one branch per PR, each on top of the one before, from the ticket commits still in force. It stops, and says why, unless:
   - lint and the tests pass on each branch,
   - each PR is under `FACTORY_PR_MAX_LINES` (default 400, added plus removed, without lockfiles and the record),
   - the last branch holds exactly the mission branch's code.

   A PR over the limit is a step for a person: move a ticket to another PR, or accept the size with a reason, which the PR then shows. A commit made by hand has no ticket, so the script asks which PR it goes to. The branches are named `mission/<name>-pr-<n>`: git can't hold `mission/<name>` and `mission/<name>/pr-1` together.

5. **A late fix goes to the right PR.** `git blame` on the lines a fix changes says which tickets wrote them. The fix joins the **last** of those PRs. No model decides.

6. **The PRs.** `mr.sh` opens them as drafts, each on the branch of the one before, with its row of the plan and its place in the stack ("2 of 4"). The mission's record goes in the last one only, so the others show nothing but code.

7. **The merge, in order.** The person merges PR 1. `merge.sh` then updates PR 2 in three merges: the target as it was just before PR 1's squash commit; the squash commit itself with `-s ours`, since PR 2 already holds that code; then the rest of the target. No force push, and it needs no recent git.

8. **A comment on PR 2 (D222)** amends the mission, as today. The new commits go to their PR by rule 5, and the PRs above it are updated by a merge.

## Where it differs from the prompt

| The prompt | Here | Why |
|---|---|---|
| A finding goes to the **earliest** PR that caused it | The **latest** PR whose lines the fix changes | The earliest conflicted in 3 of 3 |
| Rebase the later PRs | Merge into them | A rebase needs a force push, which loses a reviewer's place |
| One worktree per PR | One per ticket, as today | The PR is a way to read the work, not to build it |
| At most 2 fix rounds per PR | The factory's own limits per ticket | One limit for every mission. `FACTORY_ROUND_LIMIT` lowers it |
| Each PR passes CI before review | Lint and tests pass on this machine for each PR; the project's CI may run only when its turn comes | Many projects run CI only on PRs to the main branch. The gym does |
| A security list where every line must pass | The spec's own requirements; a scanner is P21 | It is a gate of its own, useful to missions with one PR too |

## What stays a person's

The PR plan, any PR over the limit, the PR for a commit made by hand, and every merge.

## Steps

1. **`merge.sh` updates a stacked PR without the false conflict.** Useful alone: a job's missions are stacked today, and `merge.sh` updates a PR with GitHub's plain merge. *Effort S.*
2. **`prs.mjs` with `check` and `cut`, the plan in the ticket writer's brief, the step in `next.sh`, the list in `mr.sh`.** *Effort M.*
3. **A comment on one PR of the stack.** Only after a trial shows that reviewers ask for changes there. *Effort S.*

GitHub first. `merge.sh` doesn't read GitLab yet, so there a person would update the stack by hand.

## Tests that would show it failed

- **Free, before any model run:** `prs.mjs cut` on the 8 missions above, one PR per ticket. It fails if a branch conflicts, if its tests fail, or if the last branch differs from the mission's code without naming the commit made by hand.
- **Free:** squash-merge PR 1 of each into a target that also moved, then update PR 2. It fails on any conflict, or if PR 2's code changes.
- **One paid mission,** on a change of 800 lines or more, its budget agreed first. It fails if the person has to repair the stack by hand, if a PR passes the limit without a recorded reason, or if it costs more than the same number of missions in a job would at the medians above.

**Drop it** if no real change over 400 lines comes up in the first month of use at work. Step 1 stays either way.

## Trade-offs

| Gain | Cost |
|---|---|
| A large change arrives in pieces a person can read | The ticket writer has one more thing to get right |
| Planned, validated and approved once, about $2.40 less for each extra PR than a job (an estimate from medians) | One contract for a large change is longer, and a fault in it touches every PR |
| Each PR's tests are known to pass at its place in the stack | One more test run per PR: about 20 seconds on the gym, more elsewhere |
| The cut can be tested on past missions for free | It was tested on small missions only |

## Open questions for the owner

1. **A refactor whose first PR pins today's behavior.** A refactor is refused today unless those tests already exist. *Recommended:* a maintenance mission pins them first, as now, then one refactor mission with several PRs. Doing both in one mission means freezing tests halfway through it.
2. **A code steward per PR** as well as one on the whole mission, about $0.35 each. *Recommended:* not at first. Each ticket is already reviewed, and the steward reads the whole change.
3. **Opening PR 1 before the mission ends.** *Recommended:* later. Validation runs at the end and may still change PR 1.

## Not in this proposal

- **Independent PRs, merged in any order.** Every PR is stacked. An independent one has to pass its tests without the others, which was not tried.
- **Missions that run on several runners at once.** That belongs with the scheduler (P47).
