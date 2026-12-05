#!/usr/bin/env node
// The scheduler's control plane (P47 stage 1, D204): the store over HTTP, and
// nothing else. It hands queued jobs to runners that ask, renews their leases
// and expires them. It runs no mission and holds no worktree, no forge token,
// no model key and no source code: losing it costs a queue, not a repository.
//
//   node server.mjs        settings from the environment:
//     FACTORY_SCHEDULER_DB        the SQLite file (default ./store.db; /data/store.db in the image)
//     FACTORY_SCHEDULER_PORT      default 7400
//     FACTORY_SCHEDULER_PASSWORD  the person's token: queue a job, list jobs, answer a human step
//     FACTORY_SCHEDULER_RUNNERS   "name:token,name:token": a runner's token names it, so it
//                                 can take runs and report on its own runs, nothing else
//     FACTORY_SCHEDULER_DAY_CAP   dollars a day (UTC) the runs may cost, default 25, 0 for no cap:
//                                 at the cap no new run starts; runs in progress finish (D207)
//
// Routes, JSON in and out, "Authorization: Bearer <token>":
//   person   POST /api/jobs                     queue a job (the same key twice: one job)
//            GET  /api/jobs                     every job, `hold` when the day's cap stops new runs, and `now`, this clock
//            POST /api/jobs/<id>/answer         {answer}: a waiting job is queued again
//   runner   POST /api/runner/poll              {repos}: a run, or 204 when there is none
//            POST /api/runner/runs/<id>/heartbeat  {snapshot?, cost?}: 409 when the run is no longer its own
//            POST /api/runner/runs/<id>/complete   {outcome, step?, question?, note?, cost?}
//            cost: dollars this run has cost so far
//            POST /api/runner/report            {missions}: what the runner finds on the forge, for a store
//                                               that was lost (D209); the answer gives the runs it keeps
// Every answer names the store in "x-factory-store": a runner that reads a new name reports.
//   anyone   GET  /healthz
import http from "node:http";
import { timingSafeEqual, createHash } from "node:crypto";
import { fileURLToPath } from "node:url";
import { open, ENDS } from "./store.mjs";

const MAX_BODY = 1 << 20;   // a spec or a snapshot; more is refused
const same = (a, b) => timingSafeEqual(createHash("sha256").update(a).digest(), createHash("sha256").update(b).digest());

export function parseRunners(text) {
  const out = [];
  for (const part of String(text || "").split(",").map((p) => p.trim()).filter(Boolean)) {
    const i = part.indexOf(":"), name = part.slice(0, i), token = part.slice(i + 1);
    if (i < 1 || !token) throw new Error(`FACTORY_SCHEDULER_RUNNERS: "${part}" is not name:token`);
    out.push({ name, token });
  }
  return out;
}

export const DAY_CAP = 25;   // dollars; three missions cost $8.79 on 2026-12-02

