// The scheduler's store (D203, P47 stage 1): every row of the state table,
// leases, the one intake, and the rebuild after the file is lost.
// Run: node --test tests/store.test.mjs   (Node 22.13 or newer)
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { open, ENDS, STATES, LEASE, RETRY_DELAY, MAX_RETRIES } from "../scripts/scheduler/store.mjs";

const lib = fileURLToPath(new URL("../scripts/scheduler/store.mjs", import.meta.url));
const R = "o/p";
const fresh = () => open(join(mkdtempSync(join(tmpdir(), "store-")), "store.db"));
// One job, taken by runner A at time 0.
const running = () => { const s = fresh(); s.enqueue({ repo: R, mission: "m" }, 0); return { s, t: s.take("A", [R], 0) }; };

test("intake: the same key twice makes one job", () => {
  const s = fresh();
  const a = s.enqueue({ repo: R, mission: "m", spec: "spec text" }, 1), b = s.enqueue({ repo: R, mission: "m" }, 2);
  assert.equal(a.created, true); assert.equal(b.created, false); assert.equal(b.job.id, a.job.id);
  assert.equal(s.jobs().length, 1); assert.equal(a.job.state, "queued"); assert.equal(a.job.kind, "mission");
  const t = s.enqueue({ key: "issue-7", repo: R, mission: "m2", issue: "the issue's text", kind: "triage", origin: "intake" }, 3);
  assert.deepEqual([t.created, t.job.issue, t.job.spec, t.job.kind], [true, "the issue's text", null, "triage"], "an issue's text is its own field, never the spec (D214)");
});

test("a file made before the triage intake gets the issue column", () => {
  const file = join(mkdtempSync(join(tmpdir(), "store-")), "store.db"), db = new DatabaseSync(file);
  db.exec("create table jobs (id integer primary key, key text not null unique, repo text not null, mission text not null, spec text, origin text, kind text not null default 'mission', state text not null default 'queued', retries integer not null default 0, not_before integer not null default 0, step text, question text, answer text, note text, created integer not null, updated integer not null)");
  db.close();
  assert.equal(open(file).enqueue({ repo: R, mission: "m", issue: "text" }, 1).job.issue, "text");
});

test("take: oldest queued job of a repository the runner serves, then none", () => {
  const s = fresh();
  s.enqueue({ repo: "other/x", mission: "a" }, 0); s.enqueue({ repo: R, mission: "b" }, 0); s.enqueue({ repo: R, mission: "c" }, 0);
  assert.equal(s.take("A", [], 1), null);
  const t = s.take("A", [R], 1);
  assert.equal(t.job.mission, "b"); assert.equal(t.leaseUntil, 1 + LEASE); assert.equal(s.job(t.job.id).state, "running");
  assert.equal(s.take("A", [R], 1).job.mission, "c");
  assert.equal(s.take("A", [R], 1), null, "the other repository's job is not this runner's");
});

test("state table: a draft PR is open", () => {
  const { s, t } = running();
  assert.equal(s.complete(t.run, "A", "pr_open", {}, 9).state, "pr_open");
  assert.equal(s.runs(t.job.id)[0].outcome, "pr_open");
  assert.equal(s.take("A", [R], 10), null);
});

test("state table: a human step frees the slot, and the answer queues the job again", () => {
  const { s, t } = running();
  s.enqueue({ repo: R, mission: "second" }, 0);
  const j = s.complete(t.run, "A", "waiting", { step: "approve-design", question: "Is the design right?" }, 5);
  assert.deepEqual([j.state, j.step, j.question], ["waiting", "approve-design", "Is the design right?"]);
  assert.equal(s.take("A", [R], 6).job.mission, "second", "with one slot, the second job starts while the first waits");
  assert.equal(s.answer(999, "yes", 7), null);
  const a = s.answer(j.id, "approve", 7);
  assert.deepEqual([a.state, a.answer], ["queued", "approve"]);
  assert.equal(s.take("A", [R], 8).job.answer, "approve", "the next run gets the answer");
  assert.equal(s.job(j.id).answer, null, "and gets it once");
  assert.equal(s.answer(j.id, "again", 9), null, "only a waiting job takes an answer");
});

