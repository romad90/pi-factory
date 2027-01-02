# Settings

Every `FACTORY_*` setting a person or a project may set, beyond the ones the [cheat sheet](../CHEATSHEET.md) explains where they are used. Most projects set none of these.

Set a setting in `.factory/commands.env` or in the environment. A few are read from the environment only: their line says so.

The headings follow the cheat sheet's sections.

## Once per laptop

- `FACTORY_PI_CMD` is the command that starts Pi, split on spaces. It defaults to `pi`. Set it only when Pi needs extra flags.
- `FACTORY_SRT_BIN` is the path of `srt`, the sandbox. It defaults to the `srt` on your PATH.
- `FACTORY_PI_BIN` is the Pi executable as one path, and spaces are allowed. When it is set, it replaces `FACTORY_PI_CMD`. Set it when Pi is not on your PATH.

## Once per target repo

- `FACTORY_AUTHOR` sets the name and email on factory commits. It defaults to `pi-factory <pi-factory@localhost>`. Set it to your bot identity.
- `FACTORY_COMMIT_TYPE` sets the conventional-commit type of integration commits. It defaults to the ticket's type. Set it when your history needs one type.
- `FACTORY_ALLOW_NO_TESTS` set to `1` lets integration run without a test command. It defaults to `0`. Use it only for a repo with no tests.
- `FACTORY_DEPS_LINKS` lists the folders each worktree links from your checkout, space-separated. It defaults to `node_modules .venv`.
- `FACTORY_TEST_FILES_CMD` runs only the patch's test files, with `{files}` replaced by them. Without it, the whole `FACTORY_TEST_CMD` suite runs.
- `FACTORY_SELF_CHECK_GATE` set to `1` makes each worker's self-check a gate, with one retry. It defaults to `0`.
- `FACTORY_MR_BLOCKED_BRANCHES` lists branch patterns that deploy when pushed. `mr.sh` refuses them.
- `FACTORY_MR_REVIEWER` names the merge request's reviewer. It defaults to the spec's `**Reviewer:**` line.
- `FACTORY_GITLAB_TOKEN_ENV` names the environment variable that holds the GitLab token. Never put the token itself here. It defaults to `GITLAB_TOKEN`.
- `FACTORY_GITLAB_API` is the API address of a self-hosted GitLab. It defaults to `https://<host>/api/v4`. `retro.sh` reads it from the environment only.
- `FACTORY_GATEWAY_PROD_RE` is a regular expression for gateway hosts that count as production. `env-check` warns when an agent routes there. Without it, a guess matches hosts named `prod` or `production`.
- `FACTORY_BEHAVIOR_PATHS_FILE` moves the behavior-paths list to another file. It defaults to `.factory/behavior-paths`.

## A mission

- `FACTORY_ROUND_LIMIT` is the number of fix rounds a ticket gets before it escalates to you. It defaults to `3`. Set it in the environment.
- `FACTORY_MODE`, `FACTORY_STABLE_REF`: read by `factory start` (D254) from the environment, `~/.pi-factory/start.env`, then the team's `start.env`. The first is the mode of a person who never chose one. The second is the branch or tag on origin that this machine follows; unset, the factory never updates itself.
- `FACTORY_TEAM_DIR` is the team's folder, by default `pi-factory-team` next to the factory. `PI_FACTORY_HOME` is the person's, by default `~/.pi-factory`.
- `FACTORY_REVIEW_MAX_LINES` is the most changed lines a person is asked to review at once (D256): added plus removed, tests included, without lockfiles, generated files and the mission's record. It defaults to `400`; `0` is no limit. A plan keeps to it. Real code may go a fifth over (480) before a person is asked (D259). Set it in `.factory/commands.env` or the environment.
- `FACTORY_MAX_COST` is how many dollars one mission may cost (D248). At the cap, `factory run` starts no new wave and stops for you. A wave that is running finishes, so a mission can pass the cap by one wave. It has no default; `0` is no cap. It counts only runs that report a cost.
- `FACTORY_SANDBOX` set to `srt` runs the agents and the project's own commands in a sandbox (D252, macOS). In `.factory/commands.env` it wins over the environment. It is off by default. The cheat sheet says what it closes.
- `FACTORY_MISSION_BRANCHES` set to `0` keeps a mission on the branch you started it from. It defaults to `1`, which gives each mission its own `mission/<f>` branch.
- `FACTORY_FROZEN_MAINTENANCE` lists paths that a maintenance mission may not change, space-separated. It defaults to `src/`. Set it in the environment.
- `FACTORY_CRITICAL_PATHS` is a regular expression for the paths that make a mission critical (D245). It replaces the default, which matches names such as `auth`, `security`, `payment` and `migration`.

## The quality bar (G5)

