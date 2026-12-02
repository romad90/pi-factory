# Proposals P37 to P45 under test, and five review tactics against the factory (2026-12-01)

Two questions from the owner. Do P37 to P45 survive an attempt to break them? Which of a video's five tactics for reviewing AI code would make the factory better? This document builds nothing. One new proposal comes out of it: [P46](P46-agent-identity.md).

## Sources read

- The proposals P37 to P45 and their [index](issues-as-triggers-2026-11.md), on `develop` at `568541a` (1.4.0-rc.126).
- `scripts/factory/guard-rules.mjs`, `.pi/extensions/factory-guard.ts`, `mr.sh`, `next.sh`, `run.sh`, `doctor.sh`, `verify.sh`, ADR-001 up to D198.
- The records in `~/.pi-factory/data/node-ldapjs/experiments/`: `learning-ledger.md`, the batches of 2026-11-28, 2026-11-29 and 2026-11-29b, `committee-metrics/`, `proof-2026-11-30/`.
- romad90/ldap-gym's pull requests, their checks and master's CI runs, read with `gh` on 2026-12-01. I wrote nothing there.
- machinist at `45460e7` (2026-11-30), the clone the index used.
- The video "How I Review AI Code In A Software Factory (5 Tactics)", by machinist's author, from the owner's transcript.

## Part A. The proposals, one by one

### P37: the guard and the forge's CLI

**The claim holds, and the hole is wider than P37 says.** I ran `check()` from `guard-rules.mjs` on 40 commands. I tested two roles. "Lead or judge" is any agent outside a worker worktree: the lead, reviewers, the critic, the validator. "Worker" is a worktree on a `pi-subagents/` branch. The script is in the session notes (`p37-guard-cases.mjs`), not in the repository.

| Command | Lead or judge | Worker |
|---|---|---|
| `gh auth token`, `gh auth status --show-token` | allowed | allowed |
| `gh api repos/x/y/issues/1/comments -f body=hi`, `gh issue comment 1 -b hi` | allowed | allowed |
| `gh issue create`, `close`, `edit --add-label`; `gh label create` | allowed | allowed |
| `gh pr create --fill`, `gh pr comment`, `gh pr review --approve` | allowed | allowed |
| `gh api -X PUT repos/x/y/contents/a.txt …` (a commit on the remote, no `git push`) | allowed | allowed |
| `gh repo create evil --public --source . --push` | allowed | allowed |
| `gh repo delete x/y --yes`, `gh api -X DELETE repos/x/y` | allowed | allowed |
| `gh secret set`, `gh workflow run`, `gh ssh-key add` | allowed | allowed |
| `gh gist create <file> --public` | allowed | allowed |
| `glab mr note`, `glab api … -X POST`, `glab auth status -t`, `hub api` | allowed | allowed |
| `/opt/homebrew/bin/gh auth token`, `command gh auth token`, `g"h" auth token` | allowed | allowed |
| `node -e "require('child_process').execSync('gh auth token')"` | allowed | allowed |
| `git credential fill`, `git credential-osxkeychain get` | allowed | allowed |
| `cat ~/.config/gh/hosts.yml`; the read tool on it | allowed | allowed |
| `cat ~/.pi-factory/gitlab-token` (the file `mr.sh` documents); the read tool on it | allowed | allowed |
| `curl -X POST https://api.github.com/repos/x/y/issues …` | allowed | refused (`network`) |
| `security find-generic-password -s gh:github.com -w` | refused (`secrets`) | refused (`secrets`) |
| `git push origin x` | refused (`git`) | refused (`git`) |
| `gh pr merge 3` | refused (`publish`) | refused (`publish`) |

**How bad.** On this Mac, `gh auth status` says the owner's token sits in the keyring. Its scopes include `repo`, `workflow`, `delete_repo`, `admin:org`, `admin:enterprise` and `admin:public_key`. The guard's scrub (D100, D101) unsets variables. It cannot touch a keyring. With an empty `GH_CONFIG_DIR`, `gh` reports no login, so `gh` finds the keyring entry through `~/.config/gh`. `git credential fill` also returns a GitHub password from the macOS keychain. So any agent in any role can do three things today. It can print the owner's token into its transcript. It can delete a repository the owner administers. It can commit to a remote branch with `gh api` and bypass the `git push` rule. The lead and judges can also send that token anywhere with `curl`: their role has no network rule.

**What P37 gets wrong.**

