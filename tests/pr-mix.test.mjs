// The pull request mix: one category per title, releases left out.
// Run: node --test tests/pr-mix.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { categoryOf, mix } from "../scripts/dev/pr-mix.mjs";

test("a title's type gives its category", () => {
  assert.equal(categoryOf("feat(factory): read GitLab issues"), "feature");
  assert.equal(categoryOf("fix: avoid SIGPIPE failures under pipefail"), "bugfix");
  assert.equal(categoryOf("docs(factory): the 16-issue result"), "documentation");
  assert.equal(categoryOf("test(guard): replay 12 refusals"), "testing");
  assert.equal(categoryOf("ci: bump actions"), "maintenance");
  assert.equal(categoryOf("refactor!: one store"), "maintenance");
  assert.equal(categoryOf("learn 2026-12-01: a person's correction"), "other");
});

test("a release is not counted", () => {
  assert.equal(categoryOf("chore: release 1.1.0"), null);
  assert.equal(categoryOf("chore(release): 1.4.0-rc.73"), null);
  assert.equal(categoryOf("chore(deps): release notes tool"), "maintenance");
});

test("the mix counts per month, oldest first", () => {
  const rows = mix([
    { title: "fix: b", mergedAt: "2026-11-03T10:00:00Z" },
    { title: "feat: a", mergedAt: "2026-11-02T10:00:00Z" },
    { title: "feat: c", mergedAt: "2026-10-30T10:00:00Z" },
    { title: "chore: release 1.0.0", mergedAt: "2026-10-30T11:00:00Z" },
  ]);
  assert.deepEqual(rows.map((r) => [r.month, r.total, r.feature, r.bugfix]), [["2026-10", 1, 1, 0], ["2026-11", 2, 1, 1]]);
});