- `FACTORY_G5` set to `off` skips the G5 health check on the gate. It defaults to `on`. Use it only for a mission that started before G5 existed.
- `FACTORY_CODE_RE` is a regular expression for the files the health check counts as source. It defaults to the common source extensions in `lib.sh`. Set it in the environment.
- `FACTORY_EXCLUDE_RE` is a regular expression for paths the health check never measures. It defaults to the factory's own folders, `vendor`, `dist`, `build`, `coverage` and `node_modules`.
- `FACTORY_TEST_RE` is a regular expression for test files. It defaults to test folders and names such as `*.test.*`, `*.spec.*`, `*_test.go` and `*_test.py`.
- `FACTORY_GENERATED_RE` adds a regular expression for generated files the health check skips. It has no default.
- `FACTORY_MAX_FILE_LINES` sets how many lines make a source file large. It defaults to `400`.
- `FACTORY_MAX_NESTING` sets how deep a line may nest before it counts as deep. It defaults to `4`.
- `FACTORY_MUTATION_REPORT` is the mutation-test report that `measure.sh` reads. It defaults to `reports/mutation/mutation.json`.

## Safety: what agents can never do

- `FACTORY_GENERATED_DIRS_RE` is a regular expression for folders where the patch guard refuses new files, because they hold tool output. It defaults to reports, coverage, `.stryker-tmp`, `.nyc_output`, `htmlcov` and `mutants.out`.
- `FACTORY_INSTRUMENT_DIR` names the hidden folder of behavior cases that workers cannot see. It defaults to `instrument`.

## Commands you may run yourself

- `FACTORY_APPROVER` names the person written on each approval. It defaults to your git `user.name`. Set it when git has no name.
- `FACTORY_RESOLVER` set to `0` stops `human.sh ask` from answering a settled question by rule. It defaults to `1`.
- `FACTORY_NOTIFY` set to `0` turns notifications off. It defaults to `1`.
- `FACTORY_NOTIFY_CMD` is a shell command that runs for each notification, with `FACTORY_TITLE` and `FACTORY_MESSAGE` set. It defaults to the macOS or Linux notifier.
- `FACTORY_QUIET_MIN` sets how many minutes a worker may be silent before `status` shows it as quiet. It defaults to `10`.
- `FACTORY_STATUS_METRICS` set to `0` leaves the metrics out of `status.sh --all`; a file path makes it read them from that file. It defaults to `1`.
- `FACTORY_STATUS_CACHE` is a folder where `status.sh` keeps what merged missions show. `cockpit.sh` sets it; it has no default.
- `FACTORY_COCKPIT_PORT` is the port `cockpit.sh` serves on. It defaults to `7357`.
- `FACTORY_COCKPIT_EVERY` sets the seconds between the cockpit's refreshes. It defaults to `3`.
- `FACTORY_MR_URL` gives the merge request link that `retro.sh close` uses. It defaults to the first line of the mission's `mr.url`.
- `FACTORY_MR_BOT_USERS` lists usernames whose review comments are tools, not reviewers, space-separated. It has no default. Set it in the environment: `retro.sh` does not read `commands.env` for it.

## Gates and lanes

- `FACTORY_COMPARE` set to `0` stops the factory from running the whole suite before and after the mission ahead of each review and validation (D238). It defaults to `1`. Each comparison costs two to four runs of the suite, so turn it off when the suite is slow.
- `FACTORY_CI_CHECKS` set to `0` stops `next.sh` from reading the project's CI on an open pull request. It defaults to `1`. The read needs `gh` and a GitHub pull request.
- `FACTORY_MERGE_WAIT` is how many minutes `merge.sh` waits for one pull request's CI (D233), and `run.sh` for the CI of the one it opened (D247). It defaults to `30`; with `0`, `run.sh` does not wait. Set it in the environment.
- `FACTORY_MERGE_POLL` is how many seconds they wait between two reads of that CI. It defaults to `15`.
- `FACTORY_DOCS_RE` is a regular expression for documentation paths. A change that touches only these paths does not count as a code change at the gate. It defaults to `docs/` and top-level `.md` files.

## Troubleshooting

- If reviewers are slow to write verdicts, raise `FACTORY_COLLECT_WAIT`, in seconds. It defaults to `60`.
- `FACTORY_RESUME_NOW=1 scripts/factory/pause.sh resume <f>` resumes a quota pause before its reset time. It is off by default.
- Each worktree gets `BOT_PORT` from `FACTORY_PORT_BASE` plus its worktree index. It defaults to `8100`. Change it if that port is taken.
- `FACTORY_SELF_CHECK_LINES` sets how many lines of a failed self-check are shown. It defaults to `40`.
- `FACTORY_LESSON_DEBUG=1` makes `learn-export` name the denied term in a refused lesson. It is off by default.

## Choose models with data (D98)

