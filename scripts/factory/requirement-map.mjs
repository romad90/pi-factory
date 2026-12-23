#!/usr/bin/env node
// The worker's requirement map, checked before its self-check passes (B17, D210).
// One line per requirement of the ticket: each id under ## Covers, and each
// numbered or bulleted line under ## Acceptance (A1, A2, … in order):
//
//   <requirement> | <test name> | <file>:<line>
//   <requirement> | $ <command> | -
//
// A line holds when the cited test is in the change (an added line names it),
// the run self-check just made doesn't report it failing, and <file>:<line>
// falls inside a hunk of the change and is code, not a comment or a blank line
// (E128). A requirement about the run rather than
// the behaviour (lint passes, the suite's counts, which files changed, a copy's
// bytes) cites the command that shows it instead (D225): the reviewer runs it.
// Whether the line really proves the requirement is the reviewer's first
// question; this only checks the map.
//
// Usage: node requirement-map.mjs --ticket <issues/NN.md> --patch <change.patch>
//          --map <file> [--ids "VAL-A-001 VAL-A-002"] [--tests-out <log>] [--how "<command>"]
// Prints the problems, one per line, and exits 1; exits 0 with one line otherwise.
import { readFileSync, existsSync, realpathSync } from "node:fs";
import { pathToFileURL } from "node:url";

const argv = process.argv.slice(2);
const opt = (name) => { const i = argv.indexOf(name); return i >= 0 ? argv[i + 1] ?? "" : ""; };
const read = (f) => (f && existsSync(f) ? readFileSync(f, "utf8") : "");

// The numbered or bulleted lines under "## Acceptance", in order.
export function acceptance(ticket) {
  const out = []; let inside = false;
  for (const line of ticket.split("\n")) {
    if (/^## /.test(line)) { inside = /^## Acceptance\b/i.test(line); continue; }
    if (!inside) continue;
    const m = line.match(/^(?:[-*]|\d+[.)])\s+(.+)/);
    if (m) out.push(m[1].trim());
  }
  return out;
}

