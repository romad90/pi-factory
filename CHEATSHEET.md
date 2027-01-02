# Blit cheat sheet

Everything you type, in the order you'll need it. Why the factory works this way: [DESIGN.md](docs/DESIGN.md); every decision in order: [ADR-001](docs/adr/ADR-001-agentic-factory.md).

> **The one rule:** drive missions with `/blit …` commands in Pi. Don't run `!scripts/...` by hand mid-mission and don't commit mission files yourself. The scripts commit their own state, and the lead relays.

**The old names still work.** `/factory` and every `/factory-…` command run the same text as `/blit` and `/blit-…`, and a `factory` alias on your machine needs no change. Folders, settings and agents keep the name factory: `.factory/`, `FACTORY_*`, `~/.pi-factory` (D265).

---

## 1. Who does what: manual, automatic, and why

You keep the decisions that define value and risk; the factory does everything that can be checked or repeated.

| Step | Who | Why it is that way |
|---|---|---|
| Grill the idea, write the spec (`/grill-with-docs`, `/to-spec`) | **You** | The spec decides what value is. A model guessing it would optimize the wrong thing. |
| Write the validation contract | Factory (author agent) | Mechanical translation of the spec into checkable assertions. |
| Attack the contract | Factory (critic, another family) | A second model family finds what the author can't see in its own work. |
| **Approve the contract (G1)** | **You, one word** | The definition of done is the highest-leverage artifact; a human owns it. |
| Write the program design: call stacks, files, signatures, slices (feature, refactor) | Factory (designer) | The model drafts the shape of the code in minutes; arguing with it costs ten. |
| **Approve the design (G1b)**, ideally with the MR's reviewer | **You, one word** | Every decision taken here is one the reviewer would otherwise make in code review, when changing it costs most (D94, D95). |
| Write the tickets, as vertical slices | Factory (ticket writer) | Sizing and ordering is repeatable work; each ticket runs end to end. |
| **Approve the tickets** | **You, one word** | Cheap to check, expensive to get wrong: a bad split costs rounds. |
| Coverage check (G2), tests configured | Factory (script) | Pure bookkeeping. |
| Build, integrate (lint, tests, extra check, patch guard) | Factory (workers + scripts) | Deterministic gates never get tired. |
| Code review per ticket (G3) | Factory (reviewer, another family) | Fresh eyes on every change, no bias from the builder. |
| **Answer a question a worker raised** | **You, one word** | Irreversible choices (deletes, secrets, production, the contract) never default. |
| Behavior validation (G4) | Factory (validator, holds the instrument) | Workers never see the tests they're judged by. |
| **Ship an assertion you can't prove yet** | **You** | Only a named human, on a date, accepts a known limit. |
| Fix tickets from findings (behavior or health) | Factory (ticket writer), **you approve** | One root cause, one ticket; your approval keeps the scope honest. |
| Code health (G5): ratchet, then steward | Factory (script, then steward on another family) | The codebase is the fuel; erosion is caught before it merges. |
| Escalation after 3 failed rounds | **You** | Repeated failure means the contract or the design is wrong, which is a human call. |
| Open the MR (`/pr`), merge | **You** | You sign what ships. |
| Retro (`/skill:mission-retro`) | **You** | Learning becomes rules only on a human's word. Built from the mission's whole record; kept private. |
| Checkpoints, rounds, models in verdicts, notifications, pause/resume | Factory (scripts) | Bookkeeping a human used to do and forget. |

**Watch:** `scripts/factory/cockpit.sh`, then open http://127.0.0.1:7357: it opens on **Needs you**, one card per decision with what each answer does and the command to copy, and the header says what the factory is waiting on (D119). Then **Missions**, a board by phase (needs you, running, lead's turn, closed), each card with its runs as a strip; a mission opens on its cost, wall time, refusals and a timeline by role from the run archive, guard refusals in red (D120). At G1, **Read contract and critique** opens the gate page: the critic's findings (what would pass wrongly, the fix), each assertion as Given/When/Then with the findings that name it, the spec and your amendments, the commands at the top (D130). Click a run (or a ticket's Runs list) for the run page: what the guard refused and whether today's guard still refuses it, then the run call by call, failed and refused calls marked (D121). The page follows the browser's light or dark setting, and every control answers to Tab and Enter (D194). **Committee** (key C, for a steering committee): seven numbers per mission, sorted by a click on a heading, each with what it misleads about, and a link that saves the rows as a TSV file (D193). **Health** (key H, for the factory engineer): cost and your decisions per mission, the guard's refusals by rule judged again today (allowed today = fixed since), and the causes classified in `.git/pi-factory/learn/taxonomy.tsv` with their status (D122). Keys N L H M R Esc; read-only, D90. In a cloud IDE, open the forwarded port; if the page says the Host is not allowed, the terminal names it: set `FACTORY_COCKPIT_HOSTS` to that name (or a `.suffix`). `FACTORY_COCKPIT_BIND=0.0.0.0` only if the forwarding can't reach loopback: anyone who reaches the machine can then read the missions. **Without a lead:** `scripts/factory/run.sh <mission>` runs the same loop as `/blit` with no model for the lead, and stops at your steps (D91); run it again after you act. **One command:** `scripts/factory/mr.sh <mission>` pushes the branch and opens the MR from `/pr`'s body (`.scratch/<mission>/pr.md`), with glab, a GitLab token (`GITLAB_TOKEN`, or once per machine in `~/.pi-factory/gitlab-token`, mode 600, api scope), or push options (D86); rerun it after editing the body. A mission that ends without an MR (a private repository, merged by hand): `mr.sh <mission> --local "<why>"`; next.sh then says `closed`. With glab or a token the MR is filled completely: description, squash on, reviewer, and an "Also in this MR" section naming setup commits and the mission-record files; push options can only set the title. **Still manual, and planned:** reading red CI (roadmap F13); a drift check of spec ↔ code before `/pr` (C10).

## 2. Which lane for which problem

The goal is not more code, faster: it is the day correction and maintenance run in the background and the team spends its time elsewhere (INTENT.md in the factory repo). Each lane removes one kind of human work. Pick the lane by the problem, not by the size of the change. The read-only prompts are installed in `docs/factory/prompts/` (in the factory repo: `docs/prompts/`); proposals are in the factory repo, `docs/proposals/`.

| Problem | Lane | Start with | You get | Status |
|---|---|---|---|---|
| New behavior to build | **Feature mission** | `/grill-with-docs`, `/to-spec` (`**Intent:** feature`), `/blit <f>` | contract, tickets, tested and reviewed code, MR | available |
| Legacy code nobody dares to change | **Maintenance mission** (characterization) | spec with `**Intent:** maintenance`, `/blit <f>` | tests that pin today's behavior, bugs included; glossary and docs. `src/` is frozen (D61) | available; a lane of its own is planned (proposal P3) |
| Change the structure of code whose behavior is pinned; bring it under `AGENTS.md` | **Refactor mission** | spec with `**Intent:** refactor` and `## Frozen tests` (the characterization tests), `/blit <f>` | the same behavior, new structure, every `AGENTS.md` rule it applies cited; the frozen tests never change (D93) | available |
| A bug between services: this repo and the repos that call it or sync with it | **Investigation across services** | spec with `**Intent:** bugfix` (or `exploration`) and `## Context repos`, `/blit <f>` | read-only clones, one brief per repo, a hypothesis log, a reproduction test here, a conclusion you approve; a fix elsewhere becomes a finding for that team (D99) | available |
| A small, contained fix | **Fix lane** | `/blit-fix <slug> start "<what>"` | one reviewed commit, at most 80 lines, no behavior path touched | available |
| A change made by hand needs a second pair of eyes | **Light review** | `/blit-light <slug> <base>` | a verdict from another model family, checked by the MR gate | available |
| You don't know where a repo is weak | **Audit and gaps** (read-only) | the `audit-gaps.md` prompt, with any agent | findings with evidence, the characterization test and acceptance criteria for each, questions | prompt available; becomes the discovery phase of proposal P3 |
| Secrets or personal data could leak | **Security audit** (read-only) | gitleaks or trufflehog first, then the `security-audit.md` prompt | leaks with evidence (never the value), secrets to rotate | prompt available; scanners in the gates planned (proposal P7) |
| "Done", but does the service start? | **Launch gate** (G6) | none yet | build, boot and smoke in a sandbox before `/pr` | planned (proposal P7) |
| The code erodes slowly | **Continuous improvement** | the strategist, between missions | draft MRs for one improvement at a time, never merged by the factory | planned (proposal P5) |
| An alert in production | **Incident lane** | a labeled issue (`factory:incident`) | a test that reproduces it, a fix, a draft MR; deploying stays human | planned (proposal P6) |
| The same change across many repos | **Cross-repo** | one plan, one mission per repo | one MR per repo | planned (proposal P4) |