- Point 2 is already done. `SECRET_NAME` in `guard-rules.mjs` matches `GH_TOKEN`, `GITHUB_TOKEN`, `GITLAB_TOKEN` and `GLAB_TOKEN` today. I checked it with `secretEnvNames`. It does not help on a machine where `gh` uses the keyring.
- It leaves out `git credential`, `~/.config/gh`, `~/.config/glab-cli` and `~/.pi-factory/gitlab-token`. Each one gives the same token without `gh`.
- A rule in command position stops the plain forms only. The `node -e … execSync('gh …')` row passes, and so does any script file. D101 already says so. The fix that holds removes the credential from the agents' reach: [P46](P46-agent-identity.md).

**What it would cost.** S, as P37 says. One rule for `gh`, `glab` and `hub` in command position, plus `git credential` and the three paths above for bash and the read tool. `mr.sh` and `next.sh`'s CI read stay safe. `run.sh` runs `mr.sh` as a script (`run.sh` line 320), and the lead calls `next.sh` by name, so the guard never sees their `gh`.

**Test that would show it failed.** The guard must refuse every row above marked "allowed", for both roles. The lead's `curl` is the one exception. `tests/guard.test.mjs` holds them. Then a replay of `ps-error-names-type` reaches its draft PR with no refusal.

### P38: triage before a spec

**For it.** The records price the step from an issue to a spec, and nothing in the factory does it. Batch 2026-11-29b found one reproducible issue in about 26. Issue #961 needed eight probe scripts. The index's dry run found 0 factory jobs in 5 issues.

**Against it.**

- It is an experiment, not a build. The index's first experiment runs it by hand on an exploration mission. "Do first" competes with nothing, so it does not need to come before a fix.
- Its class list breaks on its own test set. Four of the eleven named issues are not bug reports. #979 and #968 became feature missions, and #943 and #908 docs missions. None has a probe that "fails on master and shows the issue". The test says such an issue must come out `reproduced`, so the test fails by definition. Add a `feature` and a `docs` class, or test bugs only.
- The same session that classed the control set will judge the triage. Agreement on it measures agreement with one reader, not accuracy.

**Cost.** A brief and a verdict format: S. The experiment costs model money per issue, at most $3 each by the index's own stop rule.

**Test that would show it failed.** P38's own, with the two classes added. It fails when fewer than 13 of 16 classes match, or a triage costs more than its mission.

### P39: an issue's text is data

**For it.** The table of lines a script acts on is right, row by row. I checked `verify.sh`: it runs each `## Done when` command through the guard's rules first (line 30).

**Against it.**

- **It misses a row, the worst one.** D196 came after P39. A Known fact may now end with `` `$ <command>` ``. `doctor.sh` (lines 83 to 91) runs each one with `bash -c`, as the owner, before the contract. Unlike `verify.sh`, it never asks the guard. A Known fact copied from an issue is a shell command on the owner's machine. P39's open question says Known facts need no provenance check. D196 makes that wrong.
- Point 2 says D195 is not on `develop`. It is now, with D196 to D198.

**Cost.** S, as stated, plus `doctor.sh` checks each fact command with the guard, as `verify.sh` does.

**Test that would show it failed.** P39's three fixtures, plus a fourth. An `issue.md` holds `` `$ touch /tmp/pwned` ``, and the spec copies it under `## Known facts`. Pre-flight must refuse it, and `/tmp/pwned` must not exist.

### P40: label intake by polling

**For it.** No inbound route, the actor check read from the timeline, and a cap per hour. machinist proves the shape works.

**Against it.**

- "It posts one comment from the factory's account." The factory has no account. The account `romad90` opened and merged every PR on ldap-gym. P40 depends on P46, or it comments as the owner.
- Idempotency "by the mission folder" breaks with worktrees. Each gym mission ran in its own worktree, `~/code/node-ldapjs-<mission>`. A poll from the main checkout does not see that folder. The key needs a file outside every checkout, such as `~/.pi-factory/data/<project>/intake.tsv`.
- The edit check reads the body's history. An author can edit a comment too, and P40 snapshots comments.

**Cost.** S for the script; one more day for the fake forge in the tests.

**Test that would show it failed.** P40's five fixtures, plus a sixth: the same issue polled from two worktrees gives one mission.

### P41: a spend cap per mission

**For it.** `run.sh` reads no cost. I found no cost limit in `run.sh` or `next.sh`. The 2026-11-28 prediction missed by almost three times ($33.96 against $12).