- `FACTORY_BENCH_CASE_MINUTES` is the wall-clock limit per bench case, in minutes. A case over it fails with gate `timeout`. It defaults to `45`; `0` means no limit.
- `FACTORY_JUDGE_CMD` is the command `score.sh` runs as judge, split on spaces. It defaults to `bash judge-pi.sh`, which runs Pi.
- `FACTORY_JUDGE_BIN` is one judge executable as a path, spaces allowed. When set, it replaces `FACTORY_JUDGE_CMD`.
- `FACTORY_JUDGE_MODELS` lists the judge models for `score.sh`, space-separated. It defaults to the factory's judge roles.
- `FACTORY_SCORE_SAMPLE` is how many runs per dimension `mr.sh` has judged when it keeps the mission's data. It defaults to `3`; `0` judges none. The sample is the same runs each time.
- `FACTORY_REMOTE_CHECKPOINT` makes `factory run` push the mission's commits to `refs/factory/<mission>` on `origin` after each step. That ref is not a branch: it opens no pull request. It defaults to `1`; `0` pushes nothing before the draft PR. `factory restore <mission>` brings a mission back from it. When the PR opens, the agents' working files and the saved tickets stay on that ref and leave the PR (D260); with `0` they stay in the PR.
- `FACTORY_SCHEDULER_PASSWORD` is the person's token on the scheduler's control plane. The control plane does not start without it. `factory enqueue` and `factory jobs` send it.
- `FACTORY_SCHEDULER_RUNNERS` lists the runners the control plane accepts, as `name:token,name:token`. A runner's token names it.
- `FACTORY_SCHEDULER_DB` is the control plane's SQLite file. It defaults to `store.db`; the image sets `/data/store.db`, on its volume.
- `FACTORY_SCHEDULER_PORT` is the port the control plane listens on. It defaults to `7400`.
- `FACTORY_SCHEDULER_DAY_CAP` is how many dollars the control plane's runs may cost in a day, from 00:00 UTC. At the cap no new run starts, and `factory jobs` says why; runs in progress finish. It defaults to `25`; `0` is no cap.
- `FACTORY_SCHEDULER_URL` is where `factory runner`, `factory enqueue` and `factory jobs` find the control plane. It defaults to `http://127.0.0.1:7400`.
- `FACTORY_INTAKE_PER_HOUR` is how many triages `factory intake` may queue in an hour. It defaults to `2`; `0` queues none. An issue past the limit waits for a later poll (D214).
- `FACTORY_INTAKE_ANSWER=off` keeps `factory intake` from writing to the forge. By default, when a person has approved a triage's class, the intake says the class in a comment on the issue, in a fixed text, and removes the label (D219).
- `FACTORY_RUNNER_TOKEN` is the token `factory runner` sends: one of the tokens in `FACTORY_SCHEDULER_RUNNERS`. The runner does not start without it.
- `FACTORY_CONTEXT_BUDGET` is the token budget `tokens.mjs` uses when `--budget` is not given. It defaults to `0`, no budget.
- `FACTORY_USAGE_DIRS` lists the folders `usage.sh` searches for Pi run records, space-separated. It defaults to `.pi/subagents`, `~/.pi/agent` and the temp folder.

## Where things live

- `FACTORY_DIR` is the folder for mission state, as one path segment. It defaults to `.scratch`. Set it in the environment.
- `FACTORY_DATA_DIR` is where retros, learning output and lesson files go, outside the repo. It defaults to `~/.pi-factory/data`.
- `FACTORY_ARCHIVE_DIR` is where archived runs go. It defaults to `pi-factory/archive` in the git common folder.
- `FACTORY_LEARN_DIR` is where `status` finds learning output. It defaults to `learn` beside the archive.
- `FACTORY_AGENTS_DIR` is the folder of agent definitions. It defaults to `.pi/agents/factory` if it exists, else the installed package's.
- `FACTORY_SKILLS_DIR` is the folder of pinned skills. It defaults to `.pi/skills`, else the installed package's.
- `FACTORY_CONTEXT_DIR` is where `context.sh` puts the cloned context. It defaults to `.factory/context`.
- `FACTORY_HEALTH_BASELINE` is the health ratchet file. It defaults to `.factory/health-baseline.json`.
- `FACTORY_LINT_BASELINE` is the committed lint baseline. It defaults to `.factory/lint-baseline.txt`.
- `FACTORY_BENCH_DIR` is the bench folder. It defaults to `.factory/bench`.
- `FACTORY_BENCH_WORKTREES` is where bench worktrees are made. They are never inside `.git`. It defaults to `~/.cache/pi-factory/bench`.
- `FACTORY_RUN_DIRS` lists the folders where `status` looks for pi-subagents run records, space-separated. It defaults to the temp folder's pi-subagents runs.
- `FACTORY_GITLAB_TOKEN_FILE` is a file that holds the GitLab token, with mode 600. It defaults to `~/.pi-factory/gitlab-token`.

## Plain writing (D111)

- `FACTORY_PROSE_MAX_WORDS` is the longest sentence the plain-writing check accepts, in words. It defaults to `25`.
- `FACTORY_PROSE_MAX_INSTRUCTION` is the longest instruction sentence, in words. It defaults to `20`.
