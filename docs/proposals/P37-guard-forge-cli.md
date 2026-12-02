# P37. The command guard refuses the forge's CLI to every agent

**Status:** done (D201), amended by the analysis of 2026-12 (pull request 241): also git's credential helper and the token paths; point 2 was already in the code · **Effort:** S · **Depends on:** D51, D101; needed before P40 puts a forge token on the machine for a trigger

## Problem

The guard refuses `git push` and `gh pr merge` to every agent. It lets through every other `gh` and `glab` call. Checked on 2026-11-30 with `check()` from `scripts/factory/guard-rules.mjs`, roles `worker` and `reviewer`:

| Command | Result |
|---|---|
| `gh api repos/x/y/issues/1/comments -f body=hi` | allowed |
| `gh issue comment 1 -b hi` | allowed |
| `gh auth token` | allowed |
| `git push origin x` | refused (rule `git`) |

So an agent on a machine where the owner logged `gh` in can post on any repository the owner can reach. It can print the owner's token into its own transcript. It can open issues, close them, add labels, and call any REST endpoint. The network rules (D101 point 3) name `curl`, `wget` and interpreter code. They do not name `gh`, `glab` or `hub`.

Today this hole needs a prompt injection inside a repository the owner chose. With a label trigger, strangers write the issue text, and it reaches the agents (see the [threat model](issues-as-triggers-2026-11.md#threat-model)). The trigger also wants a forge token on the machine all the time.

## Proposal

1. One rule in `guard-rules.mjs`: the guard refuses `gh`, `glab` and `hub` in command position to every agent, the lead included. The scripts that need them (`mr.sh`, `next.sh`'s CI read of D189, `retro.sh`) run outside the agents and keep them.
2. The scrub list (D101 point 4) adds `GH_TOKEN`, `GITHUB_TOKEN`, `GITLAB_TOKEN` and `GLAB_TOKEN` by name. The rule reads `GH_CONFIG_DIR` and `~/.config/gh/hosts.yml` like Pi's credential files (D101 point 6).
3. A read-only exception only if a mission shows a need for it: `gh pr view` and `gh issue view` on the mission's own repository. We know of none today.

## Trade-offs

| For | Against |
|---|---|
| Closes a hole that exists today, with or without a trigger | An investigation agent cannot read an issue's comments with `gh`. The intake (P40) copies the issue into the mission folder, so it does not need to |
| One regular expression and four names, unit-tested like the other rules | A command assembled at run time still passes (D101, what still doesn't hold). The sandbox of P42 is the backstop |

## Test that would show it failed

`tests/guard.test.mjs` gets the first three commands of the table above, for every role. The guard must refuse each. Then replay the proof mission `ps-error-names-type`. It must end at the same draft PR with no refusal of `gh`. A factory script that runs `gh` through an agent would show there. If any of the three still passes, or the replay stops on the new rule, the proposal failed.

## Open questions for Rode

- Does any brief tell an agent to use `gh` today? A search of `.factory/briefs/` and `.pi/prompts/` on 2026-11-30 found none.
