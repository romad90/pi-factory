#!/usr/bin/env node
// The mix of merged pull requests per month, in five categories, read from
// the type each title starts with (the commit check enforces it). A blind
// read of 30 diffs agreed with the title on 28 (2026-12-09). Release pull
// requests are left out: they carry work already counted once.
//
// Usage: node scripts/dev/pr-mix.mjs            (asks gh, in this repository)
//        node scripts/dev/pr-mix.mjs prs.json   (a list of {title, mergedAt})
import { execFileSync } from "node:child_process";
import { readFileSync, realpathSync } from "node:fs";
import { pathToFileURL } from "node:url";

export const CATEGORIES = ["feature", "bugfix", "maintenance", "testing", "documentation", "other"];
const BY_TYPE = {
  feat: "feature", fix: "bugfix", perf: "bugfix", docs: "documentation", test: "testing",
  chore: "maintenance", ci: "maintenance", build: "maintenance", refactor: "maintenance", style: "maintenance", revert: "maintenance",
};

// null for a release; "other" for a title with no known type.
export function categoryOf(title) {
  const m = /^(\w+)(\(([^)]*)\))?!?:\s*(.*)/.exec(title);
  if (!m) return "other";
  if (m[1] === "chore" && (m[3] === "release" || /^release \d/.test(m[4]))) return null;
  return BY_TYPE[m[1]] || "other";
}

// [{month: "2026-11", total, feature, bugfix, ...}], oldest first.
export function mix(prs) {
  const months = new Map();
  for (const pr of prs) {
    const category = categoryOf(pr.title);
    if (!category || !pr.mergedAt) continue;
    const month = pr.mergedAt.slice(0, 7);
    if (!months.has(month)) months.set(month, { month, total: 0, ...Object.fromEntries(CATEGORIES.map((c) => [c, 0])) });
    const row = months.get(month);
    row[category] += 1;
    row.total += 1;
  }
  return [...months.values()].sort((a, b) => a.month.localeCompare(b.month));
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  const json = process.argv[2]
    ? readFileSync(process.argv[2], "utf8")
    : execFileSync("gh", ["pr", "list", "--state", "merged", "--limit", "5000", "--json", "title,mergedAt"], { encoding: "utf8", maxBuffer: 1 << 26 });
  const cell = (s) => String(s).padStart(16);
  console.log("month  " + [...CATEGORIES, "total"].map(cell).join(""));
  for (const row of mix(JSON.parse(json))) {
    const share = (c) => `${row[c]} (${Math.round((100 * row[c]) / row.total)}%)`;
    console.log(row.month + CATEGORIES.map((c) => cell(share(c))).join("") + cell(row.total));
  }
}
