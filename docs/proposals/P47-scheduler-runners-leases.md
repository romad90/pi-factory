# P47. A scheduler with runners and leases: a queue of missions, several at once, one cockpit

**Status:** stage 1 built (D203 to D212); stage 2 built in part on 2026-12-05 (D215 to D218: one page for every job, the login, the answer box, what to read at each human step, a form to queue a mission; a mission's board and timeline are not on it); stages 3 and 4 not built, but the label intake of stage 4 exists (D214). Revised on 2026-12-02 after the owner's answers: the resilient form, not the shortest · **Effort:** L, in four stages · **Depends on:** D91 (the scripted lead), D151 (idle watch), D189, D199; P37 done. P36, P40, P42 and P46 plug into it. It takes over part of P12

## Problem

On 2026-12-02 three missions ran at once and each reached a draft PR with green CI. The run worked. What surrounded it did not exist in the factory:

| What the operator did by hand | Why |
|---|---|
| The operator's own script made each worktree and branch, copied `commands.env`, linked the factory, installed dependencies, copied the spec, then called `factory run` | Starting a mission is not a factory command |
| Three cockpits on three ports | `status.sh --all` lists `.scratch/*/` in one folder; each mission lives in its own worktree |
| Nothing limited how many ran | The only limit, `FACTORY_MAX_PARALLEL`, counts workers inside one mission |
| The operator watched three logs to learn that a mission stopped | A stopped mission waits in its log; nothing says so |
| The cockpit took minutes to start on the gym's 21 missions | Every snapshot reads every mission again |

A reboot the night before also killed a run in the middle. A person restarted it by hand.

The owner wants the factory to run like machinist. Work comes in. A fixed number of runs go at once. Another runner takes up a run that dies. One page shows all of it.

## What machinist does, read at its source

From `ARCHITECTURE.md`, `docs/runners.md` and `internal/engine/leases.go` of owainlewis/machinist, read on 2026-12-02:

- **One control plane, any number of runners.** The control plane stores jobs and runs in SQLite or PostgreSQL. It never runs a step.
- **Runners dial out.** A runner polls only when it has a free slot. Four routes: poll, heartbeat, events, complete. A runner needs no inbound route.
- **A lease per run.** 10 minutes, stored in the database, renewed by heartbeats. When a lease expires, the run goes to another runner. A run whose runner is lost three times fails.
- **A run frees its slot at a gate.** The runner saves a checkpoint of the workspace, reports "waiting" and deletes the workspace. Approval queues a new run that restores the checkpoint.
- **One intake.** The web form, the API, schedules and trackers all create jobs through one function. Each request has a key, so a second send does nothing.
- **A runner token can take runs and report on its own runs, nothing else.**

## What the factory already has

Several of machinist's hardest parts are already in the factory, in another form.

| machinist | pi-factory today |
|---|---|
| Job, with one branch | Mission, on `mission/<name>` |
| Pipeline of steps | `next.sh` decides the step from the files; `run.sh` drives them (D91) |
| Workspace checkpoint, to resume after a gate or a failure | The mission's folder is committed after each step. `next.sh` on a fresh checkout of the branch gives the same step. No checkpoint to build |
| Gate, slot freed | A human step: `run.sh` exits with `WAITING: human (<step>)`, and nothing holds a process |
| Idle timeout on a hung step | D151 |
| Tokens and cost per run | `usage.tsv`, D85, D168 |
| Job page and board | The cockpit, on a versioned snapshot (D119) |

The part around the missions is missing. It is a queue, a place that owns it, runners that take from it, leases, and a cockpit over all of it.

## Proposal

Four parts. Each one can die and restart without a person.

1. **The control plane, in a container.** One small Node program, one image. It runs with `docker run` on a laptop or as one pod in Kubernetes. It owns the store, hands a queued job to a runner that asks, renews leases and expires them. It serves the cockpit. It holds no worktree and never runs a mission. There is one control plane for every repository.
2. **The store**: one SQLite file on a volume of that container. A job is a mission to run: its repository, its name, its spec, where it came from. A key makes a second request do nothing. A run is one attempt by one runner: its lease, its last heartbeat, its last snapshot, how it ended.
3. **Runners**, outside the control plane. A runner is a daemon with slots, three by default. It dials out to the control plane and says which repositories it serves. For each run it makes the mission's worktree and calls `run.sh`. It sends a heartbeat with the mission's snapshot. It reports how the run ended.
4. **The cockpit**, served by the control plane behind a small login. It reads the store only. A runner's last snapshot is in the store, so the cockpit never reaches into a worktree.

The mission itself does not change: same scripts, same gates, same record in git. The person keeps the merge.

### Where a worktree lives

The control plane is in a container, so worktrees cannot live with it. They live with the runner, and a runner's disk may vanish (a pod, a reboot, a wiped laptop).

Today that would lose work. `mr.sh` pushes the mission branch once, at the end. Until the draft PR, a mission exists on one disk. "Git stays the checkpoint" holds only on that disk.

So the runner pushes after every step:

- After each step of `run.sh`, the runner pushes the mission branch to a hidden ref on the project's forge: `refs/factory/<mission>`. A hidden ref is not a branch. It opens no pull request and starts no CI.
- To start or take over a run, a runner fetches that ref into a fresh worktree and calls `run.sh`. `next.sh` gives the same step as before.
- A worktree becomes a cache. A runner may keep it to save an install, or delete it when the run ends.
- At most one step is lost when a disk dies: the step in progress. The next runner does it again.
- A person's answer travels the same way. The control plane stores it. The next run applies it with `human.sh` after the fetch, and the runner pushes that commit like any other.

A runner on a laptop keeps its worktrees on the laptop's disk. A runner in Kubernetes may use a volume or nothing: the hidden ref is the copy that counts.

### What dies, and what repairs it

| What dies | What is lost | Who repairs it |
|---|---|---|
| The control plane's container | Nothing. Runs go on; heartbeats fail and the runners retry | The container restarts and reads the store. Leases that expired meanwhile are queued again |
| The store's volume | Who runs what now | A rebuild: read each `refs/factory/*`, ask `next.sh`. Missions lose nothing |
| A runner's process | The step in progress | Its leases expire. Another runner, or the same one restarted, fetches and goes on |
| A runner's disk | The step in progress, the installed dependencies | The same, plus one install |
| The forge | Nothing. No push, no pull request | Runners wait and retry. A run past its lease is queued again |
| The model gateway | The step in progress | `run.sh` exits 3; the job is queued again after a delay |

### How a run ends, and what happens next

| `run.sh` ends with | The control plane sets the job to | Slot |
|---|---|---|
| draft PR open | `pr_open`; the runner reads the pull request again every five minutes: a failed check makes it `ci_failed`, a merge or a close makes it `closed` (D217) | freed |
| `WAITING: human (<step>)` | `waiting`, with the step and its question | freed |
| the `report` step of a triage or an investigation | `done`, with the step's text and the conclusion (D216) | freed |
| exit 3 (provider error, hang) | `queued` again, after a delay, three times at most | freed |
| a failure | `failed`, with the last lines | freed |
| nothing: the lease expires | `queued` again, three times at most, then `failed` | lost |

A person's answer, given in the cockpit, moves a `waiting` job back to `queued`.

### Login and tokens

- **A person**: one password, set when the container starts. The cockpit gives a session cookie. A person may read every job and answer a human step. That is enough for one owner.
- **A runner**: its own token. It may take runs and report on its own runs, nothing else.
- Neither may merge. The control plane holds no forge token at all; the runners do.

### Four stages, each usable alone

| Stage | What exists at its end | What it replaces |
|---|---|---|
| 1. Control plane in a container, one runner on this machine | The image, the store, machinist's four routes. `factory enqueue <spec>` and `factory runner` (3 slots). The hidden ref, pushed after each step. A killed run is taken up again | The operator's launch script; watching logs; a mission on one disk |
| 2. One cockpit, with the login | The control plane serves the cockpit for every job of every repository. Answers to human steps come from it | One cockpit per mission; the slow start; a person at the runner's terminal |
| 3. A runner in a container | The runner's image: Pi, the factory, a project's dependencies. It runs under the factory's own identity (P46) and in isolation (P42). Kubernetes manifests for both images | A runner tied to one laptop |
| 4. Intake and merge | Label intake (P40) calls the same intake as `enqueue`. The merge train (P36) becomes a job kind | A person typing `enqueue` |

The first draft began with a store made of files, which stage 3 replaced. This form drops it: the first stage builds the store and the routes the last stage still uses.

## Choices made here, and why

- **Git is the checkpoint, on the forge.** machinist saves a workspace diff in its database. The factory commits the mission's record after each step and derives the next step from it. Pushed to a hidden ref, that record outlives any runner.
- **The store is not the record.** The store says who runs what now. A mission's decisions, verdicts and costs stay in its folder. If the store is lost, the hidden refs rebuild it.
- **SQLite on a volume, one replica.** The container pins its own Node, so Node's built-in SQLite is available there. One writer needs no PostgreSQL. A second replica would; nothing here asks for one.
- **The control plane holds no secret of a project.** No forge token, no model key, no source code. Losing it or exposing it costs a queue, not a repository.
- **Runners dial out.** A runner behind a home router or in a cluster needs no inbound route.
- **Looking never changes a mission (D199).** The cockpit reads the store. Only a runner writes to a mission.
- **No model in the scheduler.** It is code: a queue, a clock and a state table. Every row of the table gets a test, as machinist's does.

## Trade-offs

| For | Against |
|---|---|
| Several missions at once with a limit, started by one command each | The largest change since the scripted lead. Stage 1 is about two weeks with its tests, a week more than the file store |
| No single disk holds a mission. A reboot, a dead pod or a wiped laptop needs no person | Every step pushes. The forge sees more traffic, and a mission's unfinished work is on the forge before any review |
| One cockpit for every repository, fast with history | Docker becomes a requirement to run more than one mission. `factory run <mission>` stays for a single mission, with no container |
| The same image runs on a laptop and in a cluster | A second place holds state (the store). The rebuild from the hidden refs is the safeguard, and it needs its own test |
| Label intake, merge train, identity and isolation each have a place to plug in | Parallel runs multiply spend: three missions cost $8.79 in 30 minutes. A cap (P41) lands with stage 1 |

## Tests that would show it failed

1. **Two runners, one job.** Start two runners on one queued job 100 times. If both ever run it, stage 1 failed.
2. **Kill a runner in a wave.** `kill -9` during a build wave. After the lease expires, another runner must finish the mission with one integration per ticket and no lost verdict.
3. **Delete a runner's disk.** Remove every worktree in the middle of a mission. A runner with an empty disk must finish it from the hidden ref. At most one step runs twice.
4. **Kill the control plane.** `docker kill` it with three missions running, start it a minute later. No mission stops; no job runs twice.
5. **Lose the store.** Delete the volume with three missions in different states. The rebuild must give the same states from the hidden refs.
6. **A hidden ref stays hidden.** Push `refs/factory/x` to GitHub and to GitLab. If either starts CI, lists a branch or refuses the push, the design of the checkpoint changes.
7. **A human step frees its slot.** With one slot and two jobs, the second must start while the first waits for a person.
8. **Looking changes nothing.** The test of D199, on the new cockpit.
9. **A runner's token is narrow.** With runner A's token, report on runner B's run. The control plane must refuse.
10. **Replay of 2026-12-02.** Queue the three specs of that batch with two slots. Expected: three draft PRs, at most two missions at any moment, one cockpit showing all three.
11. **Speed.** With 20 finished missions and 3 running, the cockpit answers in under a second.

## What this does to other proposals

- **P12 (durable runner on Pi Durable):** its first goal is a mission that survives a closed laptop. Leases and the hidden ref meet it here, without a new library. Its second goal, answering from anywhere, is stage 2. P12 stays open only for what Pi Durable alone gives: resuming inside a model's turn.
- **P40 (label intake):** becomes a caller of `enqueue`. Its rate limit becomes the queue's.
- **P36 (merge train):** a job kind in stage 4.
- **P41 (spend cap):** moves up, to land with stage 1.
- **P42 and P46:** required for stage 3, and before strangers' issue text reaches a runner.

## Decided by the owner on 2026-12-02

| Question | Answer |
|---|---|
| Where does the control plane live? | In its own container. It runs locally or in Kubernetes from the same image |
| One control plane or one per repository? | One, for every repository |
| Who may answer a human step from the cockpit? | Whoever passes a small login. One password is enough for now |
| How many slots by default? | Three. The model gateway is the real limit |

## Still open

- **Does every forge accept a hidden ref?** GitHub does: tested on the gym on 2026-12-02. GitHub accepted a push to `refs/factory/zz-p47-hidden-test`, then a second push that moved it forward. An empty clone fetched it. The branch list and a plain clone did not show it, and no workflow ran. Two limits of that test: the gym's workflows start only on `master` and `next`, and nobody tested GitLab. If a forge refuses, the fallback is a branch named `factory/<mission>`, with CI told to skip it.
- **Which runner serves which repository?** A runner needs the project's dependencies and its `commands.env`. The proposal lets a runner declare its repositories. An image per project is the likely form in stage 3.
- **Where does the password live?** An environment variable of the container is the simplest. A Kubernetes secret maps to it.

## After this version is stable: the factory as code

The owner asked to keep one idea for later, seen in another product on 2026-12-02 ("factory blueprints"). A factory is a file under version control. It names the stages, the transitions between them and their conditions. It names the gates where a person decides, and the agent and sandbox bound to each stage. Several graphs can exist, one per kind of work. A team can measure two versions of a file against each other.

Today the factory's stages live in `next.sh` and its agents in `.pi/agents`. Nothing in this proposal blocks the idea. Two choices here help it: a job already names its kind, and a run already records its cost and its end. This is not designed here, and it gets its own proposal once the scheduler is in use.