// serve({ db, password, runners, cap?, now? }) → { server, store, tick }.
// `now` (seconds) is the clock; a test passes its own.
export function serve({ db, password, runners, cap = DAY_CAP, now = () => Math.floor(Date.now() / 1000) }) {
  if (!password) throw new Error("FACTORY_SCHEDULER_PASSWORD is not set: the control plane will not start open to anyone");
  if (!(cap >= 0)) throw new Error("FACTORY_SCHEDULER_DAY_CAP is not a number of dollars (0 for no cap)");
  const store = open(db);
  const who = (req) => {
    const m = /^Bearer (.+)$/.exec(req.headers.authorization || ""); if (!m) return null;
    if (same(m[1], password)) return { person: true };
    const r = runners.find((x) => same(m[1], x.token));
    return r ? { runner: r.name } : null;
  };
  const read = (req) => new Promise((done, fail) => {
    let size = 0; const parts = [];
    req.on("data", (d) => { size += d.length; if (size > MAX_BODY) { fail(Object.assign(new Error("body too large"), { status: 413 })); req.destroy(); } else parts.push(d); });
    req.on("end", () => { try { done(parts.length ? JSON.parse(Buffer.concat(parts).toString("utf8")) : {}); } catch { fail(Object.assign(new Error("body is not JSON"), { status: 400 })); } });
    req.on("error", fail);
  });
  // The day's cap (D207): why no new run starts, or null. A day starts at 00:00 UTC.
  // ponytail: a run counts on the day it started, also past midnight.
  const hold = () => {
    if (!(cap > 0)) return null;
    const spent = store.spent(now() - (now() % 86400));
    return spent >= cap ? `the day's cap is reached: runs cost $${spent.toFixed(2)} since 00:00 UTC, the cap is $${cap.toFixed(2)}. Queued jobs wait until 00:00 UTC, or until FACTORY_SCHEDULER_DAY_CAP is higher` : null;
  };
  const bad = (status, error) => Object.assign(new Error(error), { status });

  async function route(req) {
    const path = new URL(req.url, "http://x").pathname, m = req.method;
    if (m === "GET" && path === "/healthz") return [200, { ok: true }];
    const me = who(req); if (!me) throw bad(401, "no valid token");
    let p;
    if (path === "/api/jobs" || (p = /^\/api\/jobs\/(\d+)\/answer$/.exec(path))) {
      if (!me.person) throw bad(403, "a runner's token cannot do this");
      if (m === "GET" && !p) return [200, { jobs: store.jobs(), hold: hold(), now: now() }];
      if (m !== "POST") throw bad(405, "method not allowed");
      const b = await read(req);
      if (p) {
        if (typeof b.answer !== "string" || !b.answer) throw bad(400, "answer is missing");
        const j = store.answer(Number(p[1]), b.answer, now());
        if (!j) throw bad(409, "this job is not waiting for a person");
        return [200, { job: j }];
      }
      if (!b.repo || !b.mission) throw bad(400, "repo and mission are needed");
      const r = store.enqueue({ key: b.key, repo: b.repo, mission: b.mission, spec: b.spec, issue: b.issue, origin: b.origin, kind: b.kind }, now());
      return [r.created ? 201 : 200, r];
    }
    if (path.startsWith("/api/runner/")) {
      if (!me.runner) throw bad(403, "only a runner's token can do this");
      if (m !== "POST") throw bad(405, "method not allowed");
      const b = await read(req);
      if (path === "/api/runner/poll") {
        if (!Array.isArray(b.repos)) throw bad(400, "repos is missing");
        const t = hold() ? null : store.take(me.runner, b.repos.map(String), now());
        return t ? [200, t] : [204, null];
      }
      if (path === "/api/runner/report") {
        if (!Array.isArray(b.missions) || b.missions.some((f) => typeof f?.repo !== "string" || !f.repo || typeof f.mission !== "string" || !f.mission)) throw bad(400, "missions is missing, or one has no repo or no mission");
        return [200, { runs: store.rebuild(b.missions, me.runner, now()) }];
      }
      if ((p = /^\/api\/runner\/runs\/(\d+)\/(heartbeat|complete)$/.exec(path))) {
        const id = Number(p[1]);
        if (p[2] === "heartbeat") {
          const snap = b.snapshot === undefined || b.snapshot === null ? null : JSON.stringify(b.snapshot);
          if (!store.heartbeat(id, me.runner, snap, now(), b.cost)) throw bad(409, "this run is not yours any more: stop it");
          return [200, { ok: true }];
        }
        if (!ENDS[b.outcome] || b.outcome === "lost") throw bad(400, "outcome is not one a runner reports");
        const j = store.complete(id, me.runner, b.outcome, { step: b.step, question: b.question, note: b.note, cost: b.cost }, now());
        if (!j) throw bad(409, "this run is not yours any more");
        return [200, { job: j }];
      }
    }
    throw bad(404, "no such route");
  }

  const server = http.createServer((req, res) => {
    route(req).then(([status, body]) => [status, body], (e) => [e.status || 500, { error: e.status ? e.message : "internal error" }])
      .then(([status, body]) => {
        if (status === 500) console.error("scheduler: internal error on", req.method, req.url);
        res.writeHead(status, { "x-factory-store": store.id, ...(body ? { "content-type": "application/json" } : {}) });
        res.end(body ? JSON.stringify(body) : undefined);
      });
  });
  // Leases that ended, at the start and every 30 seconds after.
  const tick = () => store.expire(now());
  tick();
  const timer = setInterval(tick, 30_000); timer.unref();
  server.on("close", () => { clearInterval(timer); store.close(); });
  return { server, store, tick };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const env = process.env;
  try {
    const { server } = serve({ db: env.FACTORY_SCHEDULER_DB || "store.db", password: env.FACTORY_SCHEDULER_PASSWORD, runners: parseRunners(env.FACTORY_SCHEDULER_RUNNERS), cap: env.FACTORY_SCHEDULER_DAY_CAP ? Number(env.FACTORY_SCHEDULER_DAY_CAP) : DAY_CAP });
    const port = Number(env.FACTORY_SCHEDULER_PORT || 7400);
    server.listen(port, () => console.log(`scheduler: listening on ${port}`));
    for (const sig of ["SIGTERM", "SIGINT"]) process.on(sig, () => { server.close(() => process.exit(0)); server.closeIdleConnections(); });
  } catch (e) { console.error(`scheduler: ${e.message}`); process.exit(2); }
}
