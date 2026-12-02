// factory enqueue and factory jobs (D206, P47 stage 1) through the dispatcher,
// against a real control plane.
// Run: node --test tests/jobs.test.mjs   (Node 22.13 or newer)
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFile, execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { serve } from "../scripts/scheduler/server.mjs";

const factory = fileURLToPath(new URL("../scripts/factory/factory.sh", import.meta.url));

// A control plane in this process, and a project folder whose origin is git@forge:acme/shop.git.
async function world(t, cap) {
  const { server, store } = serve({ cap, db: join(mkdtempSync(join(tmpdir(), "sched-")), "store.db"), password: "pw", runners: [{ name: "A", token: "token-a" }], now: () => 1000 });
  await new Promise((done) => server.listen(0, "127.0.0.1", done));
  t.after(() => new Promise((done) => { server.close(done); server.closeAllConnections(); }));
  const dir = realpathSync(mkdtempSync(join(tmpdir(), "jobs-")));
  execFileSync("git", ["init", "-q", dir]); execFileSync("git", ["-C", dir, "remote", "add", "origin", "git@forge:acme/shop.git"]);
  mkdirSync(join(dir, ".scratch/cart-total"), { recursive: true });
  writeFileSync(join(dir, ".scratch/cart-total/spec.md"), "# Cart total\n");
  const env = { ...process.env, FACTORY_SCHEDULER_URL: `http://127.0.0.1:${server.address().port}`, FACTORY_SCHEDULER_PASSWORD: "pw" };
  // run(args, env?) → { code, out }: never throws, the server lives in this process so the call is not blocking.
  const run = (args, e = env) => new Promise((done) => execFile("bash", [factory, ...args], { cwd: dir, env: e, encoding: "utf8" }, (err, stdout, stderr) => done({ code: err ? err.code : 0, out: stdout + stderr })));
  return { store, dir, env, run };
}

test("enqueue: the same spec twice makes one job, named from origin and the spec's folder", async (t) => {
  const { store, run } = await world(t);
  const first = await run(["enqueue", ".scratch/cart-total/spec.md"]);
  assert.deepEqual([first.code, first.out.trim()], [0, "queued: job 1, acme/shop cart-total"]);
  const second = await run(["enqueue", ".scratch/cart-total/spec.md"]);
  assert.deepEqual([second.code, second.out.trim()], [0, "already queued: job 1, acme/shop cart-total is queued; nothing changed"]);
  const jobs = store.jobs();
  assert.equal(jobs.length, 1);
  assert.deepEqual([jobs[0].repo, jobs[0].mission, jobs[0].spec, jobs[0].state], ["acme/shop", "cart-total", "# Cart total\n", "queued"]);
});

test("enqueue: --repo takes a URL, a loose file gives its name, a bad name is refused before the call", async (t) => {
  const { store, dir, run } = await world(t);
  writeFileSync(join(dir, "fix-login.md"), "# Fix login\n"); writeFileSync(join(dir, "Bad Name.md"), "x\n");
  assert.equal((await run(["enqueue", "fix-login.md", "--repo", "https://forge.example/other/api.git"])).out.trim(), "queued: job 1, other/api fix-login");
  const bad = await run(["enqueue", "Bad Name.md"]);
  assert.equal(bad.code, 2); assert.match(bad.out, /is not a mission name.*--mission/);
  assert.equal((await run(["enqueue", "Bad Name.md", "--mission", "good-name"])).code, 0);
  assert.equal((await run(["enqueue", "nowhere.md"])).code, 2);
  assert.deepEqual(store.jobs().map((j) => `${j.repo} ${j.mission}`), ["other/api fix-login", "acme/shop good-name"]);
});

test("jobs: lists each job with what it waits for; answer queues a waiting job again", async (t) => {
  const { store, run } = await world(t);
  assert.equal((await run(["jobs"])).out.trim(), "no job");
  await run(["enqueue", ".scratch/cart-total/spec.md"]);
  const taken = store.take("A", ["acme/shop"], 1000);
  store.complete(taken.run, "A", "waiting", { step: "approve", question: "approve the contract" }, 1000);
  const list = await run(["jobs"]);
  assert.match(list.out, /^ {3}1 {2}waiting {4}acme\/shop {2}cart-total\n {6}approve: approve the contract$/m);
  const answered = await run(["jobs", "answer", "1", "approve", "tickets"]);
  assert.deepEqual([answered.code, answered.out.trim()], [0, "answered: job 1 is queued; a runner takes it at its next free slot"]);
  assert.equal(store.job(1).answer, "approve tickets");
  const twice = await run(["jobs", "answer", "1", "go"]);
  assert.equal(twice.code, 2); assert.match(twice.out, /refused \(409\): this job is not waiting for a person/);
});

test("it says why it cannot: no token, a wrong token, nobody at the address", async (t) => {
  const { env, run } = await world(t);
  const none = await run(["jobs"], { ...env, FACTORY_SCHEDULER_PASSWORD: "" });
  assert.equal(none.code, 2); assert.match(none.out, /FACTORY_SCHEDULER_PASSWORD is not set/);
  assert.match((await run(["jobs"], { ...env, FACTORY_SCHEDULER_PASSWORD: "wrong" })).out, /refused \(401\): no valid token/);
  const away = await run(["jobs"], { ...env, FACTORY_SCHEDULER_URL: "http://127.0.0.1:1" });
  assert.equal(away.code, 2); assert.match(away.out, /does not answer/);
});

test("jobs: at the day's cap the second job stays queued, and jobs says why (D207)", async (t) => {
  const { store, dir, run } = await world(t, 5);
  writeFileSync(join(dir, "second-one.md"), "# Second\n");
  await run(["enqueue", ".scratch/cart-total/spec.md"]); await run(["enqueue", "second-one.md"]);
  const taken = store.take("A", ["acme/shop"], 1000);
  store.complete(taken.run, "A", "pr_open", { cost: 5.2 }, 1000);
  const list = await run(["jobs"]);
  assert.match(list.out, /^no new run starts: the day's cap is reached: runs cost \$5\.20 since 00:00 UTC, the cap is \$5\.00\. Queued jobs wait until 00:00 UTC, or until FACTORY_SCHEDULER_DAY_CAP is higher\n/);
  assert.match(list.out, /2 {2}queued {5}acme\/shop {2}second-one/);
  assert.equal(store.job(2).state, "queued");
});