test("state table: a provider error queues the job again after a delay, three times at most", () => {
  const { s, t } = running();
  let run = t.run, now = 0;
  for (let i = 1; i <= MAX_RETRIES; i++) {
    assert.equal(s.complete(run, "A", "paused", { note: "429" }, now).state, "queued");
    assert.equal(s.take("A", [R], now + RETRY_DELAY - 1), null, "not before the delay");
    now += RETRY_DELAY; run = s.take("A", [R], now).run;
  }
  const j = s.complete(run, "A", "paused", { note: "429" }, now);
  assert.equal(j.state, "failed"); assert.match(j.note, /paused 4 times: 429/);
});

test("state table: a failure fails the job, with the last lines", () => {
  const { s, t } = running();
  const j = s.complete(t.run, "A", "failed", { note: "run: STOP — next.sh failed" }, 3);
  assert.deepEqual([j.state, j.note], ["failed", "run: STOP — next.sh failed"]);
});

test("state table: a lease past its end is queued again; the fourth loss fails the job", () => {
  const { s, t } = running();
  let now = 0;
  assert.deepEqual(s.expire(now + LEASE), [], "a lease is good up to its last second");
  for (let i = 1; i <= MAX_RETRIES; i++) {
    now += LEASE + 1;
    const [j] = s.expire(now);
    assert.equal(j.state, "queued", `loss ${i}`);
    assert.equal(s.take("B", [R], now).job.id, t.job.id, "another runner takes it up at once");
  }
  const [j] = s.expire(now + LEASE + 1);
  assert.equal(j.state, "failed"); assert.match(j.note, /lost 4 times/);
  assert.deepEqual(s.runs(t.job.id).map((r) => r.outcome), ["lost", "lost", "lost", "lost"]);
});

test("jobs: the person's decisions come from the latest snapshot a run sent (D226)", () => {
  const { s, t } = running();
  assert.equal(s.jobs()[0].decisions, null, "no snapshot yet: no count");
  s.heartbeat(t.run, "A", JSON.stringify({ step: "review", interventions: { human: 3, auto: 2 } }), 500);
  assert.equal(s.jobs()[0].decisions, 3);
});

test("heartbeat: renews the lease, keeps the snapshot, and says no once the run is lost", () => {
  const { s, t } = running();
  assert.equal(s.heartbeat(t.run, "A", '{"step":"build"}', 500), true);
  assert.deepEqual(s.expire(LEASE + 1), [], "renewed");
  assert.equal(s.heartbeat(t.run, "A", null, 600), true);
  assert.equal(s.runs(t.job.id)[0].snapshot, '{"step":"build"}', "a heartbeat with no snapshot keeps the last one");
  assert.equal(s.heartbeat(t.run, "B", null, 601), false, "another runner's token cannot renew it");
  assert.equal(s.complete(t.run, "B", "pr_open", {}, 601), null, "nor end it");
  s.expire(600 + LEASE + 1);
  assert.equal(s.heartbeat(t.run, "A", null, 600 + LEASE + 2), false, "the runner learns it lost the run");
  assert.equal(s.complete(t.run, "A", "pr_open", {}, 600 + LEASE + 2), null, "and its late report changes nothing");
  assert.equal(s.job(t.job.id).state, "queued");
  assert.throws(() => s.complete(t.run, "A", "lost", {}, 0), /cannot report its own run lost/);
});

