#!/usr/bin/env node
// The merge train's steps (D233). Run through merge.sh, which finds the
// repository and the target branch: node merge.mjs <owner/repo> <target> [--all | <pr>...]
import { spawnSync } from "node:child_process";

const [repo, target, ...args] = process.argv.slice(2);
const pollMs = Number(process.env.FACTORY_MERGE_POLL || 15) * 1000;
const waitMs = Number(process.env.FACTORY_MERGE_WAIT || 30) * 60_000;
const testFile = new RegExp(process.env.FACTORY_TEST_RE);
const bad = args.find((a) => a !== "--all" && !/^#?\d+$/.test(a));
if (bad || !(waitMs > 0) || !(pollMs >= 0)) {
  console.error(bad ? `factory: not a pull request number: ${bad} (merge.sh --help)` : "factory: FACTORY_MERGE_WAIT must be a number of minutes");
  process.exit(2);
}

class Left extends Error {}                       // this PR stays open; the train goes on
const left = (why) => { throw new Left(why); };
const sleep = () => new Promise((r) => setTimeout(r, pollMs));
const short = (sha) => sha.slice(0, 7);

function gh(path, ...opts) {
  const r = spawnSync("gh", ["api", `repos/${repo}/${path}`, ...opts], { encoding: "utf8", maxBuffer: 1 << 28 });
  if (r.status !== 0) left(`GitHub refused ${path.split("?")[0]}: ${(r.stderr || r.error?.message || r.stdout || "").trim().split("\n")[0]}`);
  return r.stdout;
}
const get = (path) => JSON.parse(gh(path));

const GREEN = new Set(["success", "neutral", "skipped"]);
function checks(sha) {
  const runs = get(`commits/${sha}/check-runs?per_page=100`).check_runs
    .map((c) => ({ name: c.name, id: c.id, state: c.status === "completed" ? c.conclusion : "pending" }));
  const old = get(`commits/${sha}/status?per_page=100`).statuses.map((s) => ({ name: s.context, state: s.state }));
  return [...runs, ...old];
}
const isRed = (c) => c.state !== "pending" && !GREEN.has(c.state);

// Waits until every check named in `expected` is there and none is running:
// GitHub adds a new commit's checks one workflow at a time.
async function settled(sha, expected) {
  for (const end = Date.now() + waitMs; ;) {
    const now = checks(sha), names = new Set(now.map((c) => c.name));
    const missing = expected.filter((n) => !names.has(n));
    if (now.length && !missing.length && !now.some((c) => c.state === "pending")) return now;
    if (!now.length && !expected.length) left("no check ran on it: nothing shows that it works");
    if (Date.now() >= end) left(`its checks did not finish in ${waitMs / 60_000} min (${[...missing, ...now.filter((c) => c.state === "pending").map((c) => c.name)].join(", ")})`);
    await sleep();
  }
}

// The test files a failed job names on its failing lines, read from its log.
function failingTests(red) {
  const files = new Set();
  for (const c of red.filter((x) => x.id && x.state === "failure")) {
    let log = ""; try { log = gh(`actions/jobs/${c.id}/logs`); } catch { continue; }   // not a GitHub Actions job
    for (const line of log.split("\n").filter((l) => /\bFAIL(ED)?\b|\bnot ok\b|[✖✗×]/.test(l)))
      for (const m of line.matchAll(/[\w@./\\-]+\.\w+/g)) if (testFile.test(m[0].replaceAll("\\", "/"))) files.add(m[0].replaceAll("\\", "/"));
  }
  return [...files];
}
const named = (red) => {                           // a matrix cancels its other jobs when one fails: the failure first
  const failed = red.filter((c) => c.state !== "cancelled");
  return (failed.length ? failed : red).map((c) => `${c.name} (${c.state})`).join(", ");
};

async function ride(n) {
  let pr = get(`pulls/${n}`), updated = false;
  if (pr.state !== "open") left(`it is ${pr.merged ? "already merged" : "closed"}`);
  if (pr.base.ref !== target) left(`it goes to ${pr.base.ref}, not ${target}`);
  if (pr.draft) left("it is a draft: mark it ready for review first");
  console.log(`#${n} ${pr.title}`);
  for (let expected = [], turn = 1; ; turn++) {
    const now = await settled(pr.head.sha, expected), red = now.filter(isRed);
    if (red.length) {
      const tests = failingTests(red), what = named(red) + (tests.length ? `; tests: ${tests.join(", ")}` : "");
      if (!updated) left(`red: ${what}`);
      const last = get(`commits/${target}`), before = `${short(last.sha)} "${last.commit.message.split("\n")[0]}"`;
      try { gh(`issues/${n}/comments`, "-f", `body=Not merged. This PR was updated to the current \`${target}\`, and its checks now fail: ${what}.\n\nMerged just before it: ${before}. Look at the two together.`); }
      catch (e) { console.log(`  no comment on the PR: ${e.message}`); }
      left(`red on top of ${before}: ${what}`);
    }
    if (!now.some((c) => c.state === "success")) left("none of its checks passed: all were skipped");
    if (get(`compare/${target}...${pr.head.sha}`).behind_by === 0) break;
    if (turn > 3) left(`${target} moved during each of its 3 checks; run merge.sh again when it is quiet`);
    const was = pr.head.sha; expected = [...new Set(now.map((c) => c.name))];
    console.log(`  ${short(was)} is green but behind ${target}: updating it`);
    gh(`pulls/${n}/update-branch`, "-X", "PUT", "-f", `expected_head_sha=${was}`);
    updated = true;
    for (const end = Date.now() + waitMs; pr.head.sha === was; pr = get(`pulls/${n}`)) {
      if (Date.now() >= end) left("GitHub did not update its branch in time");
      await sleep();
    }
    console.log(`  waiting for CI on ${short(pr.head.sha)}`);
  }
  // sha: GitHub refuses the merge if the branch moved after CI read it.
  const done = JSON.parse(gh(`pulls/${n}/merge`, "-X", "PUT", "-f", "merge_method=squash", "-f", `sha=${pr.head.sha}`));
  if (!done.merged) left(`GitHub did not merge it: ${done.message}`);
  console.log(`  ✓ merged as ${short(done.sha)}`);
}

let open = [];
if (!args.length || args.includes("--all")) {
  try { open = get(`pulls?state=open&base=${encodeURIComponent(target)}&sort=created&direction=asc&per_page=100`).filter((p) => /^mission\/|^job\//.test(p.head.ref)); }
  catch (e) { console.error(`factory: ${e.message}`); process.exit(2); }
}
if (!args.length) {
  for (const p of open) console.log(`#${p.number} ${p.title}${p.draft ? " (draft)" : ""}`);
  console.log(open.length ? `${open.length} open mission PR(s) to ${target}, oldest first. merge.sh --all merges them one at a time; merge.sh <pr>... only the ones you name.` : `No open mission PR to ${target}.`);
  process.exit(0);
}
const todo = [...new Set([...args.filter((a) => a !== "--all").map((a) => Number(a.replace("#", ""))), ...open.map((p) => p.number)])];
const stay = [];
for (const n of todo) {
  try { await ride(n); } catch (e) { if (!(e instanceof Left)) throw e; stay.push(n); console.log(`  ✗ #${n} left open: ${e.message}`); }
}
console.log(`\n${todo.length - stay.length} merged, ${stay.length} left open${stay.length ? `: ${stay.map((n) => "#" + n).join(" ")}` : ""}`);
process.exit(stay.length ? 1 : 0);
