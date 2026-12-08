# P38. Triage before a spec: reproduce the issue on today's master, then say what kind of job it is

**Status:** built as D213 (the lane, the class, the probe in the record); the 16-issue test ran on 2026-12-08 and the class failed it, 9 of 16 (see [Result](#result-of-the-16-issue-test-2026-12-08)) · **Effort:** S (a brief and a verdict format on the investigation lane) · **Depends on:** the investigation lane (D99), P37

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

## Result of the 16-issue test, 2026-12-08

The class failed the test. The cost passed it.

| Check | Bar | Result |
|---|---|---|
| Classes that match the hand class | 13 of 16 or more | **9 of 16** |
| Issues of a passing mission classed `reproduced` | 11 of 11 | **6 of 11** |
| A triage costs less than its mission | every one | every one: $0.07 to $0.28 a triage, $2.11 to $15.52 a mission |

All 16 triages cost $2.15 together and ran in under 9 minutes, three at a time. Each stopped at `approve-conclusion`. Nobody approved one.

| Issue | Tree | By hand | Triage | Cost |
|---|---|---|---|---|
| #878 | before its mission | `reproduced` | `already-fixed` | $0.11 |
| #908 | before its mission | `reproduced` | `reproduced` | $0.09 |
| #921 | before its mission | `reproduced` | `reproduced` | $0.07 |
| #943 | before its mission | `reproduced` | `reproduced` | $0.15 |
| #944 | before its mission | `reproduced` | `reproduced` | $0.13 |
| #945 | before its mission | `reproduced` | `reproduced` | $0.15 |
| #961 | before its mission | `reproduced` | `not-reproduced` | $0.18 |
| #968 | before its mission | `reproduced` | `not-a-bug` | $0.19 |
| #970 | before its mission | `reproduced` | `reproduced` | $0.08 |
| #977 | before its mission | `reproduced` | `not-a-bug` | $0.28 |
| #979 | before its mission | `reproduced` | `not-a-bug` | $0.08 |
| #931 | today's master | `already-fixed` | `already-fixed` | $0.13 |
| #978 | today's master | `already-fixed` | `already-fixed` | $0.17 |
| #927 | today's master | `elsewhere` | `reproduced` | $0.13 |
| #981 | today's master | `needs-environment` | `not-reproduced` | $0.10 |
| #980 | today's master | `not-a-bug` | `not-a-bug` | $0.11 |

The seven that differ, from each conclusion's **Cause:**

- **#968, #977, #979: the list has no class for a wish.** The triage says "feature request", "usage", "a doc gap, not a failure of the code". Two of them then name what is missing: no helper at DN level (#968), fields the docs do not name (#979). The missions built those: a helper and its doc, a doc and a field. #977's mission changed the text of an error; the triage found every failure reported and saw nothing to change. The hand class called them `reproduced` because a mission followed. The list has no word for "the code does what it was written to do, and the issue asks for more".
- **#981 and #927: two classes fit, and the triage took the other one.** #981's conclusion says the cause "needs the reporter's environment" and its class is `not-reproduced`. #927's conclusion says "the type split lives in `@ldapjs/filter`" and its class is `reproduced`. The same issue, as ldap-gym#51, came out `elsewhere` on the pilot the day before. One issue, two runs, two classes.
- **#878: the issue was half fixed already.** The mission of #977 had merged the client side before #878's mission started. The triage tested that side and found it fixed. The mission of #878 changed the server side.
- **#961: a real miss.** The hand work needed eight probes. The triage found two nearby behaviours and called both "by design". The mission changed what the client does with a request sent after `unbind`, which neither of the two is.

What I did not check: I read the 16 conclusions and did not run their probes again. The hand classes are from the batches and the dry run, by the same agent that wrote this page.

What it means:

- The text of a conclusion is worth its price. At $0.13 it names the files, the commit and the gap, also when the class is wrong.
- The class is not yet a fact to act on. Nothing may start from it without a person: not a mission, not a closed issue. The comment on the issue (D219) carries a class a person approved, and that stays the rule.
- The list and its tie-breaks need a second version before the test runs again: a class for a wish, and an order for the cases where two classes fit. [P48](P48-triage-to-spec.md) holds both.

Evidence: `experiments/t16-2026-12-08/` in the gym's factory data (the store, the runner's log, the 16 issue snapshots, the 16 conclusions). The trees were local clones of the gym with a recorded forge answer in place of `gh`, so nothing was written to GitHub.

## The test again with the class list v2, 2026-12-09

[P48](P48-triage-to-spec.md) part 1 added a class `wish`, an order for three ties, and asked the triage to name each reading it tested (D220). The 16 issues ran twice on the same trees. With `wish` as the hand class of #968, #977 and #979:

| Check | Bar | Run 1 | Run 2 |
|---|---|---|---|
| Classes that match the hand class | 13 of 16 | **11** | **10** |
| The two runs give the same class | 14 of 16 | **14** | |

The match failed again. The agreement passed, at its bar.

- **Settled:** the two ties. #927 is `elsewhere` and #981 is `needs-environment` in both runs. #968 is `wish` in both.
- **Still missed, the same way in both runs:** #878 `already-fixed` (the half-fixed issue), #977 and #979 `not-a-bug` (the triage sees a usage question where a mission later built something), #980 `needs-environment` (by hand `not-a-bug`; the conclusion says the close comes from the reporter's Active Directory, so the new tie order sends it there: the hand class may be the wrong one).
- **Not stable:** #961 (`not-reproduced`, then `wish`) and #908 (`reproduced`, then `wish`).
- Both runs name the readings they tested, as asked. #961's conclusion now lists two, and still classes on neither the mission's.

So the class is steadier and closer, and still not a fact to act on. P48's parts 2 and 3 read no class, and hold as written.

The cost of these two runs is not known per triage: the same mission name in the same folder counts the earlier runs' tokens too. Both runs together are under $6 at the provider. I read the conclusions of the misses and did not run their probes. Evidence: `experiments/t16-2026-12-08/store-v2h.db` and `store-v2i.db`.

## Open questions for Rode

- Do `already-fixed` and `elsewhere` post a comment on the issue? Decided on 2026-12-08: yes, a fixed sentence with the approved class and nothing else (D219).
- How many probes before `not-reproduced`? Draft: the investigator's existing limit.