// Per file of the change: the new-side line ranges of its hunks, its added
// text, and the new-side text of each line the hunks show.
export function changeOf(patch) {
  const files = new Map(); let cur = null, line = 0, inHunk = false;
  for (const l of patch.split("\n")) {
    if (l.startsWith("diff --git ")) { cur = null; inHunk = false; continue; }
    if (!inHunk && l.startsWith("+++ ")) {
      const p = l.slice(4).replace(/^b\//, "").replace(/\t.*$/, "");
      cur = p === "/dev/null" ? null : (files.get(p) ?? { hunks: [], added: [], text: new Map() });
      if (cur) files.set(p, cur);
      continue;
    }
    const h = l.match(/^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@/);
    if (h) { inHunk = true; line = Number(h[1]); if (cur) cur.hunks.push([line, line + Math.max(Number(h[2] ?? 1), 1) - 1]); continue; }
    if (!inHunk || !cur) continue;
    if (l.startsWith("+")) { cur.added.push(l.slice(1)); cur.text.set(line, l.slice(1)); line++; }
    else if (l.startsWith(" ")) { cur.text.set(line, l.slice(1)); line++; }
  }
  return files;
}

// E128: a line that is only a comment, or blank, satisfies no requirement.
// Comment markers by extension; a file of another kind is checked for blank lines only.
const SLASH = /\.(?:[cm]?[jt]sx?|java|go|rs|c|h|cc|cpp|hpp|cs|swift|kt|kts|scala|php|dart)$/i;
const HASH = /\.(?:sh|bash|zsh|py|rb|pl|ya?ml|toml|r)$/i;
export function isCommentOrBlank(file, text = "") {
  const t = text.trim();
  if (!t) return true;
  if (SLASH.test(file)) return /^(?:\/\/|\/\*|\*)/.test(t);
  if (HASH.test(file)) return /^#(?!!)/.test(t);
  return false;
}

const span = (a, b) => Array.from({ length: Math.max(Math.min(b, a + 500) - a + 1, 1) }, (_, i) => a + i);

export function check({ ids = [], ticket = "", patch = "", map = "", testsOut = "" }) {
  const accept = acceptance(ticket);
  const reqs = [...ids.map((id) => ({ id, label: id })), ...accept.map((text, i) => ({ id: `A${i + 1}`, label: `A${i + 1} (${text.slice(0, 80)})` }))];
  if (!reqs.length) return { reqs, problems: [] };
  const files = changeOf(patch);
  const added = [...files.values()].flatMap((f) => f.added).join("\n");
  const failing = testsOut.split("\n").filter((l) => /\bnot ok\b|✗|✖|\bFAIL\b|\bfailing\b/i.test(l));
  const lines = map.split("\n").map((l) => l.trim()).filter((l) => l && !l.startsWith("#") && l.includes("|"))
    .map((l) => l.split("|").map((x) => x.trim().replace(/^`|`$/g, "")));
  const problems = [];
  if (!map.trim()) problems.push(`no requirement map: ${reqs.length} requirement(s) need one line each (${reqs.map((r) => r.label).join(", ")})`);
  for (const r of reqs) {
    const mine = lines.filter((f) => (f[0].match(/^[A-Za-z0-9-]+/) || [""])[0].toUpperCase() === r.id.toUpperCase());
    if (!mine.length) { if (map.trim()) problems.push(`${r.label}: no line in the map`); continue; }
    for (const [, test = "", where = ""] of mine) {
      if (!test) { problems.push(`${r.label}: no test named`); continue; }
      if (test.startsWith("$")) {
        if (!test.slice(1).trim()) problems.push(`${r.label}: no command after "$"`);
        // .scratch/ stays in the worker's worktree: the reviewer would run a file it doesn't have.
        else if (/(^|[\s'"=])(\.\/)?\.scratch\//.test(test)) problems.push(`${r.label}: the command names a file under .scratch/, which doesn't travel with the change: inline it (node -e) or add the file to the change`);
        else if (printsOnly(test.slice(1))) problems.push(`${r.label}: the command only prints (${test.slice(1).trim().slice(0, 60)}): it exits 0 whatever the code does, so it proves nothing. Make it fail when the requirement is not met: grep -q, ! grep -q, test, diff, git diff --exit-code, or node -e that exits 1`);
        continue;
      }
      if (!added.includes(test)) problems.push(`${r.label}: test "${test}" is not in the change (no added line names it)`);
      else if (failing.some((l) => l.includes(test))) problems.push(`${r.label}: test "${test}" fails in this self-check's run`);
      const m = where.match(/^(.+?):(\d+)(?:-(\d+))?$/);
      if (!m) { problems.push(`${r.label}: "${where}" is not <file>:<line>`); continue; }
      const f = files.get(m[1].replace(/^\.\//, ""));
      if (!f) problems.push(`${r.label}: ${m[1]} is not in the change`);
      else if (f.added.some((l) => l.includes(test))) problems.push(`${r.label}: ${where} is in the test's own file: cite the line of the code that satisfies it`);
      else if (!f.hunks.some(([a, b]) => Number(m[2]) >= a && Number(m[2]) <= b)) problems.push(`${r.label}: ${where} is outside the change (its hunks: ${f.hunks.map(([a, b]) => `${a}-${b}`).join(", ")})`);
      else if (span(Number(m[2]), Number(m[3] ?? m[2])).every((n) => isCommentOrBlank(m[1], f.text.get(n)))) problems.push(`${r.label}: ${where.replace(/^\.\//, "")} is a comment or a blank line: cite the line of code that satisfies it`);
    }
  }
  return { reqs, problems };
}

// D237: a command line is the reviewer's evidence, so its exit status must
// depend on the requirement. A command whose every part only shows text
// (sed -n, cat, ls, git diff with no --exit-code) exits 0 whatever the code
// does: batch 2026-12-15 lost review rounds to such lines in four missions.
// Quoted text is set aside first, so a | or ; inside it splits nothing.
// ponytail: a list of printers, not a run; a command that prints through node
// or a script still passes, and the reviewer still judges whether it proves.
const PRINTERS = new Set(["cat", "head", "tail", "sed", "echo", "printf", "ls", "wc", "sort", "uniq", "tr", "cut", "nl", "true"]);
const GIT_PRINTERS = new Set(["show", "log", "status", "ls-files", "rev-parse", "blame"]);
export function printsOnly(cmd) {
  const bare = cmd.replace(/'[^']*'|"(?:\\.|[^"\\])*"/g, "''");
  // A pipeline exits with its last stage's status, so only that stage counts.
  return bare.split(/\|\||&&|;/).map((c) => c.split("|").pop().trim().split(/\s+/)).filter((w) => w[0]).every((w) => {
    if (w[0] !== "git") return PRINTERS.has(w[0]);
    const sub = w.slice(1).find((x) => !x.startsWith("-"));
    return GIT_PRINTERS.has(sub) || (sub === "diff" && !w.some((x) => /^--(exit-code|quiet|check|no-index)$/.test(x)));
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  const ids = opt("--ids").split(/[\s,]+/).filter((x) => x && x !== "enabler");
  const { reqs, problems } = check({ ids, ticket: read(opt("--ticket")), patch: read(opt("--patch")), map: read(opt("--map")), testsOut: read(opt("--tests-out")) });
  if (problems.length) {
    for (const p of problems) console.log(p);
    console.log(`One line per requirement: <requirement> | <test name> | <file>:<line>, or <requirement> | $ <command> | - for a requirement no test can show (lint, the suite's counts, the files changed)${opt("--how") ? `, saved with ${opt("--how")}` : ""}.`);
    process.exit(1);
  }
  console.log(reqs.length ? `requirement map: ${reqs.length} requirement(s), each with a test and a line in the change, or a command` : "requirement map: the ticket lists no requirement");
}
