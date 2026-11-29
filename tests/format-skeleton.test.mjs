// The format docs an agent copies from must not hand it a line the guard refuses (D163).
// Run: node --test tests/format-skeleton.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, readdirSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { check } from "../scripts/factory/guard-rules.mjs";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const proj = mkdtempSync(join(tmpdir(), "guard-format-"));
mkdirSync(join(proj, ".git")); mkdirSync(join(proj, ".scratch", "m"), { recursive: true });
const write = (path, content) => check({ tool: "write", input: { path, content }, cwd: proj });

// The recorded call (a designer, 2026-11-29): it copied the skeleton's approval line as a placeholder.
const recorded = "# Design: m\n**Design approved:** <!-- written by /factory-approve, never by the designer -->\n\nThe change is one function in an existing module.\n";

test("the recorded placeholder line stays refused (the guard is right)", () => {
  assert.equal(write(".scratch/m/design.md", recorded)?.rule, "approval");
});

test("no format doc an agent copies carries a line the guard refuses", () => {
  const dir = join(root, "docs", "agents");
  const docs = readdirSync(dir).filter((f) => /-format\.md$/.test(f));
  assert.ok(docs.includes("design-format.md") && docs.includes("contract-format.md"), "format docs found");
  for (const f of docs) {
    const r = write(`.scratch/m/${f.replace(/-format\.md$/, ".md")}`, readFileSync(join(dir, f), "utf8"));
    assert.equal(r, null, `docs/agents/${f}: copying it as written is refused: ${r?.reason}`);
  }
});
