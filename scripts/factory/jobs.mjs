#!/usr/bin/env node
// A person's commands on the scheduler's control plane (P47 stage 1, D206),
// until the cockpit of stage 2 exists:
//   factory enqueue <spec> [--repo <url>] [--mission <name>]   queue a mission
//   factory jobs                                               every job and its state
//   factory jobs answer <id> <words...>                        answer a job that waits for a person
// Settings, from the environment:
//   FACTORY_SCHEDULER_URL       the control plane (default http://127.0.0.1:7400)
//   FACTORY_SCHEDULER_PASSWORD  the person's token
//
// The mission's name is the spec's folder (<FACTORY_DIR>/<mission>/spec.md),
// else the file's name without .md. The repository is this folder's origin,
// named as the runner names it. The same repository and mission twice make
// one job: the control plane answers with the job it already has.
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { repoName } from "./runner.mjs";

const die = (text) => { console.error(`factory: ${text}`); process.exit(2); };
const url = (process.env.FACTORY_SCHEDULER_URL || "http://127.0.0.1:7400").replace(/\/+$/, "");

async function call(method, route, body) {
  const token = process.env.FACTORY_SCHEDULER_PASSWORD;
  if (!token) die("FACTORY_SCHEDULER_PASSWORD is not set: it is the person's token on the control plane");
  let r;
  try {
    r = await fetch(url + route, { method, headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, body: body && JSON.stringify(body), signal: AbortSignal.timeout(30_000) });
  } catch (e) { die(`the control plane at ${url} does not answer (${e.cause?.code || e.message})`); }
  const json = await r.json().catch(() => ({}));
  if (r.status >= 400) die(`the control plane refused (${r.status}): ${json.error || "no reason given"}`);
  return { status: r.status, ...json };
}

// One line a person reads: where the job is, and what it waits for.
const line = (j) => `${String(j.id).padStart(4)}  ${j.state.padEnd(9)}  ${j.repo}  ${j.mission}${j.state === "waiting" ? `\n      ${j.step}: ${j.question}` : ""}${j.state === "failed" && j.note ? `\n      ${j.note.trim().split("\n").pop()}` : ""}`;

const [cmd, ...args] = process.argv.slice(2);
if (cmd === "enqueue") {
  let spec, repo, mission;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === "--repo") repo = args[++i];
    else if (args[i] === "--mission") mission = args[++i];
    else if (args[i].startsWith("-")) die(`unknown option: ${args[i]}`);
    else spec = args[i];
  }
  if (!spec) die("usage: factory enqueue <spec> [--repo <url>] [--mission <name>]");
  let text; try { text = fs.readFileSync(spec, "utf8"); } catch { die(`no spec at ${spec}`); }
  mission ??= path.basename(spec) === "spec.md" ? path.basename(path.dirname(path.resolve(spec))) : path.basename(spec, ".md");
  if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(mission)) die(`"${mission}" is not a mission name (lowercase words and dashes): pass --mission <name>`);
  if (!repo) { try { repo = execFileSync("git", ["remote", "get-url", "origin"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }); } catch { die("this folder has no origin: pass --repo <url>"); } }
  try { repo = repoName(repo); } catch (e) { die(e.message); }
  const r = await call("POST", "/api/jobs", { repo, mission, spec: text });
  console.log(r.created ? `queued: job ${r.job.id}, ${repo} ${mission}` : `already queued: job ${r.job.id}, ${repo} ${mission} is ${r.job.state}; nothing changed`);
} else if (cmd === "answer") {
  const [id, ...words] = args;
  if (!/^\d+$/.test(id || "") || !words.length) die("usage: factory jobs answer <id> <words...>");
  const r = await call("POST", `/api/jobs/${id}/answer`, { answer: words.join(" ") });
  console.log(`answered: job ${r.job.id} is ${r.job.state}; a runner takes it at its next free slot`);
} else if (cmd === undefined) {
  const { jobs, hold } = await call("GET", "/api/jobs");
  if (hold) console.log(`no new run starts: ${hold}`);
  console.log(jobs.length ? jobs.map(line).join("\n") : "no job");
} else die(`unknown command: jobs ${cmd} (factory jobs, factory jobs answer <id> <words...>)`);