### The legacy chain

Legacy code is where most of the work is, and where a fix most easily breaks something else. The lanes chain in a fixed order:

```text
audit and gaps  →  you triage  →  characterization  →  refactor  →  fix missions  →  launch gate
  (read-only)      (decisions)    (freeze behavior)    (new shape,  (red, then green)  (it runs)
                                                      same tests)
```

1. **Audit and gaps** finds the problems and proves each one with `file:line`. It changes nothing.
2. **You triage.** Check three or four findings by hand, answer the questions, set aside what is intentional. Only CONFIRMED findings, or findings you checked, go further. A PROBABLE finding turned into a ticket sends workers after a problem that may not exist.
3. **Characterization** freezes today's behavior in tests, defects included. Without it, a fix can break another mode and nobody sees it.
4. **Fix missions** take the confirmed findings as spec (`/to-spec`, then the usual contract and tickets). Each fix starts with a test that fails on today's code and passes after. The characterization test that pinned the defect turns red on purpose: update it in the same MR, and say so.
5. **Launch gate** proves the fixed service still builds and starts.

The audit report is input for the spec, not a replacement for it: the contract and its approval (G1) still decide what "done" means.

## 3. Once per laptop

```bash
pi install npm:pi-subagents@0.90.0       # remove @tintinweb/pi-subagents if present
scripts/factory/install-pi-config.sh     # worktree hook (hides instrument/), concurrency
```

Under a small shared quota (about 10 requests per window), set `parallel.concurrency: 1` in `~/.pi/agent/extensions/subagent/config.json` and `FACTORY_MAX_PARALLEL=1` in `.factory/commands.env` (or exported). The retry block in `.pi/settings.json` (6 × 5 s) absorbs short 429 bursts. When the provider stops a worker anyway, the lead runs `record-no-patch.sh <mission> <ticket> --provider "<error>"`: no round is lost, the mission pauses, and `/blit <mission>` resumes it once the limit resets.

After any model change, probe the gateway once: `doctor.sh` (full) runs `models-probe.mjs --stamp`, then commit `.factory/models-probe.ok`. It needs `FACTORY_GATEWAY_URL` (OpenAI-compatible base, e.g. `https://host/v1`) in `.factory/commands.env` and the key in the variable named by `FACTORY_GATEWAY_KEY_ENV` (default `OPENAI_API_KEY`). The pre-flight refuses to start a mission whose models changed since the last probe.

## 4. Once per machine (your models)

| File | Set |
|---|---|
| `.pi/agents/factory/*.md` | `model:` and `thinking:` per agent (14 agents; a profile without `factory-architect` or `factory-strategy-critic` gives them the designer's or the contract critic's model) |
| `.pi/settings.json` | `subagents.modelScope.allow: ["<your-provider>/*"]` |
| `.factory/model-families.json` | a `{ "match": "*name*", "family": "x" }` line per model you use |

`node scripts/factory/models-lint.mjs` must print `MODELS: PASS`. It enforces: critic ≠ author family; reviewer, review-axis, validator and code steward ≠ worker families; no `fallbackModels` line (removed upstream, stops the agent from launching). It reads the model each agent really runs: its frontmatter, then `subagents.agentOverrides` in your user settings, then in the project's (D92; pi-subagents 0.87.0 applies them to `factory-*` agents).

**Set them once, reuse them everywhere.** In a repo where `MODELS: PASS`, run `node scripts/factory/models-profile.mjs capture`: it saves the models, thinking levels, scope and families to `~/.pi-factory/models.json` (outside every repo; `PI_FACTORY_MODELS` overrides the path). From then on, `install-into.sh` applies the profile to each new repo. To refresh a repo after changing the profile: `node scripts/factory/models-profile.mjs apply`, then the lint.

**Models per machine, never pulled from another one (D92).** `node scripts/factory/models-profile.mjs apply --user` writes the profile into your Pi user settings (`~/.pi/agent/settings.json`, `subagents.agentOverrides` and `modelScope`). They win over the agent files in every repo on this machine, copied or on the package, so a `git pull` can no longer bring the Mac's models to the cloud machine. A project's own `agentOverrides` still win over yours.

**Probe your models before a mission:** `node scripts/factory/models-probe.mjs --stamp`, then commit `.factory/models-probe.ok`. Each agent is probed on its own provider from Pi's `~/.pi/agent/models.json` (D79): served to your key, thinking level accepted, tool turns accepted. Run it on every machine you use: two machines can have two keys with different model lists.

**Choosing models (missions 1 and 2):**

| Role | What matters | Seen |
|---|---|---|
| Lead (your Pi session) | Follows instructions over a long session; stops when a rule says stop | gpt-oss-120b improvised and invented a report; GLM stopped and quoted the rule every time. Low thinking is enough |
| Worker | Cheap, good on routine tickets | Qwen 27B passed most tickets in one or two rounds |
| Heavy worker (round 2+, `Size: L`) | The strongest coder you have | GLM fixed in 7 minutes a ticket Qwen failed three rounds on |
| Judges (reviewer, axes, validator, steward, critic) | Another family than the workers; reliable verdict format | Gemma, all mission |

**Model notes from mission 1:**

| Symptom | Fix |
|---|---|
| 400 on `reasoning_effort` | The model accepts only some levels (e.g. `high` or none): change `thinking:` |
| 422 `extra_forbidden` on `reasoning_content` | The model rejects replayed reasoning in multi-turn runs: `thinking: off` for that agent |
| Lead repeats itself ("20.20.20…") | Esc, new session, `/blit <feature>`. Use a steady model for the lead (medium thinking is enough) |
| Verdict names a model you don't use | Harmless since v1.0: `collect.sh` writes the configured model |

## 5. Once per target repo

```bash
scripts/factory/install-into.sh "/path/to/repo" [--pack api|batch]...   # quotes matter with spaces or &
```

