// The scheduler's store (P47 stage 1, D203): jobs, runs and leases in one
// SQLite file. It says who runs what now; it is not the record. A mission's
// decisions, verdicts and costs stay in its folder, in git. When this file is
// lost, rebuild() makes it again from what the runners find on the forge (D209).
//
// No HTTP here and no clock: every call takes `now` (seconds), so a test can
// move time. The control plane (#248) is the only process that opens the file.
//
// Needs Node 22.13 or newer (node:sqlite), which the control plane's image pins.
import { DatabaseSync } from "node:sqlite";
import { randomUUID } from "node:crypto";

export const LEASE = 600;        // seconds a run lives without a heartbeat (machinist: 10 minutes)
export const RETRY_DELAY = 300;  // seconds before a paused job is offered again
export const MAX_RETRIES = 3;    // a job lost or paused a fourth time fails

// How a run ends, and what the job becomes (P47, "How a run ends").
// retry: counts against MAX_RETRIES; delay: seconds before the job is offered again.
export const ENDS = {
  pr_open: { state: "pr_open" },                       // a draft PR is open
  done: { state: "done" },                             // the mission ended with no PR: a triage or an investigation at its report (D216)
  waiting: { state: "waiting" },                       // a human step: the slot is free
  paused: { state: "queued", retry: true, delay: RETRY_DELAY },  // run.sh exit 3: provider error or hang
  failed: { state: "failed" },                         // run.sh exit 2
  lost: { state: "queued", retry: true, delay: 0 },    // the lease ended with no word from the runner
};
export const STATES = ["queued", "running", "waiting", "pr_open", "ci_failed", "failed", "closed", "done"];

const SCHEMA = `
create table if not exists jobs (
  id integer primary key, key text not null unique,
  repo text not null, mission text not null, spec text, issue text, origin text, kind text not null default 'mission',
  state text not null default 'queued', retries integer not null default 0, not_before integer not null default 0,
  step text, question text, doc text, answer text, note text, seen integer, created integer not null, updated integer not null);
create table if not exists runs (
  id integer primary key, job_id integer not null references jobs(id), runner text not null,
  started integer not null, lease_until integer not null, heartbeat integer not null,
  snapshot text, ended integer, outcome text, cost real not null default 0);
create index if not exists runs_live on runs(lease_until) where ended is null;
create table if not exists meta (store text not null);`;

