// Compares two runs of a test suite, test by test (P35, D234). compare.sh runs
// the suite and calls this with the raw outputs; no model is involved.
//
// Usage: node compare.mjs <base log> <head log> [<base log 2> <head log 2>]
// Prints the body of compare.md. Exit 0; 3 when results changed and no second
// pair was given (run both sides again: a test that disagrees with itself is
// unstable, not changed); 4 when a side printed no TAP.
import { readFileSync, realpathSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { redact } from "./redact.mjs";

// TAP → Map(test path → { result, failing: [assertion names] }). A test is a
// point announced by "# Subtest:", a buffered one ("ok 1 - name {"), or a
// top-level point; any other point is an assertion, kept only as the reason
// its test fails (its name often holds a port or an id).
export function readTap(text) {
  const tests = new Map(), names = [], failing = new Map();
  let announced = [], yaml = null, last = -1;   // last: the indent of a point on the line before
  for (const line of text.split(/\r?\n/)) {
    const indent = line.match(/^ */)[0].length, body = line.slice(indent);
    if (yaml !== null) { if (body === "..." && indent <= yaml) yaml = null; continue; }
    // Only right after a point: a "---" a test prints itself opens nothing.
    if (body === "---" && last >= 0 && indent > last) { yaml = indent; continue; }
    last = -1;
    const depth = Math.floor(indent / 4);
    const sub = body.match(/^# Subtest: (.*)$/);
    if (sub) { announced[depth] = true; names[depth] = clean(sub[1]); names.length = depth + 1; continue; }
    const point = body.match(/^(not )?ok\b(?: +\d+)?(?: +- +| +|$)(.*)$/);
    if (!point) continue;
    last = indent;
    const buffered = / \{$/.test(point[2]);
    const [, title, directive = ""] = point[2].replace(/ \{$/, "").match(/^(.*?)(?:(?:^|\s+)#\s*((?:skip|todo|time=).*))?$/i);
    const name = clean(title) || "(unnamed)";
    const result = /^(skip|todo)/i.test(directive) ? "skipped" : point[1] ? "failed" : "passed";
    const parent = names.slice(0, depth).join(" > ");
    if (depth === 0 || announced[depth] || buffered) {
      const path = parent ? `${parent} > ${name}` : name;
      let key = path;
      for (let n = 2; tests.has(key); n++) key = `${path} (${n})`;
      // A buffered test's assertions come after its point: same array, filled later.
      tests.set(key, { result, failing: failing.get(path) ?? [] });
      failing.delete(path);
      if (buffered) { failing.set(path, tests.get(key).failing); names[depth] = name; names.length = depth + 1; }
    } else if (result === "failed") {
      if (!failing.has(parent)) failing.set(parent, []);
      failing.get(parent).push(name);
    }
    announced = announced.slice(0, depth);
  }
  return tests;
}
const clean = (s) => s.replace(/\\([#\\])/g, "$1").trim();

// The tests whose result differs between the sides. Where a test and one it
// holds changed the same way, only the inner one is a row.
export function compare(base, head, base2, head2) {
  const r = (side, k) => side.get(k)?.result ?? "absent";
  const rows = [], unstable = [], redBoth = [];
  let same = 0;
  for (const k of new Set([...base.keys(), ...head.keys()])) {
    const b = r(base, k), h = r(head, k);
    if ((base2 && r(base2, k) !== b) || (head2 && r(head2, k) !== h)) { unstable.push(k); continue; }
    if (b !== h) rows.push({ test: k, before: b, after: h, failing: (h === "failed" ? head : base).get(k)?.failing ?? [] });
    else if (b === "failed") redBoth.push(k);
    else same++;
  }
  const inner = (list, k, alike = () => true) => list.some((o) => (o.test ?? o).startsWith(`${k} > `) && alike(o));
  return {
    rows: rows.filter((x) => !inner(rows, x.test, (o) => o.before === x.before && o.after === x.after)),
    unstable: unstable.filter((k) => !inner(unstable, k)),
    redBoth: redBoth.filter((k) => !inner(redBoth, k)), same,
  };
}

// Worst first: what the change broke, then what it removed or silenced.
const rank = (x) => x.after === "failed" ? (x.before === "passed" ? 0 : 1) : x.after === "absent" ? 2 : x.after === "skipped" ? 3 : x.before === "failed" ? 4 : 5;

export function render({ rows, unstable, redBoth, same }) {
  const cell = (s) => s.replace(/\|/g, "\\|");
  const kind = (x) => `${x.before} → ${x.after}`;
  const sorted = [...rows].sort((a, b) => rank(a) - rank(b));
  const counts = new Map(); for (const x of sorted) counts.set(kind(x), (counts.get(kind(x)) ?? 0) + 1);
  const out = [`**Changed:** ${[...counts].map(([k, n]) => `${n} ${k}`).join(", ") || "none"}`,
    `**Unchanged:** ${same} · **Failing on both sides:** ${redBoth.length} · **Unstable:** ${unstable.length}`, ""];
  if (sorted.length) {
    out.push("| Test | Before | After | Failing assertions |", "|---|---|---|---|");
    for (const x of sorted) out.push(`| ${cell(x.test)} | ${x.before} | ${x.after} | ${cell(x.failing.slice(0, 3).join("; "))}${x.failing.length > 3 ? ` (+${x.failing.length - 3})` : ""} |`);
    out.push("");
  }
  if (redBoth.length) out.push("## Failing on both sides", "", ...redBoth.map((k) => `- ${k}`), "");
  if (unstable.length) out.push("## Unstable: two runs of the same code disagree", "", ...unstable.map((k) => `- ${k}`), "");
  return out.join("\n");
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  const sides = process.argv.slice(2).map((f) => readTap(readFileSync(f, "utf8")));
  if (sides.some((s) => s.size === 0)) process.exit(4);
  const result = compare(...sides);
  console.log(redact(render(result)));
  if (sides.length === 2 && result.rows.length) process.exitCode = 3;
}
