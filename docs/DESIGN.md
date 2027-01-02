# How the factory works, and why

This is the readable version of the design: one page per idea, what it does and the reason behind it. The [ADR](adr/ADR-001-agentic-factory.md) holds every decision in order (D1–D72) with its history; this guide groups them by concept and links back. For what to type, see the [cheat sheet](../CHEATSHEET.md).

---

## 1. The problem it solves

*What it is for, and how the gain is measured: [INTENT.md](INTENT.md).*

Agents write code fast. What they don't do on their own is **know when they're done, judge themselves honestly, keep the codebase healthy, or stay out of trouble**. A single agent session that plans, builds, reviews and reports will happily approve its own work, invent a model name in its verdict, and declare victory on a feature nobody specified.

The factory turns that into a loop you can trust without reading every line:

1. **You decide what "done" means** before any code exists.
2. **Different agents build, judge and validate**, each starting fresh, with judges from another model family.
3. **Scripts, not models, decide what happens next** and keep the record.
4. **CI enforces the gates** on every merge request.

Two constraints shape everything: it runs **from one laptop** under a **shared, small request quota**, and it must stay **lean and understandable**: shell scripts, markdown and files in git, no service to operate.

## 2. Five principles

| Principle | Why |
|---|---|
| **Fresh context per role** (D2, D30, D32) | A subagent only knows what its brief says. If the lead summarizes its own reasoning into the brief, its bias travels with it. Briefs are generated from file paths, never written by the lead, and the gate checks their ID. |
| **The contract before the code** (D4–D7) | Without a written definition of done, every later step converges confidently on whatever the first agent assumed. A critic attacks the contract and a human approves it, so the most important artifact gets the most scrutiny. |
| **Judges report, never fix** (D12) | A reviewer that fixes what it finds becomes a builder whose work nobody reviews. Findings become tickets; a wrong assertion becomes an amendment. |
| **State in files, committed** (D3, D46) | A conversation is lost when a session crashes or a context fills up. Files survive, any session can pick up, and git is the audit trail. |
| **Judges from another model family** (D13, D31) | A model shares blind spots with itself and its relatives. The critic is never the author's family, reviewers and the steward are never the workers', and a lint enforces it in CI. |

## 3. The loop: scripts decide, the lead relays

```
/blit <feature> → next.sh prints STEP: <code> → the lead acts → repeat
```

`next.sh` reads the mission's files and prints one step. Machine steps (`contract`, `build`, `review`, `validate`, `health`, `steward`…) run a script or a generated workflow; human steps (`approve`, `decide`, `approve-tickets`, `unverified`, `pr`…) stop the loop and notify you.