export function open(file) {
  const db = new DatabaseSync(file);
  db.exec("pragma journal_mode = wal; pragma busy_timeout = 5000; pragma foreign_keys = on;");
  db.exec(SCHEMA);
  // A file made before the spend cap (D207) has no cost column.
  if (!db.prepare("pragma table_info(runs)").all().some((c) => c.name === "cost")) db.exec("alter table runs add column cost real not null default 0");
  // A file made before the triage intake (D214) has no issue column.
  if (!db.prepare("pragma table_info(jobs)").all().some((c) => c.name === "issue")) db.exec("alter table jobs add column issue text");
  // A file made before the cockpit (D215) has no doc column.
  if (!db.prepare("pragma table_info(jobs)").all().some((c) => c.name === "doc")) db.exec("alter table jobs add column doc text");
  // A file made before a review comment could send a mission back (D222) has no seen column.
  if (!db.prepare("pragma table_info(jobs)").all().some((c) => c.name === "seen")) db.exec("alter table jobs add column seen integer");
  const q = (sql) => db.prepare(sql);
  // The file's own name, made once: a runner that reads another one knows the store was lost (D209).
  if (!q("select store from meta").get()) q("insert into meta (store) values (?)").run(randomUUID());
  const id = q("select store from meta").get().store;
  // Every change runs in one write transaction: a second process waits its turn.
  const tx = (fn) => {
    db.exec("begin immediate");
    try { const r = fn(); db.exec("commit"); return r; } catch (e) { db.exec("rollback"); throw e; }
  };
  // What a runner says a run has cost so far, in dollars; null when it says nothing usable.
  const dollars = (v) => (typeof v === "number" && Number.isFinite(v) && v >= 0 ? v : null);
  const job = (id) => q("select * from jobs where id = ?").get(id);
  const liveRun = (id, runner) => q("select * from runs where id = ? and runner = ? and ended is null").get(id, runner);

  // A run ended as `outcome`: close it and move its job by the ENDS table.
  const end = (run, outcome, detail, now) => {
    const rule = ENDS[outcome]; if (!rule) throw new Error(`unknown outcome: ${outcome}`);
    const j = job(run.job_id);
    let state = rule.state, retries = j.retries, note = detail.note ?? null;
    if (rule.retry && ++retries > MAX_RETRIES) { state = "failed"; note = `${outcome} ${retries} times${note ? `: ${note}` : ""}`; }
    q("update runs set ended = ?, outcome = ?, cost = ? where id = ?").run(now, outcome, dollars(detail.cost) ?? run.cost, run.id);
    q("update jobs set state = ?, retries = ?, not_before = ?, step = ?, question = ?, doc = ?, note = ?, updated = ? where id = ?")
      .run(state, retries, now + (rule.delay || 0), detail.step ?? null, detail.question ?? null, detail.doc ?? null, note, now, j.id);
    return job(j.id);
  };

  return {
    close: () => db.close(),
    id,
    job,
    // cost: dollars the job's runs have reported, all of them.
    // D226: the person's decisions, from the latest snapshot a run sent (status.mjs counts them).
    jobs: () => q("select j.*, (select coalesce(sum(cost), 0) from runs where job_id = j.id) as cost, (select json_extract(snapshot, '$.interventions.human') from runs where job_id = j.id and snapshot is not null order by id desc limit 1) as decisions from jobs j order by id").all(),
    runs: (jobId) => q("select * from runs where job_id = ? order by id").all(jobId),

    // One intake for every caller. The same key twice makes one job.
    // issue: a forge issue's text, kept apart from the spec (D214): the runner
    // writes it to issue.md, and a mission with that file builds nothing (D213).
    enqueue({ key, repo, mission, spec = null, issue = null, origin = "cli", kind = "mission" }, now) {
      key ??= `${repo}#${mission}`;
      return tx(() => {
        const had = q("select * from jobs where key = ?").get(key);
        if (had) return { job: had, created: false };
        const r = q("insert into jobs (key, repo, mission, spec, issue, origin, kind, created, updated) values (?, ?, ?, ?, ?, ?, ?, ?, ?)")
          .run(key, repo, mission, spec, issue, origin, kind, now, now);
        return { job: job(Number(r.lastInsertRowid)), created: true };
      });
    },

    // A runner with a free slot asks for work in the repositories it serves.
    // The oldest queued job whose delay has passed; null when there is none.
    take(runner, repos, now) {
      if (!repos.length) return null;
      return tx(() => {
        const j = q(`select * from jobs where state = 'queued' and not_before <= ? and repo in (${repos.map(() => "?").join(",")}) order by id limit 1`).get(now, ...repos);
        if (!j) return null;
        q("update jobs set state = 'running', answer = null, updated = ? where id = ?").run(now, j.id);
        const r = q("insert into runs (job_id, runner, started, lease_until, heartbeat) values (?, ?, ?, ?, ?)").run(j.id, runner, now, now + LEASE, now);
        // spent: what this job's earlier runs reported, so the new run does not report it again (D212).
        const spent = q("select coalesce(sum(cost), 0) as total from runs where job_id = ? and id <> ?").get(j.id, r.lastInsertRowid).total;
        return { run: Number(r.lastInsertRowid), job: { ...j, state: "running" }, leaseUntil: now + LEASE, spent };
      });
    },

    // Renews the lease. False tells the runner the run is no longer its own
    // (the lease ended, or the store was rebuilt): it must stop the run.
    heartbeat(runId, runner, snapshot, now, cost) {
      return tx(() => {
        const run = liveRun(runId, runner); if (!run) return false;
        q("update runs set lease_until = ?, heartbeat = ?, snapshot = coalesce(?, snapshot), cost = coalesce(?, cost) where id = ?").run(now + LEASE, now, snapshot ?? null, dollars(cost), runId);
        return true;
      });
    },

    // Dollars the runs that started at `since` or later have cost, as their runners reported (D207).
    spent: (since) => q("select coalesce(sum(cost), 0) as total from runs where started >= ?").get(since).total,

    // The runner reports how its run ended. Null when the run is not its own.
    complete(runId, runner, outcome, detail = {}, now) {
      if (outcome === "lost") throw new Error("a runner cannot report its own run lost");
      return tx(() => { const run = liveRun(runId, runner); return run ? end(run, outcome, detail, now) : null; });
    },

    // Runs whose lease ended: each is lost, and its job is queued again or fails.
    expire(now) {
      return tx(() => q("select * from runs where ended is null and lease_until < ?").all(now).map((run) => end(run, "lost", {}, now)));
    },

    // A person answered a human step: the job is offered again, with the answer.
    answer(jobId, text, now) {
      return tx(() => {
        const r = q("update jobs set state = 'queued', answer = ?, retries = 0, not_before = 0, updated = ? where id = ? and state = 'waiting'").run(text, now, jobId);
        return r.changes ? job(jobId) : null;
      });
    },

    // What became of a job's pull request, as a runner read it on the forge (D189, D217):
    // its CI passed or failed, or the PR is merged or closed. Null when that changes nothing.
    pr(jobId, what, now) {
      const to = { passed: "pr_open", failed: "ci_failed", closed: "closed", merged: "closed" }[what];
      if (!to) throw new Error(`unknown PR state: ${what}`);
      const note = { merged: "the pull request is merged", closed: "the pull request is closed without a merge" }[what] ?? null;
      return tx(() => {
        const r = q("update jobs set state = ?, note = coalesce(?, note), updated = ? where id = ? and state in ('pr_open', 'ci_failed') and state != ?").run(to, note, now, jobId, to);
        return r.changes ? job(jobId) : null;
      });
    },

    // A reviewer asked for a change on the job's open pull request (D222): the job is
    // queued again, with the change as an amendment. at: the comment's time, in seconds.
    // Once per comment: a comment no newer than the last one acted on changes nothing.
    rework(jobId, text, at, now) {
      return tx(() => {
        const r = q("update jobs set state = 'queued', answer = ?, seen = ?, retries = 0, not_before = 0, step = null, question = null, doc = null, note = null, updated = ? where id = ? and state in ('pr_open', 'ci_failed') and (seen is null or seen < ?)")
          .run(`amend ${text}`, at, now, jobId, at);
        return r.changes ? job(jobId) : null;
      });
    },

    // The jobs whose pull request a runner of these repositories should read again,
    // with seen: the time of the last review comment acted on (D222).
    prs(repos) {
      if (!repos.length) return [];
      return q(`select id, repo, mission, seen from jobs where state in ('pr_open', 'ci_failed') and repo in (${repos.map(() => "?").join(",")}) order by id`).all(...repos);
    },

    // The file was lost (D209). A runner reports each mission it finds on the
    // forge (refs/factory/*, D202): { repo, mission, step, human, next }, or
    // { repo, mission, running: true } for a run it still has. A mission the
    // store does not know becomes a job; a job the store has is left as it is.
    // A run the runner still has goes on under a new id: the answer gives it,
    // as { repo, mission, run }. Only a rebuilt job that never ran is taken
    // back this way, so a runner whose lease ended cannot take its run back.
    // A mission in progress that no runner has comes back waiting, not queued:
    // the forge cannot tell a queued mission from one a person gave up, and a
    // rebuild must not start spending on its own.
    // ponytail: the cost of the runs before the loss is gone, so the day's cap (D207) starts from 0.
    rebuild(found, runner, now) {
      return tx(() => {
        const taken = [];
        for (const f of found) {
          const key = `${f.repo}#${f.mission}`;
          // By repository and mission, not by key: the intake's key names the issue (D214), and a
          // runner that starts again reports the same mission. Seen on the gym, 2026-12-08: a second job.
          let j = q("select * from jobs where repo = ? and mission = ? order by id limit 1").get(f.repo, f.mission);
          if (!j) {
            const state = f.running ? "running" : f.step === "closed" ? "closed" : f.step === "ci-failed" ? "ci_failed" : f.step === "mr-open" ? "pr_open" : f.step === "report" ? "done" : "waiting";
            const question = state !== "waiting" ? null : f.human && f.next ? f.next
              : 'this store did not know the mission. No runner has it, and the forge does not say whether it was queued or given up. Answer "go" to run it on';
            const r = q("insert into jobs (key, repo, mission, origin, state, step, question, created, updated) values (?, ?, ?, 'rebuild', ?, ?, ?, ?, ?)")
              .run(key, f.repo, f.mission, state, state === "waiting" ? f.step ?? "unknown" : null, question, now, now);
            j = job(Number(r.lastInsertRowid));
          }
          if (!f.running || j.origin !== "rebuild" || q("select 1 from runs where job_id = ?").get(j.id)) continue;
          q("update jobs set state = 'running', step = null, question = null, updated = ? where id = ?").run(now, j.id);
          const r = q("insert into runs (job_id, runner, started, lease_until, heartbeat) values (?, ?, ?, ?, ?)").run(j.id, runner, now, now + LEASE, now);
          taken.push({ repo: f.repo, mission: f.mission, run: Number(r.lastInsertRowid) });
        }
        return taken;
      });
    },
  };
}
