// The run archive's times and refusals (found on the gym's records: every
// run had durationMs 0, so the timeline drew points and no refusal was
// attached to any run).
// Run: node --test tests/archive.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { refusalsFor, toolCalls, transcriptSpan } from "../scripts/factory/archive.mjs";

const rec = (o) => JSON.stringify({ version: 1, recordType: "message", ...o });
// The reviewer of ticket 01 (8779b383), as pi-subagents writes it: ts in ms and an ISO timestamp.
const reviewer = [
  rec({ ts: Date.parse("2026-11-08T16:20:55.244Z"), timestamp: "2026-11-08T16:20:55.244Z", role: "user", text: "[prompt redacted]" }),
  JSON.stringify({ recordType: "tool_start", toolCallId: "a", toolName: "bash", argsPreview: "cd .scratch/m/tmp/review-01/commit && node_modules/.bin/tap --no-cov -R tap > ../out.txt", ts: Date.parse("2026-11-08T16:21:31.500Z") }),
  rec({ ts: Date.parse("2026-11-08T16:22:04.109Z"), role: "assistant", text: "FAIL" }),
].join("\n");
const axis = [rec({ ts: Date.parse("2026-11-08T16:20:58Z") }), JSON.stringify({ recordType: "tool_start", toolCallId: "b", toolName: "read", argsPreview: "lib/server.js" }), rec({ ts: Date.parse("2026-11-08T16:21:41Z") })].join("\n");
const refusal = (date, command) => ({ t: Date.parse(date), date, rule: "scratch", tool: "bash", input: JSON.stringify({ command }), cwd: "/p" });

test("a run's start and end come from its transcript, not the meta file's time", () => {
  assert.deepEqual(transcriptSpan(reviewer), { start: Date.parse("2026-11-08T16:20:55.244Z"), end: Date.parse("2026-11-08T16:22:04.109Z") });
  assert.equal(transcriptSpan("not json\n"), null);
  assert.equal(toolCalls(reviewer), 1);
});

test("a refusal goes to the run that made the call, not to a parallel run in the same window", () => {
  const g = [refusal("2026-11-08T16:21:31.538Z", "cd .scratch/m/tmp/review-01/commit && node_modules/.bin/tap --no-cov -R tap > ../out.txt")];
  assert.equal(refusalsFor(reviewer, Date.parse("2026-11-08T16:20:55Z"), Date.parse("2026-11-08T16:22:04Z"), g).length, 1);
  assert.equal(refusalsFor(axis, Date.parse("2026-11-08T16:20:58Z"), Date.parse("2026-11-08T16:21:41Z"), g).length, 0);
  assert.equal(refusalsFor(reviewer, Date.parse("2026-11-08T16:30:00Z"), Date.parse("2026-11-08T16:31:00Z"), g).length, 0, "outside the window");
});

test("an input cut at 300 characters in guard.log is still matched by its first characters", () => {
  const long = "cd .scratch/m/tmp/review-01/commit && node_modules/.bin/tap --no-cov -R tap > ../out.txt " + "x".repeat(400);
  const cut = { ...refusal("2026-11-08T16:21:31.538Z", ""), input: JSON.stringify({ command: long }).slice(0, 300) };
  assert.equal(refusalsFor(reviewer, Date.parse("2026-11-08T16:20:55Z"), Date.parse("2026-11-08T16:22:04Z"), [cut]).length, 1);
});

// abandon-timeout, archive run 47ac94a6…_factory-contract-author (paths anonymized):
// every assistant message carries usage.totalTokens, and the redaction took the
// count for a secret ("totalTokens":[REDACTED]): 1284 lines across the gym's
// archive stopped being JSON, so tokens, frictions and run-detail skipped every
// turn with usage and fell back to estimates.
import { redact, parseRecord } from "../scripts/factory/redact.mjs";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { execFileSync } from "node:child_process";
const turn = (input, cacheRead) => JSON.stringify({ version: 1, recordType: "message", source: "async", agent: "factory-contract-author",
  ts: 1794616233717, timestamp: "2026-11-14T00:30:33.717Z", sourceEventType: "message_end", role: "assistant",
  usage: { input, output: 1685, cacheRead, cacheWrite: 0, cost: 0.056312 },
  message: { role: "assistant", content: [{ type: "toolCall", id: "t1", name: "read", arguments: { path: "docs/agents/factory.md" } }],
    usage: { input, output: 1685, cacheRead, cacheWrite: 0, reasoning: 15, totalTokens: input + 1685 + cacheRead, maxTokens: 4096 }, stopReason: "toolUse" } });

