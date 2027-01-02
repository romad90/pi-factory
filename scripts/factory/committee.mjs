#!/usr/bin/env node
// What a steering committee reads about one mission (D192): seven numbers, all
// from the mission's files and git. Ten gym missions showed these seven tell an
// easy mission from a painful one; first-pass review rate did not.
// Each number is read beside its counter (COUNTERS): never alone.
// Production lines are the size of a change, never a rate or a target.
//
// Usage: node committee.mjs <mission dir>          the object, as JSON
//        node committee.mjs --tsv <mission dir>…   a header and one row per mission
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

export const COUNTERS = {
  personSteps: "reviewRuns", reviewRuns: "personSteps", reviewsSetAside: "reviewRuns", cost: "personSteps",
  reworkLines: "lines.production", hours: "personSteps", "lines.production": "lines.tests",
};

const env = process.env;
// lib.sh's patterns, when the caller passes the project's own.
const re = (own, usual) => { try { return new RegExp(own || usual); } catch { return new RegExp(usual); } };
const TEST_RE = re(env.FACTORY_TEST_RE, "(^|/)(tests?|__tests__|spec|specs)/|[._-](test|spec)\\.[a-z]+$|_test\\.(go|py)$");
const CODE_RE = re(env.FACTORY_CODE_RE, "\\.(js|jsx|ts|tsx|mjs|cjs|py|go|java|kt|kts|rb|rs|cs|php|scala|swift|sh)$");
const DOCS_RE = /\.(md|mdx|rst|adoc|txt)$|(^|\/)docs?\//;
const LOCKS = ["package-lock.json", "pnpm-lock.yaml", "yarn.lock", "npm-shrinkwrap.json"];

const git = (args) => { try { return execFileSync("git", args, { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], maxBuffer: 64 << 20 }); } catch { return ""; } };
const rows = (f) => {
  let l = []; try { l = fs.readFileSync(f, "utf8").split("\n").filter(Boolean); } catch {}
  if (l.length < 2) return [];
  const h = l[0].split("\t");
  return l.slice(1).map((r) => Object.fromEntries(r.split("\t").map((v, i) => [h[i], v])));
};
const round = (n, d) => Math.round(n * 10 ** d) / 10 ** d;
const role = (agent) => (/contract/.test(agent) ? "contract" : /review/.test(agent) ? "review" : /^factory-worker/.test(agent) ? "build" : /validator|steward/.test(agent) ? "validate" : "other");
const kindOf = (file) => (TEST_RE.test(file) ? "tests" : DOCS_RE.test(file) ? "docs" : CODE_RE.test(file) ? "production" : "other");
// numstat rows: "<added>\t<deleted>\t<path>"; a binary file shows "-" and is skipped.
const numstat = (text) => text.split("\n").map((l) => l.split("\t")).filter((c) => c.length === 3 && c[0] !== "-").map(([a, d, f]) => ({ added: Number(a), deleted: Number(d), file: f }));

