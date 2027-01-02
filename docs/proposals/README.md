# Proposals

Changes too large to decide in a pull request. Each proposal states the problem with its evidence, what it would build, what it costs, what it unlocks, and what is left open. A proposal becomes ADR decisions and roadmap items once accepted; until then it changes nothing.

Status: **draft** (open for discussion) · **accepted** (in the roadmap) · **rejected** (kept, with the reason).

The owner settled the order on 2027-01-02, for after 1.4.0: P28, then P30 with P32, then the mission half of P34, then steps 2 and 3 of P52. No open proposal goes into 1.4.0.

| # | Proposal | Status | Depends on |
|---|---|---|---|
| P1 | [Several gateways, fallback chain, production budget](P1-gateways.md) | keep, later | — |
| P2 | [The lead becomes a script](P2-scripted-lead.md) | built | — |
| P3 | [Maintenance lane: discover, confirm, freeze, refactor](P3-maintenance-lane.md) | done | P1 |
| P4 | [Director and triggers](P4-director.md) | folded | P1, P2 |
| P5 | [Continuous improvement: observe, decide, improve, prove](P5-continuous-improvement.md) | folded into P15 and P19 | P3, P4 |
| P6 | [Control room: a hosted factory, a dashboard, events from operations](P6-control-room.md) | hosted part dropped; the dashboard is the cockpit | P2, P4, P5 |
| P7 | [Launch gate: done when the service runs, in a sandbox, secure by design](P7-launch-gate.md) | keep, later | — |
| P8 | [Hands-off mission: the human decides, the factory does the rest](P8-hands-off-mission.md) | steps 1–3 done | P2 for the last step |
| P9 | [Rounds that converge: reproduce first, carry what was learned, doubt the contract early](P9-converging-rounds.md) | done | — |
| P10 | [Front page: every subagent, at every stage, on one page](P10-front-page.md) | done | — (P2 completes the events) |
| P11 | [Install the factory once per machine; onboard a project with only what is its own](P11-install-once.md) | done | — |
| P12 | [A durable runner: the mission survives a closed laptop, and the human answers from anywhere](P12-durable-run.md) | dropped: P47 and D202 cover it | P2 |
| P13 | [Context repos: investigate across services, change only one](P13-context-repos.md) | done | — |
| P14 | [Measure and improve: a run archive, a benchmark from our own tickets, scoring](P14-measure-and-improve.md) | done | — (P5 builds on it) |
| P15 | [The factory improves itself: agents that read failed runs and propose changes to the factory](P15-factory-improves-itself.md) | running | P14 |
| P16 | [Issue in, MR out: the factory works where the team already looks](P16-issue-in-mr-out.md) | dropped: D214, D222 and the cockpit replace it; the rest is P48 | P2 (P12 keeps it running) |
| P17 | [Plans that leave no decision: readiness, reuse, plain words, drift](P17-plans-that-leave-no-decision.md) | folded | D94, P14 |
| P18 | [Setup by rehearsal: the factory finds its own commands and proves them as a worker would](P18-setup-by-rehearsal.md) | done | P11 |
| P19 | [Proactive systems: work that starts before anyone sits down](P19-proactive-systems.md) | keep, later | P12, P16, P14, P4 |
| P20 | [Token budget: every agent fits a known budget, measured before it is cut](P20-token-budget.md) | keep, low | D97, D85 |
| P21 | [Security layer: a scanner gate in code, then a security axis that reads what the scanner can't](P21-security-layer.md) | keep, later | D62, P20 |
| P22 | [One entry, derived process: the change sets the tier, a function in code sets the steps](P22-one-entry-derived-process.md) | dropped: D245 and D256 cover its core | lanes, P20, P21 |
| P23 | [Gates that can't be fooled: checks in code where code can decide, every gate's recall measured](P23-gates-that-cannot-be-fooled.md) | keep | D98, P14 |
| P24 | [Code health as a closed loop, for any language](P24-code-health-loop.md) | keep, later | — |
| P25 | [What the first real job found](P25-first-job-findings.md) | closed: must-fixes 1–6 built, the rest to the nightly run | D113 |
| P26, P27 | The learning loop from raw records, and lessons between machines: built without a proposal page (ADR D114, D115) | done | D97 |
| P28 | [Checklist packs: what a good contract looks like for a kind of change, asked in round 1](P28-checklist-packs.md) | next, first | — |
| P29 | [A patch stays inside its ticket: a scope check in code, flagged first](P29-ticket-scope-check.md) | dropped: nothing records the flags it waited for | D125 |
| P30 | [Gate yield: what each gate catches, gets wrong, and costs the person](P30-gate-yield.md) | next, second, with P32 | D97, P23 |
| P31 | [Dependency bumps without hands: a scripted install step, outside the agents](P31-scripted-install.md) | steps 1 and 2 built (D140) | D124, P19 |
| P32 | [Every hand touch is a learning event](P32-hand-touches-are-events.md) | next, second, with P30 | D114, D89 |
| P33 | [Several angles on the contract at once: an adversary, a grounding check, a naive reader](P33-contract-angles.md) | folded into P28 | P28 |
| P34 | [Drift report: the spec says what was decided, the docs say what the code does](P34-drift-report.md) | next, third, the mission half | C10, P17 |
| P35 | [Before and after, by a script: every agent reads one comparison instead of building its own](P35-before-after.md) | steps 1 and 2 built (D234, D238) | D96, D145 |
| P36 | [Merge train: a mission merges only after its checks pass on the master it lands on](P36-merge-train.md) | step 1 built (D233) | `mr.sh`, P35 |
| P37 | [The command guard refuses the forge's CLI to every agent](P37-guard-forge-cli.md) | done (D201) | D51, D101 |
| P38 | [Triage before a spec: reproduce the issue on today's master, then say what kind of job it is](P38-issue-triage.md) | built (D213); its 16-issue test failed on the class: 9 of 16, then 11 and 10 with the class list v2 (D220) | D99, P37 |
| P39 | [An issue's text is data: the spec lines that act are a person's](P39-issue-text-is-data.md) | built in part (D213, D214) | D68, D141 |
| P40 | [Label intake by polling: who added the label, what the issue said then, at most N an hour](P40-label-intake-by-polling.md) | built for GitHub (D214) and GitLab (D221, not yet tried on a real GitLab) | P37, P39; P16 step 1 |
| P41 | [A spend cap per mission, checked between waves](P41-spend-cap.md) | step 1 built (D248); steps 2 and 3 dropped | D168, D91 |
| P42 | [Agents run in a container with no network but the gateway](P42-sandboxed-runs.md) | built with srt instead of Docker, off by default (D252) | P7, D101, P37 |
| P43 | [A red CI check on the draft PR becomes one fix round, at most twice](P43-ci-failure-round.md) | draft, later | D189, D41 |
| P44 | [A model decides the merge](P44-model-merge-gate.md) | rejected | — |
| P45 | [Jira automation, webhooks and CI jobs as triggers, now](P45-jira-and-webhook-triggers.md) | rejected for now | — |
| P46 | [The factory acts on the forge under an identity of its own](P46-agent-identity.md) | draft, third after P37 and P36 step 1 | P37, D101 |
| P47 | [A scheduler with runners and leases: a queue of missions, several at once, one cockpit](P47-scheduler-runners-leases.md) | stage 1 built (D203 to D212), stage 2 in part (D215), the intake of stage 4 (D214); stages 3 and 4 not built | D91, D151, D189, D199; P37 |
| P48 | [From an approved triage to a spec: the factory drafts, a person decides, then the mission is queued](P48-triage-to-spec.md) | draft | P38, P39, P47 |
| P49 | [A comment on the merge request sends the mission back](P49-review-comment-sends-back.md) | built (D222), not yet tried on a real pull request | P47, D214, D217 |
| P50 | [A triage may say the issue does not say enough, and the author is asked](P50-triage-unclear-issue.md) | built (D223), its 16-issue test: `unclear` never used, match as develop (8 of 16) | P38, D219, D220 |
| P51 | [Fewer decisions per mission, so one person can run more of them: rules first, a lead agent in shadow](P51-fewer-person-decisions.md) | closed: the count is built (D226), the shadow agent dropped | P47, D70, D224, D225 |
| P52 | [Every piece of a mission is small enough for a person to review, and arrives when it is ready](P52-human-reviewable-pieces.md) | step 1 built (D256, D259); steps 2 and 3 next, fourth | D34, D119, D222, D233, D240 |

## Why these four, in this order

Mission 2 ([retro](../retros/mission-02.md)) spent about four hours of human time on the mission itself and about six on the infrastructure around it. The four proposals answer the four things it taught:

1. **The gateway is part of the system.** One shared key, one quota per model, models that behave differently under tool calls. Every wave failure came from there (P1).
2. **An LLM is the wrong tool for a deterministic loop.** The lead's job is to follow `next.sh`. Each time it improvised, it cost a round or a commit to undo (P2).
3. **Maintenance asks the human the wrong question.** The interview asked a person to explain code the code could explain itself, and the contract asked a judge to decide what only running the code can decide (P3).
4. **Missions should start without a person typing `/factory`.** That is the goal in [INTENT.md](../INTENT.md): maintenance running in the background. It needs 1 and 2 to hold first (P4).

P1 and P2 are prerequisites, not features: they make the factory dependable. P3 and P4 are where the return is.

P5 came after: it answers how the codebase gets better over time once the factory can change it safely (P3) and run on its own (P4). P6 puts the whole factory where a team can watch it, and plugs in operations: alerts from an SRE agent and labeled issues become missions.

P7 changes what "done" means: a mission ends when the service builds and boots with its real configuration, in a sandbox, not when the tests pass.

P8 comes from counting what the human did in mission 2: most of it was plumbing, rules the worker didn't have and hand repairs, not decisions. Its target is at most five human interventions per mission, and it comes first.

P9 comes from the end of mission 2: 4 of 10 tickets escalated after three rounds, while others passed on round 1. Rounds started almost from scratch, fixes were written before the failure was reproduced, and one wrong line in the contract surfaced as failures in several tickets.

P10 answers what the human did most during mission 2 besides deciding: finding out what was going on. The files already know; a read-only local page shows it, and P6 later hosts the same page.

The [assessment after mission 2](assessment-2026-10.md) sorts all of them and the borrowed ideas by what that mission showed.

P11 comes from mission 3's first day: a pulled branch brought another machine's models, two machines ran two factory versions, and every release was a 25-file diff in the project. The factory belongs to the machine; a project keeps what is its own.

Smaller ideas seen in other tools, not yet proposals, are collected in [ideas to borrow](ideas.md).

P12 answers P2's open question with Pi Durable, a library from Pi's authors that saves every step before running it: the mission keeps running when the laptop closes, questions wait as approvals any client can answer, and the cockpit gets a live feed. The files stay the source of truth, so the factory still works without it.

P13 comes from a bug between an API and the two bots that keep it in sync. One mission still changes one repo; the others become read-only context, mapped by one fresh agent per repo, and an investigation step finds the cause and reproduces it in the repo being fixed before any contract is written.

P14 makes the factory measurable: keep every run, replay real tickets as a benchmark across models and factory versions, score runs for failure modes tests cannot see, and aggregate cost per merged MR across missions. It is what lets P5 prove an improvement before it is merged, and what gives the pilot its numbers.

P15 is P5 one level up: agents that read the run archive and scores across missions, find failure patterns seen at least three times, propose the smallest change to the factory, prove it with a before-and-after benchmark, and open a PR a human merges. The safety layer is out of their reach.

P16 takes the experience Warp Factories sells, issue in and reviewed MR out, without its hosted product: a labeled issue starts a mission, the factory comments on it only at human steps, and approvals come back as comments from listed humans, checked by the forge's identity, which closes the self-approval hole D101 left open.

P17 takes four checks from Google's Elephant-Goldfish Model into roles we already have: a design that leaves the worker no decision, a code search before anything new is built, every term defined, and a drift check before the MR. Each one is kept only if the next missions' numbers show it helps.

P18 comes from onboarding mission 4's project: ten problems found by hand at a red prompt, every one readable or testable by a script. Setup reads the project's CI file and manifests for its commands, rehearses them under a worker's conditions (fresh worktree, offline, no credentials, guard on), checks the machine and the gateway the same way, and hands the human one page to approve.

P19 lists what to make proactive once the engine is efficient: triggers, one intake, a durable runner in a sandbox. Nine candidates are ranked by how much code, not a model, decides their outcome, starting with dependency bumps and a red main branch. Entry criteria from measured missions decide when the first one may start, and each lane leaves the loop only on its own record.

P20 makes scarce tokens a design rule. A mission stopped because one reviewer request was over a key's 45,000-token limit: every agent turn resends its whole conversation. Step 1, `factory tokens`, shows each run's request sizes and the tool results that fill them; the next steps (capped tool output, briefs that send only what the job needs, a hard budget per request, fewer agents rereading the same diff) are each kept only if the numbers move.

P21 adds the security review the factory doesn't have. A scanner (Semgrep, rules pinned, offline) gates every mission's diff with a ratchet like lint: no new findings. Dependencies the mission adds or upgrades are audited. When the diff crosses a boundary (input, auth, outside calls, files, queries), a fresh security axis on another family traces untrusted values to their sinks and checks authorization, reading only the diff and the scanner's findings. A seeded benchmark measures recall and false alarms before any of it gates.

P22 replaces the three lanes with one entry. The person describes the work; a function in code derives the tier from the change (paths, boundaries, size, intent) twice: predicted at intake to plan the steps, actual from the diff before the MR, which can only escalate. Each mission writes its plan and why; the tier sets the steps and, through the forge, the approvals (one for low and medium, two for high). Auto-merge for low comes only after evidence, with a revert-rate circuit breaker. A shadow phase compares the function with the person's choices first.

P23 comes from mission 6: every gate green, and one defect through all of them, an inferred return type that changed the published API, caught only by a ten-second mechanical diff the human ran. A property a script can decide is decided by a script; a seeded-fault corpus measures each gate's recall per fault class, and that table decides which judges and which tiers are trusted. It also lists the next release, item by item.

P28 to P32 come from the gym's records read against a talk on trusted software factories (Tessl, November 2026). Model cost is $3.93 per MR; human interventions are 15.3 per MR. So they aim at the person's attention: ask the right questions in round 1 (P28), keep patches in scope (P29), measure what each gate costs the person (P30), take dependency installs off their hands (P31), and see every hand fix (P32).

P33 and P34 come from Google's Elephant-Goldfish Model plugin, read at its source. The [November assessment](assessment-2026-11.md) sorts every proposal and open roadmap item into done, keep, fold or drop, from what the code holds today.

P37 to P45 answer whether a labelled issue can start a mission, and what to take from machinist, read at its source. The [index](issues-as-triggers-2026-11.md) sorts them and holds the capability table, the trigger options, the threat model and a dry run of five real issues. Its finding: the label is the easy part. The step from an issue to a spec is the hard one, and the first experiment measures it.

The [December review](review-tactics-2026-12.md) tests P37 to P45 against the code and the gym's records, and weighs five tactics for reviewing AI code. P37's hole is wider than it says: every agent can read the owner's admin-scoped token. The owner's account merged two mission PRs red, both after their CI showed it. So it ranks P37, P36's `merge.sh` and P46 first. P46 gives the factory a forge account and a machine user of its own.

P47 is the owner's choice of 2026-12-02 after three missions ran at once: run the factory as machinist runs, with a queue, runners that hold a lease, and one cockpit. It reads machinist's architecture at its source and keeps git as the checkpoint, pushed to the forge after each step. The control plane runs in a container. It takes over part of P12 and gives P36, P40, P41, P42 and P46 a place to plug in.

P48 follows the 16-issue test of P38 (2026-12-08): a triage's class matched the hand class on 9 of 16, so no class starts a mission. A person asks for a spec draft, settles its decisions, and the approved spec queues the mission.

P49 and P50 come from Port's webinar on software factories (December 2026), read against the factory: most of what it shows is here under other names. Two ideas were not: a reviewer's comment on the merge request that sends the mission back (P49), and asking the issue's author when the issue does not say enough (P50).

P51 follows batch 12-14 (three missions at once, 2026-12-14): with P47 built, slots are not the limit, a person's decisions are (11.3 per mission). Of 34 decisions, 18 broke requirement-map loops that D225 removes. It measures decisions per mission, turns repeated ones into rules, and runs a lead agent in shadow only.

P52 comes from the owner's own migration prompt and from Mitchell Hashimoto's description of his factory (December 2026). The factory can build more than a person can read, so "a person can review it" becomes a rule of the plan: pieces under 400 lines, each in the inbox as soon as it is ready, accepted or sent back one at a time, and attacked by a second agent after the person accepts.
