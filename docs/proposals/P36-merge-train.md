# P36. Merge train: a mission merges only after its checks pass on the master it lands on

**Status:** step 1 built (D233), steps 2 and 3 drafts · **Effort:** S (the script), then a rule in `next.sh` · **Depends on:** `mr.sh` (the PR), the project's CI; completes P35 (before and after, inside one mission)

## Problem

Each mission is checked on its own base. Nothing checks it against the missions merged while it waited, and two missions that are green alone can break master together.

What happened in the gym on 2026-11-29:

- #32 (bind-error-message-977) made the client read the server's diagnostic message. #35 (server-error-text-878) made the server send it. Each change was green on the master it was written from. #35's PR opened 19 minutes after #32 was merged, so its CI already tested the two together and was red (16:23); it was merged anyway (16:53). Opened before #32 landed, it would have shown green.
- Once both were on master, `test/issue-845.test.js` failed: it still expected the generic `Operations Error`. #38 fixed it by hand. Its commit says: "Each mission passed alone; master failed once both were merged."
- The two PRs change different files (`lib/errors/index.js` and `lib/server.js`). When the queue was merged that day, CI was re-run only for PRs sharing a file with one already merged (#30 after #21 and #29, #31 after #23). A file-overlap rule would not have caught this pair. Only the behavior joins them.
- #34 reached master with its own CI red (its new test failed on Windows, Node 22), and #38 fixed that as well.

This will happen more often. On 2026-11-29 the gym had ten mission PRs open together (#21, #26 to #30 and #32 to #34 at once, then #35 to #37), and the factory now finishes most missions in about an hour (see the *Workshop* analysis of 2026-11-29).

## Source

Anthropic's migration of the Messages API to Rust ([article](https://www.anthropic.com/research/migrating-api-to-rust), read on 2026-11-30). Their guards against drift:

- a merge check requiring any Python change to have a matching Rust change, or an exemption;
- a daily read of merged changes, to flag what Rust might need to mirror;
- an outer loop where fixes are compared on production traffic, and a difference that persists goes back to the inner loop.

Our version: master is the production traffic, and every mission PR waiting to merge is checked again on it.

## Design

### 1. `merge.sh [<pr>...]`, run by the person (or by Claude when the person asks)

For the PRs given, or every open mission PR, oldest first:

1. Skip a PR whose CI is red on its own head, and say why (e.g. "#34: Unit Tests (windows-latest, 22) failed in `test/docs-guide-passwd.test.js`").
2. Update its branch to the current master (the forge's update-branch, a merge commit, never a force push).
3. Wait for its CI on that head. Green: squash-merge it with the forge's merge call, giving the head's sha so nothing slips in. Red: leave it open, and write in the PR what failed and which PR merged just before it.
4. Go on to the next PR, which is then checked against a master that includes this one.

The script never decides that a red check doesn't matter. A PR it skips stays for the person, with the reason.

### 2. A mission starts from the current master

`next.sh`'s first step fetches the default branch and refuses to start a mission from a checkout that is behind it (the gym's main checkout was 16 commits behind on 2026-11-29). An `--at <commit>` flag is the exception, and it is recorded.

### 3. A failure after merge names its pair

When master's CI fails after a merge, `merge.sh` names the last two merged PRs and which tests changed state (P35's table, run on master before and after). That gives the person the pair to look at, as #38 had to work out by hand.

## Steps

1. `merge.sh` with GitHub's REST calls (`gh api`: update-branch, check-runs, merge). GitLab later, as `mr.sh` does.
2. The rule in `next.sh`.
3. Naming the pair, once P35 step 1 exists.

## Outside check

- **Replay of 2026-11-29:** in a copy of the gym at master `2d20f80` (just after #26), with #32's and #35's branches and the issue-845 test as it was before #38, `merge.sh 32 35` merges #32, then refuses #35 because its CI is red on the updated head, naming `test/issue-845.test.js`. Merging them as they were merged leaves master red. That is the before.
- **No harm when nothing conflicts:** merged with `merge.sh`, the nine PRs merged on 2026-11-29 end with every CI job green except Update Docs, which was already failing on master. The total wait is reported (CI runs one after another, about 4 minutes each on the gym).

## Open questions for Rode

- Oldest first, or the order the person gives? (Draft: oldest first. A list given on the command line wins.)
- Should a red Update Docs-style job that was already red on master block a merge? (Built: any red check on the PR blocks. Update Docs runs on master only, so no PR shows it, and a list of ignored checks could hide a red test job.)
- A forge's own merge queue does the same on paid plans. Is it available on the projects that matter to you? If so, step 1 shrinks to turning it on.

## Not doing

- No merging without a person asking: `merge.sh` is a tool for the person's decision, not a gate the factory passes on its own (D141's drafts stay drafts until then).
- No reasoning about which PRs interact: every PR is checked again, because the pair that broke master had no file in common.
