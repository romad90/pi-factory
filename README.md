<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/blit-logo-on-dark.svg">
    <img src="docs/assets/blit-logo-on-light.svg" alt="Blit" height="72">
  </picture>
</h1>

**An AI-native software factory for [Pi](https://github.com/badlogic/pi-mono): a machine for software development, from issue to reviewed pull request.** It builds and maintains whatever you work on (a bot, an API, a front end, a batch job, in any language) with one disciplined loop. What it knows about *your* kind of software and *your* company's taste comes from files you own: `AGENTS.md`, the quality bar, and optional practice packs.

## Why it exists

**Delegate, don't supervise.** Chatting with agents is micromanagement: many tools, many conversations, every mistake corrected by hand, the human still in the loop. The factory aims at delegation instead: **one task, one owner; assign it and walk away; check the verifiable result at the end.**

Delegation needs three things:

1. **A complete assignment.** A spec and a validation contract that settle every decision before any code exists. When they do, the agents have nothing to ask: one mission ran with zero questions to the human. And the person needn't write that spec: given a job in one line, the factory measures the code, an architect chooses the strategy and splits it into missions, and the person approves the plan once.
2. **An owner.** A scripted loop carries the task to the end: fresh agents build, review and validate; scripts, not a model, decide what happens next and keep the record.
3. **A check that doesn't need the human.** Every claim is backed by evidence, by judges from another model family, and, wherever a script can decide, by a script. This is the part still being built: in one mission every gate was green and a changed public type got through; only a ten-second mechanical check found it. [P23](docs/proposals/P23-gates-that-cannot-be-fooled.md) is the plan to make that check a command.

> **The goal:** shift the work, not the volume. Correction and maintenance run in the background, verified by the factory itself, so the team spends its time on what was never in scope. Agents that write in three days what takes three days to review move the cost, they don't remove it. Self-verification comes first, better models second. See [docs/INTENT.md](docs/INTENT.md).

## How it works, in one paragraph

You give a job in one line, or write the spec yourself. For a job, scripts measure the code: what kind of software it is (an API, a bot, a batch job, a library) and what it talks to, tests, nesting, churn, importers, mutation scores, the public surface, and the risks an SRE looks for first. An architect then works the way a distinguished engineer would: it picks the lenses the problem needs (software engineering, reliability, computer science, security, product) and shows the evidence behind each, compares two or three strategies by value and cost, and splits the chosen one into missions whose done conditions are commands. A script holds it to the expectations you'd otherwise repeat (no refactor of weakly tested code before it is pinned; a library's public surface checked by a command; a fix that starts from a reproduction; security defaults left to your team), and a critic from another model family attacks the plan before you see it. You approve the plan once. Each mission then starts at its contract and ends when its done condition passes, run by a script. A contract of numbered assertions is written, attacked by a critic, and approved by you before any ticket exists. Fresh-context agents build tickets in parallel worktrees; each patch passes a guard, lint and tests before a reviewer from another model family sees it; a validator checks behavior against cases the workers never see; a ratchet and a code steward hold code health. Scripts decide every next step and keep the record in files. CI enforces the gates on every merge request. You come back at a handful of human steps: approve the contract, the design, the tickets, the merge.

The principles, borrowed from Factory's *Missions* and hardened over six missions:

- **Fresh context per role.** Every role is a new subagent with a generated brief of file paths and only what its job needs, never the lead's summary.
- **The contract before the code.** Assertion IDs, written, attacked, approved; a wrong assertion becomes an amendment, never a quiet edit.
- **Validators report and never fix.** A finding becomes a ticket.
- **State in files.** Missions live in `.scratch/<mission>/`, committed, so any session can pick up.
- **Judges from another model family.** Critic ≠ author, strategy critic ≠ architect; reviewers, validator and steward ≠ workers, linted in CI.
- **Scripts decide what code can decide.** Rounds, models, staleness, guards and gates are computed, never self-reported. A model judges only what is left.
- **The intent sets the reference.** Feature and bugfix: the contract; refactor: frozen tests that don't change by a line; maintenance: today's code.
- **Agents can't do harm.** A command guard blocks dangerous tool calls live and scrubs secrets from their environment; a patch guard rejects unsafe changes deterministically. On macOS an optional [sandbox](#security-three-walls) refuses what the guards can't see.
- **Agnostic machinery, owned content.** No language or framework baked in; practices arrive as content the roles read.
- **A change is a claim until it is measured.** The same cases, one variable, the noise known, an interval on the result. The next section is the method.