test("a reviewer's comment queues the job again with an amendment, once per comment (D222)", () => {
  const { s, t } = running();
  assert.equal(s.rework(t.job.id, "add a test", 50, 1), null, "no PR yet");
  s.complete(t.run, "A", "pr_open", { step: "mr-open", question: "q" }, 2);
  const j = s.rework(t.job.id, "add a test", 50, 3);
  assert.deepEqual([j.state, j.answer, j.seen, j.step, j.question], ["queued", "amend add a test", 50, null, null]);
  const again = s.take("A", [R], 4); s.complete(again.run, "A", "pr_open", {}, 5);
  assert.equal(s.rework(t.job.id, "add a test", 50, 6), null, "the same comment read again changes nothing");
  assert.equal(s.rework(t.job.id, "older", 40, 6), null, "nor an older one");
  assert.equal(s.prs([R])[0].seen, 50, "the runner learns which comment was the last one acted on");
  assert.equal(s.pr(t.job.id, "failed", 7).state, "ci_failed");
  assert.equal(s.rework(t.job.id, "fix the build", 60, 8).state, "queued", "a red CI does not stop a reviewer's change");
  const m = running(); m.s.complete(m.t.run, "A", "pr_open", {}, 2); m.s.pr(m.t.job.id, "merged", 3);
  assert.equal(m.s.rework(m.t.job.id, "too late", 50, 4), null, "a merged pull request takes no change");
});

test("pull request: the project's CI moves the job, a closed PR ends it", () => {
  const { s, t } = running();
  assert.equal(s.pr(t.job.id, "failed", 1), null, "no PR yet");
  s.complete(t.run, "A", "pr_open", {}, 2);
  assert.equal(s.pr(t.job.id, "failed", 3).state, "ci_failed");
  assert.equal(s.pr(t.job.id, "passed", 4).state, "pr_open");
  assert.equal(s.pr(t.job.id, "passed", 4), null, "the same state again changes nothing");
  assert.deepEqual(s.prs([R]).map((j) => j.id), [t.job.id]); assert.deepEqual(s.prs(["other/x"]), []);
  const c = s.pr(t.job.id, "closed", 5);
  assert.deepEqual([c.state, c.note], ["closed", "the pull request is closed without a merge"]);
  assert.equal(s.pr(t.job.id, "failed", 6), null);
  assert.deepEqual(s.prs([R]), []);
  const m = running(); m.s.complete(m.t.run, "A", "pr_open", {}, 2);
  assert.deepEqual([m.s.pr(m.t.job.id, "merged", 3).state, m.s.job(m.t.job.id).note], ["closed", "the pull request is merged"]);
});

test("state table: a mission that ends at its report is done, and nothing starts it again (D216)", () => {
  const s = fresh(), id = s.enqueue({ repo: R, mission: "t" }, 0).job.id;
  const j = s.complete(s.take("A", [R], 0).run, "A", "done", { step: "report", question: "the class is not-a-bug", doc: "# Why" }, 1);
  assert.deepEqual([j.state, j.step, j.question, j.doc], ["done", "report", "the class is not-a-bug", "# Why"]);
  assert.equal(s.answer(id, "go", 2), null);
  assert.equal(s.take("A", [R], 3), null);
  s.rebuild([{ repo: R, mission: "u", step: "report", human: true, next: "ended" }], "B", 4);
  assert.equal(s.jobs()[1].state, "done");
});

test("every way a run ends has a row, and every row a test above", () => {
  assert.deepEqual(Object.keys(ENDS).sort(), ["done", "failed", "lost", "paused", "pr_open", "waiting"]);
});