test("a token count is not a secret: a redacted transcript line stays JSON with its counts", () => {
  const line = turn(5653, 0);
  const out = redact(line);
  assert.doesNotThrow(() => JSON.parse(out), out.slice(0, 200));
  assert.equal(JSON.parse(out).message.usage.totalTokens, 7338);
  assert.equal(JSON.parse(out).message.usage.maxTokens, 4096);
  for (const s of ["max_tokens=4096", "\"input_tokens\": 12", "TOTAL_TOKENS=99"]) assert.equal(redact(s), s);
  // A secret still goes, numeric or not.
  assert.equal(redact("token=123456"), "token=[REDACTED]");
  assert.equal(redact("\"api_key\": 98765"), "\"api_key\": [REDACTED]");
});

test("a line archived before the fix is read again: the redacted count becomes null, the rest is kept", () => {
  const old = turn(5653, 0).replace(/"totalTokens":\d+/, "\"totalTokens\":[REDACTED]");
  assert.throws(() => JSON.parse(old));
  const r = parseRecord(old);
  assert.equal(r.message.usage.input, 5653);
  assert.equal(r.message.usage.totalTokens, null);
  assert.equal(parseRecord("not json"), null);
  assert.equal(parseRecord("{\"text\":\"a [REDACTED] word\"}").text, "a [REDACTED] word");

  const dir = mkdtempSync(join(tmpdir(), "tokens-"));
  mkdirSync(join(dir, "r1"));
  writeFileSync(join(dir, "r1", "run.json"), JSON.stringify({ run: "47ac94a6", agent: "factory-contract-author", model: "or/anthropic/claude-opus-5.5:high",
    usage: { input: 11653, output: 3370, cacheRead: 0, cacheWrite: 0, turns: 2 } }));
  writeFileSync(join(dir, "r1", "transcript.jsonl"), [old, turn(6000, 0).replace(/"totalTokens":\d+/, "\"totalTokens\":[REDACTED]")].join("\n") + "\n");
  const j = JSON.parse(execFileSync(process.execPath, [new URL("../scripts/factory/tokens.mjs", import.meta.url).pathname, dir, "--json"], { encoding: "utf8" }));
  assert.equal(j.runs[0].estimated, false, "the turns were read, not estimated");
  assert.equal(j.runs[0].turns, 2);
  assert.equal(j.runs[0].peak, 6000);
});

// D239, timeout-abandons-request: 14 worker runs on 4 tickets all carried their
// ticket's last commit; 4 had made an earlier one and 6 had made none.
test("a run carries only the commit that names it; without a name it is unknown, never integrated", async () => {
  const { runResult } = await import("../scripts/factory/archive.mjs");
  const { runDetail } = await import("../scripts/factory/run-detail.mjs");
  const top = mkdtempSync(join(tmpdir(), "runs-")), mission = join(top, ".scratch/m"), metas = join(top, "metas"), out = join(top, "archive");
  mkdirSync(join(mission, "state"), { recursive: true }); mkdirSync(join(mission, "verdicts")); mkdirSync(metas);
  const git = (...a) => execFileSync("git", ["-C", top, "-c", "user.name=t", "-c", "user.email=t@localhost", ...a], { encoding: "utf8" }).trim();
  git("init", "-q");
  const commit = (ticket, run) => { git("commit", "-q", "--allow-empty", "-m", `feat(m): ${ticket}`, "-m", `Factory-Script: integrate${run ? `\nFactory-Run: ${run}` : ""}`); return git("rev-parse", "HEAD"); };
  const run = (id, agent, ticket) => { const stem = join(metas, `${id}_${agent}`);
    writeFileSync(`${stem}_meta.json`, "{}"); writeFileSync(`${stem}_input.md`, `Task: mission m, ticket ${ticket}, base commit x.\n\nbrief-id: ${id}\n`); return `${stem}_meta.json`; };
  const all = [run("aaaaaaa1-1", "factory-worker", "01-a"), run("bbbbbbb2-2", "factory-worker", "01-a"), run("ccccccc3-3", "factory-worker-heavy", "01-a"),
    run("ddddddd4-4", "factory-reviewer", "01-a"), run("eeeeeee5-5", "factory-worker", "02-b")];
  const first = commit("01-a", "aaaaaaa1-1"), last = commit("01-a", "ccccccc");   // the wave's path has the whole id, a branch its start
  const old = commit("02-b", "");
  writeFileSync(join(mission, "state/01-a.integrated"), last); writeFileSync(join(mission, "state/02-b.integrated"), old);
  const cli = (...a) => execFileSync("node", ["scripts/factory/archive.mjs", ...a], { input: all.join("\n"), encoding: "utf8" });
  const read = (id, agent) => JSON.parse(execFileSync("cat", [join(out, `${id}_${agent}`, "run.json")], { encoding: "utf8" }));
  cli("collect", out, mission, "none");
  assert.equal(read("aaaaaaa1-1", "factory-worker").outcome.commit, first, "round 1 made its own commit, not the ticket's last");
  assert.equal(read("ccccccc3-3", "factory-worker-heavy").outcome.commit, last);
  const shown = Object.fromEntries(cli("list", out).trim().split("\n").map((l) => l.split("\t")).map((c) => [c[0].slice(0, 1), c[4]]));
  assert.deepEqual(shown, { a: "integrated", b: "-", c: "integrated", d: "-", e: "unknown" });
  assert.equal(runDetail(join(out, "eeeeeee5-5_factory-worker")).result, "unknown");
  // Squash-merged: the named commits are gone from HEAD; what was proven stays.
  git("checkout", "-q", "--orphan", "squashed"); git("commit", "-q", "--allow-empty", "-m", "feat: m (#1)");
  cli("collect", out, mission, "none");
  assert.equal(read("aaaaaaa1-1", "factory-worker").outcome.commit, first);
  // A record from before D239 holds the ticket's last commit: a guess, shown as one.
  assert.equal(runResult({ agent: "factory-worker", outcome: { integrated: last } }), "unknown");
  assert.equal(runResult({ agent: "factory-reviewer", outcome: { integrated: last } }), "");
  assert.equal(runResult({ agent: "factory-reviewer", outcome: { result: "PASS", integrated: last } }), "PASS");
});

