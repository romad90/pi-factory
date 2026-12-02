// The scheduler's control plane (D204, P47 stage 1): its routes, who may call
// which, and a kill in the middle of runs.
// Run: node --test tests/scheduler-server.test.mjs   (Node 22.13 or newer)
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { serve, parseRunners } from "../scripts/scheduler/server.mjs";
import { LEASE } from "../scripts/scheduler/store.mjs";

const script = fileURLToPath(new URL("../scripts/scheduler/server.mjs", import.meta.url));
const RUNNERS = "A:token-a,B:token-b", R = "o/p";
const dbFile = () => join(mkdtempSync(join(tmpdir(), "sched-")), "store.db");
// call(base)(token, method, path, body) → [status, json]
const call = (base) => async (token, method, path, body) => {
  const r = await fetch(base + path, { method, headers: { ...(token ? { authorization: `Bearer ${token}` } : {}), "content-type": "application/json" }, body: body === undefined ? undefined : typeof body === "string" ? body : JSON.stringify(body) });
  return [r.status, r.status === 204 ? null : await r.json()];
};
// A control plane in this process, on a free port, with a clock the test moves.
async function plane(t) {
  const clock = { now: 1000 };
  const { server, tick } = serve({ db: dbFile(), password: "pw", runners: parseRunners(RUNNERS), now: () => clock.now });
  await new Promise((done) => server.listen(0, "127.0.0.1", done));
  t.after(() => new Promise((done) => { server.close(done); server.closeAllConnections(); }));
  return { api: call(`http://127.0.0.1:${server.address().port}`), clock, tick };
}

test("settings: no password, no start; runner tokens are name:token", () => {
  assert.throws(() => serve({ db: dbFile(), password: "", runners: [] }), /FACTORY_SCHEDULER_PASSWORD is not set/);
  assert.deepEqual(parseRunners(" A:x , B:y:z "), [{ name: "A", token: "x" }, { name: "B", token: "y:z" }]);
  assert.deepEqual(parseRunners(""), []);
  assert.throws(() => parseRunners("A"), /not name:token/);
});

test("who may call which route", async (t) => {
  const { api } = await plane(t);
  assert.deepEqual(await api(null, "GET", "/healthz"), [200, { ok: true }]);
  assert.equal((await api(null, "GET", "/api/jobs"))[0], 401);
  assert.equal((await api("wrong", "GET", "/api/jobs"))[0], 401);
  assert.equal((await api("token-a", "GET", "/api/jobs"))[0], 403, "a runner cannot list jobs");
  assert.equal((await api("token-a", "POST", "/api/jobs", { repo: R, mission: "m" }))[0], 403, "nor queue one");
  assert.equal((await api("pw", "POST", "/api/runner/poll", { repos: [R] }))[0], 403, "a person's token takes no run");
  assert.equal((await api("pw", "GET", "/api/nothing"))[0], 404);
  assert.equal((await api("pw", "POST", "/api/jobs", "{not json"))[0], 400);
  assert.equal((await api("pw", "POST", "/api/jobs", { repo: R }))[0], 400);
  assert.equal((await api("pw", "POST", "/api/jobs", { repo: R, mission: "m", spec: "x".repeat(1 << 20) }).catch(() => [413]))[0], 413, "a body over 1 MB is refused");
});

test("a mission from the intake to a draft PR, through a human step", async (t) => {
  const { api } = await plane(t);
  const [s1, a] = await api("pw", "POST", "/api/jobs", { repo: R, mission: "m", spec: "# Spec" });
  const [s2, b] = await api("pw", "POST", "/api/jobs", { repo: R, mission: "m" });
  assert.deepEqual([s1, s2, a.created, b.created, b.job.id], [201, 200, true, false, a.job.id], "the same key twice: one job");
  assert.equal((await api("token-a", "POST", "/api/runner/poll", { repos: ["other/x"] }))[0], 204);
  const [, run] = await api("token-a", "POST", "/api/runner/poll", { repos: [R] });
  assert.deepEqual([run.job.mission, run.job.spec], ["m", "# Spec"]);
  assert.equal((await api("token-b", "POST", "/api/runner/poll", { repos: [R] }))[0], 204, "one job, one runner");
  assert.equal((await api("token-a", "POST", `/api/runner/runs/${run.run}/heartbeat`, { snapshot: { step: "build" } }))[0], 200);
  assert.equal((await api("token-a", "POST", `/api/runner/runs/${run.run}/complete`, { outcome: "lost" }))[0], 400);
  const [, w] = await api("token-a", "POST", `/api/runner/runs/${run.run}/complete`, { outcome: "waiting", step: "approve-design", question: "Right?" });
  assert.deepEqual([w.job.state, w.job.step, w.job.question], ["waiting", "approve-design", "Right?"]);
  assert.equal((await api("pw", "POST", `/api/jobs/${a.job.id}/answer`, {}))[0], 400);
  assert.equal((await api("pw", "POST", `/api/jobs/${a.job.id}/answer`, { answer: "approve" }))[1].job.state, "queued");
  assert.equal((await api("pw", "POST", `/api/jobs/${a.job.id}/answer`, { answer: "approve" }))[0], 409, "only a waiting job takes an answer");
  const [, again] = await api("token-b", "POST", "/api/runner/poll", { repos: [R] });
  assert.equal(again.job.answer, "approve", "the next run, on any runner, gets the answer");
  assert.equal((await api("token-b", "POST", `/api/runner/runs/${again.run}/complete`, { outcome: "pr_open" }))[1].job.state, "pr_open");
  assert.deepEqual((await api("pw", "GET", "/api/jobs"))[1].jobs.map((j) => [j.mission, j.state]), [["m", "pr_open"]]);
});

