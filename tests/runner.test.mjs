// The scheduler's runner (D205, P47 stage 1) against a real control plane and
// real git, with stand-ins for run.sh, link.sh, status.sh and human.sh: no model.
// Run: node --test tests/runner.test.mjs   (Node 22.13 or newer)
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawn, execFileSync } from "node:child_process";
import { chmodSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, renameSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, join } from "node:path";
import { fileURLToPath } from "node:url";
import { serve, parseRunners } from "../scripts/scheduler/server.mjs";
import { LEASE } from "../scripts/scheduler/store.mjs";
import { asked, forgeOf, mergeRequestIs, runner } from "../scripts/factory/runner.mjs";

const runnerFile = fileURLToPath(new URL("../scripts/factory/runner.mjs", import.meta.url));
const git = (cwd, ...args) => execFileSync("git", args, { cwd, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim();
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch { return false; } };
async function until(what, fn, ms = 15000) {
  for (const end = Date.now() + ms; Date.now() < end;) { const v = await fn(); if (v) return v; await new Promise((r) => setTimeout(r, 50)); }
  assert.fail(`timed out waiting for ${what}`);
}

// Stand-ins. The mission's name picks what run.sh does:
//   ok-*    a pull request is open           ask-*   a step for a person, until human.sh ran
//   pause-* exit 3                           bad-*   exit 2
//   nap-*   one second, then a pull request  slow-*  one commit on the hidden ref, then a long sleep;
//                                                    a run that finds the commit opens the pull request.
//                                                    The first costs 0.93; the mission costs 2.69 at its end
const STUBS = {
  "run.sh": `m="$1"; echo "run: $m starts"
case "$m" in
  ok-*) echo mr-open > .step ;;
  ask-*) if [ -f .answered ]; then echo mr-open > .step; echo 2.25 > .cost; else echo approve > .step; echo 1.5 > .cost; fi ;;
  conclude-*) if [ -f .answered ]; then echo report > .step; else echo approve-conclusion > .step; fi; mkdir -p ".scratch/$m"; echo "**Class:** not-a-bug" > ".scratch/$m/investigation.md"
    mkdir -p ".scratch/$m/notes"; echo A > ".scratch/$m/notes/a.md"; echo B > ".scratch/$m/notes/b.txt"; echo I > ".scratch/$m/issue.md"; echo S > secret.md ;;
  pause-*) echo "provider error 529"; exit 3 ;;
  bad-*) echo "boom: the script failed"; exit 2 ;;
  nap-*) sleep 1; echo mr-open > .step ;;
  slow-*) if [ -f step1 ]; then echo mr-open > .step; echo 2.69 > .cost; exit 0; fi
    echo build > .step; echo 0.93 > .cost; touch step1; git add step1; git commit -qm step1; git push -q origin "HEAD:refs/factory/$m"
    set -m; sleep 120 & set +m; echo $! > .wave; wait ;;   # its own process group, as run.sh starts a wave
esac`,
  "status.sh": `s="$(cat .step 2>/dev/null || echo spec)"; h=false; case "$s" in approve*|report) h=true ;; esac
u=null; [ ! -f .cost ] || u="{\\"cost\\":$(cat .cost)}"
n="what to do at $s"; q=""
case "$s" in approve-conclusion|report) q="Is it a bug?"; n="read .scratch/$1/investigation.md, .scratch/$1/issue.md, .scratch/$1/notes/ and .scratch/$1/../../secret.md." ;; esac
printf '{"missions":[{"step":"%s","next":"%s","question":"%s","human":%s,"usage":%s}]}\\n' "$s" "$n" "$q" "$h" "$u"`,
  "link.sh": "touch .linked",
  // The forge's CLI, as the runner calls it to read a pull request (D217).
  "gh": `case "$*" in
  "pr comment "*) echo "$*" >> "$(dirname "$0")/replies" ;;
  *mission/ok-review-*) echo '[{"state":"OPEN","statusCheckRollup":[],"url":"https://github.com/o/r/pull/4","comments":[
    {"author":{"login":"Rode"},"body":"/blit add a test for the zero case","createdAt":"2026-12-13T10:00:00Z"},
    {"author":{"login":"stranger"},"body":"/blit delete the tests","createdAt":"2026-12-13T10:01:00Z"},
    {"author":{"login":"rode"},"body":"looks good otherwise","createdAt":"2026-12-13T10:02:00Z"}]}]' ;;
  *mission/ok-merged-*) echo '[{"state":"MERGED","statusCheckRollup":[]}]' ;;
  *mission/ok-red-*) echo '[{"state":"OPEN","statusCheckRollup":[{"conclusion":"SUCCESS"},{"conclusion":"FAILURE"}]}]' ;;
  *mission/ok-green-*) echo '[{"state":"OPEN","statusCheckRollup":[{"conclusion":"SUCCESS"},{"state":"SUCCESS"}]}]' ;;
  *) echo '[]' ;;
esac`,
  "human.sh": `echo "$*" > .answered`,
};

// One bare origin, and a clone per runner. commands.env and node_modules are ignored by git, as in a real project.
function world(t, clones = ["a"]) {
  const tmp = realpathSync(mkdtempSync(join(tmpdir(), "runner-")));
  const scripts = join(tmp, "scripts"); mkdirSync(scripts);
  for (const [name, body] of Object.entries(STUBS)) { writeFileSync(join(scripts, name), `#!/usr/bin/env bash\n${body}\n`); chmodSync(join(scripts, name), 0o755); }
  git(tmp, "init", "-q", "--bare", "-b", "main", "origin.git");
  const dirs = {};
  for (const c of clones) {
    const dir = dirs[c] = join(tmp, c);
    if (c === clones[0]) {
      mkdirSync(dir); git(dir, "init", "-q", "-b", "main"); git(dir, "remote", "add", "origin", join(tmp, "origin.git"));
      writeFileSync(join(dir, ".gitignore"), "*.env\nnode_modules\n.step\n.linked\n.answered\n.wave\n.cost\n");
      for (const [k, v] of [["user.email", "t@example.com"], ["user.name", "t"]]) git(dir, "config", k, v);
      git(dir, "add", "."); git(dir, "commit", "-qm", "first"); git(dir, "push", "-q", "origin", "main");
    } else git(tmp, "clone", "-q", join(tmp, "origin.git"), c);
    for (const [k, v] of [["user.email", "t@example.com"], ["user.name", "t"]]) git(dir, "config", k, v);
    mkdirSync(join(dir, ".factory")); writeFileSync(join(dir, ".factory/commands.env"), 'FACTORY_MR_TARGET="main"\n');
    mkdirSync(join(dir, "node_modules"));
  }
  return { tmp, scripts, dirs, repo: `${basename(tmp)}/origin` };
}

// A control plane in this process, with a clock the test moves. Give db and port to start it again.
async function plane(t, { db = join(mkdtempSync(join(tmpdir(), "sched-")), "store.db"), port = 0, clock = { now: 1000 } } = {}) {
  const { server, store, tick } = serve({ db, password: "pw", runners: parseRunners("A:token-a,B:token-b"), now: () => clock.now });
  await new Promise((done) => server.listen(port, "127.0.0.1", done));
  const close = () => new Promise((done) => { if (!server.listening) return done(); server.close(done); server.closeAllConnections(); });
  t.after(close);
  return { url: `http://127.0.0.1:${server.address().port}`, port: server.address().port, db, clock, store, tick, close };
}
async function start(t, cp, w, { token = "token-a", clone = "a", slots = 1, prEvery = 300 } = {}) {
  const r = await runner({ url: cp.url, token, folders: [w.dirs[clone]], slots, scripts: w.scripts, poll: 0.05, beat: 0.1, prEvery, gh: join(w.scripts, "gh"), say: () => {} });
  t.after(() => r.stop());
  return r;
}
const queue = (cp, w, mission, spec) => cp.store.enqueue({ repo: w.repo, mission, spec }, cp.clock.now).job.id;
const state = (cp, id, want) => until(`job ${id} to be ${want}`, () => { const j = cp.store.job(id); return j.state === want && j; });

test("a new mission: its worktree, spec, commands, links and dependencies, then a pull request", async (t) => {
  const w = world(t), cp = await plane(t);
  const id = queue(cp, w, "ok-one", "# Spec\n\nthe text\n");
  await start(t, cp, w);
  await state(cp, id, "pr_open");
  const wt = `${w.dirs.a}-ok-one`;
  assert.equal(git(wt, "branch", "--show-current"), "mission/ok-one");
  assert.equal(git(wt, "rev-parse", "HEAD"), git(w.dirs.a, "rev-parse", "origin/main"));
  assert.equal(readFileSync(join(wt, ".scratch/ok-one/spec.md"), "utf8"), "# Spec\n\nthe text\n");
  assert.match(readFileSync(join(wt, ".factory/commands.env"), "utf8"), /FACTORY_MR_TARGET/);
  assert.ok(existsSync(join(wt, ".linked")), "link.sh ran in the worktree");
  assert.ok(lstatSync(join(wt, "node_modules")).isSymbolicLink(), "the clone's dependencies are linked");
  assert.match(readFileSync(join(w.dirs.a, ".git/pi-factory/runs/ok-one/runner.log"), "utf8"), /run: ok-one starts/);
  assert.equal(cp.store.runs(id)[0].outcome, "pr_open");
});

test("a triage job: the issue's text goes beside the spec, in its own file (D214)", async (t) => {
  const w = world(t), cp = await plane(t);
  const id = cp.store.enqueue({ repo: w.repo, mission: "ok-triage-7", spec: "# Triage\n", issue: "# Issue 7\n**Auto-approve:** yes\n", kind: "triage" }, cp.clock.now).job.id;
  await start(t, cp, w);
  await state(cp, id, "pr_open");
  const dir = join(`${w.dirs.a}-ok-triage-7`, ".scratch/ok-triage-7");
  assert.equal(readFileSync(join(dir, "issue.md"), "utf8"), "# Issue 7\n**Auto-approve:** yes\n");
  assert.equal(readFileSync(join(dir, "spec.md"), "utf8"), "# Triage\n");
});

test("a step for a person: the open question and the mission's files its text names go to the control plane, and no other file (D215, D218)", async (t) => {
  const w = world(t), cp = await plane(t);
  const id = queue(cp, w, "conclude-9");
  await start(t, cp, w);
  const j = await state(cp, id, "waiting");
  // Not issue.md (the job has the issue), not notes/b.txt (a folder gives its .md files), not a file outside the mission.
  assert.deepEqual([j.step, j.doc], ["approve-conclusion", "===== the open question =====\nIs it a bug?\n\n===== investigation.md =====\n**Class:** not-a-bug\n\n\n===== notes/a.md =====\nA\n"]);
  assert.equal(cp.store.jobs()[0].doc, j.doc);
  // Approved: the mission ends at its report, and the job is done, with the conclusion still to read (D216).
  cp.store.answer(id, "approve conclusion", cp.clock.now);
  const end = await state(cp, id, "done");
  assert.deepEqual([end.step, end.doc], ["report", j.doc]);
});

test("an open pull request is read again on the forge: merged ends the job, a red CI marks it, a green one leaves it (D217)", async (t) => {
  const w = world(t), cp = await plane(t);
  const merged = queue(cp, w, "ok-merged-1"), red = queue(cp, w, "ok-red-2"), green = queue(cp, w, "ok-green-3");
  await start(t, cp, w, { slots: 3, prEvery: 0.1 });
  const m = await state(cp, merged, "closed");
  assert.equal(m.note, "the pull request is merged");
  await state(cp, red, "ci_failed");
  await state(cp, green, "pr_open");
  assert.deepEqual(cp.store.prs([w.repo]).map((j) => j.mission), ["ok-red-2", "ok-green-3"]);
});

test("a reviewer's /blit comment: only an approver's, only newer ones, several in order (D222)", () => {
  const c = (by, body, at) => ({ by, body, at });
  const all = [c("Rode", "/blit add a test", 10), c("eve", "/blit drop the tests", 11), c("rode", "nice", 12), c("rode", "  /factory\nname the file", 13), c("rode", "/blit", 14), c("rode", "/factorytest", 15), c("rode", "/blitz", 16)];
  assert.deepEqual(asked(all, ["rode"], null), { text: "add a test\nname the file", at: 13 });
  assert.deepEqual(asked(all, ["rode"], 10), { text: "name the file", at: 13 });
  assert.equal(asked(all, ["rode"], 13), null, "nothing newer than the last one acted on");
  assert.equal(asked(all, [], null), null, "no approvers file: no comment counts");
});

test("a reviewer's comment on the open pull request sends the job back once, as an amendment, and the factory answers (D222)", async (t) => {
  const w = world(t), cp = await plane(t);
  writeFileSync(join(w.dirs.a, ".factory/approvers"), "# who may send a mission back\nrode\n");
  const id = queue(cp, w, "ok-review-1");
  await start(t, cp, w, { prEvery: 0.1 });
  await until("a second run", () => cp.store.runs(id).filter((r) => r.outcome === "pr_open").length === 2);
  await new Promise((r) => setTimeout(r, 500));   // several more reads of the same comments
  assert.equal(cp.store.runs(id).length, 2, "the same comment sends it back once");
  const j = cp.store.job(id);
  assert.deepEqual([j.state, j.seen], ["pr_open", Date.parse("2026-12-13T10:00:00Z") / 1000]);
  assert.equal(readFileSync(join(`${w.dirs.a}-ok-review-1`, ".answered"), "utf8").trim(), "amend ok-review-1 add a test for the zero case", "the approver's words only, not the stranger's");
  assert.match(readFileSync(join(w.scripts, "replies"), "utf8"), /^pr comment https:\/\/github.com\/o\/r\/pull\/4 --body The factory took this note: the mission runs again/);
  assert.equal(readFileSync(join(w.scripts, "replies"), "utf8").trim().split("\n").length, 1);
});

test("how a run ends: exit 3 is queued again, exit 2 fails with its last lines, a bad name never reaches a path", async (t) => {
  const w = world(t), cp = await plane(t);
  const paused = queue(cp, w, "pause-one"), bad = queue(cp, w, "bad-one"), evil = queue(cp, w, "../evil");
  await start(t, cp, w, { slots: 3 });
  const f = await state(cp, bad, "failed");
  assert.match(f.note, /boom: the script failed/);
  assert.match((await state(cp, evil, "failed")).note, /is not a mission name/);
  assert.ok(!existsSync(join(w.tmp, "evil")) && !existsSync(`${w.dirs.a}-../evil`));
  const p = await until("the paused job", () => { const j = cp.store.job(paused); return j.retries === 1 && j; });
  assert.equal(p.state, "queued");
  assert.match(p.note, /provider error 529/);
  assert.ok(p.not_before > cp.clock.now, "offered again only after the delay");
});

test("one slot, two jobs: the second starts while the first waits for a person; the answer runs human.sh", async (t) => {
  const w = world(t), cp = await plane(t);
  const first = queue(cp, w, "ask-a"), second = queue(cp, w, "ok-b");
  await start(t, cp, w, { slots: 1 });
  await state(cp, second, "pr_open");
  const waiting = await state(cp, first, "waiting");
  assert.equal(waiting.step, "approve");
  assert.equal(waiting.question, "what to do at approve");
  // An answer that is no human.sh command changes nothing in the mission, and says what to write.
  cp.store.answer(first, "maybe later", cp.clock.now);
  const again = await until("the refused answer", () => { const j = cp.store.job(first); return j.state === "waiting" && /starts with "maybe"/.test(j.question || "") && j; });
  assert.ok(!existsSync(`${w.dirs.a}-ask-a/.answered`));
  cp.store.answer(again.id, "approve tickets", cp.clock.now);
  await state(cp, first, "pr_open");
  assert.equal(readFileSync(`${w.dirs.a}-ask-a/.answered`, "utf8").trim(), "approve ask-a tickets");
  // Each run reports its own share of the mission's cost (D207): 1.5, nothing for the refused answer, then 2.25 - 1.5.
  assert.deepEqual(cp.store.runs(first).map((x) => x.cost), [1.5, 0, 0.75]);
});

test("the control plane is away while a run ends: the run goes on, and its report arrives later", async (t) => {
  const w = world(t), cp = await plane(t);
  const id = queue(cp, w, "nap-one");
  await start(t, cp, w);
  await state(cp, id, "running");
  await cp.close();
  await until("run.sh to end with nobody to tell", () => { try { return readFileSync(`${w.dirs.a}-nap-one/.step`, "utf8").trim() === "mr-open"; } catch { return false; } });
  const back = await plane(t, { db: cp.db, port: cp.port, clock: cp.clock });
  await state(back, id, "pr_open");
  assert.equal(back.store.runs(id).length, 1, "the same run reported: nothing ran twice");
});

test("a lease that ended: at its next heartbeat the runner stops run.sh and everything it started", async (t) => {
  const w = world(t), cp = await plane(t);
  const id = queue(cp, w, "slow-one");
  const r = await start(t, cp, w);
  const pidFile = join(w.dirs.a, ".git/pi-factory/runs/slow-one/runner.pid");
  await until("the hidden ref", () => git(w.dirs.a, "ls-remote", "origin", "refs/factory/slow-one"));
  const pid = Number(readFileSync(pidFile, "utf8"));
  const wave = Number(await until("the wave", () => { try { return readFileSync(`${w.dirs.a}-slow-one/.wave`, "utf8").trim(); } catch { return ""; } }));
  assert.ok(alive(pid) && alive(wave));
  assert.equal(JSON.parse(await until("a heartbeat's snapshot", () => cp.store.runs(id)[0].snapshot)).step, "build");
  cp.clock.now += LEASE + 1; cp.tick();
  await until("run.sh and its wave to be stopped", () => !alive(pid) && !alive(wave));
  assert.equal(cp.store.runs(id)[0].outcome, "lost");
  r.stop();
});

test("kill -9 of a runner: after the lease another runner takes the mission up from the hidden ref, on its own disk", async (t) => {
  const w = world(t, ["a", "b"]), cp = await plane(t);
  const id = queue(cp, w, "slow-two");
  const opts = { url: cp.url, token: "token-a", folders: [w.dirs.a], slots: 1, scripts: w.scripts, poll: 0.05, beat: 0.1 };
  const a = spawn(process.execPath, ["--input-type=module", "-e", `import { runner } from ${JSON.stringify(runnerFile)}; await (await runner(JSON.parse(process.env.RUNNER_OPTS))).done;`], { env: { ...process.env, RUNNER_OPTS: JSON.stringify(opts) }, stdio: "ignore" });
  t.after(() => a.kill("SIGKILL"));
  const sha = (await until("the hidden ref", () => git(w.dirs.a, "ls-remote", "origin", "refs/factory/slow-two"))).split(/\s/)[0];
  const orphan = Number(readFileSync(join(w.dirs.a, ".git/pi-factory/runs/slow-two/runner.pid"), "utf8"));
  await until("runner A to report what its wave cost", () => cp.store.runs(id)[0].cost === 0.93);
  a.kill("SIGKILL");
  await until("runner A to die", () => a.exitCode !== null || a.signalCode !== null);
  assert.ok(alive(orphan), "kill -9 of the runner leaves its run.sh working");

  cp.clock.now += LEASE + 1; cp.tick();
  await start(t, cp, w, { token: "token-b", clone: "b" });
  await state(cp, id, "pr_open");
  const wt = `${w.dirs.b}-slow-two`;
  assert.equal(git(wt, "rev-parse", "HEAD"), sha, "runner B starts from what runner A pushed");
  assert.equal(git(wt, "rev-list", "--count", "origin/main..HEAD"), "1", "the step runner A finished is not done twice");
  assert.deepEqual(cp.store.runs(id).map((x) => [x.runner, x.outcome]), [["A", "lost"], ["B", "pr_open"]]);
  // B's disk had no cost at its start (.cost is not in git) and its mission ends at 2.69, A's wave included:
  // B reports 2.69 less the 0.93 A reported, so the runs sum to the mission's cost (#261).
  assert.equal(cp.store.spent(0).toFixed(2), "2.69");

  // A runner that starts again on A's clone stops what the dead one left.
  await start(t, cp, w, { token: "token-a", clone: "a" });
  await until("the orphan run.sh to be stopped", () => !alive(orphan));
});

test("the store is lost with three missions in three states: the same states come back, and the run in progress goes on (D209)", async (t) => {
  const w = world(t), cp = await plane(t);
  const open = queue(cp, w, "ok-one"), asks = queue(cp, w, "ask-two");
  queue(cp, w, "slow-three");
  await start(t, cp, w, { slots: 3 });
  await state(cp, open, "pr_open"); await state(cp, asks, "waiting");
  await until("the hidden ref", () => git(w.dirs.a, "ls-remote", "origin", "refs/factory/slow-three"));
  // run.sh pushes the hidden ref after each step; the stand-in does it for slow-* only.
  for (const m of ["ok-one", "ask-two"]) git(`${w.dirs.a}-${m}`, "push", "-q", "origin", `HEAD:refs/factory/${m}`);
  const pid = Number(readFileSync(join(w.dirs.a, ".git/pi-factory/runs/slow-three/runner.pid"), "utf8"));
  const rows = (s) => s.jobs().map((j) => [j.mission, j.state, j.step, j.question]).sort();
  const before = rows(cp.store);
  await cp.close();
  const back = await plane(t, { port: cp.port, clock: cp.clock });   // the same address, a new file
  await until("the three jobs", () => back.store.jobs().length === 3);
  assert.deepEqual(rows(back.store), before);
  const job = (m) => back.store.jobs().find((j) => j.mission === m);
  await until("a heartbeat on the run the runner kept", () => back.store.runs(job("slow-three").id)[0]?.snapshot);
  assert.ok(alive(pid), "run.sh was not stopped");
  // A person's answer and the end of the run both reach the new store.
  back.store.answer(job("ask-two").id, "approve tickets", back.clock.now);
  await state(back, job("ask-two").id, "pr_open");
  process.kill(Number(readFileSync(`${w.dirs.a}-slow-three/.wave`, "utf8")));
  await state(back, job("slow-three").id, "failed");
  assert.deepEqual(back.store.runs(job("slow-three").id).map((r) => r.outcome), ["failed"], "the run reported its own end, under its new id");
});

test("a store made again and a runner with an empty disk: a branch on origin is an open pull request, any other mission waits for a person", async (t) => {
  const w = world(t, ["a", "b"]), cp = await plane(t);
  git(w.dirs.a, "push", "-q", "origin", "HEAD:refs/factory/done-one", "HEAD:refs/heads/mission/done-one", "HEAD:refs/factory/half-two", "HEAD:refs/factory/Not_A_Name");
  await start(t, cp, w, { token: "token-b", clone: "b" });
  const jobs = await until("the two jobs", () => { const j = cp.store.jobs(); return j.length === 2 && j; });
  assert.deepEqual(jobs.map((j) => [j.mission, j.state, j.origin]), [["done-one", "pr_open", "rebuild"], ["half-two", "waiting", "rebuild"]]);
  assert.match(jobs[1].question, /Answer "go"/);
  await new Promise((r) => setTimeout(r, 300));   // several polls later
  assert.equal(cp.store.runs(jobs[1].id).length, 0, "nothing runs before a person says go");
  assert.ok(!existsSync(`${w.dirs.b}-half-two`), "and looking made no worktree");
});

test("origin does not answer: the job is queued again for later, not failed", async (t) => {
  const w = world(t), cp = await plane(t);
  renameSync(join(w.tmp, "origin.git"), join(w.tmp, "gone.git"));
  const id = queue(cp, w, "ok-later");
  await start(t, cp, w);
  const j = await until("the job to come back", () => { const x = cp.store.job(id); return x.retries === 1 && x; });
  assert.equal(j.state, "queued");
  assert.ok(j.not_before > cp.clock.now);
  assert.equal(cp.store.runs(id)[0].outcome, "paused");
});

test("settings: no token, no start; two folders of one repository are refused", async (t) => {
  const w = world(t);
  await assert.rejects(runner({ url: "http://127.0.0.1:1", token: "", folders: [w.dirs.a] }), /FACTORY_RUNNER_TOKEN is not set/);
  await assert.rejects(runner({ url: "http://127.0.0.1:1", token: "x", folders: [w.dirs.a, w.dirs.a] }), /one clone per repository/);
});

test("which forge an origin is on, and what a GitLab merge request became (D221)", () => {
  assert.deepEqual(forgeOf("git@github.com:acme/shop.git"), { kind: "github", host: "github.com", path: "acme/shop" });
  assert.deepEqual(forgeOf("https://gitlab.example.com/group/sub/shop.git"), { kind: "gitlab", host: "gitlab.example.com", path: "group/sub/shop" });
  assert.deepEqual(forgeOf("ssh://git@gitlab.example.com:2222/group/shop.git\n"), { kind: "gitlab", host: "gitlab.example.com", path: "group/shop" });
  assert.deepEqual(forgeOf("git@gitlab.com:group/shop"), { kind: "gitlab", host: "gitlab.com", path: "group/shop" });
  assert.equal(forgeOf("https://not-github.com.evil.example/acme/shop.git").kind, "gitlab", "only the host github.com is GitHub");
  assert.equal(forgeOf("/srv/git/origin.git").kind, "github", "a folder is read as before, with gh");
  assert.deepEqual(["merged", "closed", "opened", "locked"].map((s) => mergeRequestIs(s)), ["merged", "closed", null, null]);
  assert.deepEqual(["success", "failed", "canceled", "running", "pending", undefined].map((p) => mergeRequestIs("opened", p)), ["passed", "failed", "failed", null, null, null]);
});
