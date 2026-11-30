// The committee's seven numbers (D192), checked against values computed by
// hand on two small missions: one hands-off, one a person stepped into.
// Run: node --test tests/committee.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("../scripts/factory/committee.mjs", import.meta.url));
const repo = mkdtempSync(join(tmpdir(), "committee-"));
const T0 = 1764500000;
const sh = (cmd, args, at) => execFileSync(cmd, args, { cwd: repo, encoding: "utf8",
  env: { ...process.env, GIT_AUTHOR_DATE: `${at || T0} +0000`, GIT_COMMITTER_DATE: `${at || T0} +0000`, GIT_AUTHOR_NAME: "t", GIT_AUTHOR_EMAIL: "t@t", GIT_COMMITTER_NAME: "t", GIT_COMMITTER_EMAIL: "t@t" } });
const put = (f, text) => { mkdirSync(dirname(join(repo, f)), { recursive: true }); writeFileSync(join(repo, f), text); };
const lines = (n, tag = "l") => Array.from({ length: n }, (_, i) => `${tag}${i}\n`).join("");
const commit = (msg, at, script) => { sh("git", ["add", "-A"]); sh("git", ["commit", "-qm", script ? `${msg}\n\nFactory-Script: ${script}` : msg], at); };
const tsv = (...rows) => rows.map((r) => r.join("\t")).join("\n") + "\n";
const DEC = ["date", "ticket", "kind", "question", "answer", "scope", "who", "status"];
const USE = ["date", "run", "agent", "model", "input", "output", "cache_read", "cache_write", "cost", "turns", "duration_ms"];
const RUN = ["date", "workflow", "key", "agent", "model", "thinking"];
const use = (run, agent, cost) => ["d", run, agent, "m", 1, 1, 0, 0, cost, 1, 1];

sh("git", ["init", "-q", "-b", "main"]);
put("lib/a.js", lines(1)); commit("base", T0 - 100);

// Each build is followed by a record in the mission's folder, as integrate.sh and checkpoint.sh leave one.
// easy: one build commit, nobody stepped in.
put(".scratch/easy/spec.md", "# easy\n");
put(".scratch/easy/decisions.tsv", tsv(DEC, ["d", "-", "approve", "q", "a", "mission", "factory (auto)", "unreviewed"]));
put(".scratch/easy/runs.tsv", tsv(RUN, ["d", "w", "k", "factory-worker", "m", ""], ["d", "w", "k", "factory-reviewer", "m", ""]));
put(".scratch/easy/usage.tsv", tsv(USE, use("r1", "factory-contract-author", 0.5), use("r2", "factory-reviewer", 0.25)));
commit("spec", T0);
put("lib/a.js", lines(3)); put("test/a.test.js", lines(5)); put(".scratch/easy/journal/01.md", "done\n"); commit("feat(easy): 01", T0 + 1800, "integrate");

// hard: a rewrite, two reviews set aside, two steps by a person, a run listed twice.
sh("git", ["checkout", "-q", "-b", "hard", "HEAD~2"]);
put(".scratch/hard/spec.md", "# hard\n");
put(".scratch/hard/decisions.tsv", tsv(DEC, ["d", "-", "approve", "q", "a", "mission", "Ann", "unreviewed"], ["d", "-", "hand-edit", "q", "a", "mission", "Ann", "unreviewed"],
  ["d", "01", "test-on-base", "q", "a", "ticket", "issue file", "unreviewed"], ["d", "-", "auto", "q", "a", "mission", "factory (dependencies)", "unreviewed"]));
put(".scratch/hard/runs.tsv", tsv(RUN, ...[1, 2, 3].map(() => ["d", "w", "k", "factory-reviewer", "m", ""]), ["d", "w", "k", "factory-review-axis", "m", ""]));
put(".scratch/hard/usage.tsv", tsv(USE, use("r1", "factory-reviewer", 1), use("r1", "factory-reviewer", 1), use("r2", "factory-worker-heavy", 2), use("r3", "factory-validator", 0.5)));
commit("spec", T0);
put("lib/b.js", lines(4)); put("README.md", lines(3)); put("package-lock.json", lines(10)); put(".scratch/hard/journal/01.md", "done\n"); commit("feat(hard): 01", T0 + 3600, "integrate");
put("lib/b.js", lines(2) + lines(2, "x")); put("test/b.test.js", lines(6));
put(".scratch/hard/state/01.not-run-verdict.md", "x\n"); put(".scratch/hard/state/01.superseded-verdict.md", "x\n"); put(".scratch/hard/state/01.stuck", "x\n");
commit("fix(hard): 01", T0 + 3 * 3600);

const run = (...a) => sh("node", [script, ...a]);

test("a hands-off mission: no step by a person, one review, its own cost, its lines by kind", () => {
  sh("git", ["checkout", "-q", "main"]);
  assert.deepEqual(JSON.parse(run(".scratch/easy")), {
    personSteps: { total: 0, byKind: {}, automatic: 1, byHand: 0 }, reviewRuns: 1, reviewsSetAside: 0,
    cost: { total: 0.75, byRole: { contract: 0.5, review: 0.25 }, runs: 2 }, reworkLines: 0, hours: 0.5,
    lines: { production: { added: 2, deleted: 0 }, tests: { added: 5, deleted: 0 }, docs: { added: 0, deleted: 0 }, other: { added: 0, deleted: 0 } },
  });
});

test("a painful mission: steps by kind, a commit by hand, reviews set aside, each run counted once, rework, no lockfile lines", () => {
  sh("git", ["checkout", "-q", "hard"]);
  assert.deepEqual(JSON.parse(run(".scratch/hard")), {
    personSteps: { total: 2, byKind: { approve: 1, "hand-edit": 1 }, automatic: 2, byHand: 1 }, reviewRuns: 3, reviewsSetAside: 2,
    cost: { total: 3.5, byRole: { review: 1, build: 2, validate: 0.5 }, runs: 3 }, reworkLines: 2, hours: 3,
    lines: { production: { added: 4, deleted: 0 }, tests: { added: 6, deleted: 0 }, docs: { added: 3, deleted: 0 }, other: { added: 0, deleted: 0 } },
  });
  const [head, row] = run("--tsv", ".scratch/hard").trim().split("\n").map((l) => l.split("\t"));
  const col = (k) => row[head.indexOf(k)];
  assert.equal(head.length, row.length);
  assert.deepEqual([col("mission"), col("person_steps"), col("person_steps_by_kind"), col("hand_commits"), col("cost"), col("cost_contract"), col("rework_lines"), col("tests_added")], ["hard", "2", "approve 1, hand-edit 1", "1", "3.5", "", "2", "6"]);
});

test("a mission with no commit and no record yet reads as empty, not as an error", () => {
  put(".scratch/new/spec.md", "# new\n");
  const c = JSON.parse(run(".scratch/new"));
  assert.equal(c.hours, null); assert.equal(c.reworkLines, null); assert.equal(c.cost.total, 0);
  rmSync(join(repo, ".scratch/new"), { recursive: true });
});

test.after(() => rmSync(repo, { recursive: true, force: true }));