export function committee(dir) {
  // Steps by a person: every decision row the factory did not write itself.
  const decisions = rows(path.join(dir, "decisions.tsv"));
  const person = decisions.filter((d) => !/^factory \(/.test(d.who || "") && d.who !== "issue file");
  const byKind = {};
  for (const d of person) byKind[d.kind] = (byKind[d.kind] || 0) + 1;

  let state = []; try { state = fs.readdirSync(path.join(dir, "state")); } catch {}

  // Cost: each run once (a run id listed twice was counted twice in older files).
  const seen = new Set(), byRole = {};
  let total = 0, runs = 0;
  for (const u of rows(path.join(dir, "usage.tsv"))) {
    if (seen.has(u.run)) continue;
    seen.add(u.run); runs++;
    const c = Number(u.cost) || 0, r = role(u.agent || "");
    total += c; byRole[r] = (byRole[r] || 0) + c;
  }
  for (const r in byRole) byRole[r] = round(byRole[r], 2);

  // git: from the commit before the mission's first to its last.
  // ponytail: on a branch several missions share, the range holds the others'
  // commits too; exact on a mission's own branch, which is how missions run.
  // The range ends at the last commit that touched the mission's folder: every
  // integration is followed by one (its verdict, a checkpoint).
  // The missions' folder, the factory's settings and lockfiles are not the change.
  const leftOut = [path.dirname(dir), ".factory", ...LOCKS.map((l) => `**/${l}`)].map((p) => `:(exclude,glob)${p}`);
  const commits = git(["log", "--format=%H %ct", "--", dir]).trim().split("\n").filter(Boolean).map((l) => l.split(" "));
  let hours = null, reworkLines = null, byHand = null;
  const lines = { production: { added: 0, deleted: 0 }, tests: { added: 0, deleted: 0 }, docs: { added: 0, deleted: 0 }, other: { added: 0, deleted: 0 } };
  if (commits.length) {
    const last = commits[0], first = commits[commits.length - 1];
    hours = round((Number(last[1]) - Number(first[1])) / 3600, 1);
    const base = git(["rev-parse", "--verify", "-q", `${first[0]}^`]).trim() || first[0];
    const final = numstat(git(["diff", "--numstat", "--no-renames", base, last[0], "--", ".", ...leftOut]));
    for (const f of final) { const k = lines[kindOf(f.file)]; k.added += f.added; k.deleted += f.deleted; }
    const each = numstat(git(["log", "--no-merges", "--numstat", "--no-renames", "--format=", `${base}..${last[0]}`, "--", ".", ...leftOut]));
    const sum = (l) => l.reduce((s, f) => s + f.added, 0);
    // Lines some commit added that the final diff no longer has.
    reworkLines = Math.max(0, sum(each) - sum(final));
    // Commits with no Factory-Script trailer after the mission's first: a person's (D89).
    byHand = git(["log", "--first-parent", "--no-merges", "--format=%h%x09%(trailers:key=Factory-Script,valueonly,separator=%x2C)", `${first[0]}..${last[0]}`])
      .split("\n").filter((l) => l && !l.split("\t")[1]).length;
  }
  return {
    personSteps: { total: person.length, byKind, automatic: decisions.length - person.length, byHand },
    reviewRuns: rows(path.join(dir, "runs.tsv")).filter((r) => r.agent === "factory-reviewer").length,
    reviewsSetAside: state.filter((f) => /\.(not-run|superseded)-verdict\.md$/.test(f)).length,
    cost: { total: round(total, 2), byRole, runs },
    reworkLines, hours, lines,
  };
}

export const COLS = ["mission", "person_steps", "person_steps_by_kind", "automatic_steps", "hand_commits", "review_runs", "reviews_set_aside", "cost", "cost_contract", "cost_review",
  "cost_build", "cost_validate", "cost_other", "runs", "rework_lines", "hours", "production_added", "production_deleted", "tests_added", "tests_deleted", "docs_added", "docs_deleted"];
export function tsvRow(name, c) {
  const v = (x) => (x === null || x === undefined ? "" : String(x));
  const l = c.lines, r = c.cost.byRole;
  return [name, c.personSteps.total, Object.entries(c.personSteps.byKind).sort().map(([k, n]) => `${k} ${n}`).join(", "), c.personSteps.automatic, c.personSteps.byHand, c.reviewRuns, c.reviewsSetAside,
    c.cost.total, r.contract, r.review, r.build, r.validate, r.other, c.cost.runs, c.reworkLines, c.hours,
    l.production.added, l.production.deleted, l.tests.added, l.tests.deleted, l.docs.added, l.docs.deleted].map(v).join("\t");
}

if (process.argv[1] && fs.realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const a = process.argv.slice(2);
  if (a[0] === "--tsv") {
    console.log(COLS.join("\t"));
    for (const d of a.slice(1)) console.log(tsvRow(path.basename(d), committee(d)));
  } else if (a[0]) console.log(JSON.stringify(committee(a[0]), null, 1));
  else { console.error("usage: committee.mjs <mission dir> | --tsv <mission dir>…"); process.exit(2); }
}
