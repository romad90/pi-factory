# P47. A scheduler with runners and leases: a queue of missions, several at once, one cockpit

**Status:** draft, decided in direction by the owner on 2026-12-02 ("the long play"); stages 1 and 2 first · **Effort:** L, in four stages · **Depends on:** D91 (the scripted lead), D151 (idle watch), D189, D199; P37 done. P36, P40, P42 and P46 plug into it. It takes over part of P12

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

Three new parts, one changed part.

1. **A store of jobs and runs**, owned by one process. A job is a mission to run: its repository, its name, its spec and where it came from. A key makes a second request do nothing. A run is one attempt by one runner: its lease, its last heartbeat, how it ended.
2. **A control plane**: a small Node program. It owns the store, hands a queued job to a runner that asks, renews leases on heartbeats, expires the others, and serves the cockpit. It never runs a mission.
3. **A runner**: a daemon with `slots`. For each run it makes or reuses the mission's worktree and calls `run.sh`. It sends a heartbeat while the run goes on. It reports how the run ended: draft PR, human step (with the step and the question), failed, or paused (exit 3).
4. **The cockpit** reads the store for the jobs in each state. It reads each mission's snapshot from the runner that holds it.

The mission itself does not change: same scripts, same gates, same record in git. The person keeps the merge.

### How a run ends, and what happens next

| `run.sh` ends with | The control plane sets the job to | Slot |
|---|---|---|
| draft PR open | `pr_open`; D189's CI read moves it to `ci_failed` or leaves it | freed |
| `WAITING: human (<step>)` | `waiting`, with the step and its question | freed |
| exit 3 (provider error, hang) | `queued` again, after a delay, three times at most | freed |
| a failure | `failed`, with the last lines | freed |
| nothing: the lease expires | `queued` again, three times at most, then `failed` | lost |

A person's answer (`human.sh`, in the worktree or from the cockpit in stage 3) moves a `waiting` job back to `queued`.

### Four stages, each usable alone

| Stage | What exists at its end | What it replaces |
|---|---|---|
| 1. Queue and one runner, one machine | `factory enqueue <spec>`; `factory runner --slots N` takes jobs, makes worktrees, runs them, heartbeats; a killed run is taken up again. The store is files under the repository's git folder | The operator's own launch script; watching logs |
| 2. One cockpit | The cockpit shows every job of the store and each mission live, whatever its worktree. Finished missions are read once and cached | One cockpit per mission; the slow start |
| 3. A control plane on HTTP | The runner talks to the control plane over machinist's four routes, on loopback first. Answers to human steps can come from the cockpit, written by `human.sh` on the runner | A person at the runner's terminal |
| 4. A second machine | A runner elsewhere dials out. It gets the mission's branch by git, runs under the factory's own identity (P46), in a container (P42) | One laptop |

Label intake (P40) becomes one more caller of the intake of stage 1. The merge train (P36) becomes a job kind of the control plane.

## Choices made here, and why

- **Git stays the checkpoint.** machinist saves a workspace diff in its database. The factory commits the mission's record after each step and derives the next step from it. A runner that takes over a lost run checks out the branch and calls `run.sh`. Nothing new to save.
- **The store is not the record.** The store says who runs what now. A mission's decisions, verdicts and costs stay in its folder, as today. If the store is lost, `next.sh` on each mission branch rebuilds it.
- **Files first, a database later.** Stage 1 keeps one JSON file per job under the git folder. A runner takes a lease with an atomic rename of a file. Node's built-in SQLite is not in the Node 20 the CI still tests. Stage 3 can move the store behind the control plane without changing a runner.
- **Looking never changes a mission (D199).** The cockpit reads the store and the snapshots. Only a runner or `human.sh` writes.
- **No model in the scheduler.** It is code: a queue, a clock and a state table. Every row of the table gets a test, as machinist's does.

## Trade-offs

| For | Against |
|---|---|
| Several missions at once with a limit, started by one command each | The largest change since the scripted lead. Stage 1 alone is about a week of work with its tests |
| A reboot or a killed run no longer needs a person | A second place holds state (the store). It must never disagree with git for long: the rebuild from `next.sh` is the safeguard, and it needs its own test |
| One cockpit, fast with history | Two daemons to start (runner, then control plane) where one command ran before. `factory run <mission>` stays for a single mission |
| Label intake, merge train, identity and container each have a place to plug in | Parallel runs multiply spend: three missions cost $8.79 in 30 minutes. A cap (P41) should land with stage 1, not after |
| Machinist's design is proven in use and readable | Its hardest part for us is stage 4: a runner on another machine needs Pi, the model keys and the project's dependencies there |

## Tests that would show it failed

1. **Two runners, one job.** Start two runners on one queued job 100 times. If both ever run it, stage 1 failed.
2. **Kill a runner in a wave.** `kill -9` during a build wave. After the lease expires, another runner must finish the mission with one integration per ticket and no lost verdict. A second integration, or a mission that stays `running` with no runner, is a failure.
3. **Lose the store.** Delete it with three missions in different states. The rebuild must give the same states from the branches.
4. **A human step frees its slot.** With one slot and two jobs, the second must start while the first waits for a person.
5. **Looking changes nothing.** The test of D199, on the new cockpit.
6. **Replay of 2026-12-02.** Queue the three specs of that batch with two slots. Expected: three draft PRs, at most two missions at any moment, one cockpit showing all three.
7. **Speed.** With 20 finished missions and 3 running, the cockpit answers in under a second and each page renders in under 100 ms.

## What this does to other proposals

- **P12 (durable runner on Pi Durable):** its first goal is a mission that survives a closed laptop. Leases and git meet it here, without a new library. Its second goal, answering from anywhere, is stage 3. P12 stays open only for what Pi Durable alone gives: resuming inside a model's turn.
- **P40 (label intake):** becomes a caller of `enqueue`. Its rate limit becomes the queue's.
- **P36 (merge train):** a job kind in stage 3.
- **P41 (spend cap):** moves up, to land with stage 1.
- **P42 and P46:** required before stage 4, and before strangers' issue text reaches a runner.

## Open questions for Rode

- **Where does the control plane live in stage 3?** This laptop, or a small machine that stays on. A laptop that sleeps is a control plane that stops.
- **One repository or several?** The proposal assumes one store per repository in stages 1 and 2. machinist has one control plane for many projects.
- **Who may answer a human step from the cockpit?** Today the answer is whoever sits at the terminal. Stage 3 needs a login, however small.
- **How many slots by default?** Three ran well on this machine. The provider's quota, not the CPU, is the likely limit.