## Seven levels, from chat to a factory

A useful way to read this repository: each level exists because the one below it breaks in a known way. The levels come from m4lka's article [Harness, Loops, Graphs](https://x.com/m4lkxx/status/2114338456750997922). The status is ours.

| Level | What it adds | Here | Still open |
|---|---|---|---|
| 1. Hands | the agent acts | Pi agents with few tools, the command guard | |
| 2. Memory and walls | it can stop, resume and do no harm | state in git, recovery after a crash (D251), `journal.sh`, worktrees, patch guard, `FACTORY_MAX_COST` (D248) | the sandbox (`FACTORY_SANDBOX=srt`, D252) is off by default and on macOS only: [P42](docs/proposals/P42-sandboxed-runs.md) |
| 3. A check that can fail | "done" is proven | a contract before the code, new tests that must fail on the old code, `verify.sh` | each gate's recall is not measured: [P23](docs/proposals/P23-gates-that-cannot-be-fooled.md) |
| 4. Feedback | a retry learns from the last one | the verdict and the journal reach the next round, an integration that fails twice the same way stops | a review that fails twice on the same assertions goes on, by choice: 3 cases on the gym, all passed later (D250) |
| 5. Shape | work runs in parallel where it can | tickets with `Covers` and `Blocked by`, up to four workers at once | a blocker without a reason is noted, not refused (D249) |
| 6. Gates | mistakes stay small | integrated tickets are not rebuilt, criticality decides what is asked (D245), a person merges | |
| 7. Learning | the same failure does not come back | the run archive, `blit learn`, a nightly loop that proposes one fix | no benchmark result yet proves a gain: see the next section |

To find your next step in a project, take the first row whose failure you still see. Not the one after it.

## How it measures and improves itself

Agents give a different result on every run. One good mission proves nothing, and one bad mission proves nothing. So the factory treats every change to itself as a claim: a model, a brief, a gate. It tests the claim before it believes it.

The method, in four steps:

1. **Fix the cases.** Every finished ticket, passed or escalated, becomes a benchmark case on its own (D146). The escalated ones stay in: a benchmark of successes flatters the factory.
2. **Measure the noise first.** Run the same setup twice. The gap between the two runs is the noise. A change smaller than that gap is not a result.
3. **Change one thing, on the same cases.** `bench.sh paired` compares two arms case by case. It reports the median change with a 95% confidence interval, and McNemar's test on pass and fail. A comparison that changes two things at once gets a warning, or a refusal with `--strict`.
4. **Say what the numbers allow.** An interval that includes zero means "no change shown". With fewer than 5 paired cases, read the rows, not the interval.

**Not done yet:** this README reports no benchmark result. The instruments exist; the first noise measurement and the first paired comparison are the next step. Until then, the figures under "Where this stands" are counts from single missions.

The instruments. Everything below runs on your machine; transcripts and retros stay private, outside every repository.

| Instrument | What it answers | Where |
|---|---|---|
| Run archive | What did each agent read, run and answer? | `blit archive` (D97) |
| `blit tokens` | Where do the tokens go, request by request? | P20 |
| `blit frictions` | Where did agents fight their setup: failed, repeated, refused calls? | P23 |
| `measure.sh` | What is this project (API, bot, batch, library), how strong are its tests, where is change risky? | D105, D106 |
| `verify.sh` | Does the mission meet its done condition, by command? | D106 |
| `metrics.sh` | Rounds, first-pass rate, decisions, cost per mission | D85 |
| Benchmark | Is this model, brief or factory version better on our own past tickets? Paired, with a confidence interval; every mission adds its cases | `bench.sh` (D98, D146) |
| Retro | What went wrong, with evidence; after the merge, what the team found that the gates missed | `retro.sh pack`, `save`, `close` |
| `blit learn` | Which findings recur across missions and projects? Scrubbed to share | P15 groundwork |

The rule for every improvement: count before judging, compare on the same cases, and trust a judge only once it has been checked against labelled cases.

