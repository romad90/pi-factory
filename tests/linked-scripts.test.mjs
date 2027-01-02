// A project on the installed package reaches scripts/factory through a link, and
// node gives import.meta.url the real path: a script that compares it with the
// path it was called by does nothing there and exits 0. Run: node --test tests/
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const real = fileURLToPath(new URL("../scripts/factory", import.meta.url));
const dir = mkdtempSync(join(tmpdir(), "linked-"));
after(() => rmSync(dir, { recursive: true, force: true }));
const link = join(dir, "factory");
symlinkSync(real, link);
const tap = (name, r) => { const f = join(dir, name); writeFileSync(f, `TAP version 14\n${r} 1 - binds\n1..1\n`); return f; };

for (const [script, args, status, says] of [
  ["compare.mjs", [tap("base", "not ok"), tap("head", "ok")], 3, /binds/],
  ["committee.mjs", ["--tsv"], 0, /\t/],
  ["learn-export.mjs", [], 2, /^usage: /],
  ["prompts-check.mjs", [], 2, /^usage: /],
]) test(`${script} runs when it is called through a project's link`, () => {
  const r = spawnSync(process.execPath, [join(link, script), ...args], { encoding: "utf8" });
  assert.match(r.stdout + r.stderr, says);
  assert.equal(r.status, status);
});

test("no script compares its own URL with the path it was called by, unresolved", () => {
  const wrong = readdirSync(real).filter((f) => f.endsWith(".mjs")).filter((f) =>
    readFileSync(join(real, f), "utf8").split("\n").some((l) => l.includes("process.argv[1]") && l.includes("import.meta.url") && !l.includes("realpathSync(process.argv[1])")));
  assert.deepEqual(wrong, []);
});
