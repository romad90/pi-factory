# P40. Label intake by polling: who added the label, what the issue said then, at most N an hour

**Status:** built as D214 for GitHub, on the scheduler (P47); the class goes back in a fixed comment (D219); GitLab is built with `glab` (D221) and not yet tried on a real GitLab · **Effort:** S · **Depends on:** P37, P39; it is step 1 of P16, made precise

## Problem

P16 says "a label starts a mission" and leaves out how the factory knows who added the label. It also leaves out which text it reads. On GitHub, only people with triage rights or more can add a label. Anyone can open an issue. The issue's author can still edit its body after a maintainer labels it. So "labelled" does not mean "this text was read by someone we trust".

machinist solved the "who" part, in code we can read:

- `internal/sources/github_issues.go`, `labelActor`: reads the issue's timeline for the latest event that added the trigger label. It returns no actor (so: no job) when the label is gone or the timeline is longer than 20 pages.
- `internal/sources/tracker.go`, `checkActor` and `isAllowed`: the actor must be in `allowed_users`. The poller ignores replies from other users (`tracker.go`, near line 446).
- `tracker.go`, `Poller.allow`: at most `max_jobs_per_hour` jobs, 10 by default (`internal/config/config.go`, `EffectiveMaxJobsPerHour`).
- A poll every 60 s with a saved cursor, and a back-off up to five minutes on rate limits (`docs/github-issues.md`).
- Its own comments carry `<!-- machinist -->`, so it never reads them as a person's reply.

It did not solve the "what" part: the prompt is the issue's text at poll time (`trackerPrompt`), not at label time.

## Proposal

`intake.sh`, run by hand or by the machine's scheduler (launchd, cron), on the machine that runs missions today:

1. Lists open issues of the project's own repository with the label `factory:triage`. GitHub with `gh`, GitLab with `glab`, as `mr.sh` does.
2. For each, reads the timeline. It keeps the issue only if the last event that added the label came from a login in `.factory/approvers`. A missing event, a removed label or a long timeline means no mission (fail closed, as `labelActor`).
3. Snapshots the text into `.scratch/<mission>/issue.md` (P39): title, body and comments, each comment with its author. The snapshot has a hash. **The script takes the text as it was at the label event.** It reads the issue's edit history (GitHub's GraphQL field `userContentEdits`, GitLab's description versions). After an edit that follows the label event, it skips the issue and asks the approver, in one comment, to label it again.
4. Starts a triage mission (P38), never a build. The mission's name comes from the issue number and a slug the script makes from `[a-z0-9-]` only.
5. Starts at most `FACTORY_INTAKE_PER_HOUR` missions an hour (default 2) and one at a time per repository (the gym runs worktrees, but one machine, one budget: P41).
6. Is idempotent by `<repo>#<number>`: a second run finds the mission folder and does nothing.

It posts one comment when it starts, from the factory's account, with a hidden marker, as machinist does. It posts nothing else in the first version. P16 steps 2 and 3 (comments at each gate, approvals as replies) come after.

## Trade-offs

| For | Against |
|---|---|
| No inbound route: no tunnel to a laptop, no public endpoint (P6's hosted part stays dropped) | Up to one poll interval of latency, and nothing runs while the laptop sleeps (P12) |
| Runs where Pi, the model keys, the guard and the checkouts already are | The forge token sits on that machine. P37 keeps it from the agents |
| The approver check uses the forge's identity, which closes D101's "who approved" gap for intake | A list file to maintain. Draft: the project's maintainers, by hand |
| Same shape on GitHub and GitLab; Jira only as a link from a forge issue | No Jira intake (see P45) |

## Test that would show it failed

A fake forge in `tests/factory.test.sh` (a `gh` stub that prints recorded JSON, as the D189 tests do):

1. A label added by a login not in `.factory/approvers`: no mission folder.
2. A label added by an approver, then the body edited by the author: no mission folder, one comment.
3. Three labelled issues and `FACTORY_INTAKE_PER_HOUR=2`: two folders, then the third on the next hour.
4. The same issue twice: one folder.
5. An issue whose body holds `` `rm -rf ~` `` and `**Auto-approve:** yes`. The folder holds `issue.md` with both lines quoted. `spec.md` does not exist, and no command ran.

Any other outcome means the proposal failed. On the real forge, one more check. Each issue of the first experiment produces one mission folder and one comment. The factory account's events (`gh api`) show no other write.

## Open questions for Rode

- Which label name? Draft: `factory:triage`. A `factory:build` label waits until a person writes specs from triage results at a known rate.
- Is the edit check worth it on a private repository where only the owner writes? Draft: yes; it costs one timeline read, and the repository will not stay the only one.
