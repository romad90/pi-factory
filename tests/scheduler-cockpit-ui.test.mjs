// The scheduler's cockpit, driven like a person (D224): a triage's class comes
// first, no answer goes out before its document was opened, a sent answer
// shows, the jobs that need the person come first, and every text reads at
// 4.5:1 or more in both themes.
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

// A control plane with one job per given state, and a logged-in page on it.
async function cockpit(t, states, scheme = "light") {
  const db = join(mkdtempSync(join(tmpdir(), "sched-ui-")), "store.db");
  const { server } = serve({ db, password: "pw", runners: parseRunners("A:token-a") });
  await new Promise((done) => server.listen(0, "127.0.0.1", done));
  t.after(() => new Promise((done) => { server.close(done); server.closeAllConnections(); }));
  const base = `http://127.0.0.1:${server.address().port}`;
  const sql = new DatabaseSync(db);
  const ids = [];
  for (const [i, state] of states.entries()) {
    const r = await fetch(`${base}/api/jobs`, { method: "POST", headers: { authorization: "Bearer pw", "content-type": "application/json" }, body: JSON.stringify({ repo: "o/p", mission: `triage-${i + 1}-x`, spec: "# Spec" }) });
    const { job } = await r.json(); ids.push(job.id);
    const waits = state === "waiting" || state === "done";
    sql.prepare("update jobs set state = ?, step = ?, question = ?, doc = ?, note = ?, answer = ? where id = ?").run(state,
      waits ? "approve-conclusion" : null, state === "waiting" ? "read it, then approve" : null, waits ? DOC : null,
      state === "failed" ? "the runner never called the workflow: ENOTFOUND" : state === "closed" ? "closed on the forge" : null,
      state === "queued" ? "approve conclusion" : null, job.id);
  }
  const browser = await chromium.launch(); t.after(() => browser.close());
  const page = await browser.newPage({ colorScheme: scheme });
  await page.goto(base);
  await page.fill("#pw", "pw"); await page.click("#login button");
  await page.locator("main section").first().waitFor();
  return { page, base, ids };
}

test("a triage's class comes first, an answer needs its document opened, and a sent answer shows", { skip }, async (t) => {
  const { page, base, ids: [id] } = await cockpit(t, ["waiting"]);
  const card = page.locator("main section").first();
  assert.equal(await card.locator(".verdict .pill").textContent(), "not-a-bug", "the class, as a pill");
  assert.equal(await card.locator(".verdict + .cause").textContent(), "the code does what it was written to do.", "then the cause");

  const answer = card.locator("input");
  assert.equal(await answer.inputValue(), "", "no answer is written for the person");
  assert.equal(await answer.getAttribute("placeholder"), "approve conclusion", "the usual answer, as a hint");
  await answer.fill("approve conclusion"); await answer.press("Enter");
  assert.match(await page.textContent("#err"), /open "What to read" before you answer/);
  assert.equal((await (await fetch(`${base}/api/jobs`, { headers: { authorization: "Bearer pw" } })).json()).jobs[0].state, "waiting", "nothing sent");

  await card.locator("summary", { hasText: "What to read" }).click();
  await answer.press("Enter");
  await page.waitForFunction(() => document.getElementById("sent").textContent);
  assert.equal(await page.textContent("#sent"), `Job ${id} got your answer "approve conclusion" and is queued again.`);
  assert.match(await page.locator("main section").first().textContent(), /Your answer, waiting for a runner: approve conclusion/);
});

// Every visible text against the colour under it, both resolved by a canvas
// (oklch, color-mix and see-through layers included).
const audit = () => {
  const ctx = Object.assign(document.createElement("canvas"), { width: 1, height: 1 }).getContext("2d", { willReadFrequently: true });
  const rgba = (c) => { ctx.clearRect(0, 0, 1, 1); ctx.fillStyle = c; ctx.fillRect(0, 0, 1, 1); const d = ctx.getImageData(0, 0, 1, 1).data; return [d[0], d[1], d[2], d[3] / 255]; };
  const over = (top, under) => top.slice(0, 3).map((v, i) => v * top[3] + under[i] * (1 - top[3]));
  const bgOf = (el) => {
    const layers = [];
    for (let e = el; e; e = e.parentElement) { const c = rgba(getComputedStyle(e).backgroundColor); if (c[3] > 0) layers.push(c); if (c[3] >= 1) break; }
    return layers.reverse().reduce((under, c) => over(c, under), [255, 255, 255]);
  };
  const lum = ([r, g, b]) => { const f = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }; return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b); };
  const bad = []; let seen = 0;
  for (const el of document.querySelectorAll("body *")) {
    if (!el.offsetParent || ![...el.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim())) continue;
    const bg = bgOf(el), fg = over(rgba(getComputedStyle(el).color), bg);
    seen++;
    const a = lum(fg), b = lum(bg), ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
    if (ratio < 4.5) bad.push(`${ratio.toFixed(2)} ${el.tagName.toLowerCase()}.${el.className} "${el.textContent.trim().slice(0, 30)}"`);
  }
  return { bg: getComputedStyle(document.documentElement).backgroundColor, seen, bad: [...new Set(bad)] };
};

test("the jobs that need the person come first, and every text reads at 4.5:1 in both themes", { skip }, async (t) => {
  const states = ["done", "queued", "failed", "pr_open", "waiting", "running", "closed", "waiting"];
  const bgs = {};
  for (const scheme of ["light", "dark"]) {
    const { page } = await cockpit(t, states, scheme);
    assert.deepEqual(await page.locator("main h2").evaluateAll((hs) => hs.map((h) => h.textContent)),
      ["Needs you2", "Failed1", "In progress2", "Merge requests open1", "Finished2"], `${scheme}: the groups, in order, with their counts`);
    assert.match(await page.textContent("#when"), /^2 need you · 8 jobs · /);
    assert.equal(await page.locator("main section").first().getAttribute("class"), "waiting", "the first card waits for the person");
    assert.equal(await page.locator("details.group section").first().isVisible(), false, "finished jobs are folded");
    await page.click("details.group > summary");
    await page.locator("main details summary", { hasText: "What to read" }).first().click();
    const r = await page.evaluate(audit);
    assert.ok(r.seen > 20, `${scheme}: the audit read the page`);
    assert.deepEqual(r.bad, [], `${scheme}: every text at 4.5:1 or more`);
    bgs[scheme] = r.bg;
  }
  assert.notEqual(bgs.light, bgs.dark, "the two themes differ");
});
