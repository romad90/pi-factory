// Unit tests for the requirement map's command lines (D237). Run: node --test tests/
import { test } from "node:test";
import assert from "node:assert/strict";
import { printsOnly, check } from "../scripts/factory/requirement-map.mjs";

test("a command that only prints is refused: it exits 0 whatever the code does", () => {
  for (const cmd of [
    "sed -n '369,377p' docs/server.md",                      // batch 2026-12-15, server-size-limit A1
    "git diff -- docs/server.md",                             // A3
    "git diff --stat 4021809",                                // request-queue-class
    "git diff --name-only 3c92730 -- . ':(exclude).scratch'", // server-size-limit A5
    "ls tests/rm",
    "cat a.txt && head -3 b.txt",
    "grep -o 'VAL-SEARCH-00[1-5]' test/x.test.js | sort",     // the status is sort's
    "echo ok",
    "git show HEAD:lib/a.js; git log --oneline -3",
  ]) assert.equal(printsOnly(cmd), true, cmd);
});

test("a command that can fail when the requirement is not met is kept", () => {
  for (const cmd of [
    "npm test",
    "npm run lint:ci",
    "git diff --exit-code 045523d -- test/server.test.js",
    "git diff --quiet HEAD~1 -- lib",
    "grep -q 'a|b' lib/x.js",                                 // the | is inside quotes
    "! grep -qF 'currently automatically enforce this' docs/server.md",
    "test -f lib/a.js",
    "[ \"$(git diff --name-only 4021809)\" = \"docs/errors.md\" ]",
    "node -e \"process.exit(require('./lib').ok ? 0 : 1)\"",
    "git diff --name-only 4021809 | grep -qvx docs/errors.md",
    "sed -n 1,5p a.md && grep -q enforce a.md",               // one part checks
    "diff <(git show 4021809:a.md) a.md",
    "bash probes/map.sh 4021809 layout",
  ]) assert.equal(printsOnly(cmd), false, cmd);
});

test("check() names the command that only prints, and passes one that checks", () => {
  const ticket = "# 01\n\n## Acceptance\n1. only docs/server.md changes\n";
  const bad = check({ ticket, map: "A1 | $ git diff --name-only 4021809 | -\n" }).problems;
  assert.equal(bad.length, 1);
  assert.match(bad[0], /^A1 \(only docs\/server\.md changes\): the command only prints/);
  assert.deepEqual(check({ ticket, map: "A1 | $ git diff --exit-code 4021809 -- lib | -\n" }).problems, []);
});
