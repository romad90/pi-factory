# P44. A model decides the merge (machinist's merge gate and auto-merge)

**Status:** rejected · **Effort:** — · **Depends on:** —

## What it is

machinist's default pipeline is checkout, implement, publish, merge-gate, merge (its README). The merge gate is a small model (`examples/factory/agents/merge-gate.md`, model `haiku`) that reads a policy from the default branch and decides. A deterministic check, the tripwire (`internal/ship/tripwire.go`, `CheckTripwire`), sends a change to a person when it touches `.github/workflows/`, the merge policy, migrations, or adds skipped tests. The engine checks PRs every minute and merges (`internal/ship/merge.go`, `Merge`).

## Why not

- The owner decided that a person keeps every merge. Sessions never merge (the brief of this proposal set; D141: "The person still merges").
- The factory's evidence says a model gate misses what CI and a person catch. Three gym PRs passed every factory gate and failed the project's CI (ledger rows 27 to 29). One of them reached master red (#34). A model merge gate would have merged more of them, not fewer.
- We already have the tripwire's useful part, and a wider one. On every worker patch, the patch guard refuses changes to CI, hooks, the factory and the instrument (D51). It also refuses deleted, skipped or focused tests. machinist's own open issue #791 (2026-11-30) says its tripwire misses `node:test`'s `skip:` option and `test.fixme`.

## What would reopen it

P22's condition: auto-merge for the lowest tier only, after evidence, with a revert-rate breaker. Not a model's judgement.

## Test that would show the rejection wrong

Count, over the next 20 merged mission PRs, how many a person changed or reverted after reading. If it is zero, a merge gate is worth a new proposal.