test("runner A's token on runner B's run is refused", async (t) => {
  const { api } = await plane(t);
  await api("pw", "POST", "/api/jobs", { repo: R, mission: "m" });
  const [, run] = await api("token-b", "POST", "/api/runner/poll", { repos: [R] });
  assert.equal((await api("token-a", "POST", `/api/runner/runs/${run.run}/heartbeat`, {}))[0], 409);
  assert.equal((await api("token-a", "POST", `/api/runner/runs/${run.run}/complete`, { outcome: "pr_open" }))[0], 409);
  assert.equal((await api("pw", "GET", "/api/jobs"))[1].jobs[0].state, "running", "B's run is untouched");
});

test("a lease that ends: the job goes to another runner, and the first one is told to stop", async (t) => {
  const { api, clock, tick } = await plane(t);
  await api("pw", "POST", "/api/jobs", { repo: R, mission: "m" });
  const [, run] = await api("token-a", "POST", "/api/runner/poll", { repos: [R] });
  clock.now += LEASE + 1; tick();
  const [, other] = await api("token-b", "POST", "/api/runner/poll", { repos: [R] });
  assert.equal(other.job.mission, "m");
  assert.equal((await api("token-a", "POST", `/api/runner/runs/${run.run}/heartbeat`, {}))[0], 409);
});

// The real process, killed with SIGKILL as `docker kill` does.
const waitUp = async (base) => { for (let i = 0; i < 100; i++) { try { if ((await fetch(base + "/healthz")).ok) return; } catch {} await new Promise((r) => setTimeout(r, 50)); } throw new Error("the control plane did not start"); };
const start = async (db, port) => {
  const p = spawn(process.execPath, ["--no-warnings", script], { env: { ...process.env, FACTORY_SCHEDULER_DB: db, FACTORY_SCHEDULER_PORT: String(port), FACTORY_SCHEDULER_PASSWORD: "pw", FACTORY_SCHEDULER_RUNNERS: RUNNERS }, stdio: "ignore" });
  await waitUp(`http://127.0.0.1:${port}`);
  return p;
};
const killed = (p) => new Promise((done) => { p.on("close", done); p.kill("SIGKILL"); });

test("kill the control plane with runs in progress: no job is lost, none runs twice", async () => {
  const db = dbFile(), port = 20000 + (process.pid % 20000), api = call(`http://127.0.0.1:${port}`);
  let p = await start(db, port);
  try {
    for (const m of ["one", "two", "three"]) await api("pw", "POST", "/api/jobs", { repo: R, mission: m });
    const [, r1] = await api("token-a", "POST", "/api/runner/poll", { repos: [R] });
    const [, r2] = await api("token-b", "POST", "/api/runner/poll", { repos: [R] });
    await killed(p);
    await assert.rejects(api("token-a", "POST", `/api/runner/runs/${r1.run}/heartbeat`, {}), "down: the runner's heartbeat fails, and it retries");
    p = await start(db, port);
    assert.deepEqual((await api("pw", "GET", "/api/jobs"))[1].jobs.map((j) => [j.mission, j.state]), [["one", "running"], ["two", "running"], ["three", "queued"]]);
    assert.equal((await api("token-a", "POST", `/api/runner/runs/${r1.run}/heartbeat`, {}))[0], 200, "the run goes on under its lease");
    assert.equal((await api("token-b", "POST", `/api/runner/runs/${r2.run}/complete`, { outcome: "pr_open" }))[1].job.state, "pr_open");
    const [, r3] = await api("token-b", "POST", "/api/runner/poll", { repos: [R] });
    assert.equal(r3.job.mission, "three", "the queued job is offered once, and not the running ones");
    assert.equal((await api("token-b", "POST", "/api/runner/poll", { repos: [R] }))[0], 204);
  } finally { await killed(p); }
});

test("the process refuses to start without a password", async () => {
  const p = spawn(process.execPath, ["--no-warnings", script], { env: { ...process.env, FACTORY_SCHEDULER_DB: dbFile(), FACTORY_SCHEDULER_PASSWORD: "" }, stdio: ["ignore", "ignore", "pipe"] });
  let err = ""; p.stderr.on("data", (d) => { err += d; });
  const code = await new Promise((done) => p.on("close", done));
  assert.equal(code, 2); assert.match(err, /FACTORY_SCHEDULER_PASSWORD is not set/);
});