> **Where this stands:** v1.4 (release candidates), six missions run on real projects. The last three: 12 tickets at 66% first-pass review and 14 human decisions; then 8 tickets at 100% and 2; then 4 tickets at 100%, zero questions, and one defect that every gate missed. These counts are small: 4 of 4 fits a true rate anywhere from 51% to 100%, so they show no trend yet. Step 2 on Boris Cherny's adoption ladder; Step 3 waits on item 3 above. See [docs/LADDER.md](docs/LADDER.md) and the [next release plan](docs/proposals/P23-gates-that-cannot-be-fooled.md#release-plan-what-goes-into-the-next-release).

**Start here:** [INTENT.md](docs/INTENT.md) (why it exists and how we measure the gain) · [DESIGN.md](docs/DESIGN.md) (how it works and why, one idea per section) · [CHEATSHEET.md](CHEATSHEET.md) (everything you type) · [ADR-001](docs/adr/ADR-001-agentic-factory.md) (every decision, in order) · [proposals](docs/proposals/README.md) (what comes next, with evidence) · [mission 1 case study](docs/case-studies/mission-01.md)

---

## The map

```mermaid
flowchart TB
    subgraph DEFINE["1 · Define done"]
        direction LR
        d1["grill + spec, or a one-line job"] --> d2["contract: VAL-AREA-NNN"]
        d2 --> d3["critic of another family<br/>up to 2 rounds"]
        d3 --> d4{{"G1: you approve,<br/>or it approves itself"}}
    end
    subgraph BUILD["2 · Build"]
        direction LR
        b1["ticket writer"] --> b2{{"tickets: you approve, or itself<br/>when Covers = contract IDs"}}
        b2 --> b3["parallel workers in worktrees<br/>heavy worker from round 2"]
        b3 --> b4["integrate.sh: patch guard,<br/>lint, tests"]
    end
    subgraph JUDGE["3 · Judge"]
        direction LR
        j1["fresh reviewers, other family,<br/>the mission's whole diff"] --> j2["validator holds the instrument"]
        j2 --> j3["evidence or UNVERIFIED<br/>rounds from history"]
    end
    subgraph HEALTH["4 · Code health"]
        direction LR
        h1["ratchet: never worse"] --> h2["code steward vs quality bar<br/>explains every file"]
    end
    subgraph SHIP["5 · Ship"]
        direction LR
        s1["metrics: rounds, cost"] --> s2(["mr.sh: MR, or a draft PR"])
        s2 --> s3["retro"]
    end
    DEFINE --> BUILD --> JUDGE --> HEALTH --> SHIP

    subgraph ALWAYS["Throughout"]
        direction LR
        a1["Safety: command guard,<br/>patch guard, irreversible never defaults"]
        a2["People: decisions.tsv,<br/>asked only when nothing else runs,<br/>the merge stays yours"]
        a3["Enforce: gate.sh G1–G5 in CI,<br/>model families, skills pinned v1.3.1"]
        a4["Small changes: fix lane,<br/>one light reviewer"]
        a1 ~~~ a2 ~~~ a3 ~~~ a4
    end
    SHIP ~~~ ALWAYS

    classDef gate fill:#fde68a,stroke:#b45309,color:#111
    classDef ship fill:#bbf7d0,stroke:#15803d,color:#111
    class d4,b2 gate
    class s2 ship
```

## A mission, end to end

