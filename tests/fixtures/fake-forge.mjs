#!/usr/bin/env node
// A stand-in for `gh api` on a local bare repository, for merge.sh: real
// branches and merges, and CI that really runs a command on the commit.
//   FORGE      folder: origin.git, prs.json ({ "<n>": { title, ref, base?, draft?, state? } })
//   FORGE_CI   the command CI runs in a checkout of the commit
// Every write is added to $FORGE/writes.log.
import { execFileSync, spawnSync } from "node:child_process";
import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const F = process.env.FORGE, a = process.argv.slice(2);
if (a[0] === "auth") process.exit(0);
if (a[0] !== "api") { console.error(`fake gh: ${a.join(" ")}`); process.exit(1); }
const git = (...x) => execFileSync("git", ["-C", join(F, "origin.git"), ...x], { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim();
const path = a[1].replace(/^repos\/[^/]+\/[^/]+\//, ""), f = {};
let method = "GET";
for (let i = 2; i < a.length; i++) { if (a[i] === "-X") method = a[++i]; else if (a[i] === "-f") { const [k, ...v] = a[++i].split("="); f[k] = v.join("="); if (method === "GET") method = "POST"; } }
const prsFile = join(F, "prs.json"), prs = JSON.parse(readFileSync(prsFile, "utf8"));
const out = (o) => { process.stdout.write(typeof o === "string" ? o : JSON.stringify(o)); process.exit(0); };
const no = (code, m) => { console.error(`gh: ${m} (HTTP ${code})`); process.exit(1); };
const pr = (n) => { const p = prs[n]; if (!p) no(404, "Not Found"); return { number: Number(n), title: p.title, draft: !!p.draft, state: p.state || "open", merged: !!p.merged, base: { ref: p.base || "main" }, head: { ref: p.ref, sha: git("rev-parse", p.ref) } }; };
if (method !== "GET") appendFileSync(join(F, "writes.log"), `${method} ${path} ${JSON.stringify(f)}\n`);
// a merge commit of the target into <ref>, or its tree alone; fails on a conflict
const mergeTree = (x, y) => { const r = spawnSync("git", ["-C", join(F, "origin.git"), "merge-tree", "--write-tree", x, y], { encoding: "utf8" }); return r.status === 0 ? r.stdout.split("\n")[0] : null; };

function ci(sha) {
  const d = join(F, "ci"), file = join(d, sha); mkdirSync(d, { recursive: true });
  if (!existsSync(file)) {
    const wt = mkdtempSync(join(F, "wt-"));
    git("worktree", "add", "-f", "--detach", wt, sha);
    const r = spawnSync("bash", ["-c", process.env.FORGE_CI], { cwd: wt, encoding: "utf8" });
    writeFileSync(file, JSON.stringify({ ok: r.status === 0, log: r.stdout + r.stderr, seen: 0 }));
    git("worktree", "remove", "--force", wt); rmSync(wt, { recursive: true, force: true });
  }
  const c = JSON.parse(readFileSync(file, "utf8")); writeFileSync(file, JSON.stringify({ ...c, seen: c.seen + 1 }));
  return c;
}
let m;
if (path.startsWith("pulls?")) out(Object.keys(prs).map(pr).filter((p) => p.state === "open"));
if ((m = path.match(/^pulls\/(\d+)$/))) out(pr(m[1]));
if ((m = path.match(/^pulls\/(\d+)\/update-branch$/))) {
  const p = pr(m[1]); if (f.expected_head_sha !== p.head.sha) no(422, "expected head sha didn't match current head ref");
  const tree = mergeTree(p.head.sha, p.base.ref); if (!tree) no(422, "merge conflict between base and head");
  git("update-ref", `refs/heads/${p.head.ref}`, git("commit-tree", tree, "-p", p.head.sha, "-p", p.base.ref, "-m", `Merge branch '${p.base.ref}'`)); out({});
}
if ((m = path.match(/^pulls\/(\d+)\/merge$/))) {
  const p = pr(m[1]); if (f.sha !== p.head.sha) no(409, "Head branch was modified");
  const sha = git("commit-tree", mergeTree(p.base.ref, p.head.sha), "-p", p.base.ref, "-m", `${p.title} (#${m[1]})`);
  git("update-ref", `refs/heads/${p.base.ref}`, sha); Object.assign(prs[m[1]], { state: "closed", merged: true }); writeFileSync(prsFile, JSON.stringify(prs)); out({ merged: true, sha });
}
if (/^issues\/\d+\/comments$/.test(path)) out({});
if ((m = path.match(/^compare\/(.+)\.\.\.(\w+)$/))) out({ behind_by: Number(git("rev-list", "--count", `${m[2]}..${m[1]}`)) });
// The first look at a commit finds one check, still running; the second, all of them.
if ((m = path.match(/^commits\/(\w+)\/check-runs/))) {
  if (!process.env.FORGE_CI) out({ check_runs: [] });
  const c = ci(m[1]), id = parseInt(m[1].slice(0, 8), 16);
  out({ check_runs: c.seen < 1 ? [{ name: "Lint", id: 1, status: "in_progress", conclusion: null }]
    : [{ name: "Lint", id: 1, status: "completed", conclusion: "success" }, { name: "Unit Tests", id, status: "completed", conclusion: c.ok ? "success" : "failure" }, ...(c.ok ? [] : [{ name: "Unit Tests (2)", id: 2, status: "completed", conclusion: "cancelled" }])] });
}
if (/^commits\/\w+\/status/.test(path)) out({ statuses: [] });
if ((m = path.match(/^commits\/(.+)$/))) out({ sha: git("rev-parse", m[1]), commit: { message: git("log", "-1", "--format=%B", m[1]) } });
if ((m = path.match(/^actions\/jobs\/(\d+)\/logs$/))) { const s = git("rev-list", "--all").split("\n").find((x) => parseInt(x.slice(0, 8), 16) === Number(m[1])); out(JSON.parse(readFileSync(join(F, "ci", s), "utf8")).log); }
no(404, `fake gh has no ${path}`);