The target is a repo root, or **a project folder inside a monorepo**: then everything is scoped to that folder (diffs, gates, health, patches, the instrument wall), its CI jobs are named after it and run only when it changed, and nothing outside it is touched (D56). `AGENTS.md` gets a "Monorepo project" note: wherever a skill or doc says "repo root", agents read it as the project folder. After upgrading, run `scripts/factory/install-pi-config.sh` once on each machine so the worktree hook finds monorepo projects. That puts the install on its own branch, `chore/install-pi-factory-<version>`, as one commit (with today's health baseline). Merge it through its own MR before any mission. Then in the target:

1. `.factory/commands.env`: `FACTORY_TEST_CMD` (required), `FACTORY_LINT_CMD`, `FACTORY_EXTRA_CMD` (e.g. `helm lint --strict charts/x`), `FACTORY_HEALTH_CMD` (your complexity/duplication tool), `FACTORY_GATEWAY_URL` (pre-flight network check).
2. `.factory/behavior-paths`: regexes of paths that change behavior.
3. `docs/agents/quality-bar.md`: the bar G5 judges against. Sharpen it for this repo; keep the `QB-` IDs. With a pack, also prune `docs/agents/contract-checklist-<pack>.md` and `quality-bar-<pack>.md` (blank page: keep them; existing code: drop what contradicts it). Company-wide taste goes in `AGENTS.md`.
4. `.gitlab-ci.yml`: `include: [{ local: .factory/ci/factory.gitlab-ci.yml }]` (monorepo: `include` the project's own `<project>/.factory/ci/factory.gitlab-ci.yml` from the CI that runs for it; the path is printed at install). **If that CI runs as a child pipeline** (`trigger: include:` in the root CI), install with `--ci child`, and give the parent's trigger job `variables: { FACTORY_MR_TARGET: $CI_MERGE_REQUEST_TARGET_BRANCH_NAME, FACTORY_MR_LABELS: $CI_MERGE_REQUEST_LABELS }` and `strategy: depend`: without them the gates never start, or never block the MR (D57), plus **Settings → Merge requests → Pipelines must succeed**.
Rate limits: the install adds Pi's retry to `.pi/settings.json` (`"retry": { "enabled": true, "maxRetries": 6, "baseDelayMs": 5000 }`), so a 429 waits and retries instead of failing a wave. Tune it to your quota; an existing `retry` is kept.
5. In Pi, **trust the project** once, so the command guard (`.pi/extensions/factory-guard.ts`) loads. The benchmark needs it too: its agents run in worktrees of this repo, and bench refuses a case without the guard (D101).
6. `/setup-matt-pocock-skills`: choose the local markdown tracker in `.scratch/`.
7. `scripts/factory/doctor.sh` green, then in Pi: `/subagents-doctor`, `/subagents-models` (9 `factory-*` agents).

### Or: install once per machine, onboard projects (D92, opt-in)

The factory as a Pi package: agents, prompts, skills and the command guard load from it; scripts, briefs and the factory's docs reach the project as local links (untracked, in `.git/info/exclude`). A project carries only its own files (about 10), and a factory release changes no project.

```bash
git clone <pi-factory or your mirror> ~/pi-factory          # once per machine (or git pull to upgrade)
pi install ~/pi-factory                                      # Pi loads it in place
alias blit="$HOME/pi-factory/scripts/factory/factory.sh"  # in your shell profile
blit models apply --user                                  # your models, from ~/.pi-factory/models.json
scripts/factory/install-pi-config.sh                         # worktree hook (once)
```

**For a team: `blit start` (D254).** One command does the steps above and the ones below, and can be run again at any time. Put a folder `pi-factory-team` next to the factory in your internal repo:

| File | Holds |
|---|---|
| `start.env` | `FACTORY_MODE=localuser` (the mode a new person starts in) and `FACTORY_STABLE_REF=stable` (the branch the team runs) |
| `modes/<mode>.json` | the mode's models, for every factory agent (a models profile) |
| `modes/<mode>.renew.sh` | optional: a script that renews the person's own key and returns once Pi can read it. Never the key itself |

A teammate clones that repo and adds two lines to their shell profile:

```bash
alias blit="$HOME/<internal repo>/pi-factory/scripts/factory/factory.sh"
blit start --login        # the machine: version, models, key
```

In a project, `blit start` also sets the project up the first time, on a branch of its own, and the first mission's merge request brings those files to the team. `blit start <mode>` changes the mode. You move `stable` when a version has worked for you; moving it back rolls everyone back at their next start.

Pi must read the key again for each run. In its `models.json`, use `"apiKey": "!<command that prints the key>"` or the key your script writes there. A variable the script exports is lost when it ends, and a mission that runs already never sees a new one. With `FACTORY_SANDBOX=srt`, that command runs inside too: keep what it reads in `~/.pi/agent`.

Then, in each project folder (a monorepo project: its folder), on its own branch:

```bash
blit onboard              # a new project; --ci child as above
blit onboard --migrate    # a project the factory was copied into: git rm the copies, then onboard
```

It ends with **`blit setup`** (D102): the project's test, test-files and lint commands, found in its manifests and CI file, then rehearsed as a worker runs them (fresh worktree, offline, no credentials, green twice, red with a planted failing test). Read `.factory/setup.md`: the decisions first (a test runner that isn't a dependency, an install script that writes, a CI job a branch push starts), then `blit setup --write` puts the commands that passed into `.factory/commands.env` (never over a value you set), then `factory health baseline`. Run `blit setup` again after each decision, or after changing the test setup.

```bash
blit setup                # discover and rehearse; writes .factory/setup.md
blit setup --write        # and the commands that passed, into empty FACTORY_* lines
blit report               # stuck? one redacted text block to share instead of screenshots (--full for everything)
```

It writes `.factory/commands.env`, `behavior-paths`, `model-families.json`, `VERSION` (the factory version the project expects), `package-sha` (the factory commit CI runs), the CI include, `docs/agents/quality-bar.md`, a `GLOSSARY.md` stub, the `AGENTS.md` pointer and the `.pi/settings.json` subagents block, links the rest, and never commits (with `--migrate` it stages the `git rm` of the copies): review, commit, MR. In CI the factory jobs fetch the factory from `FACTORY_PACKAGE_GIT` (a CI/CD variable you set to a URL your CI may reach, e.g. your mirror; no default) at the commit in `.factory/package-sha`, check that commit, then link it; models stay per machine, checked by each pre-flight. `onboard` writes `package-sha` from your factory checkout: commit it with the rest. **Upgrade:** `git pull` in `~/pi-factory`, then `blit onboard` in each project when you want it to move up (bumps `.factory/VERSION` and the CI include, and appends to `.factory/commands.env` any setting added since, commented, D143; its own MR). The pre-flight refuses an installed factory older than the project expects, and checks the links (`blit link` repairs them). `blit version` shows both; `factory <script>` runs any factory script (`blit next <mission>`, `blit mr <mission>`).

## 5b. A job: one line, the factory plans (D105)

```text
/blit-job tidy-api "make the api modules easy to change"
```

The factory measures the code (`measure.sh`: what kind of software it is from its manifests, the practice packs installed, tests, history, per-file nesting, churn, importers, mutation score from the last report in `reports/mutation/mutation.json`, the public API report, and risks found by pattern: certificate checks off, calls without timeouts, empty catch blocks). Then a fresh architect writes `.scratch/<job>/strategy.md`: what the numbers say, the lenses it used and why, two or three options with value and cost, the choice, up to four missions in order, and the decisions that belong to your team (no mission takes them). A script checks it first: every number cited is measured, every mission has a command for "done", at least two lenses with evidence, no refactor of a file under 70% mutation score (`FACTORY_PIN_THRESHOLD`) without a pinning mission first, a library refactor whose done condition checks the public API report (Hyrum's law), a fix that names its reproduction, options with a strength (a speculative one is never chosen) and a trade-off, and a TLS risk always left to your team. Then a strategy critic from another model family attacks it; a blocking finding sends it back to the architect before you see it. Read it and the critique, then:

```text
/blit-approve tidy-api strategy
```

Each mission's `spec.md` is written from it; `/blit tidy-api` runs them in order, each from its contract (no grilling), **each on its own branch** `job/<job>/<mission>`: the first from the branch you started the job on, each next one from the previous mission's branch (D109). Its MR targets the previous mission's branch while that one is open, and deletes its branch when merged, so GitLab moves the next MR onto the target: merge them in order. The factory switches branches itself (never over uncommitted changes); `FACTORY_JOB_BRANCHES=0` keeps a job on one branch. Before the MR, `verify.sh <mission>` runs the commands under its `## Done when` (any spec can have that section); the MR gate requires them passing on the current code. Mutation scores need a report: run Stryker once before the job if you want them used (the architect says when they're missing).

## 6. A mission

| # | You | Factory |
|---|---|---|
| 1 | Optional, for anything bigger than a fix: `/skill:deep-prompt` → `.scratch/<f>/depth.md` (expert moves, raw material, methods, the outside check). Then `/grill-with-docs` on that file, then `/to-spec` → `.scratch/<f>/spec.md` (start with `**Intent:** feature`) | |
| 2 | `/blit <f>`, from the branch its MR goes into (no `git checkout -b`) | the mission moves to its own branch `mission/<f>` (a job's: `job/<job>/<f>`), then pre-flight, contract author, then critic |
| 3 | Read the contract + critique. `/blit-approve <f>`, or `/blit-amend <f> "<change>"`. With auto-approval on, only when the critic still blocks after its rounds | a blocking finding goes back to the author on its own, 2 critic rounds at most (`FACTORY_CONTRACT_ROUNDS`, D140); amend reruns author + critic |
| 3b | Feature or refactor: read `design.md` (with the MR's reviewer if the spec names one), then `/blit-approve <f> design`, or edit it | designer drafts it after G1 |
| 4 | | ticket writer proposes tickets, as vertical slices |
| 5 | Read `issues/` (edit, split, delete freely) and the table of pieces. A piece is what you review at once: 400 changed lines at most, tests included. Then `/blit-approve <f> tickets`. With auto-approval on, only when the tickets' Covers differ from the contract IDs or the plan has several pieces | coverage check; a plan with a piece over the limit goes back to the writer by itself, twice at most |
| 6 | | build waves, integration, reviews, validation |
| 7 | Answer when notified: `/blit-decide <f> <your answer, and why>` (any text: quotes and backticks are safe) | logged in `decisions.tsv`, read by every role. Questions a rule or an earlier answer settles never reach you: logged as `auto`. A ticket's question (`human.sh ask`, it prints `HELD`) waits in `state/<ticket>.asked` and reaches you only when nothing else can build or review (D142) |
| 8 | At `STEP: unverified`: prove it, or `/blit-accept-unverified <f> <ids\|ALL> "<why>"` | listed as Known limits |
| 9 | Approve fix tickets when behavior or health finds something | fixes built, re-validated |
| 10 | | health ratchet, then code steward (G5) |
| 11 | At `STEP: pr`: `/pr`, then `scripts/factory/mr.sh <mission>` (add `--draft` for a draft), then `/skill:mission-retro`. With auto-approval on, the lead opens a draft PR itself (`STEP: pr-draft`); you review and merge | metrics printed; retro saved to `~/.pi-factory/data/<project>/retros/` |

Keep specs to roughly 12 stories or fewer; split anything bigger into two missions.

**Hands off until the draft PR (D140, D141).** Set `FACTORY_AUTO_APPROVE` in `.factory/commands.env`: `on` for every mission, `off` for none, `flag` (the default) for missions whose spec has the line `**Auto-approve:** yes`. Each approval it makes is a `decisions.tsv` row by `factory (auto)`, so `metrics.sh` and the retro show it. A critical mission still waits for you at the contract and the design; the levels are in `docs/agents/contract-format.md` (D245). A spec that lists `npm i <name>@<version>` commands in backticks under `## Dependencies` gets them installed (install scripts off) and committed before the contract, logged as a `deps` row by `factory (auto)`.

## 7. STEP codes

| STEP | Who | Means | Do |
|---|---|---|---|
| `paused` | lead | a pause note exists | lead resumes and continues |
| `measure` | lead | a job without measurements, or the job changed | `measure.sh <job>` (no model, D105) |
| `architect` | lead | a job without a strategy, or the strategy failed its check | runs the architect (its problems go into the brief) |
| `strategy-critic` | lead | the strategy passed its check, no critique of this version yet | runs the strategy critic (another family); a blocking finding sends it back to the architect |
| `approve-strategy` | you | the strategy passed its check and its critic | read `strategy.md` and `strategy-critique.md`, `/blit-approve <job> strategy` |
| `mission` | lead | the strategy is approved | continues with the job's next mission |
| `job-done` | you | every mission of the job has its MR | merge them in order; `retro.sh close` after each |
| `grill` | you | no spec (and no job) | `/grill-with-docs`, `/to-spec`, or `/blit-job` |
| `install` | lead | the spec names npm commands under `## Dependencies`, no `deps` row yet | `install.sh <f>`: runs them with install scripts off, commits manifest and lockfile (no model, D140) |
| `context-sync` | lead | context repos not cloned, or changed in the spec | `context.sh sync <f>` (read-only clones, D99) |
| `investigate` | lead | briefs, answers, a conclusion or a reproduction ticket missing | runs the investigate wave (explorers, then the investigator) |
| `approve-conclusion` | you | the investigation concluded | `/blit-approve <f> conclusion` |
| `handoff` / `report` | you | the fix belongs elsewhere / an exploration is done | send the finding / read the report; the mission ends |
| `contract` | lead | no contract, no critique, a pending amendment, or a [blocking] finding with critic rounds left (2, D140) | runs the contract wave; the author applies the critic's blocking findings |
| `approve` | you | G1 (with auto-approval on, only when the critic still blocks with rounds left, D141) | `/blit-approve <f>` or `/blit-amend` |
| `design` | lead | feature or refactor (or `**Design:** yes`), G1 approved, no `design.md` | runs the designer |
| `approve-design` | you | G1b: `design.md` not approved | read it, `/blit-approve <f> design` |
| `decide` | you | an agent ended with `DECISION NEEDED:`; a ticket's question waits until nothing else can run (D142) | `/blit-decide` |
| `tickets` | lead | no tickets | ticket writer drafts them |
| `approve-tickets` | you | tickets or fix tickets proposed | review `issues/`, `/blit-approve <f> tickets` |
| `coverage` | you | G2: an assertion uncovered or a ticket unjustified | fix `## Covers`, or amend |
| `setup` | you | `FACTORY_TEST_CMD` empty | `blit setup --write` (D102), or fill `.factory/commands.env` yourself; commit |
| `build` | lead | tickets ready | build wave → integrate each patch |
| `too-big` | you | a piece's real code passed the review limit (400 lines, D256) and regrouping its tickets did not help | split it: `scripts/factory/reset-ticket.sh <f> <ticket> --revert "<why>"`, then cut the ticket into smaller ones; or `/blit-accept-size <f> <ticket> "<why>"` |
| `review` | lead | integrated tickets | review wave → `collect.sh` |
| `collect` | lead | a code verdict is written but not recorded as a round | `collect.sh <f>`, then `next.sh` again |
| `hand` | you | a ticket changes only paths reserved for people (CI, hooks, the factory) | make the change, commit it, then `/blit-deliver <f> <ticket> "<what you did>"` |
| `escalate` | you | 3 failed rounds | usually: split the ticket, amend the contract, or rethink the design |
| `blocked` | you | `## Blocked by` can't resolve, a misspelled mission, the checkout is on another branch, or tickets are ready and the tree has changes Pi's worktrees refuse | check for cycles; use the name it suggests; `git switch` to the branch it names; commit, remove or git-ignore the files it names |
| `validate` | lead | all tickets pass, or fixes built since a failing verdict | validator → `collect.sh` |
| `behavior-fix` | lead | behavior FAIL with findings | ticket writer drafts one fix ticket per finding |
| `behavior-stale` | lead | behavior paths changed after validation | re-validates |
| `unverified` | you | PASS left assertions or bar items unproven | prove, or accept |
| `health` | lead | no health report for the current code | `health.sh check` (no model) |
| `health-fix` | lead | ratchet or steward failed | ticket writer drafts fix tickets |
| `steward` | lead | no steward verdict for the current code | code steward → `collect.sh` |
| `verify` | lead | the spec has a `## Done when` with commands, not run on the current code | `verify.sh <f>` (no model, D106) |
| `verify-failed` | you | a done command fails | fix tickets for the failure, or amend the done condition |
| `pr` | you | all gates green | `/pr`, `mr.sh`, `/skill:mission-retro` |
| `pr-draft` | lead | all gates green, auto-approval on (D141) | `metrics.sh`, then `mr.sh <f> --draft`: a draft PR, its body from the record |
| `mr-update` | lead | the mission was amended after its MR opened (a reviewer's `/blit` comment, D222), and every gate passes again | `mr.sh <f>`: pushes the new commits to the same MR and updates its body |
| `mr-open` | the MR's reviewers | `mr.url` holds the MR's link | review it, then on GitHub `scripts/factory/merge.sh <pr>...` (or `--all`) updates each PR to the target branch, waits for the project's CI and merges it only when green (D233); elsewhere do the same by hand. Then `retro.sh close <mission>` |
| `ci-failed` | you | the MR is open and a check of the project's CI fails (read with `gh`, GitHub only) | read the failing job, fix, push; never merge it red |
| `closed` | nobody | closed without an MR: `mr.sh <mission> --local "<why>"` (a private repository, work merged by hand) | nothing |

## 8. The quality bar (G5)

The codebase is the fuel that brings value to customers, so every mission must leave it **safe, understandable by any human, battle-tested and predictable**. Two layers:

- **Tests that test something (D96):** at integration and in self-check, a ticket's new tests run alone on the code before the change. Feature and bugfix: they must fail there. Maintenance and refactor: they must pass there. A ticket opts out with `## Test on base: skip — <reason>` (a decision, logged); `FACTORY_TEST_ON_BASE=0` turns it off. One extra test run per ticket with tests.
- **A requirement map (D210), off by default:** with `FACTORY_REQUIREMENT_MAP=1` in `.factory/commands.env`, the worker saves one line per requirement of its ticket (each `Covers` id, each line under `## Acceptance`) with `map.sh`: the test that proves it and the `file:line` that satisfies it. Self-check then fails `map` on a requirement with no line, a test not in the change, or a line outside it, and the reviewer's brief carries the map. It is off because first-review passes fell from 71% to 29% of tickets while it was on; it is removed if they recover without it.
- **Cost in the PR (D211):** `mr.sh` ends the PR body with the mission's cost from the run archive, the role that cost most and the multiple of the project's median; above 2x it names the run that cost most. The `pr` notification carries the same line.
- **Measured (no model):** `health.sh check` compares duplication, large files, deep nesting, debt markers and skipped tests to `.factory/health-baseline.json`. A mission may improve them, never make them worse; deep nesting is the exception, a note the steward and you read, not a failure (D50). Your repo tool (`FACTORY_HEALTH_CMD`) must pass too. Pick its thresholds on **maximum complexity** and **duplicated-code share** first: of 41 deterministic quality metrics in a long-horizon benchmark (SlopCodeBench), those two were the ones that told good and bad code apart; most others barely moved. A justified exception: a human runs `scripts/factory/health.sh baseline` and commits it with the reason.
- **Judged:** the code steward (fresh, on another family than the workers) reads the whole mission diff against `docs/agents/quality-bar.md`. Every `QB-` item gets evidence or a label, and every changed source file gets a three-sentence explanation. A file it can't explain fails the gate: a human wouldn't understand it either.

## 9. Safety: what agents can never do

| Layer | When | What it stops |
|---|---|---|
| **Command guard** (`.pi/extensions/factory-guard.ts`) | Live, on every tool call of the lead and agents | push, force, `--no-verify`, history rewrites, `sudo`, recursive deletes of `/ ~ .. .git`, cluster/cloud/secret-store changes, uploads and remote shells, reading credentials (home folder, `.env`, secrets mounted in a container such as a Kubernetes service account token), publishing, merging, writing to the factory, CI or hooks, any route to `instrument/` from a worker |
| **Patch guard** (`patch-guard.sh`) | Every worker patch, every fix-lane change | changes to the instrument, the factory, CI or hooks; deleted, skipped or focused tests; silenced checks (`eslint-disable`, `@ts-ignore`, `noqa`, …); anything that looks like a secret; paths the contract freezes (`## Frozen paths`, or `src/` for a maintenance mission; tests there stay allowed); a line removed or rewritten in a test that was there before the mission, unless `spec.md` names the file under `## Tests to change` (D232) |
| **No secrets in the hands** (D100, D101, in the guard) | Every bash call in a factory project | the command runs with credential variables unset: the gateway key (`FACTORY_GATEWAY_KEY_ENV`), the variables Pi's `models.json` names as `apiKey`, `*_TOKEN`, `*_KEY`, `*_SECRET`, `*PASSWORD*`, `*JWT*`, `*_AUTH*`, `*CREDENTIAL*`, `*COOKIE*`, `SSH_AUTH_SOCK`, `GIT_ASKPASS`, `SSH_ASKPASS`, and any variable holding a URL with credentials. A test that needs one keeps it with `FACTORY_TOOL_ENV_KEEP` in the environment that starts Pi (never `commands.env`); the gateway and models.json keys are never kept. No agent reads `auth.json` or `models.json` in Pi's agent folder, `/proc` (beyond cpuinfo, meminfo, loadavg, version, stat) or `ps e` |
| **Approvals** (D101) | next.sh, gate.sh, workflow.sh, the cockpit | an approval line counts only with its `decisions.tsv` row from `/blit-approve`; agents can't write approval lines or `decisions.tsv` |
| **Worker off the network** (D100) | Every tool call from a worker worktree | `curl`, `wget`, package installs, `git fetch/clone/pull`, network code in `python -c`/`node -e`; writes into the shared `node_modules`/`.venv` (the main checkout's, linked in) |
| **Sandbox** (`FACTORY_SANDBOX=srt`, D252, macOS and Linux, off by default) | Pi with every agent it starts; the project's lint, tests and "Done when" | the operating system refuses, whatever the command looks like: the network (agents: the model gateway only; tests: none), the home folder, other programs' temp files, other projects' sessions, the forge's token, writes to `.factory/`, Pi's settings and login file, git's config and hooks. Tests also lose the model key and can't write in `.git`. Without srt nothing runs |
| **CI gate** | Every MR | all of G1–G5, lanes, instrument rule |

**Security model.** Assume anything inside a worker's tools is controlled by an attacker: an agent reads untrusted text all the time (repo files, issues, test output), and one injected line can steer it. So the question is what it can reach, not whether it behaves.

What holds (each rule has a test, D101):
- **The command guard** sees every tool call of the lead and the agents once Pi trusts the project. It matches each command as written, with quotes and backslashes removed, and with git's global options removed: `c''url`, `\curl` and `git -c x=y push` are caught. Network rules apply in command position only, so `grep -rn http src` passes.
- **Workers and bench agents** (`FACTORY_ROLE=worker`) get no network by rule (downloads, installs, git remotes, inline interpreter network code), no writes to the shared dependencies, nothing in `.factory/`, CI, hooks or `instrument/`.
- **Nobody pushes**, the lead included; context clones have no push URL and allow only read-only git.
- **No agent runs the forge's CLI** (`gh`, `glab`, `hub`), in any role, and none reads its credentials: git's credential helper, `~/.config/gh`, `~/.config/glab-cli`, `~/.pi-factory/*token*` (D201). The factory's scripts open and read pull requests. In a Pi session of your own in a factory project, the guard refuses your `gh` too: run it in a terminal.
- **Bash runs without credential variables.** A refused call is logged redacted. The run archive keeps only this checkout's runs, redacted the same way.
- **Approvals need the human's `decisions.tsv` row.**
- **The patch guard** re-checks every patch; MRs are opened by a person.

With the sandbox on, run missions from a terminal with `blit run <mission>`. `/blit` refuses, because agents it starts are outside the sandbox (D263).

What the sandbox leaves open:
- The light lane's reviewer (`/blit-fix`, `/blit-light`) and the lenses of `repository-retrospective` run outside it.
- Agents can read the model key, and Pi's login file.
- On macOS, the ports of this machine are open to agents and tests, the control plane's included.
- `node_modules` can be written: run `npm ci` before you run a mission's code yourself.
- Your commit and push hooks don't run in a sandboxed mission, because an agent could have changed them.
- `bench.sh`, `install.sh` and the scheduler's own git calls run outside it.
- A subscription login that expires during a mission can't be renewed inside: start Pi once outside, then run the mission again.

What doesn't hold without the sandbox:
- The forge's token stays on the machine. A script file an agent writes can still call `gh`; only an account of its own for the factory removes that (P46).
- The guard reads command lines. A command built at run time (a variable, base64, a script file the agent wrote, `$'\x63url'`) is not seen.
- The scrub is a rule-level defence, not proof against a determined injection: the harness process's own environment is readable by the same user, and a network route the rules don't name stays open.
- The lead can run `human.sh approve` itself; the decision log records who, so read it.
- Root ignores the context clones' read-only permissions.

Run the factory as a user with only the gateway key it needs, on a machine whose outbound traffic your network already filters. Factory commits are authored by `pi-factory` and committed by you: `git log --author=pi-factory` (GitLab: Repository → Commits, filter by author, or `GET /projects/:id/repository/commits?author=pi-factory`) is what the factory did.

A blocked agent stops and asks; it never looks for another way. Blocks are logged in `.pi-subagents/guard.log`, and patch-guard blocks count as failed rounds in the metrics. The guard loads only once the project is trusted in Pi; the patch guard holds either way. Working on the factory itself in Pi: start Pi with `FACTORY_GUARD=off` (maintainers only, never in a target repo).

## 10. Small changes: the fix lane

```text
/blit-fix <slug> start "<what>"   [--mission <f>]
… make the smallest change, commit it (fix(scope): …) …
/blit-fix <slug> check
```

`check` blocks anything that touches behavior paths or `instrument/`, adds more than 80 lines (`FACTORY_FIX_MAX_LINES`; removed lines are reported, not counted, D76), or fails the patch guard (skips, silenced checks, secrets, deleted tests). Otherwise it runs lint, tests and the extra check, then one fresh reviewer from another family. The verdict lands in `.scratch/light/<slug>/verdicts/code.md`, and the MR gate checks it.

**Before opening the MR** of a mission whose base moved (you merged the target branch in):

```bash
git diff --stat origin/<target> HEAD -- src/          # empty for a characterization mission: no production code changed
git diff origin/<target> HEAD -- package.json         # only test tooling (scripts.test, devDependencies)
```

If the merge left your branch's dependency versions, take the target's `package.json` and lock file and add only the test tooling (`npm pkg set scripts.test=…`, `npm install -D …`).

## 11. Commands you may run yourself

| Command | When |
|---|---|
| `scripts/factory/next.sh <f>` | where is this mission? |
| `/blit-pause <f> ["<reason>"]` | stop now and pick up later: writes `PAUSED.md`; `/blit <f>` in a new session resumes |
| `blit restore <f> [<folder>]` | the disk that ran a mission is gone: any clone of the project gets the mission back in a new worktree, from the hidden ref `blit run` pushes after each step (D202) |
| `scripts/factory/doctor.sh [--quick]` | after install or a model change / before a run |
| `blit setup [--write]` | after onboarding or a change to the test setup: commands found, rehearsed offline, written (D102) |
| `blit report [--full]` | something is wrong and you need help: one redacted text with what a diagnosis needs (D102) |
| `blit tokens <f> [--budget N] [--run-budget role=N,...]` | a provider refused a request on tokens, or a mission costs too much: each run's request sizes and the tool results that fill them (P20), and each run's whole input against its role's budget (`FACTORY_RUN_BUDGET`), with the runs that read nothing from the cache (B4) |
| `blit frictions <f>` | agents spin their wheels: failed, repeated (3+ times in a run) and guard-refused tool calls, grouped by cause across runs, read from the transcripts (P23) |
| `blit verify <f>` | the mission's done condition: runs each command in backticks under `## Done when` in its spec, records `verify.md` (D106) |
| `blit measure <job>` | a job's measurements, no model: shape, tests, churn, importers, mutation scores, risks (D105) |
| `scripts/factory/retro.sh close <f>` | after the MR is merged: the team's review comments as candidate misses for you to label, reverts of the mission's commits, escaped defects; appended to the private retro (P23); then proposes at most three project rules from what a person corrected (D198) |
| `scripts/factory/retro.sh rules-accept <f>` | copies the rules you ticked (`- [x]`) in `.scratch/<f>/proposed-rules.md` to `AGENTS.md` under `## Project rules`; edit a draft before you tick it (D198). A ticked `[lint candidate]` is not copied: the command prints the `fix.sh start` line that opens a small fix for the check, and you run it when you are ready to build it. Delete the label to keep the sentence (D266) |
| `blit learn [--raw]` | across all your projects: every saved retro and its metrics, recurring findings first, scrubbed of names (projects, missions, hosts, paths, your terms in `~/.pi-factory/scrub-terms`) so you can share it; `--raw` for your eyes only |
| `blit bench paired --a <labels> --b <labels>` | did a factory change help? The same bench cases under two arms (repeats pooled): per-case deltas, median change with a bootstrap 95% CI, McNemar on pass/fail. For factory versions, run one arm with the older briefs: `FACTORY_BRIEFS_DIR=<dir> factory bench run …` |
| `<clone>/scripts/factory/sync-mirror.sh <mirror> [--dir pi-factory] [--version vX] [--push] [--projects]` | upgrade an internal mirror from your clone of this repo: pulls the clone, exports the latest release tag into the mirror's folder (no `.git`, deleted files gone), commits; `--projects` re-onboards the projects listed in `~/.pi-factory/projects` and commits their `.factory/VERSION` and `package-sha` |
| `docker build -t pi-factory-scheduler <package>/scripts/scheduler` then `docker run -d --restart unless-stopped -p 127.0.0.1:7400:7400 -v pi-factory-scheduler:/data -e FACTORY_SCHEDULER_PASSWORD=… -e FACTORY_SCHEDULER_RUNNERS=<name>:<token> pi-factory-scheduler` | once per machine, to queue missions: the scheduler's control plane, one for every repository. Its store is on the volume (D204). Add `-e FACTORY_SCHEDULER_DAY_CAP=<dollars>` to change the day's spend cap, 25 by default (D207) |
| open `http://127.0.0.1:7400/` in a browser | the cockpit of every job, behind the password (`FACTORY_SCHEDULER_PASSWORD`). A job that waits for a person shows a triage's class and cause first, its question, what to read, and an empty answer box: the answer is typed, and it goes only after "What to read" was opened (D215, D218, D224). "Queue a mission" takes a repository, a name and a spec (D218). A merged or closed pull request ends its job within five minutes (D217). A login lasts 12 hours, or until the control plane starts again |
| `blit enqueue <spec> [--repo <url>] [--mission <name>]` | queue a mission on the control plane, with `FACTORY_SCHEDULER_PASSWORD` set. The mission is named after the spec's folder, the repository after this folder's `origin`. The same mission twice makes one job (D206). `blit run <mission>` stays for one mission with no scheduler |
| `blit intake` | one poll of the forge, with your `gh` login on GitHub and your `glab` login on any other origin, read as GitLab (D221): each open issue that a login in `.factory/approvers` labelled `factory:triage` becomes a triage job, at most `FACTORY_INTAKE_PER_HOUR` an hour (default 2). An issue whose text changed after the label is skipped, with the reason. The triage classes the issue and builds nothing; you approve the class in the cockpit or with `blit jobs answer <id> approve conclusion` (D213, D214). The next poll then says the class in a comment on the issue, in a fixed text, and removes the label (D219). For `unclear` that text asks the author for what is missing; add the label again once they answered, and the next poll queues a second triage, `triage-<n>-r2-…`, from the issue as it reads then (D223). `blit intake --every 60` polls every 60 seconds until you stop it (D216); a poll that finds nothing new prints nothing |
| `blit jobs` · `blit jobs answer <id> <words...>` | every job and its state, with the question of a job that waits for you. An answer starts with `approve`, `decide`, `amend` or `accept-unverified`, or is `go` when you acted in the worktree |
| `FACTORY_RUNNER_TOKEN=<token> blit runner [--slots N] [<clone>...]` | on a machine with the factory and the project's clone: takes queued missions from the control plane, 3 at a time by default. Each mission runs in `<clone>-<mission>`, from the hidden ref when another run pushed it (D205). One runner per clone. `FACTORY_SCHEDULER_URL` names a control plane elsewhere |
| `/blit <change>` as a comment on a mission's merge request | for a login in `.factory/approvers`: the runner reads it within five minutes, queues the job again with the change as an amendment (`human.sh amend`), and answers on the merge request in fixed words. The mission goes through its contract again, then `mr-update` pushes the new commits to the same merge request (D222) |
| `scripts/factory/gate.sh mission <f>` | the gate CI will run |
| `scripts/factory/compare.sh <f> [--at <commit>]` | the whole suite before and after the mission: `compare.md` lists only the tests whose result changed (D234). Two to four runs of the suite; it never blocks. The review and validate waves run it first when the code changed (D238); `FACTORY_COMPARE=0` turns that off |
| `scripts/factory/metrics.sh <f>` | numbers for the MR |
| `scripts/factory/metrics.sh --all` | every mission and the total: cost per MR, interventions per MR, first pass, scores (D97) |
| `scripts/factory/merge.sh [--all \| <pr>...]` | the merge train (D233), GitHub only, run by a person: one PR at a time, each merged only when its CI passes on the target branch as it is then; a red one stays open with a comment saying what failed and what was merged just before. No argument: lists the open mission PRs |
| `scripts/factory/metrics.sh <f> --committee` | seven numbers for a steering committee, as JSON: steps by a person (with the commits made by hand beside them), review runs, reviews set aside, cost by role, rework lines, hours, lines by kind (D192). `mr.sh` commits them as `committee.json` |
| `scripts/factory/metrics.sh --all --tsv` | the same seven, one row per mission, for a spreadsheet |
| `scripts/factory/archive.sh list\|export <f>` | the mission's archived runs (transcripts, briefs, guard refusals), outside the repo (D97) |
| `scripts/factory/score.sh <f> [--dimension x] [--sample n]` | a judge of another family checks archived runs for failure modes in `.factory/scoring/` (D97) |
| `scripts/factory/health.sh metrics` | today's health metrics for the repo |
| `scripts/factory/skills-pin.sh verify\|check-global` | skills drifted or shadowed? |
| `scripts/factory/reset-ticket.sh <f> <ticket> [reason]` | rebuild a ticket from round 1 (verdict, round copies and integration marker removed, one commit) |
| `/blit-rereview <f> <ticket> <why>` (`reset-ticket.sh <f> <ticket> --review "<why>"`) | review an integrated ticket again instead of rebuilding it: its code stands, the verdict is set aside, the round copies stay, an open question about it is closed (F4). When a review asked to amend the contract and you amended, `next.sh` runs this by itself; `decisions.tsv` then names `factory (amended contract)` (`FACTORY_DECISION_WHO`) |
| `scripts/factory/human.sh why <f> "<reason>"` | give the reason for a change you made by hand to the contract or a ticket. The factory records such a change by itself (`hand-edit` in `decisions.tsv`, a commit of its own) and `next.sh` asks for the reason until you give it |
| `/blit-deps <mission> "<what>"` | You made a dependency change by hand (install, upgrade, lockfile) and committed it; workers never install (D124). Reviewers count its files as delivered, and test-on-base skips a base older than it. |
| `/blit-deliver <mission> <ticket> "<what>"` | A ticket that changes only paths reserved for people (CI, hooks, the factory) waits for you (`STEP: hand`): make the change, commit it, run this. The commit becomes the ticket's integration and goes to review; a failed review comes back to you, never to a worker (B3). |
| `scripts/factory/self-check.sh <f>` | from a worker's worktree: the checks integration will run (workers run it themselves) |
| `scripts/factory/map.sh <f>` | from a worker's worktree: save the requirement map self-check checks, when it is on (D210) |
| `scripts/factory/resolve.sh <f> <ticket> "<question>"` | would this question be auto-answered, and by which rule? |
| `scripts/factory/health.sh baseline` | after setting `FACTORY_LINT_CMD`: records today's lint errors, so only new ones fail |

### Skills: who uses which

Every factory agent gets its role's skills, plus one it may load when its task calls for it: `deepen-prompt` (D197). An agent sees each skill's name and one-line description and reads the file only when it fits. The other skills talk with a person or set up a repository; they are for you, in Pi, with `/skill:<name>`.

| Skill | Who uses it |
|---|---|
| `tdd`, `codebase-design` | workers; `codebase-design` also the designer, the architect and the strategy critic |
| `contract`, `contract-critic`, `ticket-writer` | the contract author, the contract critic, the ticket writer |
| `code-review`, `code-steward`, `verify-behavior` | the reviewer, the code steward, the validator |
| `deepen-prompt` | every agent, when the task calls for it |
| `diagnosing-bugs` | the investigator; you, on a hard bug |
| `domain-modeling`, `writing-for-agents` | you: a project's terms and ADRs; editing skills, agents and `AGENTS.md` |
| `deep-prompt` | you, before a spec bigger than a fix (step 1 of the mission steps) |
| `grill-me`, `grilling`, `grill-with-docs` | you, to have a plan questioned; `grill-with-docs` also writes the glossary and ADRs |
| `to-spec`, `to-tickets` | you, to turn a conversation into a spec or tickets outside a mission |
| `pr`, `mission-retro`, `retro` | the lead or you, at `STEP: pr` and after the MR |
| `handoff` | you, to pass a session on to another agent |
| `repository-retrospective` | you, on a whole repository or one subsystem: what to keep, fix, simplify or delete, with evidence. On a whole repository it ends by updating `README.md` (D264) |
| `improve-codebase-architecture`, `teach` | you: a report of design opportunities; a lesson on a concept |
| `setup-matt-pocock-skills`, `setup-pre-commit` | you, once per repository |

## 12. Gates and lanes

- **G1** critique present, approved by a human.
- **G2** every assertion covered, every ticket justified; tests configured.
- **G3** each ticket PASS on its latest integration commit, with a generated brief id, recorded by `collect.sh`.
- **G4** behavior PASS, recorded, generated brief, every assertion proven or accepted, and no behavior change since.
- **G5** health report PASS (ratchet + repo tool), steward PASS, recorded, generated brief, every bar item proven or accepted, every changed source file explained, and no source change since.
- **Lanes (MR):** behavior paths touched → a mission must be in the MR. Otherwise a light review is needed. Fix-lane reviews are checked either way. Changing or deleting an instrument case needs `**Amended:**` or `**Withdrawn:**` in the same MR. The `factory:bypass` label skips the gates, visibly.

## 13. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `PREFLIGHT: FAIL … gateway unreachable` | VPN or network | reconnect, `/blit <f>` |
| "blocked by the factory guard" | an agent tried something on the deny-list | read what it needed; if legitimate, you do it by hand (or through the fix lane) |
| `patch blocked` in a verdict | worker touched CI, a test, the factory or a frozen path | recorded as a round; the next build sees the reason |
| Integration fails on lint in code nobody touched | no lint baseline | `scripts/factory/health.sh baseline`, commit `.factory/lint-baseline.txt` |
| Lint baseline misses errors | the lint's output format isn't recognized | prefer a one-line format (`eslint -f unix`, `tsc --pretty false`), or set `FACTORY_LINT_ERROR_RE` |
| `STEP: health-fix` after a refactor | a metric got worse | fix tickets, or a justified new baseline committed by you |
| Gate: "no explanation for: …" | steward skipped a changed file | rerun the steward (`workflow.sh steward`) |
| Red band "workflow: true needs one fenced block" | lead pasted a script | playbook passes `WORKFLOW_FILE` paths; if it persists, update the factory |
| Skills listed as agents, builtins visible | repo has no `.pi/`, discovery walked up to `~/.agents` | install the factory in the repo |
| `skills-pin` fails after `npx skills add` | it installs `main`, not v1.3.1 | install from the v1.3.1 tag; `skills-pin.sh check-global` |
| Worker returns no patch | run ended on a thinking-only turn, or ticket too big | recorded automatically as a round; round 2 goes to the heavy worker |
| Gate: "verdict not recorded" | `collect.sh` didn't run | `scripts/factory/collect.sh <f>` |
| 429 rate limit | shared quota | concurrency 1, `FACTORY_MAX_PARALLEL=1` |
| `run: STOP — provider hang` | no run wrote anything for 10 minutes: a model call never answered | `blit run` paused the mission; run it again later. Change the wait with `FACTORY_RUN_IDLE_SECONDS` in `.factory/commands.env` (0: off) |
| `run: STOP — the mission's cost cap is reached` | the mission's runs cost `FACTORY_MAX_COST` or more | read why it cost that much (`blit tokens <f>`), then raise the cap in `.factory/commands.env` and run it again, or stop there |
| `FACTORY_SANDBOX=srt, and srt is not installed` | the project asks for the sandbox | `npm install -g @anthropic-ai/sandbox-runtime@0.0.84` |
| `bwrap: No permissions to create a new namespace` or `Can't mount proc` | Linux, or a container, refuses user namespaces, which the sandbox needs (D255) | Docker: `--security-opt seccomp=unconfined --security-opt systempaths=unconfined`. Ubuntu 24.04 and later: an administrator allows them for `bwrap`. Nothing ran meanwhile |
| `the model gateway is on this machine` | on Linux the sandbox has a localhost of its own | give the gateway another host, or run without the sandbox |
| A test fails only with `FACTORY_SANDBOX=srt` (`EPERM`, `ENOTFOUND`) | it uses the network, or an address such as `127.0.0.2` | use `127.0.0.1` or a local server in the test. Nothing in the sandbox can be opened for one test |
| `not a git repo` from install | unquoted path with spaces or `&` | `cd` into it, pass `"$PWD"` |
| Lead context above 70% | long mission | it pauses itself; `/blit <f>` in a new session |
| `STEP: blocked` … "Did you mean" | misspelled mission name | `/blit <the suggested name>` |
| `STEP: blocked` … "is on branch" | the checkout was switched (by you or another agent) | stash foreign changes, `git switch <that branch>`. Other agents work in their own worktree, never in the mission's checkout |
| A worker asks to install a dependency | dependencies not installed in the checkout | install them in the checkout once (`npm ci`); workers get a link (D65). Or set `FACTORY_DEPS_CMD` |
| An `auto` answer in `decisions.tsv` is wrong | a rule matched a question it shouldn't have | change the row's answer, or `/blit-decide` when the worker asks again (a repeat always reaches you) |
| "factory agents start only from a generated workflow file" | the lead tried to call an agent directly (D71) | Esc, then: `Use only subagent({ workflow: "<the WORKFLOW_FILE path>", options: { context: "fresh" }, async: false }).` |
| 429 on the lead's model in a burst | the lead's quota is per minute (5 on some gateways) | Pi waits and retries; ask for more requests per minute for the lead model |
| `run: STOP — the key was refused` | the key expired and could not be renewed (D253); no round was recorded | `blit start`, then run the mission again |
| "Workflow script timed out after 1800000ms" | pi-subagents' 30-minute default for a wave | `bash scripts/factory/install-pi-config.sh` once (raises it to 2 h); salvage the work: `scripts/factory/integrate.sh <f> <ticket> null` |
| "sent back to review" in `collect.sh` | the reviewer's verdict had no `**Result:**` line | nothing: reviewed again once, not counted as a round |

## 13b. Choose models with data (D98)

Pick models, thinking levels and factory changes on your own tickets, not on public benchmarks or feel.

0. **Every mission feeds it on its own (D146):** each finished ticket (passed, or escalated) is captured as a case in its mission folder (`<mission>/bench/<ticket>/`) at checkpoint, with the models it really ran on. They form the suite `missions`: `bench.sh list missions`, `bench.sh run missions --config …`. `FACTORY_BENCH_CAPTURE=0` turns the capture off.
1. **Build a suite** from tickets the factory did: `scripts/factory/bench.sh add <mission> <ticket> --area <tag>` (difficulty comes from the ticket's rounds; `--difficulty` to override). Mix easy, hard and one escalated ticket, so the suite tells good setups from bad ones. A suite tests one role (`--role`, worker by default).
2. **Run one configuration per run:** a models profile (as `models-profile.mjs` writes) with the roles you test, `bench.sh run default --config gw-maker-1.json --label maker1`. `--case <id> --debug` replays one case and keeps its worktree to look at. `--review` also runs the reviewer on the passes.
3. **Change one thing at a time:** each new profile differs from the default by one variable, a model or a thinking level.
4. **Compare:** `bench.sh compare maker1 maker2 maker1-high` prints the answer first (highest quality, most efficient, lowest cost, with cost per trial; cost recommendations only above a quality floor: within 10 points of the default, or `--min-pass <pct>`), then the breakdown by difficulty and area. The cockpit shows it under **B** (Benchmarks), with a scatter whose axes you pick.
5. **Judge a refactor by changeability:** write two or three follow-up tickets (`bench.sh add-file <issue.md> <mission>`), run `bench.sh probe default --config cheap.json --at <before>` and again `--at <after>`: a cheap model passing more of them on the refactored code is the number that says the refactor helped.

Replays cost tokens: a suite of 10 cases × 3 configurations is 30 worker runs. Run it before changing a model or a brief, not after every mission.

Every other `FACTORY_*` setting, with its default and when to set it: [docs/settings.md](docs/settings.md).

## 14. Where things live

```
.scratch/<f>/spec.md                 spec + validation contract (+ approval, accepted-unverified lines)
.scratch/<f>/contract-critique.md    critic's findings
.scratch/<f>/issues/NN-slug.md       tickets (docs/agents/ticket-format.md)
.scratch/<f>/verdicts/               <ticket>-code.md, behavior.md, health.md (+ .rN.md history)
.scratch/<f>/health/report.md        ratchet and repo tool results (G5)
.scratch/<f>/decisions.tsv           every human decision, status unreviewed → promoted
.scratch/<f>/state/                  integration markers, open question, tickets pending, PAUSED.md
.scratch/<f>/workflows/              every workflow that ran (audit)
.scratch/light/<slug>/               fix lane: request, blast radius, verdict
docs/agents/factory.md               rules every factory role shares (factory-owned; AGENTS.md only points to it)
docs/agents/quality-bar.md           the bar G5 judges against (repo-owned)
docs/agents/*-<pack>.md              practice pack checklists and bar items (repo-owned)
.factory/health-baseline.json        the ratchet (repo-owned)
instrument/scenarios/                behavior cases (validator only)
```

## Plain writing (D111)

Every brief points agents at `docs/agents/writing.md` (short sentences, active voice, one word for one thing) and at the project's `GLOSSARY.md`. In the glossary, `- **Mission** — one MR of work. Not: task, job` makes `task` and `job` findings. `next.sh` shows the count; `scripts/factory/prose.sh <mission>` lists them. A warning for now; `FACTORY_PROSE=off` turns it off.
