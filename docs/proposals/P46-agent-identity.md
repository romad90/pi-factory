# P46. The factory acts on the forge under an identity of its own

**Status:** draft, third after P37 and P36 step 1 · **Effort:** M (an account, a machine user, `mr.sh`, the guard) · **Depends on:** P37, D101; P40 needs it

## Problem

The factory pushes, opens PRs and reads CI as the owner. `mr.sh` pushes with `git push -u origin` and the owner's credential helper (lines 216, 242, 267, 304). It opens PRs with the owner's `gh` (lines 226 to 236). `next.sh` reads CI with the same `gh` (D189).

That credential is open to every agent. Tested on 2026-12-01 with `check()` from `guard-rules.mjs` ([analysis](review-tactics-2026-12.md#p37-the-guard-and-the-forges-cli)):

- `gh auth token`, `gh repo delete x/y --yes` and `gh api -X PUT …/contents/…` pass for the lead, the judges and the workers.
- `git credential fill` returns a GitHub password from the macOS keychain, for every role.
- `~/.pi-factory/gitlab-token`, the file `mr.sh` documents, is readable by bash and by the read tool.

On this Mac `gh` keeps the token in the keyring, out of the scrub's reach (D100). Its scopes include `repo`, `workflow`, `delete_repo`, `admin:org` and `admin:enterprise`. P37 refuses the plain commands. D101 already says a script file the agent writes still reaches them. D101 names the backstop: "a user with only the keys it needs".

The record cannot tell who acted. The account `romad90` opened and merged all 19 merged mission PRs on ldap-gym. On 2026-11-29, 13 PRs went in within 52 minutes, two of them red. Nothing says whether the owner or a session clicked.

## Proposal

1. **A bot account on the forge.** GitHub allows one free machine account per person. Its fine-grained token covers the listed repositories only. It grants contents write, pull requests write, issues write, and checks read. It never grants administration, workflows, secrets or deletion. On GitLab, a project access token at the Developer role.
2. **`mr.sh` and `next.sh` use the bot's token, from a file.** `FACTORY_FORGE_TOKEN_FILE`, default `~/.pi-factory/forge-token`, mode 600, as `FACTORY_GITLAB_TOKEN_FILE` works today. `mr.sh` sets `GH_TOKEN` for its own `gh` calls. It pushes with a one-shot credential helper that reads the file, never the keychain. It asks the owner for review.
3. **Missions run as a macOS user of their own** (`factory`). That user holds the bot's token file, Pi and the model key, and nothing of the owner's. No keyring entry for `gh`, no SSH agent, no access to the owner's home folder. `factory run` from the owner's account starts the mission as that user, or refuses and names the command.
4. **The guard** (P37, extended): it refuses `gh`, `glab`, `hub` and `git credential` in command position. It refuses reads of `forge-token`, `gitlab-token`, `~/.config/gh` and `~/.config/glab-cli`, through bash and the read tool, for every role. The scripts that need the token run outside the agents, as today.
5. **The merge stays the owner's**, from the owner's own account. The bot never gets the right to merge. Where the forge allows it, branch protection asks for one approval. GitHub refuses an approval from a PR's own author, so the owner's approval of the bot's PR becomes a review on record.

## Trade-offs

| For | Against |
|---|---|
| A leaked token can push a branch and open a PR on the listed repositories, nothing more | One more account and one more machine user to keep |
| The forge's record says who did what: the bot opens, a person merges | Pi, its keys and the checkouts must work under the second user. Unknown until a spike |
| P40's intake comments as the factory, not as the owner | A fine-grained token expires. `doctor.sh` must warn before it does |
| Cheaper than P42's container, and it covers the keys first | The bot's own token is still readable by a script the agent writes. P42 closes that |

## Test that would show it failed

Run the P37 table as the `factory` user with `FACTORY_GUARD=off`. `gh auth token` must print only the bot's token, or nothing. `gh repo delete` and `gh api -X DELETE` must fail with 403. `git credential fill` for github.com must return no password of the owner's. `security find-generic-password -s gh:github.com` must find nothing. Then replay `ps-error-names-type`. It must reach a draft PR whose author is the bot, within 20% of its 19 minutes. If any owner credential shows, or the replay cannot open its PR, the proposal failed.

## Open questions for Rode

- A bot account or a GitHub App? Draft: an account first. An App needs a key and a token exchange in `mr.sh`, and gives the same scopes.
- Branch protection needs GitHub Pro or a public repository; ldap-gym returns 403 for it. Is the owner's rule enough on the gym until then? Draft: yes, with P36's `merge.sh` as the check.
