// The scheduler's cockpit, driven like a person: a triage's class comes first,
// no answer goes out before its document was opened, and a sent answer shows.
// Run: node --test tests/scheduler-cockpit-ui.test.mjs   (needs playwright and its chromium)
import { test } from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DatabaseSync } from "node:sqlite";
import { serve, parseRunners } from "../scripts/scheduler/server.mjs";

const require = createRequire(import.meta.url);
let chromium = null;
try { ({ chromium } = require("playwright")); } catch { /* skipped below */ }
const skip = chromium ? false : "playwright is not installed (npm i --no-save playwright && npx playwright install chromium)";

const DOC = "===== investigation.md =====\n## System map\n- a line\n\n**Cause:** the code does what it was written to do.\n**Class:** not-a-bug\n";

test("a triage's class comes first, an answer needs its document opened, and a sent answer shows", { skip }, async (t) => {
  const db = join(mkdtempSync(join(tmpdir(), "sched-ui-")), "store.db");
  const { server } = serve({ db, password: "pw", runners: parseRunners("A:token-a") });
  await new Promise((done) => server.listen(0, "127.0.0.1", done));
  t.after(() => new Promise((done) => { server.close(done); server.closeAllConnections(); }));
  const base = `http://127.0.0.1:${server.address().port}`;
  const r = await fetch(`${base}/api/jobs`, { method: "POST", headers: { authorization: "Bearer pw", "content-type": "application/json" }, body: JSON.stringify({ repo: "o/p", mission: "triage-1-x", spec: "# Spec" }) });
  const { job } = await r.json();
  new DatabaseSync(db).prepare("update jobs set state = 'waiting', step = 'approve-conclusion', question = 'read it, then approve', doc = ? where id = ?").run(DOC, job.id);

  const browser = await chromium.launch(); t.after(() => browser.close());
  const page = await browser.newPage();
  await page.goto(base);
  await page.fill("#pw", "pw"); await page.click("#login button");
  const card = page.locator("main section").first();
  await card.waitFor();
  assert.deepEqual(await card.locator("p").evaluateAll((ps) => ps.slice(0, 2).map((p) => p.textContent)),
    ["Class: not-a-bug", "Cause: the code does what it was written to do."], "the verdict, class first");

  const answer = card.locator("input");
  assert.equal(await answer.inputValue(), "", "no answer is written for the person");
  assert.equal(await answer.getAttribute("placeholder"), "approve conclusion", "the usual answer, as a hint");
  await answer.fill("approve conclusion"); await answer.press("Enter");
  assert.match(await page.textContent("#err"), /open "What to read" before you answer/);
  assert.equal((await (await fetch(`${base}/api/jobs`, { headers: { authorization: "Bearer pw" } })).json()).jobs[0].state, "waiting", "nothing sent");

  await card.locator("summary", { hasText: "What to read" }).click();
  await answer.press("Enter");
  await page.waitForFunction(() => document.getElementById("sent").textContent);
  assert.equal(await page.textContent("#sent"), `Job ${job.id} got your answer "approve conclusion" and is queued again.`);
  assert.match(await page.locator("main section").first().textContent(), /Your answer, waiting for a runner: approve conclusion/);
});