test("rebuild: a lost file comes back with the same states, from what the runners find (D209)", () => {
  const s = fresh();
  for (const m of ["waits", "open", "works"]) s.enqueue({ repo: R, mission: m }, 0);
  s.complete(s.take("A", [R], 0).run, "A", "waiting", { step: "approve-tickets", question: "approve the tickets" }, 1);
  s.complete(s.take("A", [R], 0).run, "A", "pr_open", {}, 1);
  s.take("A", [R], 0);
  const row = (j) => [j.mission, j.state, j.step, j.question], before = s.jobs().map(row);
  const found = [
    { repo: R, mission: "waits", step: "approve-tickets", human: true, next: "approve the tickets" },
    { repo: R, mission: "open", step: "mr-open", human: false },
    { repo: R, mission: "works", running: true },
  ];
  const again = fresh();
  assert.notEqual(again.id, s.id, "each file has its own name");
  const kept = again.rebuild(found, "A", 9);
  assert.deepEqual(again.jobs().map(row), before);
  assert.deepEqual(kept.map((k) => [k.repo, k.mission]), [[R, "works"]]);
  assert.equal(again.heartbeat(kept[0].run, "B", null, 10), false, "the run is runner A's");
  assert.equal(again.heartbeat(kept[0].run, "A", null, 10), true, "and it goes on under its new id");
  assert.deepEqual(again.rebuild(found, "A", 11), [], "a second report changes nothing");
  assert.equal(again.jobs().length, 3); assert.equal(again.runs(again.jobs()[2].id).length, 1);
});

test("rebuild: a mission the intake queued under an issue's key is the same job, not a second one (D214)", () => {
  const s = fresh();
  const id = s.enqueue({ key: `${R}#issue-7`, repo: R, mission: "triage-7-x", origin: "intake", kind: "triage" }, 0).job.id;
  s.complete(s.take("A", [R], 0).run, "A", "done", { step: "report" }, 1);
  assert.deepEqual(s.rebuild([{ repo: R, mission: "triage-7-x", step: "report", human: true, next: "ended" }], "B", 2), []);
  assert.deepEqual(s.jobs().map((j) => [j.id, j.state, j.origin]), [[id, "done", "intake"]]);
});

test("rebuild: nothing starts on its own, and only a rebuilt job that never ran is taken back (D209)", () => {
  // A mission in progress that no runner has waits for a person's "go".
  const s = fresh();
  s.rebuild([{ repo: R, mission: "b", step: "build", human: false }, { repo: R, mission: "c", step: "ci-failed", human: true, next: "fix CI" }, { repo: R, mission: "d", step: "closed" }, { repo: R, mission: "e" }], "A", 0);
  assert.deepEqual(s.jobs().map((j) => j.state), ["waiting", "ci_failed", "closed", "waiting"]);
  assert.deepEqual(s.jobs().filter((j) => j.state === "waiting").map((j) => j.step), ["build", "unknown"]);
  assert.match(s.jobs()[0].question, /Answer "go"/);
  assert.equal(s.take("A", [R], 1), null, "a rebuild queues nothing");
  s.answer(s.jobs()[0].id, "go", 2);
  assert.equal(s.take("A", [R], 3).job.mission, "b");
  // A job a person queued is not a runner's to take by a report.
  const own = fresh(); own.enqueue({ repo: R, mission: "q" }, 0);
  assert.deepEqual(own.rebuild([{ repo: R, mission: "q", running: true }], "A", 1), []);
  assert.equal(own.jobs()[0].state, "queued");
  // Runner B reported the mission first; runner A, which runs it, still keeps its run.
  const two = fresh();
  two.rebuild([{ repo: R, mission: "w", step: "build" }], "B", 0);
  assert.equal(two.rebuild([{ repo: R, mission: "w", running: true }], "A", 1).length, 1);
  assert.equal(two.jobs()[0].state, "running");
  // Its lease ended: the run is lost, and no report takes it back.
  two.expire(1 + LEASE + 1);
  assert.deepEqual(two.rebuild([{ repo: R, mission: "w", running: true }], "A", LEASE + 3), []);
  assert.equal(two.jobs()[0].state, "queued");
  // The file's name stays with the file.
  const file = join(mkdtempSync(join(tmpdir(), "store-")), "store.db"), a = open(file), id = a.id; a.close();
  assert.equal(open(file).id, id);
});

