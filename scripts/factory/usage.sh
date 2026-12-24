#!/usr/bin/env bash
# Tokens and cost per subagent run (D85), from the per-run metadata
# pi-subagents writes ({runId}_{agent}_meta.json: usage, model, duration).
# Appends the runs not seen yet to .scratch/<mission>/usage.tsv; metrics.sh
# sums them. Best effort: no metadata found means nothing to add.
#
# Usage: scripts/factory/usage.sh <feature>
# Roots searched: $FACTORY_USAGE_DIRS (space-separated), else .pi/subagents,
# ~/.pi/agent and the temp folder.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

feature="${1:?usage: usage.sh <feature>}"
dir="$(mission_dir "$feature")"
[ -f "$dir/spec.md" ] || die "no mission '$feature'"
out="$dir/usage.tsv"
read -r -a roots <<<"${FACTORY_USAGE_DIRS:-.pi/subagents $HOME/.pi/agent ${TMPDIR:-/tmp}}"
existing=()
for r in "${roots[@]}"; do [ -d "$r" ] && existing+=("$r"); done
[ ${#existing[@]} -gt 0 ] || exit 0
# Runs newer than spec.md, as before; and the runs since the mission began that
# this checkout owns (D101): every amendment rewrites spec.md, so the contract
# author, critic and ticket writer before it were never counted
# (search-attrs-case: 6 runs in usage.tsv, 11 in runs.tsv).
metas() {
  # A run whose brief names another mission is that mission's (D155). Two
  # missions at the same time in two worktrees share the temp folder: 51 of
  # 154 rows of the 2026-11-28 batch were another mission's runs.
  find "${existing[@]}" -maxdepth 7 -type f -name '*_meta.json' -newer "$dir/spec.md" 2>/dev/null \
    | node "$here/archive.mjs" owned "$dir" || true
  local since owned=()
  since="$(mission_since "$dir")" || return 0
  while IFS= read -r w; do owned+=("$w"); done < <(checkout_roots)
  find "${existing[@]}" -maxdepth 7 -type f -name '*_meta.json' -newermt "$since" ! -newer "$dir/spec.md" 2>/dev/null \
    | node "$here/archive.mjs" owned "$dir" "${owned[@]}" || true
}
metas | node --input-type=module -e '
import fs from "node:fs";
const out = process.argv[1]; const { transcriptSpan } = await import(process.argv[2]);
// pi-subagents meta has no duration (2 of 544 gym runs had one): take the
// transcript span, as archive.mjs does (D228).
const durationOf = (f, j) => {
  if (j.durationMs) return j.durationMs;
  const sib = (s) => f.replace(/_meta\.json$/, s);
  for (const t of [j.transcriptPath, sib("_transcript.jsonl"), sib(".jsonl")]) {
    try { const ts = transcriptSpan(fs.readFileSync(t, "utf8")); if (ts) return ts.end - ts.start; } catch {}
  }
  return 0;
};
const files = fs.readFileSync(0, "utf8").split("\n").filter(Boolean);
// A run is counted once. One that names no mission was newer than the spec of
// every mission after it, so each took it in (gym: 467 of 1,207 rows, $42 of
// $201); the first mission of this checkout to record it keeps it.
const seen = new Set();
const { dirname, join } = await import("node:path");
const folder = dirname(dirname(out));
for (const m of fs.readdirSync(folder)) {
  const f = join(folder, m, "usage.tsv");
  if (fs.existsSync(f)) for (const l of fs.readFileSync(f, "utf8").split("\n").slice(1)) if (l) seen.add(l.split("\t")[1]);
}
let add = "";
for (const f of files) {
  let j; try { j = JSON.parse(fs.readFileSync(f, "utf8")); } catch { continue; }
  const base = f.split("/").pop().replace(/_meta\.json$/, "");
  const i = base.indexOf("_"); const runId = j.runId || (i > 0 ? base.slice(0, i) : base);
  const agent = j.agent || (i > 0 ? base.slice(i + 1) : "?");
  if (!String(agent).startsWith("factory-") || seen.has(runId)) continue;
  const u = j.usage || {}; seen.add(runId);
  const when = new Date(fs.statSync(f).mtimeMs).toISOString().slice(0, 16).replace("T", " ");
  add += [when, runId, agent, j.model || "", u.input || 0, u.output || 0, u.cacheRead || 0, u.cacheWrite || 0, u.cost || 0, u.turns || 0, durationOf(f, j)].join("\t") + "\n";
}
if (add) {
  if (!fs.existsSync(out)) fs.writeFileSync(out, "date\trun\tagent\tmodel\tinput\toutput\tcache_read\tcache_write\tcost\tturns\tduration_ms\n");
  fs.appendFileSync(out, add);
}
process.stdout.write(add ? `usage: ${add.trim().split("\n").length} run(s) added to ${out}\n` : "usage: nothing new\n");
' "$out" "$here/archive.mjs"
