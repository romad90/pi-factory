// Unit tests for the before/after comparison (P35, D234). Run: node --test tests/
import { test } from "node:test";
import assert from "node:assert/strict";
import { compare, readTap } from "../scripts/factory/compare.mjs";

const results = (tap) => Object.fromEntries([...readTap(tap)].map(([k, v]) => [k, v.result]));

test("reads node-tap's output: files, their tests, and assertions only as reasons", () => {
  const tests = readTap(`> tap -R terse
TAP version 14
# Subtest: test/a.test.js
    # Subtest: binds
        ok 1 - listening on 127.0.0.1:60780
        not ok 2 - same dn
          ---
          source: |
            ok 9 - not a point
          ...
        1..2
    not ok 1 - binds # time=7.7ms
    # Subtest: waits
    ok 2 - waits # SKIP no server
    1..2
not ok 1 - test/a.test.js # time=35ms
`);
  assert.deepEqual([...tests].map(([k, v]) => [k, v.result, v.failing]), [
    ["test/a.test.js > binds", "failed", ["same dn"]],
    ["test/a.test.js > waits", "skipped", []],
    ["test/a.test.js", "failed", []],
  ]);
});

test("reads escaped names, buffered subtests, repeated names and a test's own ---", () => {
  assert.deepEqual(results("ok 1 - z \\# 1\nok 2 - b {\n    not ok 1 - in\n}\nok 3 - z \\# 1\n---\nnot ok 4 - after"),
    { "z # 1": "passed", b: "passed", "z # 1 (2)": "passed", after: "failed" });
  assert.equal(readTap("2 passing\nlooks ok to me\n").size, 0);
});

test("a file that changed only because a test in it did is no row of its own", () => {
  const side = (r, extra = "") => readTap(`# Subtest: f\n    # Subtest: x\n    ${r} 1 - x\n${extra}${r} 1 - f\n`);
  assert.deepEqual(compare(side("ok"), side("not ok")).rows.map((x) => x.test), ["f > x"]);
  // The file broke for a reason of its own: its row stays.
  const own = readTap("# Subtest: f\n    # Subtest: x\n    ok 1 - x\nnot ok 1 - f\n");
  assert.deepEqual(compare(side("ok"), own).rows.map((x) => x.test), ["f"]);
});