test("two runners, 100 jobs, two processes: every job runs once", async () => {
  const dir = mkdtempSync(join(tmpdir(), "store-race-")), file = join(dir, "store.db"), taker = join(dir, "taker.mjs");
  const s = open(file);
  for (let i = 0; i < 100; i++) s.enqueue({ repo: R, mission: `m${i}` }, 0);
  writeFileSync(taker, `import { open } from ${JSON.stringify(lib)};
const s = open(${JSON.stringify(file)}); let n = 0;
while (s.take(process.argv[2], [${JSON.stringify(R)}], 1)) n++;
console.log(n);`);
  const one = (name) => new Promise((done, fail) => {
    let out = ""; const p = spawn(process.execPath, ["--no-warnings", taker, name]);
    p.stdout.on("data", (d) => { out += d; }); p.on("error", fail);
    p.on("close", (code) => (code === 0 ? done(Number(out)) : fail(new Error(`taker ${name} exited ${code}`))));
  });
  const [a, b] = await Promise.all([one("A"), one("B")]);
  assert.equal(a + b, 100, `A took ${a}, B took ${b}`);
  for (const j of s.jobs()) assert.equal(s.runs(j.id).length, 1, `${j.mission} has one run`);
});

test("cost: a run keeps the last cost its runner reported, and spent() sums the runs since a time (D207)", () => {
  const s = fresh();
  s.enqueue({ repo: R, mission: "a" }, 0); s.enqueue({ repo: R, mission: "b" }, 0);
  const a = s.take("A", [R], 100), b = s.take("A", [R], 200);
  assert.equal(s.spent(0), 0);
  s.heartbeat(a.run, "A", null, 110, 1.25);
  s.heartbeat(a.run, "A", null, 120);                 // a heartbeat with no cost keeps the last one
  s.heartbeat(b.run, "A", null, 210, "a lot");        // not a number: ignored
  s.heartbeat(b.run, "A", null, 215, -3);             // not a cost: ignored
  assert.equal(s.spent(0), 1.25);
  s.complete(a.run, "A", "pr_open", { cost: 2 }, 130);
  s.complete(b.run, "A", "failed", {}, 220);
  s.heartbeat(b.run, "A", null, 230, 0.5);            // a run that ended takes no more cost
  assert.deepEqual([s.runs(a.job.id)[0].cost, s.runs(b.job.id)[0].cost], [2, 0]);
  assert.equal(s.spent(0), 2); assert.equal(s.spent(150), 0); assert.equal(s.spent(100), 2);
});

test("cost: take says what the job's earlier runs reported, so the next run reports only its own (#261)", () => {
  const { s, t } = running();
  assert.equal(t.spent, 0);
  s.complete(t.run, "A", "paused", { cost: 0.93 }, 10);
  assert.equal(s.take("B", [R], 10 + RETRY_DELAY).spent, 0.93);
});

test("cost: a file made before the cap gets the column, and keeps its rows (D207)", () => {
  const file = join(mkdtempSync(join(tmpdir(), "store-")), "store.db");
  const old = new DatabaseSync(file);
  old.exec("create table runs (id integer primary key, job_id integer not null, runner text not null, started integer not null, lease_until integer not null, heartbeat integer not null, snapshot text, ended integer, outcome text); insert into runs (job_id, runner, started, lease_until, heartbeat) values (1, 'A', 5, 605, 5);");
  old.close();
  const s = open(file);
  assert.equal(s.spent(0), 0);
  assert.equal(s.runs(1)[0].cost, 0);
  s.close(); open(file).close();   // a second open changes nothing
});