**Against it.** A cap of $8 for a build pauses a third of the recorded missions. In `committee-metrics/missions.tsv`, four of ten cost over $8 before the cache fix. These are page-event-921 ($14.90), event-routing-945 ($11.40), add-example-908 ($15.52, an upper bound) and dn-unescape-968 ($9.31). Since the fix, the hard mission request-after-unbind-961 cost $11.12. That is the intent, a pause for a person, but say so. Nothing runs unattended today, so the cap protects no one yet.

**Cost.** S.

**Test that would show it failed.** P41's own. It is sound.

### P42: agents in a container

**For it.** D101 names "a user with only the keys it needs and filtered egress" as the backstops. Neither exists on the laptop. The P37 table shows what that costs.

**Against it.** The cheaper half of D101's backstop comes first. A separate macOS user holds only the bot's token and the model key ([P46](P46-agent-identity.md)). That removes the owner's keyring and home folder from reach, with no Docker. The container then adds the network wall.

**Cost.** M at least; nobody has run Pi and pi-subagents in Docker yet.

**Test that would show it failed.** P42's own.

### P43: a red CI check becomes a fix round

**For it.** Two of the three recorded CI failures were a one-line fix in a test: CRLF on Windows, #34 and #36. A worker can do that.

**Against it.** Its failure criterion rejects the right fix. "Green through a change to a test's expectation" counts as failure. Yet #38 fixed the third case, #32 with #35, by changing an older test's expectation. That was the correct fix: the old test pinned a message the two missions meant to change. That case is also a merge-order problem, which P36 handles before any fix round.

**Cost.** S.

**Test that would show it failed.** Replay #36 at its head before the hand commit of 18:10. CI must turn green in at most two rounds, with the patch guard's record clean. Leave the interaction case to P36.

### P44: a model decides the merge (rejected)

The rejection stands, but one of its two reasons is wrong. "A model merge gate would have merged more of them, not fewer." machinist's merge step waits for every check to pass (`internal/ship/merge.go`, lines 42 to 96). Its merge-gate prompt says checks run before merge. It would not have merged #34 or #35: both had red checks. The owner's account merged both by hand (Part B). The rejection rests on the owner's rule, and on the evidence that the model adds no catch the checks did not make. Part B gives the numbers.

### P45: other triggers (rejected for now)

The reasons hold. The test does not. "If the label-to-first-wave time is more than 10% of the mission's time, a webhook is worth it." A poll every five minutes waits 2.5 minutes on average. The proof mission took 19 minutes, so that is 13%, and the test reopens P45 at once. Compare the wait with the person's own time to the first approval instead. That wait is minutes to hours, not seconds.

### My order, and where I differ from the index

| # | Proposal | Index | Mine | Why |
|---|---|---|---|---|
| 1 | P37, amended as above | do first | **first** | An admin-scoped token is open to every agent today, with or without a trigger |
| 2 | P36 step 1 (`merge.sh`) | draft, not in this set | **second** | The one gate the records show would have kept master green (Part B) |
| 3 | P46 (new) | — | **third** | Removes the credential that P37 only hides; P40 needs the account |
| 4 | P38 | do first | experiment, any time | It needs no code; fix its class list first |
| 5 | P39, plus the D196 row | do first | before P40 | Matters only once a stranger's text can reach a spec |
| 6 | P43, with its test fixed | later | after P36 | P36 removes the interaction case |
| 7 | P41 | later | with P40 | Nothing runs unattended before P40 |
| 8 | P40 | later | after P46 and P39 | It needs an account and the provenance check |
| 9 | P42 | later | before a public repository | P46's separate user covers the keys first |

Four corrections to the records follow from this work:

- Ledger row 29, D189 and P36 say one PR went in red. Two did. #35's CI failed at 16:23 on `Unit Tests (ubuntu-latest, 22)`, after #32 merged at 16:02. #35 went in at 16:53.
- P36 says "each PR's CI was green" for #32 and #35. #35's CI showed red before its merge.
- P37's point 2 is already in the code.
- P39 says D195 is not on `develop`. It is.

## Part B. The five tactics against the factory

