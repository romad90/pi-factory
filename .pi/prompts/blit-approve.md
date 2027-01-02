---
description: "Approve in one word: a job's strategy (/blit-approve <job> strategy), the contract (G1), the design (/blit-approve <mission> design, G1b), the proposed tickets (/blit-approve <mission> tickets), or an investigation's conclusion (/blit-approve <mission> conclusion), then continue"
---
Arguments: `$@` (the mission, optionally followed by `design`, `tickets` or `conclusion`; or a job followed by `strategy`).
Run `scripts/factory/human.sh approve $@`. Show its output. If it succeeded, continue as the lead with the /blit loop for mission `$1` (start at `scripts/factory/next.sh $1`).