// node-ldapjs-style validator run, archive …_factory-validator (paths anonymized,
// learning loop 2026-12-26): the guard's reason "…other processes' secrets:
// blocked by the factory guard" was archived as "secrets: [REDACTED] by the
// factory guard", because "secrets: blocked" reads as a name and its value. The
// extractor looks for "blocked by the factory guard", so three refusals in the
// archive never reached the learning loop or its replay.
import { check as guardCheck } from "../scripts/factory/guard-rules.mjs";
test("a guard refusal survives redaction: its words reach the archive whole", () => {
  for (const command of ["ps e", "env | grep -i factory", "printenv", "cat ~/.ssh/id_rsa", "git credential fill", "cat .env"]) {
    const r = guardCheck({ tool: "bash", input: { command }, cwd: process.cwd() });
    assert.ok(r, `should block: ${command}`);
    assert.equal(redact(r.reason), r.reason, `redaction changed the refusal of ${command}`);
  }
  // The rule that kept the refusal does not keep a real secret.
  assert.equal(redact("secret: blocked42"), "secret: [REDACTED]");
});

test("a refusal archived before the fix is still read as a refusal by the learning loop", () => {
  const p = mkdtempSync(join(tmpdir(), "learn-redacted-"));
  const run = join(p, ".git", "pi-factory", "archive", "m1", "aa11_factory-validator");
  mkdirSync(run, { recursive: true });
  writeFileSync(join(run, "transcript.jsonl"), [
    JSON.stringify({ recordType: "tool_start", timestamp: "2026-12-24T10:15:34.010Z", toolCallId: "c1", toolName: "bash", argsPayload: JSON.stringify({ command: "env | grep -i factory" }) }),
    JSON.stringify({ recordType: "message", timestamp: "2026-12-24T10:15:34.057Z", role: "toolResult", toolCallId: "c1", isError: true,
      message: { role: "toolResult", toolCallId: "c1", isError: true, content: [{ type: "text", text: "dumping environment or keychain secrets: [REDACTED] by the factory guard. If this is really needed, stop and ask the human." }] } }),
    JSON.stringify({ recordType: "tool_start", timestamp: "2026-12-24T10:15:35.010Z", toolCallId: "c2", toolName: "bash",
      argsPayload: JSON.stringify({ command: "mkdir -p instrument/results/m/round-1\nnode -e \"const ps = require('./lib/watch'); assert.strictEqual(ps.checkChangeType(req, type), 2)\" | tee instrument/results/m/round-1/probe.txt" }) }),
    JSON.stringify({ recordType: "message", timestamp: "2026-12-24T10:15:35.057Z", role: "toolResult", toolCallId: "c2", isError: true,
      message: { role: "toolResult", toolCallId: "c2", isError: true, content: [{ type: "text", text: "ps with environments (e, -E): other processes' secrets: [REDACTED] by the factory guard. If this is really needed, stop and ask the human." }] } }),
  ].join("\n") + "\n");
  const out = join(p, "out");
  const ev = execFileSync(process.execPath, [new URL("../scripts/factory/learn-records.mjs", import.meta.url).pathname, "events", p, out], { encoding: "utf8" });
  assert.match(ev, /2 guard refusals/);
  const rp = execFileSync(process.execPath, [new URL("../scripts/factory/learn-records.mjs", import.meta.url).pathname, "replay", out], { encoding: "utf8" });
  // The validator's write to instrument/results replays where it ran: the
  // project root, which has the instrument (a worker's worktree has none).
  assert.match(rp, /replay: 1 of 2 recorded refusals now pass; 1 still refused/);
  assert.match(rp, /still refused \(secrets\).*env \| grep/);
});
