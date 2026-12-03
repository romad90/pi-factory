#!/usr/bin/env node
// What a mission cost, said where the person decides the merge (B18, D209):
// the total, the role that cost most, and the total as a multiple of the
// median of this project's other archived missions. Above 2x the median it
// also names the single most expensive run. The numbers come from the run
// archive (run.json usage.cost), the same source as `factory tokens`.
//
// Usage: node mission-cost.mjs <archive-root> <mission> [--md] [--shown-as <path of the archive root>]
//   default: one line (the notification, mr.sh --dry-run); --md: the PR's section.
// A mission with no archived cost says so instead of a number.
import { readFileSync, readdirSync, existsSync, statSync, realpathSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { cacheShare, modelOf } from "./cache.mjs";

const readJson = (f) => { try { return JSON.parse(readFileSync(f, "utf8")); } catch { return null; } };
const isDir = (d) => { try { return statSync(d).isDirectory(); } catch { return false; } };
const money = (x) => `$${x.toFixed(2)}`;
export const median = (a) => { if (!a.length) return 0; const s = [...a].sort((x, y) => x - y); const m = s.length >> 1; return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2; };
// Rounded down: a multiple never reads higher than it is.
export const times = (x, m) => `${(Math.floor((x / m) * 10) / 10).toFixed(1)}x`;

// The runs of one mission that carry a cost.
export function runsOf(root, mission) {
  const md = join(root, mission), out = [];
  if (!isDir(md)) return out;
  for (const name of readdirSync(md).sort()) {
    const r = readJson(join(md, name, "run.json"));
    const cost = Number(r?.usage?.cost);
    if (!r || !Number.isFinite(cost)) continue;
    out.push({ dir: name, role: String(r.agent || "?").replace(/^factory-/, ""), model: modelOf(r.model), cost,
      turns: Number(r.usage.turns) || 0, cache: cacheShare(r.usage).share });
  }
  return out;
}

export function missionCost(root, mission) {
  const runs = runsOf(root, mission);
  if (!runs.length) return { mission, none: true };
  const total = runs.reduce((a, r) => a + r.cost, 0);
  const byRole = {};
  for (const r of runs) byRole[r.role] = (byRole[r.role] || 0) + r.cost;
  const [topRole, topRoleCost] = Object.entries(byRole).sort((a, b) => b[1] - a[1])[0];
  const others = isDir(root) ? readdirSync(root).filter((m) => m !== mission).map((m) => runsOf(root, m)).filter((rs) => rs.length)
    .map((rs) => rs.reduce((a, r) => a + r.cost, 0)) : [];
  const med = median(others);
  const top = [...runs].sort((a, b) => b.cost - a.cost)[0];
  return { mission, total, runs: runs.length, topRole, topRoleCost, others: others.length, median: med,
    multiple: med > 0 ? total / med : null, top };
}

export function line(c) {
  if (c.none) return `cost: no run archive for ${c.mission}, so no number`;
  const vs = c.multiple === null ? "no other archived mission to compare" : `${times(c.total, c.median)} the median of ${c.others} archived mission(s) (${money(c.median)})`;
  return `cost ${money(c.total)}, most in ${c.topRole} (${money(c.topRoleCost)}), ${vs}`;
}

export function markdown(c, shownAs = "archive") {
  if (c.none) return `## Cost\n\nNo run archive for this mission, so no cost to give.\n`;
  let s = `## Cost\n\nThis mission cost ${money(c.total)} in ${c.runs} run(s). The ${c.topRole} cost most: ${money(c.topRoleCost)}.`;
  s += c.multiple === null ? " No other mission of this project is archived to compare.\n"
    : ` That is ${times(c.total, c.median)} the median of this project's ${c.others} other archived mission(s) (${money(c.median)}).\n`;
  if (c.multiple !== null && c.multiple > 2) {
    const t = c.top;
    s += `\nThe most expensive run: ${t.role} on ${t.model}, ${money(t.cost)}, ${t.turns} turns, ${t.cache === null ? "cache share unknown" : `${Math.round(t.cache * 100)}% of its input from cache`} (\`${shownAs}/${c.mission}/${t.dir}\`).\n`;
  }
  return s;
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  const argv = process.argv.slice(2);
  const i = argv.indexOf("--shown-as"); const shownAs = i >= 0 ? argv[i + 1] : "archive";
  const [root, mission] = argv.filter((a, j) => !a.startsWith("--") && argv[j - 1] !== "--shown-as");
  if (!root || !mission) { console.error("usage: mission-cost.mjs <archive-root> <mission> [--md] [--shown-as <path>]"); process.exit(2); }
  const c = existsSync(root) ? missionCost(root, mission) : { mission, none: true };
  process.stdout.write(argv.includes("--md") ? markdown(c, shownAs) : `${line(c)}\n`);
}