**Why:** a model choosing the next step drifts, skips, or loops (mission 1's lead once repeated "20.20.20…" until stopped). A state machine over files is deterministic, testable without a model (`tests/factory.test.sh` plays a whole mission), and the lead's only job is to relay: run what the script says, pass workflow files by path, stop for humans (D33).

## 4. Defining done

| Step | What happens | Why |
|---|---|---|
| Spec | You grill the idea and write `spec.md` | The spec decides what value is; a model guessing it optimizes the wrong thing. |
| Contract | An author writes `VAL-AREA-NNN` assertions (Given / When / Then) | Checkable statements, not prose, so every later judge checks the same thing. |
| Critique | A critic from another family attacks it, with a domain checklist | Mission 1's critic caught a missing cap and a contradictory assertion before any code. |
| Approval | `/blit-approve` writes a dated line | The definition of done is yours; a one-word command keeps it cheap without making it implicit (D43). |
| Amendment | `/blit-amend "<change>"` removes approval and reruns author + critic | Contracts are wrong sometimes; the fix goes through the same scrutiny, never a quiet edit (D7). |

## 5. Building

**Tickets** (D52) are drafted by the ticket writer from the approved contract, each with `## Covers` (the assertions it makes true) and an honest `**Size:**`; you approve them in one word. *Why:* in mission 1, tickets written by hand needed fixing by hand, and approving a plan is cheaper than writing it. `coverage.sh` (G2) then checks every assertion is covered.

**Workers** build one ticket each, in parallel, each in its own git worktree, with TDD (D16, D35). *Why:* isolation lets tickets run side by side without stepping on each other, and a failed ticket can be thrown away.

**The wall** (D21): behavior test cases live in `instrument/`, which worker worktrees don't contain, and the command guard blocks routes to it. *Why:* once a builder can see the exact sample it's judged on, the sample becomes the target.

**Escalation by model** (D24, D52): a ticket that failed twice, or is marked `Size: L`, goes to the heavy (frontier) worker. *Why:* efficient models for the common case, expensive ones only where evidence says they're needed.

**Integration** (D34, D44, D51): `integrate.sh` applies the worker's patch only after the patch guard passes, then runs lint, tests and your extra check, and commits only if everything is green. Otherwise the failure is recorded as a round. *Why:* reviewers then only spend effort on code that already works, and no integration happens without tests.

## 6. Judging

**Reviewers** check each integrated ticket against its assertions, in a fresh context, on another family (D2, D13). **The validator** runs the hidden instrument against the whole feature and reports findings clustered by root cause, never case contents (D14, D25).

**Records the factory can't overstate** (D38–D40):

| Mechanism | Why |
|---|---|
| Rounds come from verdict history (`<stem>.rN.md`), written by `collect.sh` | Mission 1 showed "round 1" after two failures, and metrics claimed 100% first-pass. An agent shouldn't count its own attempts. |
| The model in a verdict is the configured one | Models guess who they are; every mission 1 verdict named a model that wasn't in use. |
| A run without a patch, a red integration, a blocked patch: each is a recorded round | Otherwise escalation needed a hand-written verdict. |
| Every assertion is `PASS — evidence`, `FAIL`, or `UNVERIFIED — why` | Mission 1 reported every behavior assertion as passed with no harness. Unverified behavior now needs a named human's acceptance and shows up as a Known limit in the MR. |

## 7. Code health: the codebase is the fuel (G5)

The codebase is what the team uses to bring value to customers, so every mission must leave it **safe, understandable by any human, battle-tested and predictable** (D49, D50).

1. **Measured first:** `health.sh` compares duplication, large files, deep nesting, debt markers and skipped tests to a committed baseline, and runs your own tool. A mission may improve the numbers, never make them worse.
2. **Then judged:** the code steward reads the **whole mission diff** against `docs/agents/quality-bar.md` (the `QB-` items), with evidence per item, and explains every changed file in three sentences. The gate fails on a file it couldn't explain.

**Why both:** per-ticket reviews see small diffs, and erosion happens across them: the same logic three times, a clever abstraction, an untested failure path. Measurement catches what is countable without spending a request. Judgement catches what isn't, against a bar written down rather than everyone's opinion. A ratchet improves a codebase without a big-bang cleanup: old debt isn't the mission's fault, but no mission may add to it. And a file a fresh model can't explain is a file a newcomer won't understand.

## 8. Humans: few decisions, never watching

| Mechanism | Why |
|---|---|
| One-word gates: approve, decide, amend, accept-unverified, approve tickets (D43) | Approvals typed by hand into files got skipped or mangled; a command writes the line, logs it, checkpoints. |
| A mission's code is planned in pieces a person can review, 400 changed lines at most with tests, and measured again once built (`pieces.sh`, D256) | Four of 33 missions ended in a change over 400 lines, and nothing said so before the end. A person who can't read a change approves it unread. |
| The contract converges without you: the author applies the critic's blocking findings, 2 critic rounds at most; a dependency mission installs and commits first (D140) | In four measured missions each critic round stopped at G1 until a person typed `/blit-amend`, and a person ran every dependency install by hand (D124). |
| Gates approve themselves when clean, per project (`FACTORY_AUTO_APPROVE`): G1 when the critic's last round has no blocking finding or its rounds are used, the design when it names exactly the contract IDs (D243), tickets when their Covers equal the contract IDs; the PR opens as a draft; each approval is a `decisions.tsv` row by `factory (auto)` (D141) | About 44 of 50 measured hours were the mission waiting for a person, mostly at approvals whose outcome the record already showed. The draft PR keeps the merge with you. |
| What a flagged mission still asks depends on its criticality: low, normal or high, from its intent, the paths it names and what it breaks for callers (D245) | One switch for every mission either asked about small fixes or let a risky contract through unread. |
| One way to ask: any agent ends with `DECISION NEEDED:`; a ticket's question is held while other work can run, and asked only when nothing else can (D142) | Agents that asked the supervisor inside a workflow got "Supervisor unavailable" (5 of 8 retros), and one ticket's question stopped the whole mission. |
| `decisions.tsv`, read by every role (D43) | In mission 1, decisions lived only in chat; agents now read your answers and they win over agent judgement. |
| Irreversible choices never default (D47) | A worker timed out on a question and picked the option the spec had ruled out. Deletes, secrets, production behavior and the contract now stop the mission until you answer. |
| Notifications on every human step, pause and resume (D45) | Long waves were watched by hand; a VPN cut or a full context forced restarts from memory. |
| The reviewer judges the mission's diff from the mission base; a FAIL the reviewer marks `**Cause:** process` is not a build round and goes back to review (D142) | A reviewer failed a file a later round had edited, and a review that couldn't finish cost a ticket one of its three rounds (6 of 8 retros). |
| A mission stops for you at its cost cap, between waves (`FACTORY_MAX_COST`, D248) | Nothing stopped one mission for its cost: the step limit counts steps, and the day's cap (D207) holds back only new queued runs. |
| Agents and the project's commands can run in a sandbox (`FACTORY_SANDBOX=srt`, D252, D255) | The guard reads command lines, and a script an agent writes gets past it (D101). The operating system does not read: it refuses. |
| With the sandbox on, the guard refuses a mission wave started outside it (D263) | `/blit` started its agents outside while the pre-flight said they were inside. `blit run` starts them in it. |
| Pre-flight and automatic checkpoints (D46) | A dropped VPN produced seven errors instead of one message; checkpoints were typed about ten times per mission. |

The full table of what is manual, what is automatic and why is in [the cheat sheet §1](../CHEATSHEET.md#1-who-does-what-manual-automatic-and-why).

## 9. Safety: agents can't do harm

Agents have bash on your laptop, with your identity. "Please don't" in a prompt is not a control. There are two guards (D51), and a sandbox you can turn on (D252):

- **Command guard** (live): a Pi extension blocks dangerous tool calls by the lead and every agent: pushes and history rewrites, `--no-verify`, `sudo`, recursive deletes of `/ ~ .. .git`, cluster/cloud/secret-store changes, uploads and remote shells, credential reads (home folder, `.env`, secrets mounted in a container), publishing, merging, writes to the factory/CI/hooks, routes to the instrument. A blocked agent stops and asks; it never looks for another way.
- **Patch guard** (deterministic): every worker patch is checked before integration. No changes to the instrument, the factory, CI or hooks; no deleted, skipped or focused tests; no silenced checks; no secrets. A block is a recorded round.
- **Sandbox** (`FACTORY_SANDBOX=srt`, macOS and Linux, off by default): the operating system refuses the network, the home folder and writes to the factory's own files, whatever the command looks like. It holds the agents, and also the tests they wrote, which the factory runs itself.

**Why two:** the live guard prevents harm before it happens but depends on Pi loading the extension. The patch guard can't be skipped and holds even if the extension doesn't load. **What they are not:** a sandbox. A deny-list stops known dangerous commands, not every possible one, which is why the sandbox exists. Step 3 also needs it on Linux, short-lived credentials and a kill switch; the options and the plan are in the [sandboxing study](research/agent-sandboxing.md), refreshed quarterly.

## 10. Agnostic machinery, owned content

The factory builds and maintains bots, APIs, front ends and batch jobs, in any language. Nothing domain-specific lives in its scripts or roles (D54). What it knows about *your* work comes from files you own:

| File | Holds | Read by |
|---|---|---|
| `AGENTS.md` | your company's engineering taste, for everything; the factory only adds a pointer (D64) | every agent |
| `docs/agents/factory.md` | the rules every factory role shares; owned by the factory, replaced on upgrade (D64) | every factory role, through its brief |
| `docs/agents/quality-bar.md` | the code health bar | the steward (G5) |
| `packs/<name>/` → `contract-checklist-<name>.md`, `quality-bar-<name>.md` | practices for a shape of software (`api`, `batch`) | the contract author and critic (G1), the steward (G5) |

**Why content, not code:** a factory that knows "APIs" in its scripts is neither agnostic nor lean. Markdown read by the existing roles adds knowledge without adding machinery, and you can read, edit and prune it. Install a pack on a blank page, where conventions cost nothing (the `api` pack is Stripe-inspired). On existing code, prune it first: consistency with what's there beats any ideal, and the steward judges the diff, never the past.

**Why shapes, from missions:** a pack captures how a kind of software runs, fails and is proven done, so "bot" is not a pack: a batch bot is `batch`, a chat bot would be `llm-app`. Each pack is written from the first real mission that needs it, because a checklist written from imagination is thin, and a thin pack looks covered and isn't. That is why the conversational `bot` checklist was dropped before 1.1.0.

## 11. Enforcement: gates nobody can skip silently

| Mechanism | Why |
|---|---|
| CI runs the gates on every MR (`gate.sh`, D9) | A gate run only on the laptop is advisory; "Pipelines must succeed" makes it real. A `factory:bypass` label exists, visible and counted. |
| Lanes from `behavior-paths` (D11) | Changing behavior requires a mission; small non-behavior changes take the light lane. The size of the process follows the risk of the change. |
| Fix lane with blast radius (D41) | A three-line fix shouldn't cost a mission, nor bypass every gate. It gets checks, the patch guard and one fresh reviewer. |
| Behavior verdicts stale only on behavior paths; G5 only on source files (D42) | Re-validating after a README edit wastes scarce requests. |
| Install through its own MR (D48) | Tooling hid the feature in mission 1's MR (193 files). |
| Models set once per machine (D55) | Re-entering nine models per repo is error-prone busywork, and the rules (families, scope) don't change between repos. |
| Gates in a child pipeline (D57) | A gate that never starts, or whose failure doesn't block, is worse than none: it looks enforced. Child pipelines need the MR passed down and `strategy: depend`. |
| A provider error is not a round (D58) | Escalation measures the code, not the gateway. A 429 that counts as a round escalates tickets nobody wrote; pausing keeps the rounds for real failures. |
| A check's own changes never land, and a red patch goes back path by path (D262) | The patch guard reads the patch, not what a test run writes afterwards. A reversed patch can fail after a 3-way apply and leave the change behind. |
| Probe the gateway, not only the config (D59) | A config can be valid and still fail on the gateway: refused model, thinking level, message order, quota. Two small requests per model find it in seconds, before a wave spends rounds. |
| The worktree is the patch of last resort (D60) | A run that changed files must never count as "no patch". When the wave returns no path, `integrate.sh` rebuilds the patch from the worker's worktree instead of trusting the lead to look for it. |
| A contract can freeze paths (D61) | A maintenance mission must not change the code it describes. Prose didn't stop a worker; the patch guard does, before anything is applied. Tests next to the code stay allowed. |
| Lint fails only on new errors (D62) | Legacy code fails the team lint, and a worker that can't pass it ends up silencing checks. A baseline of today's errors keeps the bar where it is without asking anyone to fix what the mission must not touch. |
| A refused key pauses, is renewed, and is no round (D253) | A key that changes every day ended runs mid-mission, and each counted as a worker's failure. |
| One command from login to a project ready to work (D254) | A new person had about ten steps to do in order, and each project had its own. |
| A run killed during an integration is recovered by the next one (D251) | The commit and its record are two steps. A crash between them made the factory build the same ticket again and stop. |
| A ticket is reset by a script (D63) | A ticket's state lives in three places; a reset that misses one rebuilds at the wrong round. |
| AGENTS.md stays yours (D64) | It is in every agent's context, so each line is paid on every call; the factory's rules live in `docs/agents/factory.md` and the briefs name it. |
| Dependencies in every worktree (D65) | A worker that can't run the tests can't check its work, and asks a question at 1 a.m. that a link answers. |
| Workers self-check (D66) | A failed integration costs a whole round; the same failure seen by the worker costs a few turns. The ticket and commit go last in the brief so workers share a cached prompt prefix. |
| Right mission, right branch (D67) | A typo or another agent's branch switch should stop the run before it spends anything. |
| Human text never goes through the shell (D68) | Backticks in an answer ran as commands. A quoted heredoc keeps any text as text. |
| A format slip is not a round (D69) | Escalation measures the code, not the reviewer's formatting. |
| Settled questions answered by a script (D70) | The human's time goes to real decisions. Only exact rules and earlier answers, never production, data, secrets or the contract; every auto-answer is logged and counted. |
| The lead starts agents only from workflow files (D71) | A model told to pass a file path still improvises; a guard that refuses anything else turns a confusing crash into a clear block. |
| Waves run up to 2 h; a timeout is salvaged (D72) | A strong model thinking hard is slow; 30 minutes cut it off mid-work. The worktree still holds the work, so integrating it costs nothing. |
| Self-check saves a draft patch (D73) | A worktree can be removed before anyone salvages it. Saving the change at every self-check means a timeout loses at most the work since the last check. |
| Only the `STEP:` line moves the lead (D74) | A table of statuses invites interpretation; one machine-readable line doesn't. |
| Reviewers dispatch axes, fixes can ask (D75) | A guard that refuses the one call a brief asks for turns every review into a question for the human. |
| A correction a tool can check becomes a check, not a sentence (D266) | A sentence in `AGENTS.md` can be missed, and every agent pays to read it. `rules-accept` offers a fix for the check; the person starts it. |
| The fix lane limits added lines (D76) | Deleting duplication is the safest change; counting it as risk blocks the wrong thing. |
| Every run records its model (D77) | Models change mid-mission; metrics have to say which model did the work, not only which judged it. |
| The worker's check is recorded, then enforced (D78) | A hand-over without a passing self-check costs a whole round; first make it visible, then make it impossible. |
| Each model probed on its own provider (D79) | Two machines, two keys, two model lists: a probe that knows one gateway passes while the other refuses. |
| A monorepo folder is its own project (D56) | Many teams keep each domain in a folder with its own CI. Installing at the root would impose the factory on every team; scoping every diff, patch, gate and CI job to the folder keeps the pilot to your project, and the guards prove nothing leaks to a sibling. |
| Skills pinned by checksum (D36), models linted (D31) | "Use version X" and "judges on another family" must be checkable, not conventions. |

## 12. What it deliberately doesn't do

| Not this | Why |
|---|---|
| A second skill collection or router | Same-job skills override each other silently. mattpocock/skills v1.3.1 is the only foundation; ideas from elsewhere are borrowed as content. |
| An orchestration service or graph engine | Files, git and a state machine in bash are enough for one laptop, and anyone can read them. |
| Pi Durable, for now | A framework for durable agent applications: a second architecture on an experimental API. It's the candidate for an unattended Step 3 runner, with these scripts staying the brain (roadmap X13). |
| Token optimizations | The bottleneck is requests per window, not tokens. |
| Hosted bots and apps | Code and history would leave your environment. |

## Where to go next

- What to type: [CHEATSHEET.md](../CHEATSHEET.md)
- Every decision, in order, with its history: [ADR-001](adr/ADR-001-agentic-factory.md)
- Where this stands on the adoption ladder: [LADDER.md](LADDER.md)
- The mission that shaped v1.0 and v1.1: [case study](case-studies/mission-01.md), [retro](retros/mission-01.md)
- What's next: [ROADMAP.md](ROADMAP.md)
