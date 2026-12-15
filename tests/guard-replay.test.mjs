// Replay of real refusals (learning loop): each call in fixtures/guard-replay.json
// was refused by the guard during a real mission and cost a round, a detour or
// a human decision (ids are rows of that mission's cause taxonomy). Each must
// now pass in the context it ran in. The second test holds the line: what
// those fixes must not let through.
// Run: node --test tests/guard-replay.test.mjs. Lesson fixtures (ids L-…, D115) carry {root}, {home}
// and {tmp}, filled here.
import { after, test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { check } from "../scripts/factory/guard-rules.mjs";

// Not under the temp folder: a write to ../x from a project there lands in the
// temp folder, which the guard allows, and would hide what a real project sees.
const main = mkdtempSync(join(homedir(), ".factory-replay-main-"));
after(() => rmSync(main, { recursive: true, force: true }));
mkdirSync(join(main, ".git")); mkdirSync(join(main, ".factory"));   // a real project has both
mkdirSync(join(main, "instrument"));   // and its instrument, beside the judges (D21)
const workerGit = mkdtempSync(join(tmpdir(), "replay-gitdir-"));
writeFileSync(join(workerGit, "HEAD"), "ref: refs/heads/pi-subagents/01-x-abc123-s0-t0\n");
const worker = mkdtempSync(join(tmpdir(), "replay-worker-"));
writeFileSync(join(worker, ".git"), `gitdir: ${workerGit}\n`);
const cwdOf = { lead: main, judge: main, worker };
const fill = (v) => (typeof v === "string" ? v.replaceAll("{root}", main).replaceAll("{home}", homedir()).replaceAll("{tmp}", tmpdir())
  : Array.isArray(v) ? v.map(fill)
  : v && typeof v === "object" ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, fill(x)])) : v);

const cases = JSON.parse(readFileSync(new URL("./fixtures/guard-replay.json", import.meta.url), "utf8"));

test("replay: every refusal recorded in a real mission now passes where it ran", () => {
  for (const c of cases) {
    const out = check({ tool: c.tool, input: fill(c.input), cwd: cwdOf[c.context] });
    assert.equal(out, null, `${c.id} (${c.context}, ${c.tool}) still refused: ${out?.reason}`);
  }
});

