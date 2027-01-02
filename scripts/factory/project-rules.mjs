#!/usr/bin/env node
// A person's corrections, proposed as project rules (B16, D198).
//
// Usage (retro.sh calls it from the project folder):
//   node project-rules.mjs propose <mission> <mission dir> <target ref> <since> [<saved retro>]
//   node project-rules.mjs print   <mission> <mission dir> <target ref> <since>
// <since> (lib.sh mission_since) is used only when the mission's branch is gone.
//   node project-rules.mjs accept  <mission> <mission dir>
//
// propose writes <mission dir>/proposed-rules.md (kept if it is already there:
// the person may have edited it) and, given a saved retro, appends the
// proposals to it. print writes the same list on stdout and nothing else.
// accept copies the lines the person ticked (- [x]) to AGENTS.md under
// "## Project rules". Nothing reaches AGENTS.md before that.
// A ticked line that still ends with [lint candidate] is not copied (D266): a
// tool can check it, so accept prints the fix-lane command that starts the
// check. The person runs it, or deletes the label to keep the sentence.
//
// What counts as a correction:
// - a commit on the target branch since the mission forked from it that no
//   mission made: no Factory-Script trailer, no bot author, not a mission's
//   own squash (it touches the factory folder, or its scope names a mission),
//   not the factory's own files only, not already cited in AGENTS.md, with no
//   check started for it in the fix lane;
// - a decisions.tsv row a person answered, other than an approval.
// At most three are proposed, one line each, citing their source.
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import path from "node:path";

const [cmd, mission, dir, target, since, retro] = process.argv.slice(2);
const usage = "usage: project-rules.mjs propose|print <mission> <dir> <target ref> <since> [<retro>] | accept <mission> <dir>";
if (!cmd || !mission || !dir) { console.error(usage); process.exit(2); }
const factoryDir = path.dirname(dir).split(path.sep).pop() || ".scratch";
const file = path.join(dir, "proposed-rules.md");
const agents = "AGENTS.md";
const MAX = 3;

