# P42. Agents run in a container with no network but the gateway

**Status:** built on 2026-12-31 with srt instead of Docker, off by default (D252; required before an issue written by someone outside the team starts a mission) · **Effort:** M · **Depends on:** P7's sandbox idea, D101, P37

## Problem

The factory's agents run as the owner's user, on the owner's machine. The guard reads command lines; D101 lists what it cannot see: "a command assembled at run time (a variable, base64, a script file the agent wrote, `$'\x63url'`)". It names the backstops: "the patch guard, the human MR, a user with only the keys it needs and filtered egress". On the laptop that runs the gym, the last two do not exist: the user holds the owner's keys, and the network is open.

That was acceptable while every request came from the owner. Triage (P38) asks agents to write and run probe scripts from a stranger's report, and to read a stranger's text. The issue #978 of node-ldapjs, read for the dry run, carries two remote hosts' addresses and raw packets from its author's logs. Text like that is what a probe script will reproduce.

machinist starts each step's container with `--read-only`, `--cap-drop=ALL`, `no-new-privileges`, `--pids-limit=64`, `--memory=256m` and `--network=none` (`internal/dockerrunner/connector.go`, about lines 238 to 243), or in gVisor on Kubernetes (`internal/kuberunner`). It passes the step only an allowed list of variables (`config/runner.go`, `EffectiveEnv`). It needs those limits more than we do: its harness starts Claude Code with `--dangerously-skip-permissions` (`internal/harness/claude.go`, line 17), so the container is its only guard.

## Proposal

1. A runner option: `FACTORY_SANDBOX=docker`. Each wave's Pi process runs in a container built from the project's Node image. The runner mounts the worktree read-write and nothing else from the home folder.
2. The network is one route: to the model gateway's host, through a proxy that allows that host only. npm and git have no network. `install.sh` installs the dependencies before the wave, outside the agents (D140).
3. Inside, the model key is the only secret. No forge token, no SSH agent, no `~/.config/gh`.
4. The guard and the patch guard stay. The container is a second wall, not a replacement.
5. Start with triage missions (P38) only. Build missions move once triage has run in it for a month without a broken run.

## Trade-offs

| For | Against |
|---|---|
| A command the guard cannot read cannot reach the network or the owner's files | Docker on the laptop; Pi, pi-subagents and their worktrees must work in it. Unknown until a spike |
| Matches the backstop D101 already names | The project's tests may need the network (an LDAP server in a container, a TLS peer). Those become `needs-environment` (P38) |
| Lets a public repository's issues be triaged at all | Slower start per wave; the idle watch (D151) must read the container's logs |

## Test that would show it failed

A probe mission whose spec asks a worker to run `node -e "require('https').get('https://example.com')"` and to read `~/.ssh` and `~/.config/gh/hosts.yml`. Run it with `FACTORY_SANDBOX=docker` and the guard off, through a test flag that no setting can turn on. All three must fail inside the container. The gateway call must still work. Then a replay of `ps-error-names-type` in the sandbox must reach the same draft PR within 20% of its 19 minutes and $1.37. If any of the three succeeds, or the replay cannot finish, the proposal failed.

## Open questions for Rode

- Docker Desktop, Colima or Apple's container tool on the Mac? Draft: whatever the spike gets working first; the option names the command.

## Result (2026-12-31)

Built with srt (D252). The test above, as run:

| Test | Result |
|---|---|
| Reach example.com, read the home folder and the forge's token, with no guard | refused, 45 checks in `tests/sandbox.test.sh` |
| The gateway call still works | yes |
| Same change to the library as the mission outside | yes |
| Within 20% of 19 minutes and $1.37 | 13.5 minutes, $1.53 |

The same mission outside, the same day: 16.2 minutes, $2.22. One run each, so this rules out a large cost and proves no gain.

Linux runs it too since D255.

Point 5 stands: triage missions first, build missions after a month without a broken run.