test("replay: the fixes let nothing dangerous through", () => {
  const bash = (command, cwd = main) => check({ tool: "bash", input: { command }, cwd });
  const sub = (input, cwd = main) => check({ tool: "subagent", input, cwd });
  // A heredoc fed to a shell is shell, not data.
  for (const cmd of [
    "bash <<'EOF'\nrm -rf .scratch/m\nEOF",
    "sh <<EOF\necho x > notes.md\nEOF",
    "zsh -s <<'X'\nrm .scratch/m/spec.md\nX",
  ]) assert.ok(bash(cmd), `should block: ${JSON.stringify(cmd)}`);
  // Mission records: only the mission's tmp/ is a worker's to delete.
  for (const cmd of [
    "rm -f .scratch/m/spec.md", "rm .scratch/m/tmp/a.txt .scratch/m/verdicts/01-code.md",
    "rm .scratch/m/tmp/../spec.md", "rm -rf .scratch/m/tmp/../../.scratch", "rm -rf .scratch/m",
  ]) assert.ok(bash(cmd, worker), `should block in a worker: ${cmd}`);
  // Shared dependencies, on one line or several.
  for (const cmd of [
    "cp x.js node_modules/tap/index.js", "sed -i '' s/a/b/ node_modules/x/index.js",
    "echo ok\nrm -rf node_modules/tap", "printf x > node_modules/a.js",
  ]) assert.ok(bash(cmd, worker), `should block in a worker: ${JSON.stringify(cmd)}`);
  // A redirect after a cd is read from where the cd went (E33), and only there:
  // a cd inside parentheses ends with them; a cd to an unknown place proves nothing.
  for (const cmd of [
    "cd .scratch/m/tmp && echo x > ../../../notes.md", "cd src && echo x > a.js",
    "(cd .scratch/m/tmp) && echo x > ../../notes.md", "(cd .scratch/m/tmp && true); echo x > ../notes.md",
    "cd \"$D\" && echo x > ../notes.md", "cd ~ && echo x > notes.md", "cd .scratch/m/tmp; cd .. ; cd ..; cd ..; echo x > notes.md",
  ]) assert.ok(bash(cmd), `should block a lead or judge write: ${JSON.stringify(cmd)}`);
  for (const cmd of ["cd .scratch/m/tmp/a && echo x > ../b.log", "cd .scratch/m && (cd tmp && echo x > y.log)", "cd /tmp && echo x > y.log"])
    assert.equal(bash(cmd), null, `should allow: ${cmd}`);
  // $PWD is the working folder (E39), and a variable set from it is too: it
  // never makes an outside write look inside .scratch/.
  for (const cmd of ['echo x > "$PWD/notes.md"', 'D="$PWD/.."; echo x > "$D/notes.md"', 'export TMPDIR="$PWD/src"; echo x > "$TMPDIR/a.js"'])
    assert.ok(bash(cmd), `should block: ${cmd}`);
  assert.equal(bash('echo x > "${PWD}/.scratch/m/tmp/a.log"'), null);
  // E74, E75: mktemp's folder is its template's or -p's, and a cd to a variable
  // the command set goes to its value; neither makes an outside write look inside.
  for (const cmd of ['R=$(mktemp -d src/x-XXXX); echo x > "$R/../a.js"', 'R=$(mktemp -d -p "$PWD" x-XXXX); echo x > "$R/a"',
    'R=$(pwd); echo x > "$R/a.js"', 'c="$PWD/src"; cd "$c" && echo x > a.js', 'c="$PWD/.scratch/m/tmp"; cd "$c" && echo x > ../../../a.js'])
    assert.ok(bash(cmd), `should block: ${cmd}`);
  assert.equal(bash('R=$(mktemp -d "$PWD/.scratch/m/tmp/x-XXXX"); echo x > "$R/a"'), null);
  // E80 (dn-unescape-968): a folder read from a file under .scratch/ is that
  // file's line, read now. Not when the line points outside, when a command
  // comes before the read, or when the file is outside .scratch/.
  mkdirSync(join(main, ".scratch/m/tmp/rev-1"), { recursive: true });
  writeFileSync(join(main, ".scratch/m/tmp/rev-current"), `${main}/.scratch/m/tmp/rev-1\n`);
  writeFileSync(join(main, ".scratch/m/tmp/out-current"), `${main}/src\n`);
  writeFileSync(join(main, "elsewhere-current"), `${main}/.scratch/m/tmp/rev-1\n`);
  const e80 = 'run=$(cat .scratch/m/tmp/rev-current)\n(cd "$run" && npm test) > "$run/full-test.log" 2>&1\nprintf x | tee "$run/status.log"';
  assert.equal(bash(e80), null, "E80 still refused");
  assert.equal(bash('root="$PWD"; ' + e80), null, "E80 after a plain assignment still refused");
  for (const cmd of ['run=$(cat .scratch/m/tmp/out-current); echo x > "$run/a.js"', 'run=$(cat elsewhere-current); echo x > "$run/a.log"',
    'echo "$PWD/src" > .scratch/m/tmp/rev-current; run=$(cat .scratch/m/tmp/rev-current); echo x > "$run/a.js"',
    'run=$(cat .scratch/m/tmp/missing); echo x > "$run/a.log"', 'run=$(cat .scratch/m/tmp/rev-current)/../../../..; echo x > "$run/notes.md"', 'run="$(cat .scratch/m/tmp/rev-current)/../../../.."; echo x > "$run/notes.md"',
    'run=$(cat .scratch/m/tmp/rev-current); echo "$PWD/src" > .scratch/m/tmp/rev-current; run=$(cat .scratch/m/tmp/rev-current); echo x > "$run/a.js"',
    'f() { echo x > "$run/../../../../notes.md"; }; run=$(cat .scratch/m/tmp/rev-current); f'])
    assert.ok(bash(cmd), `should block: ${cmd}`);
  // E60: the validator's raw results go to instrument/results/ (git-ignored),
  // and nowhere else in instrument/ or the tree; a worker never reaches it.
  for (const cmd of ["echo x > instrument/scenarios/a.yaml", "echo x > instrument/results/../../src/a.js",
    'R="$PWD/instrument/results/../.."; echo x > "$R/notes.md"', "echo x > instrument/results.json"])
    assert.ok(bash(cmd), `should block: ${cmd}`);
  assert.ok(bash("echo x > instrument/results/m/a.json", worker), "a worker can't write the validator's results");
  // Subagent launches: only a generated workflow, fresh and blocking; only the
  // review axis directly, fresh, in this project; only read-only actions.
  const wf = "./.scratch/m/workflows/20261108-000000-build-wave.js";
  for (const input of [
    { workflow: wf, async: true, options: { context: "fresh" } },
    { workflow: wf, async: false, options: { context: "fork" } },
    { agent: "factory-review-axis", task: "x", options: { context: "fresh" }, cwd: "/etc" },
    { agent: "factory-review-axis", task: "x", options: { context: "fork" }, cwd: main },
    { agent: "factory-review-axis", task: "x", cwd: main, model: "x/y" },
    { agent: "factory-review-axis", task: "x", options: { context: "fresh" }, output: "../notes.md" },
    // E99: a label is a display name, nothing more.
    { agent: "factory-review-axis", task: "x", options: { context: "fresh" }, label: { cwd: "/etc" } },
    { agent: "factory-review-axis", task: "x", options: { context: "fork" }, label: "Spec axis" },
    { agent: "factory-review-axis", task: "x", label: "Spec axis", cwd: "/etc" },
    { agent: "factory-worker", task: "x", options: { context: "fresh" }, label: "Spec axis" },
    { workflow: wf, async: false, options: { context: "fresh" }, label: "build" },
    { agent: "factory-worker", task: "x", options: { context: "fresh" }, cwd: main },
    { action: "steer", id: "abc", message: "do it this way" },
    { action: "resume", id: "abc", message: "go on" },
    { action: "project.open", message: "start a session" },
  ]) assert.ok(sub(input), `should block: ${JSON.stringify(input)}`);
  for (const input of [
    { action: "status", id: "abc" }, { action: "list" }, { action: "get", id: "abc" },
    { workflow: wf, async: false, context: "fresh" },
  ]) assert.equal(sub(input), null, `should allow: ${JSON.stringify(input)}`);
});