```mermaid
flowchart TD
    J[Human: /blit-job, one line] --> M[measure.sh: the code's numbers, no model]
    M --> AR[architect: lenses, options, choice, missions]
    AR --> SC[check by script, then critic of another family]
    SC -- blocking --> AR
    SC --> AS{Human, once: /blit-approve job strategy}
    AS --> IN
    A[Or by hand: /grill-with-docs, /to-spec] --> IN[install.sh, when the spec lists npm dependencies: installed and committed, no model]
    IN --> B[contract wave: author, then critic, up to 2 rounds]
    B --> G1{G1: /blit-approve, or itself when nothing blocks or the critic's rounds are used}
    G1 -- amend --> B
    G1 --> DS[designer: program design for feature and refactor]
    DS --> G1b{G1b: /blit-approve design}
    G1b --> T[ticket writer drafts tickets]
    T --> TA{Human: /blit-approve tickets, or itself when Covers equal the contract IDs}
    TA --> G2{G2: coverage, tests configured}
    G2 --> W[build wave: up to 4 workers in parallel worktrees]
    W -- patch --> I[integrate.sh: patch guard, lint, tests, extra]
    W -- no patch --> R[recorded failed round]
    W -- DECISION NEEDED --> D[Human: /blit-decide, asked when nothing else can run]
    D --> W
    I -- red --> R
    R -- round 2+ --> W
    I -- green commit --> V[review wave: fresh reviewers, other family]
    V --> C[collect.sh: round from history, configured model]
    C -- FAIL --> W
    C -- FAIL on the process, not a round --> V
    C -- PASS all --> VAL[validate: validator runs the instrument]
    VAL --> G4{G4: proven or accepted, still fresh}
    G4 -- findings --> F[ticket writer: fix tickets]
    F --> TA
    G4 --> H[health.sh: ratchet + repo tool]
    H -- worse --> F
    H --> S[code steward: whole diff vs quality bar]
    S --> G5{G5: bar met, every file explained}
    G5 -- findings --> F
    G5 --> PR[metrics, /pr, mr.sh opens the MR or a draft PR, CI gate]
    PR --> RT[retro: pack, save; after the merge, close]
```

You type `/blit <mission>` once. The lead loops on `scripts/factory/next.sh`, which prints a `STEP:` code. Machine steps run on their own, and human steps stop the loop and notify you. A ticket that fails three rounds escalates to you; the cause is usually a wrong contract or a ticket that is too big.

**Hands off until the draft PR (D140–D142).** The contract author applies the critic's blocking findings itself, for up to 2 critic rounds. With auto-approval on (`FACTORY_AUTO_APPROVE=on` in `.factory/commands.env`, or `flag` and the spec line `**Auto-approve:** yes`), G1 approves itself when the critic's last round has nothing blocking or its rounds are used, the design when it names exactly the contract IDs, ticket approval approves itself when the tickets' Covers equal the contract IDs, and `mr.sh` opens a draft PR. Each of these is a `decisions.tsv` row by `factory (auto)`. How much still waits for you depends on the mission's criticality, which a script works out from the spec (D245): a critical one stops at the contract and the design. A ticket's question waits while other tickets can still run; you are asked only when nothing else can. The merge stays yours.

## The roles

| Agent | Does | Model guidance | Context |
|---|---|---|---|
| `factory-architect` | Turns a one-line job into a strategy: the project's shape, the lenses it needs, options with strength and trade-off, choice and missions, all from measurements (D105–D107) | Frontier, family A | fresh |
| `factory-strategy-critic` | Attacks the strategy before you read it; a blocking finding sends it back (D107) | Frontier, **family ≠ architect** | fresh |
| `factory-contract-author` | Writes or amends the validation contract from the spec | Frontier, family A | fresh |
| `factory-contract-critic` | Attacks the contract before you approve it | Frontier, **family ≠ author** | fresh |
| `factory-designer` | Writes the program design (call stacks, files, signatures, slices) after G1, for feature and refactor missions | Frontier, family A | fresh |
| `factory-ticket-writer` | Drafts sized, ordered tickets (and fix tickets from findings); you approve | Frontier, any family | fresh |
| `factory-explorer` | Maps one repo's side of a cross-service bug, or answers one question about it; read-only (D99) | Efficient | fresh |
| `factory-investigator` | Reasons from the explorers' briefs: hypotheses, questions, a reproduction ticket, where the fix belongs (D99) | Frontier | fresh |
| `factory-worker` | Implements one ticket with TDD, in its own worktree | Efficient, family C | fresh |
| `factory-worker-heavy` | Takes over a ticket from round 2 | Frontier, family ≠ judges | fresh |
| `factory-reviewer` | Reviews one integration commit; never fixes | Frontier, **family ≠ workers** | fresh |
| `factory-review-axis` | One code-review axis, dispatched by the reviewer | Same family as the reviewer | fresh |
| `factory-validator` | Runs the hidden instrument; reports findings by root cause | Frontier, **family ≠ workers** | fresh |
| `factory-code-steward` | Judges the whole mission diff against the quality bar; explains every changed file (G5) | Frontier, **family ≠ workers** | fresh |