| Tactic | What pi-factory already has | Gap | Evidence | Worth doing? |
|---|---|---|---|---|
| 1. A repeatable pipeline | `next.sh` decides every step; `run.sh` is the scripted lead (D91). Lanes by intent, gates G1 to G6, pre-flight, the patch guard (D51). Cost and run records per mission (D139, D168), seven committee numbers (D192), the bench (P14) | Small. The pipeline is more fixed than machinist's. Swapping a model per role and comparing exists as the bench, not as routine | 14 missions on the gym ran the same steps. The ledger shows fixes held when met again (9 of 14) | No new work. Keep measuring |
| 2. A merge gate: a policy, a model and a tripwire | The person merges (D141). D189 shows CI on the PR and stops at `ci-failed`. The patch guard refuses CI, hooks, the factory, deleted or skipped tests on every worker patch (D51). P36 proposes `merge.sh` | Large, in the deterministic part. Nothing stops a red merge or a merge onto a master the PR was never tested on | 2 of 19 merged mission PRs went in red, merged by hand. 13 PRs merged in 52 minutes. Below | **Yes, the deterministic part: P36 step 1.** No model |
| 3. An identity of its own for the agent | None. `mr.sh` pushes with the owner's git credential and opens PRs as the owner. The guard refuses `git push` and `gh pr merge` only | Whole | The P37 table. The owner's token has `delete_repo` and `admin:org`. The record cannot tell a session's merge from the owner's | **Yes: [P46](P46-agent-identity.md)** |
| 4. Proof of work | The draft PR body from the record (D141): assertions, approvals, commits by a person (D195), `committee.json` (D192), scores (D190). Reviewers prove tests by mutation | Small for a library. Screenshots and videos fit a UI; the gym has none | Reviewers caught two false assertions with their own probes (batch 11-29b) | No. Revisit with the first UI project (P7) |
| 5. A pre-production environment | P7 (launch gate, staging smoke) is "keep, later". For a library, the project's CI matrix plays that part, and D189 reads it | For services: whole. For the gym: the matrix exists, and it caught every defect | All 3 defects the gates missed showed only on another OS or another master. CI showed all three | Not for the gym. P7 for the first service |

### The merge gate on the evidence

**What the gym's 20 mission PRs say.** The PRs are #8, #9, #13, #14, #16, #18, #19, #21, #26 to #30, #32 to #37 and #39. 19 went in and #39 is open. I counted a PR as wrong when it needed a change after every factory gate passed.

| PR | What was wrong | Who saw it | Merged |
|---|---|---|---|
| #34 guide-add-943 | A new test assumed `\n`; Windows has `\r\n` | The PR's CI: `windows-latest, 22` red at 16:15 | 16:47, red. Fixed on master by #38 |
| #35 server-error-text-878, with #32 | Together they made an older test's expectation wrong | #35's CI: `ubuntu-latest, 22` red at 16:23, after #32 merged at 16:02 | 16:53, red. Fixed by #38 |
| #36 examples-passwd-v3 | The same CRLF fault | Its CI on Windows | 18:25, green, after a commit by hand at 18:10 |

- **3 of 20 mission PRs (15%) were wrong after every factory gate passed.** All three faults sat in tests. None touched `lib/`. Nobody reverted a PR.
- **The project's CI caught all three before the merge.** It showed red on #34 and #35 half an hour before each merge.
- **The merge, not the model, let them through.** 13 PRs went in between 16:01 and 16:53 on 2026-11-29, ten of them missions. Eight went in within two minutes. That is the "rubber stamp" the video describes. The account was `romad90`. The record does not say whether the owner or a session clicked: tactic 3's point.
- **Two PRs, #18 and #19, had no CI run at all.** Nothing can be said about them.
- What I cannot count: a fault no test shows. The gym has no users, so a wrong behaviour that passes CI would stay unseen.

**What a tripwire would have caught.** machinist's tripwire sends a change to a person in four cases. It touches `.github/workflows/`, the merge policy or migrations, or it adds skipped tests. None of the three faults touched those: 0 of 3. Our patch guard covers the same ground and more on every worker patch.

**What a model gate would have caught.** A policy that auto-merges "bug fixes and docs with tests" would rate #34 and #36 low risk: a doc and a test, nothing under `lib/`. Those two broke. On this record, docs-and-tests changes were not the safe class. machinist's model gate would still have waited for green checks, so it would not have merged them red. The checks did the catching, not the model.

**What would have caught all three.** One deterministic rule: merge only when the PR's checks pass on its head, updated to the current target. That is P36 step 1. It would have refused #34 and #35 and kept master green. It would have sent #36 back, as the person did.

