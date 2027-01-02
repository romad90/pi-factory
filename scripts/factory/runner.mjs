#!/usr/bin/env node
// The scheduler's runner (P47 stage 1, D205): a daemon with slots. It dials
// out to the control plane (D204), takes a job when a slot is free, and does
// what a person's launch script did on 2026-12-02: the mission's worktree,
// commands.env, the factory's links, the dependencies, then run.sh. While
// run.sh works it sends a heartbeat with the mission's snapshot; at the end it
// reports how the run ended. It decides nothing about a mission: run.sh does.
// When the control plane has a store this runner never talked to (its first
// answer, or a store made again after a loss), the runner reports the missions
// it finds on the forge and keeps the runs it has (D209).
//
// Usage, on a machine with the factory installed:
//   blit runner [--slots N] [<project folder>...]     default: 3 slots, this folder
// Settings, from the environment:
//   FACTORY_SCHEDULER_URL   the control plane (default http://127.0.0.1:7400)
//   FACTORY_RUNNER_TOKEN    this runner's token, one of FACTORY_SCHEDULER_RUNNERS
//
// A project folder is a clone the runner may add worktrees to. Its name on the
// control plane is the last two parts of origin's URL (owner/name). A mission
// runs in <clone>-<mission>, on the branch mission/<mission>.
// One runner per clone: at its start a runner stops every run.sh an earlier
// runner left in its clones.
import { spawn, execFile, execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { promisify } from "node:util";
import { fileURLToPath } from "node:url";

const here = path.dirname(fs.realpathSync(fileURLToPath(import.meta.url)));
const exec = promisify(execFile);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const NAME = /^[a-z0-9]+(-[a-z0-9]+)*$/;   // a mission's name ends up in a path and a ref
// What a person's answer may start with: a human.sh command, or "go" when the
// person already acted in the worktree by hand.
const ANSWERS = ["approve", "decide", "amend", "accept-unverified", "accept-size"];
// What a person must read before answering a step, sent with the question so
// the cockpit shows it (D215, D218): the person may be far from this disk.
// It is the open question, then each file of the mission that the step's text
// names (next.sh says what to read), a folder as its .md files. Never a file
// outside the mission's folder, and not issue.md: the job has the issue's text.
const DOC = 1 << 16;   // characters; the control plane keeps no more
const toRead = (cwd, mission, s) => {
  const rel = path.join(process.env.FACTORY_DIR || ".scratch", mission), parts = [], seen = new Set(["issue.md"]);
  let base; try { base = fs.realpathSync(path.join(cwd, rel)); } catch { return undefined; }
  if (s.question) parts.push(`===== the open question =====\n${s.question}`);
  const add = (name) => {
    if (seen.has(name)) return; seen.add(name);
    try {
      const f = fs.realpathSync(path.join(base, name));
      if (f !== base && !f.startsWith(base + path.sep)) return;
      if (fs.statSync(f).isDirectory()) { for (const e of fs.readdirSync(f).sort()) if (e.endsWith(".md")) add(path.join(name, e)); return; }
      parts.push(`===== ${name} =====\n${fs.readFileSync(f, "utf8")}`);
    } catch {}
  };
  const at = rel.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  for (const m of String(s.next || "").matchAll(new RegExp(`${at}/([\\w./-]+)`, "g"))) add(m[1].replace(/[./]+$/, ""));
  return parts.length ? parts.join("\n\n").slice(0, DOC) : undefined;
};
const NOTE = 1500;                         // characters of a run's last output kept in a report

const sh = async (cwd, cmd, args) => (await exec(cmd, args, { cwd, maxBuffer: 16 << 20, env: { ...process.env, GIT_TERMINAL_PROMPT: "0" } })).stdout.trim();
const git = (cwd, ...args) => sh(cwd, "git", args);
const ok = (p) => p.then(() => true, () => false);
const exists = (p) => { try { fs.lstatSync(p); return true; } catch { return false; } };
// The reason a command failed, not Node's "Command failed: …" line.
const why = (e) => String(e.stderr || e.stdout || e.message).trim().split("\n").slice(-5).join("\n");

// Stops run.sh and every process it started. A wave runs in its own process
// group (run.sh, B12), so killing run.sh's group alone would leave pi working.
function stopRun(pid) {
  let rows = [];
  try { rows = execFileSync("ps", ["-A", "-o", "pid=,ppid=,pgid="], { encoding: "utf8" }).trim().split("\n").map((l) => l.trim().split(/\s+/).map(Number)); } catch {}
  const seen = new Set([pid]), groups = new Set([pid]);
  for (let grew = true; grew;) {
    grew = false;
    for (const [p, parent, group] of rows) if (seen.has(parent) && !seen.has(p)) { seen.add(p); groups.add(group); grew = true; }
  }
  for (const g of groups) try { process.kill(-g, "SIGKILL"); } catch {}
}

// A repository's name on the control plane: the last two parts of its URL.
// enqueue (jobs.mjs) names a job's repository with the same rule, so the two agree.
export function repoName(url) {
  const m = /([^/:]+\/[^/]+?)(\.git)?\/?$/.exec(String(url).trim());
  if (!m) throw new Error(`${url} does not end in owner/name`);
  return m[1];
}

// Which forge an origin is on (D221): github.com is GitHub and is read with gh; any
// other host is taken as GitLab and read with glab, as mr.sh does. path is the
// project's whole path, groups included.
export function forgeOf(url) {
  const m = /^(?:[a-z+]+:\/\/)?(?:[^@/]+@)?([^/:]+)[:/](?:\d+\/)?(.+?)(?:\.git)?\/?$/.exec(String(url).trim());
  // An origin with no host (a folder) is read as before D221, with gh.
  if (!m) return { kind: "github", host: "", path: "" };
  return { kind: m[1] === "github.com" ? "github" : "gitlab", host: m[1], path: m[2] };
}

// What became of a GitLab merge request, in the store's words (D217): its state,
// else the status of its last pipeline. Nothing while a pipeline runs or none exists.
export function mergeRequestIs(state, pipeline) {
  return { merged: "merged", closed: "closed" }[state] ?? (["failed", "canceled"].includes(pipeline) ? "failed" : pipeline === "success" ? "passed" : null);
}

// D222: what a reviewer asks on a mission's merge request. A comment counts when its text
// starts with /blit (or its old name, /factory), a login of .factory/approvers wrote it, and it is newer than the
// last one acted on (seen, in seconds). comments: [{ by, body, at }], at in seconds.
// Returns { text, at } (several comments: their texts in order, the newest time), or null.
export function asked(comments, approvers, seen) {
  const asks = comments
    .filter((c) => approvers.includes(String(c.by || "").toLowerCase()) && c.at > (seen ?? 0))
    .map((c) => ({ at: c.at, m: /^\/(?:blit|factory)\s+(\S[\s\S]*)$/.exec(String(c.body || "").trim()) }))
    .filter((c) => c.m).sort((a, b) => a.at - b.at);
  return asks.length ? { text: asks.map((c) => c.m[1].trim()).join("\n"), at: asks.at(-1).at } : null;
}
// The factory's own words on the merge request: no word of a model goes there (D219).
const TOOK = "The factory took this note: the mission runs again, through its contract. The merge request is updated when it is done.";

async function project(folder) {
  const dir = fs.realpathSync(folder);
  const top = await git(dir, "rev-parse", "--show-toplevel");
  const origin = await git(dir, "remote", "get-url", "origin"), repo = repoName(origin);
  const env = (() => { try { return fs.readFileSync(path.join(dir, ".factory/commands.env"), "utf8"); } catch { return ""; } })();
  // Who may send a mission back from its merge request: the logins whose label starts a triage (D214).
  const approvers = (() => { try { return fs.readFileSync(path.join(dir, ".factory/approvers"), "utf8").split("\n").map((l) => l.replace(/#.*/, "").trim().toLowerCase()).filter(Boolean); } catch { return []; } })();
  return {
    dir, top, repo, forge: forgeOf(origin), prefix: path.relative(top, dir), approvers,
    common: path.resolve(dir, await git(dir, "rev-parse", "--git-common-dir")),
    lock: Promise.resolve(),
    // A setting from the environment, else its last NAME=... line in commands.env (as worktree-hook.mjs reads it).
    setting(name) {
      if (process.env[name] !== undefined) return process.env[name];
      let v = "";
      for (const line of env.split("\n")) { const s = line.match(new RegExp(`^\\s*(?:export\\s+)?${name}=(.*)$`)); if (s) v = s[1].trim().replace(/^(["'])(.*)\1$/, "$2"); }
      return v;
    },
  };
}

// runner({ url, token, folders, slots, scripts, poll, beat, say }) → { stop() }
// scripts: where run.sh, link.sh, status.sh and human.sh live (a test passes its own).
// poll, beat: seconds between two polls, and between two heartbeats.
// prEvery: seconds between two reads of the open pull requests (D217); gh: the forge's CLI.
export async function runner({ url, token, folders, slots = 3, scripts = here, poll = 10, beat = 60, prEvery = 300, gh = "gh", glab = "glab", say = (t) => console.log(`runner: ${t}`) }) {
  if (!token) throw new Error("FACTORY_RUNNER_TOKEN is not set: the control plane accepts no runner without its token");
  const projects = [];
  for (const f of folders) {
    const p = await project(f);
    if (projects.some((x) => x.repo === p.repo)) throw new Error(`two folders are ${p.repo}: a runner serves one clone per repository`);
    projects.push(p);
  }
  const mine = new Set();   // { id, repo, mission, pid }: this runner's runs, from the take to the report
  let free = slots, stopping = false, down = false;
  let store = null, reporting = null;   // the store this runner last reported to, and a report in progress

  // null when the control plane did not answer: the caller tries again later.
  const api = async (route, body, reports = true) => {
    let r;
    try {
      r = await fetch(url + route, { method: "POST", headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, body: JSON.stringify(body), signal: AbortSignal.timeout(30_000) });
      const json = await r.json().catch(() => null);
      if (r.status >= 500) throw new Error(`it answered ${r.status}`);
      if (down) { down = false; say("the control plane answers again"); }
      r = { status: r.status, body: json, store: r.headers.get("x-factory-store") };
    } catch (e) {
      if (!down) { down = true; say(`the control plane does not answer (${e.cause?.code || e.message}): the runs go on, and I keep trying`); }
      return null;
    }
    // A store this runner has not reported to knows none of its runs: its "no" to
    // a heartbeat is no reason to stop one. Until the report is in, it gave no answer.
    if (reports && r.store && r.store !== store) {
      reporting ??= report(r.store).finally(() => { reporting = null; });
      if (!(await reporting) && mine.size) return null;
    }
    return r;
  };

  const pidFile = (p, mission) => path.join(p.common, "pi-factory/runs", mission, "runner.pid");
  // A runner killed with -9 leaves its run.sh working. The next one stops it first.
  const sweep = (p, missions) => {
    for (const m of missions) {
      const f = pidFile(p, m);
      let pid; try { pid = Number(fs.readFileSync(f, "utf8")); } catch { continue; }
      let cmd = ""; try { cmd = execFileSync("ps", ["-o", "command=", "-p", String(pid)], { encoding: "utf8" }); } catch {}
      if (cmd.includes("run.sh")) { stopRun(pid); say(`stopped the run.sh an earlier runner left on ${m} (pid ${pid})`); }
      fs.rmSync(f, { force: true });
    }
  };
  for (const p of projects) { let ms = []; try { ms = fs.readdirSync(path.join(p.common, "pi-factory/runs")); } catch {} sweep(p, ms); }

  const snapshot = async (cwd, mission) => {
    try { return JSON.parse(await sh(cwd, "bash", [path.join(scripts, "status.sh"), mission, "--json"])).missions[0] ?? null; } catch { return null; }
  };

  // D209: tells a store this runner never talked to what is on the forge, and
  // keeps this runner's runs under the ids the store gives. False: try again.
  // Nothing here changes a mission (D199): a fetch of objects, and reads.
  // ponytail: with no worktree of the mission at the ref's commit on this disk,
  // only its branch on origin says its pull request is open (mr.url is ignored
  // by git): a merged mission whose branch was deleted comes back waiting. Ask
  // the forge's API if that list grows.
  async function report(name) {
    const found = [];
    try {
      for (const p of projects) {
        const tips = new Map(), open = new Set();
        for (const line of (await git(p.top, "ls-remote", "origin", "refs/factory/*", "refs/heads/mission/*")).split("\n")) {
          const [sha, ref = ""] = line.split(/\s+/), m = ref.replace(/^refs\/(factory|heads\/mission)\//, "");
          if (!NAME.test(m)) continue;
          if (ref.startsWith("refs/factory/")) tips.set(m, sha); else open.add(m);
        }
        for (const r of mine) if (r.repo === p.repo) tips.delete(r.mission);
        for (const [m, sha] of tips) {
          const wt = `${p.top}-${m}`;
          const s = exists(wt) && (await git(wt, "rev-parse", "HEAD").catch(() => "")) === sha ? await snapshot(path.join(wt, p.prefix), m) : null;
          found.push(s?.step ? { repo: p.repo, mission: m, step: s.step, human: !!s.human, next: s.next } : { repo: p.repo, mission: m, step: open.has(m) ? "mr-open" : undefined });
        }
      }
    } catch (e) { say(`could not read the missions on origin for the control plane's new store (${why(e).split("\n").pop()}): I try again`); return false; }
    const runs = [...mine];
    const r = await api("/api/runner/report", { missions: [...found, ...runs.map((x) => ({ repo: x.repo, mission: x.mission, running: true }))] }, false);
    if (r?.status !== 200 || r.store !== name) return false;
    for (const t of r.body.runs) { const x = runs.find((y) => y.repo === t.repo && y.mission === t.mission); if (x) x.id = t.run; }
    store = name;
    say(`the control plane has a store I had not talked to: told it of ${found.length} mission(s) on origin, and kept ${r.body.runs.length} run(s) of ${runs.length} here`);
    return true;
  }

  // The mission's worktree, ready for run.sh; returns the project's folder in it.
  async function prepare(p, job) {
    const m = job.mission, wt = `${p.top}-${m}`, cwd = path.join(wt, p.prefix), branch = `mission/${m}`, ref = `refs/factory/${m}`;
    // The hidden ref (D202) is the mission as its last run left it, on any disk.
    // An origin that does not answer is a reason to try later, not a failed mission.
    const sha = (await git(p.top, "ls-remote", "origin", ref).catch((e) => { throw Object.assign(e, { outcome: "paused" }); })).split(/\s/)[0];
    if (!exists(wt)) {
      await git(p.top, "worktree", "prune");
      if (sha) await git(p.top, "fetch", "-q", "origin", ref);
      if (await ok(git(p.top, "show-ref", "-q", "--verify", `refs/heads/${branch}`))) await git(p.top, "worktree", "add", "-q", wt, branch);
      else if (sha) await git(p.top, "worktree", "add", "-q", "-b", branch, wt, sha);
      else {
        const base = p.setting("FACTORY_MR_TARGET") || (await git(p.top, "symbolic-ref", "-q", "--short", "refs/remotes/origin/HEAD").catch(() => "")).replace(/^origin\//, "");
        if (!base) throw new Error("no base branch: set FACTORY_MR_TARGET in .factory/commands.env, or run git remote set-head origin -a in the clone");
        await git(p.top, "fetch", "-q", "origin", base);
        await git(p.top, "worktree", "add", "-q", "-b", branch, wt, `origin/${base}`);
      }
    }
    // Another runner may have gone further since this worktree last ran.
    if (sha) { await git(wt, "fetch", "-q", "origin", ref); await git(wt, "merge", "-q", "--ff-only", sha); }
    const spec = path.join(cwd, process.env.FACTORY_DIR || ".scratch", m, "spec.md");
    if (job.spec && !exists(spec)) { fs.mkdirSync(path.dirname(spec), { recursive: true }); fs.writeFileSync(spec, job.spec); }
    // A triage job (D214): the issue's text beside the spec, never in it.
    const issue = path.join(path.dirname(spec), "issue.md");
    if (job.issue && !exists(issue)) { fs.mkdirSync(path.dirname(issue), { recursive: true }); fs.writeFileSync(issue, job.issue); }
    // commands.env is often ignored by git (*.env): the worktree gets the clone's.
    const cmds = path.join(p.dir, ".factory/commands.env");
    if (exists(cmds) && !exists(path.join(cwd, ".factory/commands.env"))) { fs.mkdirSync(path.join(cwd, ".factory"), { recursive: true }); fs.copyFileSync(cmds, path.join(cwd, ".factory/commands.env")); }
    await sh(cwd, "bash", [path.join(scripts, "link.sh")]);
    // Dependencies, as the worktree hook gives them to a worker (D65).
    const deps = p.setting("FACTORY_DEPS_CMD");
    if (deps) await sh(cwd, "bash", ["-c", deps]);
    else for (const d of new Set([p.prefix, ""])) for (const n of (p.setting("FACTORY_DEPS_LINKS") || "node_modules .venv").split(/\s+/).filter(Boolean)) {
      const from = path.join(p.top, d, n), to = path.join(wt, d, n);
      if (exists(from) && !exists(to)) fs.symlinkSync(from, to, "dir");
    }
    if (job.answer) {
      const [verb, ...rest] = job.answer.trim().split(/\s+/);
      if (ANSWERS.includes(verb)) await sh(cwd, "bash", [path.join(scripts, "human.sh"), verb, m, ...rest]);
      else if (verb !== "go") throw Object.assign(new Error(`the answer starts with "${verb}": start it with ${ANSWERS.join(", ")} (a human.sh command), or with go when you already acted in the worktree`), { outcome: "waiting" });
    }
    return cwd;
  }

  async function mission(p, { run, job, spent }) {
    // me.id changes when a store made again gives this run a new id (D209).
    const me = { id: run, repo: p.repo, mission: job.mission };
    mine.add(me);
    try { await work(p, me, job, spent); } finally { mine.delete(me); }
  }
  async function work(p, me, job, spent = 0) {
    let outcome, detail = {};
    try {
      if (!NAME.test(job.mission)) throw new Error(`"${job.mission}" is not a mission name (lowercase words and dashes)`);
      sweep(p, [job.mission]);
      // One worktree at a time per clone: git's own files, and an install, do not like two.
      const turn = p.lock.then(() => prepare(p, job)); p.lock = turn.catch(() => {});
      const cwd = await turn;
      // What the mission had cost before this run: the run reports only its own share (D207).
      // That is the larger of two numbers: what its files say now, and what the job's earlier
      // runs reported. A run taken over on another disk starts from files that do not have the
      // earlier runs' cost yet, and reads it later with its own (D212).
      // ponytail: when the earlier cost never reaches this disk, this run reports less than it
      // spent, by that amount at most; the runs still sum to the mission's own record.
      const before = Math.max(spent, (await snapshot(cwd, job.mission))?.usage?.cost || 0);
      const cost = (s) => (s?.usage ? Math.max(0, s.usage.cost - before) : undefined);
      const logFile = path.join(path.dirname(pidFile(p, job.mission)), "runner.log");
      fs.mkdirSync(path.dirname(logFile), { recursive: true });
      const log = fs.openSync(logFile, "a"), from = fs.fstatSync(log).size;
      // Its own session: a Ctrl-C on the runner must not reach run.sh before the runner decides.
      const child = spawn("bash", [path.join(scripts, "run.sh"), job.mission], { cwd, detached: true, stdio: ["ignore", log, log] });
      fs.closeSync(log);
      fs.writeFileSync(pidFile(p, job.mission), String(child.pid));
      me.pid = child.pid;
      say(`run ${me.id}: ${p.repo} ${job.mission} in ${cwd}`);
      let lost = false, busy = false;
      const timer = setInterval(async () => {
        if (busy) return; busy = true;
        const now = await snapshot(cwd, job.mission);
        const id = me.id, r = await api(`/api/runner/runs/${id}/heartbeat`, { snapshot: now, cost: cost(now) });
        // A "no" to the old id of a run the new store just took back is not a "no".
        if (r?.status === 409 && me.id === id && !lost) { lost = true; say(`run ${id}: the control plane gave ${job.mission} to another run; stopping this one`); stopRun(child.pid); }
        busy = false;
      }, beat * 1000);
      const code = await new Promise((done) => { child.on("error", () => done(2)); child.on("exit", (c) => done(c ?? 2)); });
      clearInterval(timer); me.pid = undefined; fs.rmSync(pidFile(p, job.mission), { force: true });
      if (lost || stopping) return;      // not this runner's run any more: nothing to report
      const tail = fs.readFileSync(logFile, "utf8").slice(from).trim().slice(-NOTE);
      const s = await snapshot(cwd, job.mission);
      if (code === 3) { outcome = "paused"; detail = { note: tail }; }
      else if (code !== 0) { outcome = "failed"; detail = { note: tail }; }
      else {
        if (s?.step === "mr-open") outcome = "pr_open";
        // The report is where a triage or an investigation ends (D99, D213): nothing is left to answer.
        else if (s?.step === "report") { outcome = "done"; detail = { step: s.step, question: s.next, doc: toRead(cwd, job.mission, s) }; }
        else if (s?.human) { outcome = "waiting"; detail = { step: s.step, question: s.next, doc: toRead(cwd, job.mission, s) }; }
        else { outcome = "failed"; detail = { note: `run.sh ended at step "${s?.step ?? "unknown"}", which is neither an open pull request nor a step for a person\n${tail}` }; }
      }
      detail.cost = cost(s);
    } catch (e) {
      outcome = e.outcome || "failed";
      detail = outcome === "waiting" ? { step: job.step, question: e.message } : { note: why(e).slice(-NOTE) };
    }
    // The control plane may be away: the report waits for it, the run is over either way.
    for (;;) {
      const id = me.id, r = await api(`/api/runner/runs/${id}/complete`, { outcome, ...detail });
      if (r && me.id !== id) continue;   // the store was made again meanwhile: report under the new id
      if (r) { say(`run ${id}: ${job.mission} ${r.status === 200 ? `ended ${outcome}` : `ended ${outcome}, and the control plane refused the report (${r.body?.error || r.status})`}`); return; }
      if (stopping) return;
      await sleep(poll * 1000);
    }
  }

  const loop = (async () => {
    while (!stopping) {
      if (free > 0) {
        const r = await api("/api/runner/poll", { repos: projects.map((p) => p.repo) });
        if (r?.status === 401 || r?.status === 403) throw new Error(`the control plane refuses this runner's token (${r.body?.error || r.status})`);
        if (r?.status === 200) {
          free--;
          mission(projects.find((p) => p.repo === r.body.job.repo), r.body).finally(() => { free++; });
          continue;
        }
      }
      await sleep(poll * 1000);
    }
  })();
  // D217: a job stays "pr open" in the store until someone reads the forge. The runner has
  // the clone and the forge's login, so it reads each open pull request and says what became of it.
  // gh on GitHub, glab on any other forge (D221). ponytail: one call per open pull request (two on GitLab): read the list in one call if it grows.
  // D222: the same read takes a reviewer's /blit comment, and the job goes back with it as an amendment.
  // ponytail: one page of comments (GitHub's first 100, GitLab's 100 notes); comments on a line of the diff are not read.
  const GONE = { MERGED: "merged", CLOSED: "closed" }, BAD = ["FAILURE", "CANCELLED", "TIMED_OUT", "ERROR", "ACTION_REQUIRED", "STARTUP_FAILURE"], GOOD = ["SUCCESS", "SKIPPED", "NEUTRAL"];
  let reading = false, deaf = false;
  const prs = async () => {
    if (reading || stopping) return; reading = true;
    try {
      const r = await api("/api/runner/prs", { repos: projects.map((p) => p.repo) });
      for (const j of r?.body?.jobs ?? []) {
        const p = projects.find((x) => x.repo === j.repo); if (!p || !NAME.test(j.mission)) continue;
        let what, comments, reply;
        const secs = (t) => Math.floor(Date.parse(t) / 1000);
        if (p.forge.kind === "github") {
          const pr = JSON.parse(await sh(p.top, gh, ["pr", "list", "--head", `mission/${j.mission}`, "--state", "all", "--limit", "1", "--json", "state,statusCheckRollup,comments,url"]))[0];
          if (!pr) continue;
          const checks = (pr.statusCheckRollup ?? []).map((c) => c.conclusion || c.state || c.status);
          what = GONE[pr.state] ?? (checks.some((c) => BAD.includes(c)) ? "failed" : checks.length && checks.every((c) => GOOD.includes(c)) ? "passed" : null);
          comments = () => (pr.comments ?? []).map((c) => ({ by: c.author?.login, body: c.body, at: secs(c.createdAt) }));
          reply = () => sh(p.top, gh, ["pr", "comment", pr.url, "--body", TOOK]);
        } else {
          // GitLab (D221): the newest merge request of the branch, then its last pipeline.
          const at = `projects/${encodeURIComponent(p.forge.path)}/merge_requests`, call = async (route, ...more) => JSON.parse(await sh(p.top, glab, ["api", "--hostname", p.forge.host, ...more, route]) || "null");
          const mr = (await call(`${at}?source_branch=${encodeURIComponent(`mission/${j.mission}`)}&state=all&order_by=created_at&sort=desc&per_page=1`))[0];
          if (!mr) continue;
          what = mergeRequestIs(mr.state) ?? mergeRequestIs(mr.state, (await call(`${at}/${mr.iid}`)).head_pipeline?.status);
          comments = async () => (await call(`${at}/${mr.iid}/notes?sort=asc&order_by=created_at&per_page=100`)).filter((n) => !n.system).map((n) => ({ by: n.author?.username, body: n.body, at: secs(n.created_at) }));
          reply = () => call(`${at}/${mr.iid}/notes`, "-X", "POST", "-f", `body=${TOOK}`);
        }
        if (what) await api(`/api/runner/jobs/${j.id}/pr`, { what });
        if (what === "merged" || what === "closed") continue;
        const ask = asked(await comments(), p.approvers, j.seen);
        if (!ask) continue;
        const back = await api(`/api/runner/jobs/${j.id}/rework`, ask);
        if (!back?.body?.job) continue;
        say(`${j.mission}: a reviewer asked for a change on its merge request; the job is queued again with it as an amendment`);
        await reply().catch((e) => say(`${j.mission}: could not say so on the merge request (${why(e).split("\n").pop()})`));
      }
      deaf = false;
    } catch (e) { if (!deaf) { deaf = true; say(`could not read the open pull requests (${why(e).split("\n").pop()}): their jobs stay as they are, and I try again`); } }
    reading = false;
  };
  prs(); const prTimer = setInterval(prs, prEvery * 1000); prTimer.unref();
  say(`${slots} slot(s) for ${projects.map((p) => p.repo).join(", ")} on ${url}`);
  return {
    done: loop,
    // Stops every run and reports nothing: each lease ends, and the job is offered again.
    stop() { stopping = true; clearInterval(prTimer); for (const r of mine) if (r.pid) stopRun(r.pid); },
  };
}

if (process.argv[1] && fs.realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2), folders = [];
  let slots = 3;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === "--slots") slots = Number(args[++i]);
    else if (args[i].startsWith("-")) { console.error(`runner: unknown option: ${args[i]}`); process.exit(2); }
    else folders.push(args[i]);
  }
  if (!(slots >= 1)) { console.error("runner: --slots needs a number, 1 or more"); process.exit(2); }
  try {
    const r = await runner({ url: (process.env.FACTORY_SCHEDULER_URL || "http://127.0.0.1:7400").replace(/\/+$/, ""), token: process.env.FACTORY_RUNNER_TOKEN, folders: folders.length ? folders : ["."], slots });
    for (const sig of ["SIGTERM", "SIGINT"]) process.on(sig, () => { r.stop(); process.exit(0); });
    await r.done;
  } catch (e) { console.error(`runner: ${e.message}`); process.exit(2); }
}
