# P45. Jira automation, webhooks and CI jobs as triggers, now

**Status:** rejected for now (P40's polling first) · **Effort:** — · **Depends on:** —

## What it is

Three other ways to start a mission from a label, compared with polling in the [index](issues-as-triggers-2026-11.md#trigger-options):

- a forge webhook to a receiver on the factory's machine;
- a CI job on the label event (GitHub Actions `on: issues: types: [labeled]`, a GitLab pipeline started by a webhook);
- a Jira Automation rule that sends a web request when an issue gets a label or a status.

## Why not now

- **A webhook needs an inbound route to the machine that runs Pi.** That machine is a laptop. The November assessment dropped P6's hosted part, and nobody built P12's durable runner. machinist made the same choice for the same reason: "Nothing calls Machinist from outside, so it needs no public route" (`internal/sources/tracker.go`, the comment above `Poller`).
- **A CI job needs Pi and its keys on the runner.** A hosted runner gets the keys as secrets. Issue text can reach that job. A self-hosted runner on a public repository runs on the owner's machine. Strangers can cause its events. Missions take 19 minutes to 1 h 41 (D195, batch 2026-11-29b) and stop at human steps. A CI job ends at each stop and must resume from the branch. The factory commits the mission folder (D3), so a resume is possible. Nothing does it today.
- **Jira has no code in either project.** machinist's own issue #583 asks for Jira and GitLab; the maintainer put it on the roadmap. A Jira issue does not name a repository or a branch. Who may add a label in Jira is every user with edit rights in the project, often the whole company. A Jira ticket can still reach the factory as a link inside a forge issue that an approver labels.

## What would reopen it

- Webhook: P12 on a shared machine with a public address.
- CI job: P42's container, and a team that wants the run where its CI already runs.
- Jira: a team that tracks work in Jira asks for it, and P40 has run for a month.

## Test that would show the rejection wrong

Measure the time from the label to the first wave, and the time the mission then took. If the first is more than 10% of the second, a webhook is worth its route.