const git = (...a) => { try { return execFileSync("git", a, { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }); } catch { return ""; } };
const one = (s) => String(s || "").replace(/\s+/g, " ").trim();
const plain = (s) => one(s).replace(/^[a-z]+(\([^)]*\))?!?:\s*/i, "").replace(/\s*\(#\d+\)$/, "");
const read = (f) => { try { return readFileSync(f, "utf8"); } catch { return ""; } };
const LABEL = /\s*\[lint candidate\]\s*$/;
// The fix that builds a correction's check: named after the commit, so an edited draft keeps its name.
const checkSlug = (sha) => `check-${sha.slice(0, 8)}`;
const started = (slug) => existsSync(path.join(path.dirname(dir), "light", slug, "request.md"));
const sh = (s) => `'${s.replace(/'/g, "'\\''")}'`;

if (cmd === "accept") {
  const text = read(file);
  if (!text) { console.error(`factory: no ${file}: retro.sh close ${mission} proposes the rules first`); process.exit(2); }
  const ticked = text.split("\n").filter((l) => /^- \[[xX]\] /.test(l)).map((l) => `- ${l.replace(/^- \[[xX]\] /, "").trim()}`);
  if (!ticked.length) { console.log(`rules: none ticked in ${file}, ${agents} unchanged (tick a rule with - [x] to keep it)`); process.exit(0); }
  const checks = ticked.filter((l) => LABEL.test(l)).map((l) => l.replace(/^- /, "").replace(LABEL, ""));
  for (const rule of checks) {
    const sha = (rule.match(/\(from ([0-9a-f]{8}) "/) || [])[1];
    const slug = sha ? checkSlug(sha) : `check-${rule.toLowerCase().replace(/[^a-z0-9]+/g, "-").slice(0, 40).replace(/^-|-$/g, "")}`;
    if (started(slug)) { console.log(`check: ${slug} is already started in the fix lane`); continue; }
    const ask = `Add a check that fails when this mistake comes back: ${rule}. Use the project's own linter, tests or CI. Show that it fails on a wrong example and passes on the code as it is.`;
    console.log(`check: a tool can check this rule, so it is not written to ${agents}: ${rule}\n  To build the check, run: scripts/factory/fix.sh start ${slug} ${sh(ask)}\n  To keep the sentence instead, delete [lint candidate] from its line in ${file} and run rules-accept again.`);
  }
  const sentences = ticked.filter((l) => !LABEL.test(l));
  if (!sentences.length) process.exit(0);
  let a = read(agents);
  const fresh = sentences.filter((l) => !a.includes(l));
  if (!fresh.length) { console.log(`rules: the ticked rules are already in ${agents}`); process.exit(0); }
  const h = a.search(/^## Project rules[ \t]*$/m);
  if (h < 0) a = `${a.replace(/\s*$/, "")}${a.trim() ? "\n\n" : ""}## Project rules\n\n${fresh.join("\n")}\n`;
  else {
    const rest = a.slice(h);
    const next = rest.slice(1).search(/^## /m);
    const end = next < 0 ? a.length : h + 1 + next;
    a = `${a.slice(0, end).replace(/\s*$/, "")}\n${fresh.join("\n")}\n${end < a.length ? `\n${a.slice(end)}` : ""}`;
  }
  writeFileSync(agents, a);
  console.log(`rules: ${fresh.length} rule(s) written to ${agents} under "## Project rules"; review and commit it`);
  process.exit(0);
}
if (cmd !== "propose" && cmd !== "print") { console.error(usage); process.exit(2); }

const candidates = [];
const notes = [];
const cited = read(agents);
const missions = new Set((() => { try { return readdirSync(path.dirname(dir)); } catch { return []; } })());
const owned = /^(\.pi\/|\.factory\/|docs\/agents\/|scripts\/factory\/|AGENTS\.md$)/;

if (!target) notes.push("no target branch known (FACTORY_MR_TARGET, the remote's default branch): no commit read");
else {
  // The mission's fork: where its first commit left the target branch. A
  // squash-merged mission whose branch is gone has its first commit on the
  // target itself; then every target commit since the mission began counts.
  const onTarget = new Set(git("rev-list", target).split("\n").filter(Boolean));
  const own = git("log", "--all", "--format=%H", "--", dir).split("\n").filter((h) => h && !onTarget.has(h));
  const base = own.length ? git("merge-base", target, own[own.length - 1]).trim() : "";
  const range = base ? [`${base}..${target}`] : since ? [`--since=${since}`, target] : [target];
  if (!base) notes.push(since ? `the mission's branch is gone: commits since ${since}` : "the mission's start is unknown: every commit on the target branch read");
  const log = git("log", "--first-parent", "--no-merges", "--reverse",
    "--format=%H%x1f%an%x1f%ae%x1f%s%x1f%(trailers:key=Factory-Script,valueonly,separator=%x2C)%x1f%b%x1e", ...range, "--", ".");
  for (const rec of log.split("\x1e")) {
    const [sha, an, ae, subject, trailer, body] = rec.replace(/^\n/, "").split("\x1f");
    if (!sha || one(trailer)) continue;
    if (/\[bot\]/i.test(`${an} ${ae}`)) continue;
    const scope = (subject.match(/^[a-z]+\(([^)]+)\)/i) || [])[1];
    if (scope && missions.has(scope)) continue;
    const files = git("diff-tree", "--no-commit-id", "--name-only", "-r", "--relative", sha).split("\n").filter(Boolean);
    if (!files.length || files.some((f) => f.startsWith(`${factoryDir}/`)) || files.every((f) => owned.test(f))) continue;
    if (cited.includes(sha.slice(0, 7)) || started(checkSlug(sha))) continue;
    // A squash of several commits lists them as "* subject" lines: those are the corrections.
    const bullets = String(body || "").split("\n").filter((l) => /^\* \S/.test(l)).map((l) => plain(l.slice(2)));
    const draft = bullets.length ? bullets.join("; ") : plain(subject);
    let changed = 0;
    for (const l of git("show", "--numstat", "--format=", sha).split("\n")) { const [a, d] = l.split("\t"); changed += (Number(a) || 0) + (Number(d) || 0); }
    const lint = changed > 0 && changed <= 4 && files.length <= 2;
    candidates.push(`${draft} (from ${sha.slice(0, 8)} "${one(subject).slice(0, 120)}"; ${files.slice(0, 3).join(", ")}${files.length > 3 ? ", …" : ""})${lint ? " [lint candidate]" : ""}`);
  }
}
const tsv = read(path.join(dir, "decisions.tsv")).split("\n").slice(1).filter(Boolean);
for (const row of tsv) {
  const [date, , kind, question, answer, , who] = row.split("\t");
  // An amendment or a decision a person wrote out; an approval, a re-review,
  // a reset or a one-letter choice teaches no rule.
  if (!who || /^factory\b|^issue file$/i.test(who) || !/^(amend|decide)$/.test(kind || "") || one(answer).length < 15) continue;
  candidates.push(`${one(answer).slice(0, 200)} (from decisions.tsv ${date} ${kind}: "${one(question).slice(0, 100)}")`);
}

const out = [];
out.push(`# Proposed project rules: ${mission}`, "");
out.push("Drafted by retro.sh from what a person corrected: commits on the target branch that no mission made, and decisions a person answered. Rewrite a draft as the rule the project should keep, tick it (`- [x]`), then run `scripts/factory/retro.sh rules-accept " + mission + "`: only ticked lines go to AGENTS.md, under `## Project rules`. A [lint candidate] is a rule a tool could check, and a check is better than a sentence (D17): tick it, and rules-accept prints the command that starts a small fix for the check. Delete the label to keep the sentence instead.", "");
for (const n of notes) out.push(`Note: ${n}`, "");
if (!candidates.length) out.push("- none: no correction by a person since the mission began");
for (const c of candidates.slice(0, MAX)) out.push(`- [ ] ${c}`);
if (candidates.length > MAX) out.push("", `Not proposed (at most ${MAX} per mission):`, "", ...candidates.slice(MAX).map((c) => `- ${c}`));
const text = `${out.join("\n")}\n`;

if (cmd === "print") { process.stdout.write(text.replace(/^# .*\n\n/, "")); process.exit(0); }
const kept = existsSync(file);
if (!kept) writeFileSync(file, text);
if (retro && existsSync(retro)) {
  // Before "## After the merge": retro-close.mjs rewrites everything from
  // there on, and learn.mjs reads its last section to the end of the file.
  const body = read(file).replace(/^# .*\n\n/, "").replace(/\s*$/, "\n");
  const section = `## Proposed project rules (${file})\n\n${body}`;
  let r = read(retro).replace(/^## Proposed project rules\b[\s\S]*?(?=^## |(?![\s\S]))/m, "");
  const at = r.search(/^## After the merge\b/m);
  r = at < 0 ? `${r.replace(/\s*$/, "\n")}\n${section}` : `${r.slice(0, at).replace(/\s*$/, "\n")}\n${section}\n${r.slice(at)}`;
  writeFileSync(retro, r);
}
console.log(`rules: ${Math.min(candidates.length, MAX)} proposed from ${candidates.length} correction(s) by a person${kept ? `; ${file} was already there and is kept` : ` in ${file}`}; AGENTS.md is unchanged until retro.sh rules-accept ${mission}`);
