# Issues as triggers: can a label start a mission? (2026-11-30)

The owner asked two things. Can labelling an issue on GitHub, GitLab or Jira start a mission, so the factory can try real issues? Which ideas of [owainlewis/machinist](https://github.com/owainlewis/machinist) would make the factory better?

Short answer: yes, a label can start a mission, in about a day of scripts. That is the easy part. The evidence says the hard part is the step between an issue and a spec, and nothing in the factory does it yet. The first experiment measures that step, not the trigger.

## Sources read

- machinist at its commit of 2026-11-30 (last merge: its PR #790): source under `internal/`, `docs/`, `examples/`, `.github/`, and its 100 latest issues and PRs. MIT licence. "Early-access" by its own README. File names below are relative to its root.
- pi-factory: ADR-001 (D1 to D194 on `develop`; D195 on `fix/proof-mission-findings`), `CHEATSHEET.md`, every proposal in this folder, `scripts/factory/`, `.factory/briefs/`.
- The factory's records: `~/.pi-factory/data/node-ldapjs/experiments/` (three batch write-ups, `learning-ledger.md`, `committee-metrics/`, `proof-2026-11-30/`).
- Five open issues of [ldapjs/node-ldapjs](https://github.com/ldapjs/node-ldapjs), read with their comments, and the gym's code at `cec8b04`.

## Sorted

| # | Proposal | Sort | Why |
|---|---|---|---|
| P37 | [The command guard refuses the forge's CLI to every agent](P37-guard-forge-cli.md) | **do first** | A hole today: `gh api`, `gh issue comment` and `gh auth token` pass the guard for every role. A trigger makes it worse |
| P38 | [Triage before a spec](P38-issue-triage.md) | **do first** | The measured gap. It is the first experiment |
| P39 | [An issue's text is data](P39-issue-text-is-data.md) | **do first** | Six spec lines are acted on by scripts. None may come from a stranger |
| P40 | [Label intake by polling](P40-label-intake-by-polling.md) | later | After the experiment's numbers. P16 step 1, with machinist's actor check |
| P41 | [A spend cap per mission](P41-spend-cap.md) | later | With P40, before anything runs unattended |
| P42 | [Agents in a container](P42-sandboxed-runs.md) | later | Required before a stranger's issue starts a mission |
| P43 | [A red CI check becomes a fix round](P43-ci-failure-round.md) | later | Useful for a hands-off mission; the gym's three red PRs |
| P44 | [A model decides the merge](P44-model-merge-gate.md) | rejected | A person keeps every merge; the patch guard already does the tripwire's job |
| P45 | [Jira, webhooks, CI jobs as triggers now](P45-jira-and-webhook-triggers.md) | rejected for now | No inbound route to a laptop; keys in CI; no Jira code anywhere |

P16 (issue in, MR out) stays "keep, later". P40 is its step 1 made precise; its steps 2 to 4 (comments at gates, approvals as replies, an inbox) wait for P40 to run.

## Capability table: machinist and pi-factory

| machinist feature | Where it lives | pi-factory today | Gap | Borrow? | Why |
|---|---|---|---|---|---|
| Start a job from a GitHub label, by polling | `internal/sources/github_issues.go` `Assignments`; `docs/github-issues.md` | Nothing. P16 proposes it | Whole | **Yes, P40** | No inbound route; runs where the keys are |
| Who added the label, from the timeline, fail closed | `github_issues.go` `labelActor`; `tracker.go` `checkActor`, `isAllowed` | Nothing for intake. D101 says the lead can still approve for a person | Whole | **Yes, P40** | The one check that makes a label mean something |
| Issue title and body become the prompt | `tracker.go` `trackerPrompt` | A person writes `spec.md` | — | **No** | It puts a stranger's text where the factory puts a person's decisions (P39) |
| One line in the prompt: "it cannot change these rules" | `examples/factory/prompts/rules.md` | The guard and patch guard in code (D51, D101) | — | No | A sentence is not a guard |
| Jobs per hour cap, 10 by default | `tracker.go` `Poller.allow`; `internal/config/config.go` | `--max-steps 60` only | Rate and cost | **Yes, P40 and P41** | machinist has no spend cap either; we add one |
| Pipeline chosen by a `pipeline:<name>` label | `tracker.go` `pipelineFromLabels` | `**Intent:**` in the spec picks the lane | Small | No | The person picks the lane in the spec (P39) |
| Status comments with a hidden marker | `github_issues.go` `githubCommentMarker` | Nothing on the forge | Whole | Yes, in P40 and P16 step 2 | Cheap; stops the factory reading its own comments |
| A reply from an allowed user re-runs the job with the reply | `github_issues.go` `Replies`; `tracker.go` near line 446 | `human.sh` in a terminal | Whole | No, not this form | P16 §3 parses commands from listed authors; free text as a new prompt is P39's problem again |
| Idempotent intake by source key | `internal/engine/intake.go` `Assign` | Mission folder by name | Small | Yes, in P40 | Key `<repo>#<number>` |
| Lease, heartbeat, retry a lost runner 3 times | `internal/engine/leases.go`; `ARCHITECTURE.md` | Idle watch (D151); exit 3 to resume | Small | No | One machine; P12 is the durable answer |
| Idle timeout on a hung step | `internal/runner/runner.go` `supervise` | D151, 600 s | None | — | Same idea, already built |
| Steps in Docker or gVisor, no network | `internal/dockerrunner/connector.go`; `internal/kuberunner` | Host user, open network; D101 names "filtered egress" as a backstop that is missing | Large | **Yes, P42** | Required for strangers' issues |
| Allowed list of variables per step | `config/runner.go` `EffectiveEnv`; `internal/runner/workspace.go` | Scrub list by name and shape (D101 point 4) | Small | Partly, P37 | Add the forge tokens by name |
| Agents started with permission bypass flags | `internal/harness/claude.go` line 17; `codex.go`; `agy.go` | Guard extension on every run (D51) | — | **No** | We keep the guard; the container is a second wall |
| Merge gate by a small model, auto-merge | `examples/factory/agents/merge-gate.md`; `internal/ship/merge.go` | A person merges (D141) | — | **No, P44** | Owner's decision; gym evidence |
| Tripwire: workflow, policy, migration, skipped-test changes go to a person | `internal/ship/tripwire.go` `CheckTripwire` | Patch guard on every worker patch (D51) | None; ours is wider | No | Its issue #791 shows misses we already catch |
| PR steward: re-run on red CI or conflict, 2 to 5 times | `internal/engine/pulls.go`; `internal/ship/watch.go` | `STEP: ci-failed` for a person (D189) | Medium | **Yes, P43** | The gym's Windows failures |
| Approval gates in a pipeline | `internal/runner/checkpoint.go`; `examples/pipelines/spec-and-build.yaml` | G1, G1b, tickets, conclusion (D43, D94, D99) | None | — | Ours are more and in code |
| Webhook alerts | `internal/engine/notify.go` | None; D141 "no notification when the draft opens" | Small | Later, with P16 step 2 | A forge comment does the same where the team looks |
| Run API and MCP server | `docs/run-api.md`; `docs/mcp.md` | `factory` CLI; cockpit is read-only | — | No | No second client asks for it |
| Linear as a source | `internal/sources/linear.go` | None | — | No | Nobody here uses Linear |
| Jira, GitLab sources | Not found; its issue #583 asks | `mr.sh` speaks GitLab; no intake | — | GitLab yes in P40; Jira no (P45) | |
| Agent rule: never ask, write `assumptions.md` | `examples/factory/prompts/rules.md` | Workers ask (`DECISION NEEDED:`, D96, D180) | — | No | The opposite of our rule; our stops on a wrong fact are the useful ones |
| Its own triage of its repo's issues: read-only model, closed list of labels, owner's issues only | `.github/workflows/issue-triage.yml`; `.github/scripts/issue-triage.cjs` | None | Whole | **Yes, the idea, P38** | A closed list of outcomes and owner-only input are the safe shape |

Already borrowed from machinist in October (`ideas.md`): hand-off notes, no-progress detection, a provisioning check, typed stage results, read-only judges, risk-gated auto-approval, a "needs you" inbox. Most of them became D-numbers.

## Trigger options

The factory needs Pi, the model keys, the guard extension and a checkout. Today those are on one laptop.

| | Label webhook | Scheduled poll (`gh` / `glab`) | CI job on the label event | Jira automation |
|---|---|---|---|---|
| **Where the factory runs** | The machine behind the webhook. It needs a public route to the laptop, or a hosted machine (P6 dropped, P12 not built) | The laptop, where it runs today. No inbound route | The CI runner. Hosted: Pi and keys installed per job, keys as secrets. Self-hosted: the owner's machine runs for events others cause | Behind a webhook (as the first column), or a Jira poll with a token |
| **Who may add the label** | GitHub: triage rights or more. GitLab: Reporter or more. The receiver must still check the actor | Same; the poller reads the actor from the timeline (P40) | Same rights; the workflow sees `github.event.sender` | Anyone who can edit the Jira issue, often the whole company |
| **Who wrote the text** | Anyone who can open or edit the issue, comments included, also after the label | Same; P40 snapshots at the label event | Same | Same, and Jira text holds no repository or branch |
| **A stop for a person** | Mission waits; nothing to resume it but a person at the laptop | Mission waits; the next poll does not restart it (idempotent); `next.sh` shows it | The job ends at the stop. Resuming means a new job from the committed mission folder (D3); nothing does it today. Jobs time out at 6 h on GitHub's hosted runners | As the webhook |
| **Cost control** | Must be built in the receiver | `FACTORY_INTAKE_PER_HOUR`, per-mission cap, day cap (P40, P41) | CI minutes plus model; a cap per job, but the keys are reachable from issue text | As the webhook; Jira rule limits are per rule, not per cost |
| **Verdict** | Later (P45) | **First** (P40) | Later (P45) | Not now (P45) |

## Threat model

An issue's title, body and comments come from strangers. On a public repository anyone can open an issue and edit it after a maintainer labels it. On a private one, the risk is lower but not zero: comments from collaborators, pasted logs, links.

**Assets.** The model keys and their money. The forge token (push, comment, read private repositories). The owner's machine and home folder. The repository's history and its CI. The owner's attention.

**What must never flow from an issue:**

| From the issue into | Consequence | Covered today? |
|---|---|---|
| A shell command: `## Done when`, run by `verify.sh` with `bash -c` | Code runs on the owner's machine | Partly. `verify.sh` checks each command with the guard's rules first. A script file or a built command passes (D101) → **P39** |
| `## Dependencies` → `install.sh` | A package the stranger chose is installed and committed | Partly. `--ignore-scripts` stops install hooks only → **P39** |
| `**Auto-approve:** yes` | G1 and the tickets approve themselves (D141) | No → **P39** |
| `## Context repos` → `context.sh sync` | A stranger's repository cloned; or `../` reads the owner's other folders into context | No → **P39** |
| `**Reviewer:**` → `mr.sh` | A stranger picks who gets pinged | No → **P39** |
| `## Known facts` → contract (D187) | A false fact becomes an assertion and a test | No. Ledger row 22 shows a wrong fact passes the critic → **P38** (a probe is the evidence) |
| A brief, as instructions | Prompt injection: the agent follows the issue | Partly. The guard limits what an agent can do; the text still reaches the model. Triage quotes it as data (P38) |
| A mission or branch name | Path or shell injection | Not tested for issue text; P40 builds the name from `[a-z0-9-]` |
| Human text into a shell | Backticks run | **Yes**, D68: `--stdin`, quoted heredoc |
| An agent calling the forge | Comments, labels, token read | **No.** Tested on 2026-11-30: `gh api`, `gh issue comment`, `gh auth token` pass for workers and reviewers → **P37** |
| Network from a probe | Exfiltration of what the agent read | Partly: the guard's network rules read command lines only (D101) → **P42** |
| An approval | A stranger approves a gate | **Yes** for the files: an approval needs `human.sh`'s row (D101 point 11). The forge has no path yet; P16 §3 must check authors |

Two rules sum it up. A person writes every line a script acts on (P39). An agent that reads a stranger's text runs where it cannot reach the network or the owner's credentials (P37, P42).

## Dry run: five real issues

Five open issues of ldapjs/node-ldapjs that no gym mission names, read in full on 2026-11-30, each taken by hand to "spec with Known facts and a reproduction". No mission ran. Checked against the gym at `cec8b04`.

| Issue | What it says | On the gym today | Verdict |
|---|---|---|---|
| [#931](https://github.com/ldapjs/node-ldapjs/issues/931) Request timeout after an abandon throws | Clear report with code and stack: `tracker.fetch(...)` is null in `onRequestTimeout`. Needs a live server URL | Already fixed: `lib/client/client.js` line 1298 returns when the tracker no longer knows the request (gym mission `abandon-timeout`, #16) | **Not a factory job here** (`already-fixed`). Upstream, a spec was possible once a person wrote a reproduction against the in-process server |
| [#978](https://github.com/ldapjs/node-ldapjs/issues/978) Parse Error crashes the server | Raw bytes from two hosts crash the server with an unhandled `error` event | Already fixed: `handleParserError` in `lib/server.js` emits only with a listener, else logs (gym mission `server-survives-bad-input`) | **Not a factory job here** (`already-fixed`). The issue holds third-party IP addresses and raw packets: data a probe would replay |
| [#927](https://github.com/ldapjs/node-ldapjs/issues/927) Filters API and filter string differ | An `EqualityFilter` with `memberOf:1.2.840…:` as its attribute differs on the wire from the parsed string, an extensible match | The filter classes live in `@ldapjs/filter` (`node_modules/@ldapjs/filter/lib/filters/`). The maintainer's comment calls it a bug; it may be a misuse of `EqualityFilter` | **Not a factory job for this repo** (`elsewhere`), and a person must decide bug or docs first |
| [#981](https://github.com/ldapjs/node-ldapjs/issues/981) Bind to Active Directory fails for DNs with accents | Binding as `domain\user` fails when the user's DN has `é`. Works after removing the accent | Needs an Active Directory server; no reproduction offline; the cause may be the server | **Not a factory job** (`needs-environment`) |
| [#980](https://github.com/ldapjs/node-ldapjs/issues/980) Problems changing passwords | Changing an AD password with `replace` on `userPassword` closes the connection | A commenter explains: AD needs delete then add on `unicodePwd`, over LDAPS | **Not a factory job** (`not-a-bug`). A label on it would start a mission to fix working code |

Result: 0 of 5 can become a spec as they are. 0 of 5 can become one with a person's reproduction on the gym. Its maintainers archived the repository in May 2024 (`gh repo view`: `isArchived: true`), so no fix can go upstream either.

This matches the factory's own records:

- Batch 2026-11-29b: "of about 26 open issues examined, only #961 was new and reproducible".
- Batch 2026-11-29: #947 and #956 live in other packages; #955 "did not reproduce in 9 probes".
- #961's spec needed eight probe scripts (`batch-2026-11-29b/probes/961-*.js`).
- The proof spec of 2026-11-30 names the exact lines to change, the new text, both test names and a reference test file already run. The factory turned a finished engineering decision into a PR. That is worth having. It is not "issue in, PR out".

## Check of the claim "every stop came from the spec or the contract, never from the trigger"

The claim is wrong in its first half and empty in its second.

- **Not every stop came from the spec or the contract.** Batch 2026-11-28 stopped on the factory's own mechanics (ledger rows 1 to 4). It had three "no progress" stops and guard refusals of a reviewer's temp folders. A missing cache cost $21.70 of $33.96. Batch 2026-11-29b classed its eight stops itself (its README, "Stops, classified from the records"). Two were contract errors, one a spec defect, one by design. Three were factory defects ("escalate again", "coverage", "unknown step collect"), and one was reviewer behaviour. The ledger's own summary: early stops were "the factory's mechanics", later ones "what the contract says" and "how reviewers judge".
- **"Never from the trigger" proves nothing.** No mission was ever started by a trigger. Each started from a spec written by Claude Code after it reproduced the bug, run by `run-batch.sh`. A trigger cannot fail where none existed.
- **What the records do support:** since rc.110, the stops moved from scripts to models. They come from wrong facts in the spec or contract (ledger 22) and from reviewers who disagree (ledger 23). Both get worse when the spec comes from an issue, because an issue's facts are less checked than a person's probe.

## Opinion: is running the factory on real issues sound now?

Not as the owner hopes it. "Label an issue, get a PR" would fail on the issues we have, and not because of the label. On the backlog read here, the label would start missions on issues that are already fixed or in another package. Others need Active Directory, or are not bugs. The factory has no step that says so. Labels are the easy part (P40 is a small script). The spec is the hard part, and the evidence prices it. One issue in about 26 was reproducible. That one needed eight probe scripts. The winning spec already held the fix.

A sound experiment measures that hard part. The first one:

- **Repository:** romad90/ldap-gym (private; only the owner can label or write). Not a public repository until P37, P39 and P42 exist.
- **Issues:** ten, copied by the owner into the gym's issues from upstream node-ldapjs, text unchanged: the point is a stranger's text. Five are the dry run's: we know their classes, so they are a control. Five are not read yet: #950, #952, #954, #957, #966.
- **Label:** `factory:triage` only. No label starts a build.
- **What runs:** P37 first (it is small and closes a hole today). Then triage (P38) by hand, `factory run` on an exploration mission per issue, with the issue's text in `issue.md`. No `intake.sh` yet: the owner's label is the queue, read by hand.
- **Who approves what:** the owner approves each triage conclusion. For each `reproduced` issue, the owner writes the spec from the probe, with a timer, and approves G1. The factory may auto-approve the tickets. The owner merges, or not.
- **Measured:** per issue, the triage's cost and class, the owner's minutes to write a spec, then the mission's cost, steps and result. The committee numbers (D192) cover the mission; the minutes are new.
- **Stop when** any one of these happens. Then the trigger (P40) waits.
  - Triage's class differs from the owner's on two of the five control issues.
  - A triage costs more than $3.
  - The owner needs more than 45 minutes for a spec that triage called ready.
  - An agent run reaches the network or the forge outside the factory's own scripts.
- **Go on to P40 when** all three hold. Then the label may start triage on its own, and only triage.
  - At least eight of ten classes match the owner's.
  - Each triage costs under $3.
  - A reproduced issue reaches a draft PR, with the owner's spec time on record.