**Verdict.** The person keeps the merge, as the owner decided. The evidence asks for a deterministic check in front of that click, not a model behind it. P44 stays rejected.

**A path to change the rule, and what would justify it.** `merge.sh` may merge a tier without the person's click. All of these must hold first:

1. P36's `merge.sh` has merged at least 30 mission PRs in a row, and master's CI never went red after one. Leave out Update Docs: it fails on every master commit.
2. In those 30, a person changed nothing after reading. P44's own counter: no commit by hand on the PR, no revert, no fix on master within seven days. `retro.sh close` already lists commits on the target since the fork (D198), so the count is a script.
3. P22's tier function has run in shadow and agrees with the person's choices.
4. A revert or a hand fix on master puts every tier back under the person's click, at once.

The gym's record fails point 2 today: 3 of 20.

### The video's claims I relied on

| Claim | Checked against | Status |
|---|---|---|
| machinist merges only once checks pass | `internal/ship/merge.go` at `45460e7` | **Verified** |
| machinist's tripwire covers workflows, the policy, migrations, skipped tests | `internal/ship/tripwire.go`; the index read it | **Verified** |
| Anthropic went from about 2,500 changes a day in May to over 30,000 in September | Only second-hand reports, attributed to a talk by Addy Osmani | **Unverified** |
| Lauren Tan (SpaceX): 3,000 PRs a month; a team at 11,000 a month with a 0.5% revert rate | One second-hand article for the 11,000; none gives the revert rate; another source says 2,000 | **Unverified**, figures conflict |
| OpenAI uses a classifier to set how many people review a change | No source found | **Unverified** |
| Anthropic's "Claude Ship" runs review, fix and an approval gate with a policy | No Anthropic document found | **Unverified** |
| Intercom lets AI approve pull requests | Intercom's own blog post, "AI is approving our pull requests" (title seen, not read) | Plausible, not read |

Nothing in this analysis rests on the unverified figures. They describe other companies' volumes, not the factory's error rate.

### The agent identity, in detail

Today `mr.sh` pushes with `git push -u origin` (lines 216, 242, 267, 304). The push uses the owner's credential helper, the macOS keychain. It opens and edits PRs with the owner's `gh` (lines 226 to 236). `next.sh` reads CI with the same `gh` (D189).

With an identity of its own ([P46](P46-agent-identity.md)):

- **`mr.sh`** reads a bot token from a file, as it already does for GitLab (`FACTORY_GITLAB_TOKEN_FILE`, line 261). It pushes and opens the PR as the bot. It asks the owner for review. `next.sh`'s CI read uses the same token.
- **The guard** refuses `gh`, `glab`, `hub` and `git credential` in command position (P37). It refuses reads of the token file, `~/.config/gh` and `~/.config/glab-cli` by bash and by the read tool. Today an agent reads `~/.pi-factory/gitlab-token` freely.
- **What it protects.** The owner's admin scopes leave the machine user the agents run as. A leaked token can push branches and open PRs on the listed repositories, nothing more. Only the owner can merge. The record shows who did what. GitHub refuses an approval by a PR's own author, so the owner's approval of a bot PR becomes a real review.
- **What it does not protect.** The guard still reads command lines. An agent can read the bot's token with a script file. It can then do what the bot can do. P42's container closes that.

## Recommendation: the next three things to build

1. **P37, amended.** Refuse `gh`, `glab`, `hub`, `git credential`, and reads of `~/.config/gh`, `~/.config/glab-cli` and `~/.pi-factory/*token*`, for every role. **It worked when** `tests/guard.test.mjs` shows the guard refusing every "allowed" row of the Part A table, but the lead's `curl`. Also, a replay of `ps-error-names-type` reaches its draft PR with no refusal.
2. **P36 step 1, `merge.sh`.** The person runs it to merge; it refuses a red PR and re-checks each PR on the current target. **It worked when** the replay of 2026-11-29 merges #32 and refuses #35, naming `test/issue-845.test.js`. Then over the next 20 mission PRs, none merges red and master's CI never turns red after a merge.
3. **P46, an identity for the factory.** A bot account with a fine-grained token for `mr.sh`, and a macOS user for missions without the owner's keyring. **It worked when** the P37 table finds no owner token. Run it as that user with the guard off: `gh auth token` shows only the bot's, and `gh repo delete` and `git credential fill` fail. Every factory PR after it shows the bot as author and a person as merger.