The lead (your main Pi session) never implements, reviews or briefs in its own words. It runs scripts and passes generated workflow files by path.

## Quick start

Prerequisites: Pi **1.11.0** or later, [pi-subagents](https://github.com/nicobailon/pi-subagents) **0.90.0**, Node 18+, git, a model gateway with at least two model families.

The factory is installed **once per machine**, as a Pi package; a project keeps only its own files (D92).

```bash
# 1. Once per machine
git clone <this repo or your mirror> ~/pi-factory
pi install npm:pi-subagents@0.90.0
pi install ~/pi-factory
alias blit="$HOME/pi-factory/scripts/factory/factory.sh"   # in your shell profile
scripts/factory/install-pi-config.sh          # worktree hook that hides instrument/, concurrency

# 2. Your models, once per machine (never in a repository)
#    ~/.pi-factory/models.json: a model and thinking level per agent, an allow list, the families
#    an agent a new version brings gets a pinned model close to its role, written back here (D108)
blit models apply --user

# 3. In each project (a monorepo project: its folder), on its own branch
blit onboard                               # writes the project's own files, links the rest
blit setup                                 # finds and rehearses its test and lint commands
blit models-lint                           # MODELS: PASS (judges and workers in different families)
blit models-probe --stamp                  # every agent answers on its model, tool calls work
blit doctor
#    then commit, open an MR, and in GitLab: Settings → Merge requests → "Pipelines must succeed"
```

In Pi, from the project: trust it once (that loads the command guard), then `/subagents-models` shows the 14 `factory-*` agents, each on its own model. **Upgrading** a mirror and every project in one command: `scripts/factory/sync-mirror.sh <mirror> --projects`. Copying the factory into a repo instead (`install-into.sh`) still works; see the [cheat sheet](CHEATSHEET.md).

## Daily use

| You want to | Type |
|---|---|
| Start, on any machine or project | `blit start`: the version, the models, the key and the project, in one command (D254) |
| Give the factory a job in one line | `/blit-job <name> "<what you want>"`, then `/blit-approve <name> strategy` once; each mission gets its own stacked branch and MR |
| Start or continue a mission (or a job) | `/blit <mission>` |
| Approve the contract (G1) | `/blit-approve <mission>` |
| Approve the proposed tickets | `/blit-approve <mission> tickets` |
| Change the contract | `/blit-amend <mission> "<change>"` |
| Answer the question a worker raised | `/blit-decide <mission> <answer> "<why>"` |
| Take a piece that is too big to review, as it is | `/blit-accept-size <mission> <ticket> "<why>"` |
| Ship assertions you can't prove yet | `/blit-accept-unverified <mission> <ids\|ALL> "<why>"` |
| Stop for now | `/blit-pause <mission>` → later `/blit <mission>` |
| Make a small fix without a mission | `/blit-fix <slug> start "<what>"`, commit, `/blit-fix <slug> check` |
| See where a mission is | `blit next <mission>`, or the read-only cockpit: `blit cockpit` |
| Open the merge request | `blit mr <mission>` (title and description from `pr.md`) |
| Write the retro, privately | `/skill:mission-retro`, then after the merge `scripts/factory/retro.sh close <mission>` |
| Keep a correction as a project rule | after `retro.sh close`, edit and tick the drafts in `.scratch/<mission>/proposed-rules.md`, then `scripts/factory/retro.sh rules-accept <mission>`. For a rule a tool can check, it offers a small fix instead of a sentence |
| See where tokens and friction went | `blit tokens <mission>`, `blit frictions <mission>` |

What stays manual, what is automatic and why, the full list of commands, troubleshooting and model notes: [the cheat sheet](CHEATSHEET.md).

## Practice packs

The factory doesn't know whether you're building an API or a bot; packs tell it, as plain markdown the existing roles already read. No new role, no new script.

| Pack | What it adds |
|---|---|
| `api` | Stripe-inspired conventions: one error shape, idempotency keys, cursor pagination, request IDs, additive changes; **Public** items for third-party APIs (versioning, signed webhooks) |
| `batch` | Exit codes, counts that add up, safe re-runs, caps, dry-run, no overlap, stop on upstream failure |

A pack is a shape (how the software runs and fails), not a label: a batch bot is `batch`. New packs (`front-end`, `llm-app`) are written from the first mission that needs them.

`install-into.sh <repo> --pack api`. Each pack is a checklist for the contract critic (G1) and `QB-` items for the code steward (G5); both are yours to edit once installed. **On a blank page, install the pack:** conventions are cheapest before the first line. **On existing code, prune it first:** consistency with what's there beats any ideal. Details: [packs/README.md](packs/README.md).

## Security: three walls

An agent reads text that others wrote: code, issues, test output. One injected line can steer it. So the question is what it can reach, not whether it behaves.

| Wall | How it works | What gets past it |
|---|---|---|
| **Command guard** | reads each command before it runs, and refuses the dangerous ones | a command hidden in a script the agent wrote |
| **Sandbox** (new, `FACTORY_SANDBOX=srt`, macOS and Linux) | the operating system refuses, whatever the command looks like | what it leaves open: see below |
| **Patch guard, then your review** | checks each change before it lands | a harmful change that looks right |

With the sandbox on, a mission has two closed rooms. The second matters as much as the first: the factory runs tests that an agent wrote.

| | Agents | The project's lint and tests |
|---|---|---|
| Network | the model gateway only | none |
| Your home folder: SSH keys, forge login | closed | closed |
| Model key | readable | removed |
| Can write in | the project and its worktrees | the project, but not `.git` |
| The factory's settings, git's config and hooks | read-only | read-only |

To turn it on, install the sandbox once per machine:

```bash
npm install -g @anthropic-ai/sandbox-runtime@0.0.84
```

Linux also needs `bubblewrap`, `socat` and `ripgrep` from its packages, and the right to make user namespaces. Ubuntu 24.04 and later refuse it until an administrator allows it. So does a container: with Docker, `--security-opt seccomp=unconfined --security-opt systempaths=unconfined` is enough, without `--privileged` or root (D255).

Then put `FACTORY_SANDBOX=srt` in the project's `.factory/commands.env`. If it can't start, nothing runs: the factory never goes on without it. Run missions with `blit run <mission>` from a terminal: `/blit` refuses while the sandbox is on, because its agents would run outside (D263). `tests/sandbox.test.sh` attacks it, and runs each attack without the sandbox too, to show that the attack works. On ldap-gym it added 0.2 to 0.7 seconds to each check, and a full mission cost no more with it.

**Still open:** the light lane's reviewer runs outside the sandbox. Agents can read the model key and, on macOS, reach the ports of your machine. They can change `node_modules`, so run `npm ci` before you run a mission's code yourself. Your commit and push hooks don't run in a sandboxed mission. [The cheat sheet](CHEATSHEET.md#9-safety-what-agents-can-never-do) has the full list, D252 the reasons.

## What it guarantees, and what it doesn't

**Guaranteed by scripts and CI** (not by a model's goodwill):

- No integration without lint and tests; reviewers only see green, committed code.
- A mission with a done condition (`## Done when`) can't merge until its commands pass on the current code, run by `verify.sh`, not judged by a model.
- A verdict counts only if `collect.sh` recorded it. Rounds come from history, and the model is the configured one.
- Every behavior assertion is proven, or explicitly accepted as unverified by a named human on a date.
- A judge never shares a model family with what it judges.
- Changing behavior without a mission, or weakening the instrument without an amendment, fails the MR.
- A mission can't make measured code health worse (ratchet), and can't merge until a steward from another family has judged it against the quality bar and explained every changed file.
- No worker patch lands if it touches the instrument, the factory, CI or hooks, deletes or skips a test, silences a check, or adds something that looks like a secret.
- Pinned skills can't drift or be shadowed.
- In a refactor mission, the frozen tests and frozen paths can't change; in a bugfix or feature mission, a new test must fail on the code before the change (test on base), and in a maintenance one it must pass on today's code.
- A verdict the gate can't parse is sent back and the step runs again, never read as a failure; the main checkout is never checkpointed on a detached HEAD.
- No agent runs unguarded, including the benchmark's; agents' commands run with credential-like variables removed from their environment.

**Not guaranteed (yet):**

- **A green gate judged by a model can still be wrong.** In mission 6, four model judges passed "the public surface is unchanged" while an inferred return type had changed it; a mechanical diff of the declarations caught it after validation. A mission's done condition is now a command `verify.sh` runs; put the API report check and the mutation threshold there (the architect does).
- **The wall is firmer, not absolute.** Workers' worktrees don't contain `instrument/`, and the command guard blocks routes to it (git show, git log, reads). A separate repo is the hard version.
- **Behavior evidence needs a harness.** Without one, G4 passes only on human acceptance, and the MR shows it under Known limits.
- **The command guard is a deny-list, and it loads only in a trusted project.** It stops the known dangerous commands, not every possible one; the patch guard and CI stand behind it. The [sandbox](#security-three-walls) closes most of that gap, but it is off by default and on macOS only.
- **The steward is a model.** The ratchet and the "explain every file" check are mechanical; the judgement on clarity is not. Two families and evidence per item limit the risk; your review of the MR stays.
- **The lead is the most expensive agent.** Its conversation grows for the whole mission and is resent every turn; a fresh session per step is planned (P23, section 7).
- **It is built for one person, on a laptop or a cloud workspace, under a shared request quota.** Concurrency defaults are conservative.

## Repository layout

```
.pi/agents/factory/        14 factory agents (model + thinking in frontmatter; your models override them per machine)
.pi/extensions/            factory-guard.ts: the command guard
.pi/prompts/               /blit, /blit-job, /blit-approve|decide|amend|accept-unverified|accept-size|pause|fix|light
.pi/skills/                mattpocock/skills v1.3.1 (pinned) + contract, contract-critic, verify-behavior, ticket-writer, code-steward, mission-retro, deep-prompt, repository-retrospective
.pi/settings.json          builtins off, model scope, retry for shared quotas
.factory/                  briefs, skills pin, model families, commands.env, behavior-paths, VERSION
scripts/factory/           the factory: next, workflow, brief, integrate, collect, gate, human, fix, mr, bench, archive, tokens, frictions, retro, learn, …
templates/gitlab/          CI jobs to include in a project
instrument/scenarios/      behavior cases, hidden from workers (example)
packs/                     practice packs: api, batch (checklists + quality-bar items)
docs/                      intent, design guide, ADR, ladder, case study, retros, roadmap, proposals, agent formats, quality bar
tests/                     an end-to-end mission without models (about 330 checks, plain and monorepo), guard rule tests
```

## Roadmap

| Release | Theme |
|---|---|
| v1.0 | Records that can't overstate; humans in one word; fix lane |
| v1.1 | Code health (G5: ratchet + code steward), command and patch guards, ticket writer, practice packs |
| v1.2–v1.3 | Monorepo projects, child-pipeline CI, a models profile per machine |
| **v1.4** (release candidates) | Installed once per machine, program design, context repos and investigation, the run archive and the benchmark, setup by rehearsal, merge requests in one command, token measurement, private retros and `learn`, paired benchmark, verdict and git-state fixes, friction and post-merge review |
| next | [P23](docs/proposals/P23-gates-that-cannot-be-fooled.md): the human's checks as commands (`blit prepare`, `blit verify`), canary releases, assertions checked by scripts, gate recall on seeded faults |

Earlier items and their status: [docs/ROADMAP.md](docs/ROADMAP.md). Larger changes, each with its evidence: [docs/proposals](docs/proposals/README.md).

## Contributing and releases

Conventional Commits, `develop` is the default branch, `main` carries releases, versions and the changelog come from [semantic-release](https://semantic-release.gitbook.io). See [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).

## Licence

[MIT](LICENSE). The vendored mattpocock/skills keep their own MIT licence (`.factory/skills-pin/`).

## Credits

- [mattpocock/skills](https://github.com/mattpocock/skills) v1.3.1 (MIT), vendored and pinned in `.pi/skills/`, license in `.factory/skills-pin/`. The only skill foundation.
- [pi-subagents](https://github.com/nicobailon/pi-subagents) for orchestration, and [Pi](https://github.com/badlogic/pi-mono).
- Ideas borrowed (not installed) from Factory's *Missions*, Addy Osmani's agent-skills, pstack and ECC; see [docs/ROADMAP.md](docs/ROADMAP.md).
- Boris Cherny's *Steps of AI Adoption* for the ladder.