// Every order of calls, not the orders someone thought of: a breadth-first walk
// of the real store (two runners, one mission), with the rules checked after
// each call. A broken rule prints a shortest sequence that breaks it.
// ponytail: bounded at DEPTH, the states have no end (runs pile up). Losing a
// lease four times takes 12 calls, so the retry limit is out of reach here; raise DEPTH to 13 to walk it (about 30 s).
test("walk: the rules hold after every sequence of 9 calls", () => {
  const DEPTH = 9, M = { repo: R, mission: "m" };
  const A = {
    "enqueue": (s, c) => s.enqueue(M, c.now),
    "tick lease": (s, c) => { c.now += LEASE + 1; },
    "tick retry": (s, c) => { c.now += RETRY_DELAY; },
    "expire": (s, c) => s.expire(c.now),
    "answer": (s, c) => s.answer(1, "go", c.now),
    "rebuild: A has the run": (s, c) => s.rebuild([{ ...M, running: true }], "A", c.now),
    "rebuild: B sees mr-open": (s, c) => s.rebuild([{ ...M, step: "mr-open" }], "B", c.now),
    "rebuild: B sees closed": (s, c) => s.rebuild([{ ...M, step: "closed" }], "B", c.now),
    "rebuild: B sees a human step": (s, c) => s.rebuild([{ ...M, step: "plan-review", human: true, next: "ok?" }], "B", c.now),
  };
  for (const w of ["passed", "failed", "closed", "merged"]) A[`pr ${w}`] = (s, c) => s.pr(1, w, c.now);
  A["rework"] = (s, c) => s.rework(1, "add a test", c.now, c.now);
  for (const r of ["A", "B"]) {
    A[`take ${r}`] = (s, c) => s.take(r, [R], c.now);
    for (const run of [1, 2]) {
      A[`heartbeat ${r} run ${run}`] = (s, c) => s.heartbeat(run, r, null, c.now, 1);
      for (const o of ["pr_open", "waiting", "paused", "failed", "done"]) A[`complete ${r} run ${run} ${o}`] = (s, c) => s.complete(run, r, o, {}, c.now);
    }
  }
  const replay = (path) => { const s = open(":memory:"), c = { now: 1000 }; for (const a of path) A[a](s, c); return [s, c]; };
  // What the next calls can tell apart: no ids, and of time only before or after now.
  const shape = (s, c) => JSON.stringify([
    s.jobs().map((j) => [j.state, j.retries, j.not_before > c.now, j.origin, j.answer, j.step]),
    s.jobs().flatMap((j) => s.runs(j.id).map((r) => [r.runner, r.ended === null ? r.lease_until < c.now : r.outcome])),
  ]);
  const broken = (was, s, a) => {
    for (const j of s.jobs()) {
      const open = s.runs(j.id).filter((r) => r.ended === null).length, from = was.find((b) => b.id === j.id)?.state;
      if (!STATES.includes(j.state)) return `unknown state ${j.state}`;
      if ((j.state === "running") !== (open === 1)) return `a ${j.state} job with ${open} open run(s)`;
      if (j.retries > MAX_RETRIES && j.state !== "failed") return `${j.retries} retries and not failed`;
      if (!from || from === j.state) continue;
      if (from === "failed") return `a failed job became ${j.state}`;
      // D209: a runner that still has the run takes a rebuilt job back, even one another runner saw closed.
      if ((from === "closed" || from === "done") && a !== "rebuild: A has the run") return `a ${from} job became ${j.state}`;
      if (j.state === "running" && !/^(take|rebuild)/.test(a)) return `a job began to run on "${a}"`;
    }
  };
  let frontier = [[]];
  const seen = new Set([shape(...replay([]))]);
  for (let d = 0; d < DEPTH; d++) {
    const next = [];
    for (const path of frontier) for (const a of Object.keys(A)) {
      const [s, c] = replay(path), was = s.jobs();
      A[a](s, c);
      const bad = broken(was, s, a);
      assert.equal(bad, undefined, `${bad}, after:\n  ${[...path, a].join("\n  ")}`);
      const k = shape(s, c);
      if (!seen.has(k)) { seen.add(k); next.push([...path, a]); }
      s.close();
    }
    frontier = next;
  }
  assert.ok(seen.size > 500, `the walk saw ${seen.size} states: too few to mean anything`);
});
