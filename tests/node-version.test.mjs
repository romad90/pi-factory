// D127: the Node that runs the checks matches what the project says it runs on.
// Run: node --test tests/node-version.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { check, ciNodes, satisfies } from "../scripts/factory/node-version.mjs";

test("ranges the projects use", () => {
  const cases = [
    ["v26.13.0", ">=22", true], ["v20.11.1", ">=22", false], ["v22.23.4", "^22.13.0 || >=24", true], ["v23.1.0", "^22.13.0 || >=24", false],
    ["v20.19.0", "20 || >=22", true], ["v21.0.0", "20 || >=22", false], ["v22.1.0", "22.x", true], ["v18.0.0", ">= 18 < 21", true],
    ["v22.0.0", ">= 18 < 21", false], ["v16.20.2", "~16.20", true], ["v16.19.0", "~16.20", false], ["v22.0.0", "lts/*", null],
  ];
  for (const [v, r, want] of cases) assert.equal(satisfies(v, r), want, `${v} vs ${r}`);
});

test("engines.node first, then .nvmrc; a mismatch says what to do", () => {
  const d = mkdtempSync(join(tmpdir(), "nv-"));
  assert.equal(check(d, "v26.13.0")[0], "unknown");
  writeFileSync(join(d, ".nvmrc"), "22\n");
  assert.deepEqual(check(d, "v26.13.0")[0], "mismatch");
  assert.equal(check(d, "v22.23.4")[0], "ok");
  writeFileSync(join(d, "package.json"), JSON.stringify({ engines: { node: ">=22" } }));
  const [s, why] = check(d, "v26.13.0");
  assert.equal(s, "ok", "deps-node-22: Node 26 under engines >=22 is fine");
  assert.match(why, /package.json engines.node ">=22"/);
  assert.match(check(d, "v20.11.1")[1], /doesn't match package.json engines.node ">=22".*nvm use/);
});

// D247: starttls-holds-requests passed every gate on Node 26, and its PR failed on 22 and 24.
test("the Node versions a project's CI tests a pull request on", () => {
  const d = mkdtempSync(join(tmpdir(), "nv-ci-")), wf = join(d, ".github/workflows");
  assert.deepEqual(ciNodes(d), []);
  mkdirSync(wf, { recursive: true });
  const put = (name, on, rest) => writeFileSync(join(wf, name), `on:\n  ${on}:\n    branches: [main]\njobs:\n  t:\n${rest}`);
  put("main.yml", "pull_request", "    strategy:\n      matrix:\n        os:\n          - ubuntu-latest\n        node:\n          - 22\n          - 24 # current\n    steps:\n      - uses: actions/setup-node@v7\n        with:\n          node-version: ${{ matrix.node }}\n");
  put("lint.yml", "pull_request", "    steps:\n      - with:\n          node-version: 'lts/*'\n");
  put("docs.yml", "push", "    steps:\n      - with:\n          node-version: '18'\n");
  assert.deepEqual(ciNodes(d), [22, 24], "a workflow that runs on push only, and an alias, say nothing");
  put("main.yml", "pull_request", "    strategy:\n      matrix:\n        node-version: [20.x, \"22.4.1\"]\n    steps:\n      - with:\n          node-version: ${{ matrix.node-version }}\n");
  assert.deepEqual(ciNodes(d), [20, 22]);
  put("main.yml", "pull_request", "    strategy:\n      matrix:\n        include:\n          - node: 18\n            os: x\n          - os: y\n            node: 26\n    steps:\n      - with:\n          node-version: ${{matrix.node}}\n");
  assert.deepEqual(ciNodes(d), [18, 26]);
  const g = mkdtempSync(join(tmpdir(), "nv-gl-"));
  writeFileSync(join(g, ".gitlab-ci.yml"), "test:\n  image: registry.example/library/node:22-alpine\n  script: [npm test]\n");
  assert.deepEqual(ciNodes(g), [22]);
});
