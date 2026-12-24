#!/usr/bin/env node
// Helpers for archive.sh (D97). No dependencies.
//   node archive.mjs collect <out-dir> <mission-dir> <head> [guard.log] [root...]   (meta paths on stdin)
//     root: this checkout's folders (top level, worktrees, git common dir)
//   node archive.mjs owned <mission-dir> [root...]   (meta paths on stdin → the ones this checkout owns)
//   node archive.mjs refresh <out-dir> [guard.log] [mission-dir]
//   node archive.mjs list <out-dir>
import { readFileSync, writeFileSync, existsSync, mkdirSync, readdirSync, statSync, realpathSync, renameSync, rmSync } from "node:fs";
import { join, dirname, basename, isAbsolute, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { execFileSync } from "node:child_process";

// Redaction is shared with the guard's refusal log (redact.mjs, D101).
import { redact } from "./redact.mjs";
export { redact };

const read = (f) => { try { return readFileSync(f, "utf8"); } catch { return null; } };
const field = (text, name) => (text.match(new RegExp(`^\\*\\*${name}:\\*\\*\\s*(.*)$`, "m")) || [])[1]?.trim() ?? "";

// D154: pi-subagents' Prompt Audit writes "[prompt redacted]" as a run's
// _input.md. The brief is then the transcript's first user message carrying a
// brief id. transcript is a thunk: the file is read only when the input lacks one.
const hasId = (t) => /^brief-id:/m.test(t || "");
function briefIn(transcript) {
  for (const l of (transcript || "").split("\n")) {
    if (!l.includes("brief-id:")) continue;
    let r; try { r = JSON.parse(l); } catch { continue; }
    const c = r.message?.content;
    const text = typeof r.text === "string" ? r.text : Array.isArray(c) ? c.map((x) => x?.text || "").join("") : "";
    if ((r.role || r.message?.role) === "user" && hasId(text)) return text;
  }
  return null;
}
const briefOf = (input, transcript) => hasId(input) ? input : briefIn(transcript()) ?? input;
const briefFields = (brief) => ({ briefId: (brief.match(/^brief-id:\s*(\S+)/m) || [])[1] || "",
  // The brief's closing "Task: mission m, ticket t, base commit c." names it; a
  // ticket's own text may cite another ("ticket 01 created it") before that line.
  ticket: (brief.match(/^Task: mission \S+, ticket (\d{2}[\w-]*)/m) || brief.match(/\bticket\s+(\d{2}[\w-]*)/i) || [])[1] || "" });
// D155: the mission a brief is for: its closing Task line, else the first
// .scratch/<mission>/ path it names; "" when it names none (kept, as before).
const missionOf = (b) => ((b || "").match(/^Task: mission ([^\s,]+),/m) || (b || "").match(/\.scratch\/([\w.-]+)\//) || [])[1] || "";
const elsewhere = (brief, missionDir) => { const m = missionOf(brief); return m && m !== basename(missionDir) ? m : ""; };
const metaBrief = (meta) => { const stem = join(dirname(meta), basename(meta).replace(/_meta\.json$/, ""));
  return briefOf(read(`${stem}_input.md`), () => read(`${stem}_transcript.jsonl`) ?? read(`${stem}.jsonl`)) || ""; };

// A run whose brief names no mission (a reviewer's axis: "Axis: Standards.
// Review the whole diff") is told by the folder it ran in, which the meta or
// the transcript's first record gives. Missions side by side each have their
// own checkout: a judge's or an author's run in another one is that mission's.
// A worker runs in a worktree of its own, so its folder says nothing.
const runCwd = (meta, j) => {
  const cwd = j.cwd || j.execution?.cwd; if (typeof cwd === "string" && isAbsolute(cwd)) return cwd;
  const stem = join(dirname(meta), basename(meta).replace(/_meta\.json$/, ""));
  const first = (read(`${stem}_transcript.jsonl`) ?? read(`${stem}.jsonl`) ?? "").split("\n", 1)[0];
  try { const c = JSON.parse(first).cwd; return typeof c === "string" && isAbsolute(c) ? c : ""; } catch { return ""; }
};
const tops = {};
const topOf = (missionDir) => tops[missionDir] ??= (() => {
  try { return execFileSync("git", ["-C", missionDir, "rev-parse", "--show-toplevel"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).trim(); } catch { return ""; }
})();
function otherCheckout(meta, j, brief, missionDir) {
  if (missionOf(brief) || worker(basename(meta))) return false;
  const cwd = runCwd(meta, j), top = topOf(missionDir);
  return !!cwd && !!top && !under(cwd, [top, real(top)]);
}

// D239: a mission's integration commits, newest first, with the run each names
// ("none": a patch made by hand; "": integrated before the trailer existed).
const commits = {};
const integrations = (missionDir) => commits[missionDir] ??= (() => {
  const subject = new RegExp(`^[a-z]+\\(${basename(missionDir).replace(/[.]/g, "\\.")}\\): (.+)$`);
  let log = "";
  try { log = execFileSync("git", ["-C", missionDir, "log", "--grep=^Factory-Script: integrate$", "--format=%H%x09%(trailers:key=Factory-Run,valueonly,separator=%x2C)%x09%s"], { encoding: "utf8", maxBuffer: 1 << 26, stdio: ["ignore", "pipe", "ignore"] }); } catch { /* no commit yet */ }
  return log.split("\n").map((l) => l.split("\t")).map(([sha, run, s]) => ({ sha, run, ticket: (s?.match(subject) || [])[1] })).filter((c) => c.ticket);
})();

// What a run ended as: its verdict, "integrated" for the commit that names it,
// "unknown" when only the ticket ties them (outcome.integrated, written before
// D239, is the ticket's last commit whichever run made it), else "".
const worker = (agent) => /worker/.test(agent || "");
export const runResult = (j) => { const o = j.outcome || {};
  return o.result || (o.commit === "unknown" || (!o.commit && o.integrated && worker(j.agent)) ? "unknown" : o.commit ? "integrated" : ""); };

function outcome(missionDir, { briefId, ticket, run, agent, outcome: before }) {
  const res = {};
  const vdir = join(missionDir, "verdicts");
  if (briefId && existsSync(vdir)) {
    for (const f of readdirSync(vdir).sort()) {
      const t = read(join(vdir, f));
      if (t && field(t, "Brief") === briefId) { res.verdict = f; res.result = field(t, "Result") || "unknown"; }
    }
  }
  if (ticket && worker(agent)) {
    const own = integrations(missionDir).filter((c) => c.ticket === ticket);
    const mine = own.find((c) => c.run.length >= 6 && run.startsWith(c.run));
    // A named commit stays once found: a squash merge takes it off this branch.
    const commit = mine?.sha || (before?.commit !== "unknown" && before?.commit) || (own.some((c) => !c.run) ? "unknown" : "");
    if (commit) res.commit = commit;
  }
  return res;
}

function thinkingOf(missionDir, agent) {   // runs.tsv (D77): date workflow key agent model thinking
  const t = read(join(missionDir, "runs.tsv"));
  if (!t) return "";
  let th = "";
  for (const l of t.split("\n").slice(1)) { const c = l.split("\t"); if (c[3] === agent && c[5]) th = c[5]; }
  return th;
}

// D101: a run belongs to this checkout when the meta file or a path it holds
// (transcript, execution folder) is under one of the checkout's folders, or
// when its brief id is one the mission recorded (a workflow file, a verdict).
// A run of another clone, another project or another user's mission sharing
// the temp folder is not archived here.
const real = (p) => { try { return realpathSync(p); } catch { return resolve(p); } };
const under = (p, roots) => { const a = [resolve(p), real(p)];
  return roots.some((r) => a.some((x) => x === r || x.startsWith(r.endsWith("/") ? r : r + "/"))); };
// Pi keeps a project's sessions, and pi-subagents its runs' artifacts, under
// ~/.pi/agent/sessions/--<cwd with / as ->--/: the folder name is the working
// directory the run belonged to. One of ours: exactly a root (the project, a
// worktree still listed), or a folder under the git common dir (a worker's
// worktree, removed since).
const piDir = (p) => `--${p.replace(/^[/\\]/, "").replace(/[/\\:]/g, "-")}--`;
function sessionOwned(paths, roots) {
  const exact = new Set(roots.map(piDir));
  const prefixes = roots.filter((r) => /\.git$/.test(r)).map((r) => piDir(r).slice(0, -2) + "-");
  return paths.some((p) => {
    const m = p.match(/\/sessions\/(--[^/]*--)\//);
    return !!m && (exact.has(m[1]) || prefixes.some((x) => m[1].startsWith(x)));
  });
}
// One run's meta (path and parsed JSON) is ours by its paths or its brief id.
function owned(meta, j, roots, recorded, brief = metaBrief(meta)) {
  const { briefId: id } = briefFields(brief);
  const cwd = runCwd(meta, j);
  return under(meta, roots) || pathsIn(j).some((p) => under(p, roots)) || (!!cwd && under(cwd, roots)) || sessionOwned([meta, ...pathsIn(j)], roots)
    || (id.length >= 6 && recorded.includes(id));
}
function pathsIn(v, out = []) {
  if (typeof v === "string") { if (isAbsolute(v)) out.push(v); }
  else if (Array.isArray(v)) v.forEach((x) => pathsIn(x, out));
  else if (v && typeof v === "object") Object.values(v).forEach((x) => pathsIn(x, out));
  return out;
}
function missionText(dir, acc = []) {     // every text the mission recorded, for brief ids
  let entries = []; try { entries = readdirSync(dir, { withFileTypes: true }); } catch { return acc; }
  for (const e of entries) {
    const p = join(dir, e.name);
    if (e.isDirectory()) missionText(p, acc);
    else if (/\.(md|js|tsv|json|txt)$|\.integrated$|\.pending$/.test(e.name)) { const t = read(p); if (t) acc.push(t); }
  }
  return acc;
}

// Tool calls in a transcript: pi-subagents' tool_start records, else the
// assistant messages' toolCall parts, else bare tool records (older formats).
// A run's start and end, from its transcript's records (ts in ms, or an ISO
// timestamp). pi-subagents' meta has no duration: without this every run
// lasted 0 ms and no refusal fell in its window (found on the gym's records).
export function transcriptSpan(text) {
  let start = Infinity, end = -Infinity;
  for (const line of String(text || "").split("\n")) {
    if (!line) continue;
    const m = line.match(/"ts":\s*(\d{12,})/) || line.match(/"timestamp":\s*"([^"]+)"/);
    if (!m) continue;
    const t = /^\d+$/.test(m[1]) ? Number(m[1]) : Date.parse(m[1]);
    if (Number.isNaN(t)) continue;
    if (t < start) start = t; if (t > end) end = t;
  }
  return start <= end ? { start, end } : null;
}

// The guard's refusals that belong to a run: inside its time window and, when
// the refused command can be read, found in its transcript. Parallel runs in
// the same folder (review axes next to the reviewer) share a window; only the
// one that made the call has it in its transcript.
export function refusalsFor(text, start, end, refusals) {
  return refusals.filter((r) => {
    if (r.t < start - 1000 || r.t > end + 1000) return false;
    // guard.log keeps the input as JSON text, cut at 300 characters (F10):
    // take the command's first characters as the transcript spells them.
    // Both sides are redacted the same way: compare up to the first [REDACTED].
    const head = (x) => { const i = x.indexOf("[REDACTED"); return (i >= 0 ? x.slice(0, i) : x).slice(0, 60); };
    let probe;
    try { const i = JSON.parse(r.input); probe = JSON.stringify(head(String(i.command || i.path || i.task || ""))).slice(1, -1); }
    catch { probe = head(String(r.input || "").replace(/^\{"(command|path|task)":"/, "")).replace(/\\$/, ""); }
    return probe.length < 12 || String(text || "").includes(probe);
  }).map(({ t, ...r }) => r);
}

export function toolCalls(text) {
  const n = (re) => (text.match(re) || []).length;
  return n(/"recordType":\s*"tool_start"/g) || n(/"type":\s*"toolCall"/g) || n(/"type":\s*"tool"[,}]/g);
}

// Imported (tests, other scripts): the helpers only, no command runs.
const isMain = !!process.argv[1] && existsSync(process.argv[1]) && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href;
const [cmd, ...args] = isMain ? process.argv.slice(2) : ["(imported)"];
if (cmd === "collect") {
  const [out, missionDir, head, guardLog = "", ...rootArgs] = args;
  const roots = [...new Set(rootArgs.filter(Boolean).flatMap((r) => [resolve(r), real(r)]))];
  const recorded = missionText(missionDir).join("\n");
  // The guard's refusals (factory-guard.ts): ISO date, rule, tool, input, cwd.
  const refusals = (read(guardLog) || "").split("\n").filter(Boolean).map((l) => l.split("\t"))
    .map(([date, rule, tool, input, cwd]) => ({ t: Date.parse(date), date, rule, tool, input: redact(input || ""), cwd: cwd || "" }))
    .filter((r) => !Number.isNaN(r.t));
  const metas = readFileSync(0, "utf8").split("\n").filter(Boolean);
  let added = 0, redacted = 0, foreign = 0, other = 0;
  for (const meta of metas) {
    let j; try { j = JSON.parse(readFileSync(meta, "utf8")); } catch { continue; }
    const base = basename(meta).replace(/_meta\.json$/, "");
    const i = base.indexOf("_");
    const runId = String(j.runId || (i > 0 ? base.slice(0, i) : base));
    const agent = String(j.agent || (i > 0 ? base.slice(i + 1) : "?")).replace(/_\d+$/, "");
    if (!agent.startsWith("factory-")) continue;
    const b = metaBrief(meta);
    if (roots.length && !owned(meta, j, roots, recorded, b)) { foreign++; continue; }
    const key = `${runId}_${agent}`.replace(/[^\w.-]/g, "_");
    // Missions one after another in the same checkout: the first to archive a
    // run that names no mission keeps it.
    const taken = !missionOf(b) && !existsSync(join(out, key)) && existsSync(dirname(out))
      && readdirSync(dirname(out)).some((m) => m !== basename(out) && existsSync(join(dirname(out), m, key, "run.json")));
    if (elsewhere(b, missionDir) || otherCheckout(meta, j, b, missionDir) || taken) { other++; continue; }
    const dest = join(out, key);
    const known = existsSync(join(dest, "run.json"));   // archived before: add what was missing, refresh the outcome
    mkdirSync(dest, { recursive: true });
    const sib = (suffix) => join(dirname(meta), `${base}${suffix}`);
    const files = { "brief.md": sib("_input.md"), "output.md": sib("_output.md"),
      "transcript.jsonl": existsSync(sib("_transcript.jsonl")) ? sib("_transcript.jsonl") : sib(".jsonl") };
    let brief = read(join(dest, "brief.md")) || "";
    for (const [name, src] of Object.entries(files)) {
      if (existsSync(join(dest, name))) continue;
      const t = name === "brief.md" ? briefOf(read(src), () => read(files["transcript.jsonl"])) : read(src);
      if (t === null) continue;
      const clean = redact(t); if (clean !== t) redacted++;
      writeFileSync(join(dest, name), clean);
      if (name === "brief.md") brief = clean;
    }
    const { briefId, ticket } = briefFields(brief);
    const u = j.usage || {};
    const transcript = read(join(dest, "transcript.jsonl")) || "";
    const ts = transcriptSpan(transcript);
    const endMs = ts ? ts.end : statSync(meta).mtimeMs, durationMs = j.durationMs || (ts ? ts.end - ts.start : 0);
    const run = {
      run: runId, agent, model: j.model || "", thinking: j.thinking || thinkingOf(missionDir, agent),
      date: new Date(statSync(meta).mtimeMs).toISOString(), start: new Date(endMs - durationMs).toISOString(), durationMs,
      usage: { input: u.input || 0, output: u.output || 0, cacheRead: u.cacheRead || 0, cacheWrite: u.cacheWrite || 0, cost: u.cost || 0, turns: u.turns || 0 },
      briefId, ticket, head, outcome: {},   // below, with what an earlier collect found
      // Refusals inside the run's window that its transcript shows it made.
      guard: refusalsFor(transcript, endMs - durationMs, endMs, refusals),
      calls: toolCalls(transcript),   // D119: the cockpit's timeline never reads transcripts
      files: Object.keys(files).filter((n) => existsSync(join(dest, n))),
    };
    const prev = known ? read(join(dest, "run.json")) : null;
    const first = prev ? JSON.parse(prev) : run;   // when and at which commit it was first seen
    run.outcome = outcome(missionDir, { ...run, outcome: first.outcome });
    const next = JSON.stringify({ ...run, date: first.date, head: first.head }, null, 2) + "\n";
    if (next !== prev) writeFileSync(join(dest, "run.json"), next);
    if (!known) added++;
  }
  console.log(`archive: ${added} run(s) added to ${out}${redacted ? ` (${redacted} file(s) redacted)` : ""}${foreign ? `; ${foreign} run(s) of another checkout ignored` : ""}${other ? `; ${other} run(s) of another mission ignored` : ""}`);
} else if (cmd === "owned") {
  // usage.sh: of the meta paths on stdin, print the ones this checkout owns (D101).
  const [missionDir, ...rootArgs] = args;
  const roots = [...new Set(rootArgs.filter(Boolean).flatMap((r) => [resolve(r), real(r)]))];
  const recorded = missionText(missionDir).join("\n");
  for (const meta of readFileSync(0, "utf8").split("\n").filter(Boolean)) {
    let j; try { j = JSON.parse(readFileSync(meta, "utf8")); } catch { continue; }
    const b = metaBrief(meta);
    // No root given: only the mission test (usage.sh's runs newer than spec.md).
    if ((!roots.length || owned(meta, j, roots, recorded, b)) && !elsewhere(b, missionDir) && !otherCheckout(meta, j, b, missionDir)) console.log(meta);
  }
} else if (cmd === "refresh") {
  // Runs archived before their times, tool calls or refusals were read from
  // the transcript: fill what's missing from the archived transcript and
  // guard.log. Only runs lacking a field are read. A brief archived redacted
  // is rebuilt from the archived transcript (D154). A run whose brief names
  // another mission moves to that mission's archive, or is dropped when it is
  // there already (D155).
  const [out, guardLog = "", missionDir = ""] = args;
  if (!existsSync(out)) process.exit(0);
  const refusals = (read(guardLog) || "").split("\n").filter(Boolean).map((l) => l.split("\t"))
    .map(([date, rule, tool, input, cwd]) => ({ t: Date.parse(date), date, rule, tool, input: redact(input || ""), cwd: cwd || "" }))
    .filter((r) => !Number.isNaN(r.t));
  let changed = 0, moved = 0;
  const move = (d, j) => {
    const away = missionDir ? elsewhere(read(join(out, d, "brief.md")), missionDir) : "";
    if (!away) return false;
    const to = join(dirname(out), away, d);
    if (existsSync(to)) rmSync(join(out, d), { recursive: true });
    else {
      j.outcome = outcome(join(dirname(missionDir), away), j);
      writeFileSync(join(out, d, "run.json"), JSON.stringify(j, null, 2) + "\n");
      mkdirSync(dirname(to), { recursive: true }); renameSync(join(out, d), to);
    }
    moved++; return true;
  };
  for (const d of readdirSync(out).sort()) {
    const f = join(out, d, "run.json"), prev = read(f); if (!prev) continue;
    const j = JSON.parse(prev);
    if (move(d, j)) continue;
    if (j.start && typeof j.calls === "number" && j.durationMs && j.briefId) continue;
    const transcript = read(join(out, d, "transcript.jsonl")) || "";
    const brief = j.briefId ? null : briefIn(transcript);
    if (brief) {
      writeFileSync(join(out, d, "brief.md"), redact(brief));
      Object.assign(j, briefFields(brief));
      if (missionDir) j.outcome = { ...j.outcome, ...outcome(missionDir, j) };
    }
    const ts = transcriptSpan(transcript);
    if (ts && !j.durationMs) { j.durationMs = ts.end - ts.start; j.start = new Date(ts.start).toISOString(); j.end = new Date(ts.end).toISOString(); }
    if (!j.start) j.start = new Date(Date.parse(j.date) - (j.durationMs || 0)).toISOString();
    if (typeof j.calls !== "number") j.calls = toolCalls(transcript);
    if (ts && !(j.guard || []).length) j.guard = refusalsFor(transcript, ts.start, ts.end, refusals);
    const next = JSON.stringify(j, null, 2) + "\n";
    if (next !== prev) { writeFileSync(f, next); changed++; }
    move(d, j);   // its brief may name its mission only now, rebuilt above
  }
  console.log(`archive: ${changed} run(s) refreshed in ${out}${moved ? `; ${moved} run(s) moved to their mission` : ""}`);
} else if (cmd === "list") {
  const [out] = args;
  if (!existsSync(out)) process.exit(0);
  for (const d of readdirSync(out).sort()) {
    const r = read(join(out, d, "run.json")); if (!r) continue;
    const j = JSON.parse(r);
    console.log([j.run, j.agent, j.model, j.ticket || "-", runResult(j) || "-", j.usage?.cost ?? 0, join(out, d), (j.guard || []).length].join("\t"));
  }
} else if (isMain) {
  console.error("usage: archive.mjs collect <out> <mission-dir> <head> | refresh <out> [guard.log] | list <out>"); process.exit(2);
}
