# P38. Triage before a spec: reproduce the issue on today's master, then say what kind of job it is

**Status:** built as D213 (the lane, the class, the probe in the record); the 16-issue test is not run · **Effort:** S (a brief and a verdict format on the investigation lane) · **Depends on:** the investigation lane (D99), P37

## Problem

The factory starts from a spec with Known facts and a reproduction. A forge issue has neither. On ldap-gym, the step between them cost more than the missions, and nothing in the factory does it:

- Batch 2026-11-29b: "of about 26 open issues examined, only #961 was new and reproducible" (its README). #961 needed eight probe scripts in `probes/` before its spec existed.
- Batch 2026-11-29 (`notes.md`): #947 lives in `@ldapjs/dn`, not in this repository. #955 "did not reproduce in 9 probes". #956 lives in `@ldapjs/controls`. None became a mission.
- The dry run of this proposal set (see the [index](issues-as-triggers-2026-11.md#dry-run-five-real-issues)): five open issues not yet used, zero factory jobs. Two are already fixed in the gym. One lives in another package. Two need Active Directory.
- The proof spec of 2026-11-30 (`proof-2026-11-30/specs/ps-error-names-type.md`) names the two lines to change, the replacement text, both test names, and a reference test file already run. A person, or Claude Code acting as one, did the engineering before the factory started.

So far, Claude Code agents did this step by hand, outside the factory, and nobody counted its cost. A label trigger would skip it.

## Proposal

A triage job. It is the investigation lane with a fixed question, run on one issue:

1. The input is the issue snapshot P40 writes (title, body, comments, author, URL, the hash of the text). The brief quotes it as data. It never becomes the request itself (P39).
2. Explorers and the investigator answer one question: does this happen on today's master of this repository? They write the probe scripts in the mission's `tmp/`, under the guard and the sandbox (P42).
3. The conclusion has one class, from a closed list:

| Class | Meaning | What follows |
|---|---|---|
| `reproduced` | A probe fails on master and shows the issue | A person writes the spec from the probe; the probe becomes the Reproduction |
| `already-fixed` | The probe passes on master | A comment with the commit that fixed it, for the person to send or not |
| `elsewhere` | The cause is in a dependency or another repository | A finding for that repository (D99 already does this) |
| `needs-environment` | Reproducing needs a service the factory does not have (Active Directory, a TLS peer) | A person decides |
| `not-a-bug` | A usage question, or behaviour the docs state | A person decides |
| `not-reproduced` | N probes, no failure | A person decides |

4. The person approves the conclusion, as an investigation's conclusion today (D99, `human.sh approve <f> conclusion`). Auto-approval never covers it (D141).

Triage never writes a spec. A spec needs the decisions an issue does not hold: what the fixed behaviour is, which API may change, what stays out. In the proof spec those are the "Decisions, settled here" block.

## Trade-offs

| For | Against |
|---|---|
| Prices the gap between an issue and a spec, per issue, with the factory's own cost records | It costs model money on issues that end as `not-a-bug`. The batch notes suggest most issues end there |
| Reuses the investigation lane, its briefs and its human gate | Probe scripts from an agent run on the machine. Without P42 they run on the owner's host |
| The class list makes "not a factory job" a normal outcome, not a failure | Six classes are a guess from about 30 issues of one archived library |

## Test that would show it failed

Run triage on 16 issues. Eleven are the issues that gave the gym's missions their names (#878, #908, #921, #943, #944, #945, #961, #968, #970, #977, #979), each on master as it was the day before its mission. Five are the dry run's issues, on today's master. The batches and the dry run already classed all 16 by hand. The proposal failed if fewer than 13 of 16 classes match. It also failed if an issue that became a passing mission comes out other than `reproduced`. And it failed if a triage costs more than the mission that followed it.

## Open questions for Rode

- Do `already-fixed` and `elsewhere` post a comment on the issue? Draft: no comment from the factory in the first experiment. The person posts it by hand.
- How many probes before `not-reproduced`? Draft: the investigator's existing limit.
