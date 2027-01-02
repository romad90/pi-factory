// The cockpit, driven like a person (D123): each question asked in chat
// during the gym missions must be answered on the page within two clicks,
// on the gym's real records (tests/fixtures/cockpit-gym.json, scrubbed by
// scripts/dev/cockpit-fixture.mjs). And every page renders in under 100 ms
// with 50 missions.
// Run: node --test tests/cockpit-ui.test.mjs   (needs playwright and its chromium)
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { toContract, parseCritique, parseReport } from "../scripts/factory/cockpit-contract.mjs";
import { gateDoc } from "../scripts/factory/gate-doc.mjs";
import { COLS, tsvRow } from "../scripts/factory/committee.mjs";

const require = createRequire(import.meta.url);
let chromium = null;
try { ({ chromium } = require("playwright")); } catch { /* skipped below */ }
const skip = chromium ? false : "playwright is not installed (npm i --no-save playwright && npx playwright install chromium)";

const html = readFileSync(new URL("../scripts/factory/cockpit.html", import.meta.url), "utf8");
const gym = JSON.parse(readFileSync(new URL("./fixtures/cockpit-gym.json", import.meta.url), "utf8"));
const MISSION = "server-survives-bad-input", T03 = "03-fix-parser-error-handler-nesting";

// The moment the lead relayed in chat: ticket 03 out of rounds, before the
// heavy worker; the records otherwise as they are.
function atTheStop() {
  const s = structuredClone(gym);
  const m = s.missions.find((x) => x.name === MISSION);
  Object.assign(m, { step: "escalate", human: true, mr: "", next: "human: 03 failed 3 rounds." });
  const t = m.tickets.find((x) => x.name === T03);
  Object.assign(t, { state: "escalate", round: 3, history: t.history.slice(0, 3) });
  m.counts = { total: 3, pass: 2, escalate: 1 };
  return s;
}

// eslint-10 at G1 (D130): the contract amended once, the critique on the
// version before; the files as they were (tests/fixtures/gate/eslint-10).
const GATES = new URL("./fixtures/gate/", import.meta.url).pathname;
function atG1() {
  const s = structuredClone(gym), m = structuredClone(gym.missions.find((x) => x.name === MISSION));
  const crit = parseCritique(readFileSync(GATES + "eslint-10/contract-critique.md", "utf8"));
  Object.assign(m, { name: "eslint-10", title: "eslint-10", intent: "maintenance", step: "approve", human: true, mr: "", otherBranch: "",
    next: "G1, human: read the contract and .scratch/eslint-10/contract-critique.md, then /factory-approve eslint-10.",
    contract: { total: 14, approved: false }, counts: { total: 0 }, tickets: [], timeline: [], workers: [], needs: [], log: [],
    critique: { ...crit, round: 2, at: "2026-11-10T11:56:00Z", afterContract: false } });
  s.missions = [m, ...s.missions];
  return s;
}

let server, browser, snapshot = gym;
before(async () => {
  if (skip) return;
  server = createServer((req, res) => {
    const u = new URL(req.url, "http://x");
    if (u.pathname === "/") { res.writeHead(200, { "content-type": "text/html" }); res.end(html); return; }
    if (u.pathname === "/gate.json") { const d = gateDoc(GATES, u.searchParams.get("m") || ""); res.writeHead(d ? 200 : 404, { "content-type": "application/json" }); res.end(d ? JSON.stringify(d) : ""); return; }
    if (u.pathname === "/state.json") { res.writeHead(200, { "content-type": "application/json" }); res.end(JSON.stringify(toContract({ ...snapshot, generated: new Date().toISOString() }))); return; }
    res.writeHead(404); res.end();
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  browser = await chromium.launch();
});
after(async () => { await browser?.close(); server?.close(); });

async function open(snap, hash = "", colorScheme = "dark") {
  snapshot = snap;
  const page = await browser.newPage({ viewport: { width: 1400, height: 1000 }, colorScheme });
  await page.goto(`http://127.0.0.1:${server.address().port}/${hash}`);
  await page.waitForFunction(() => document.querySelector("#waiting")?.textContent);
  return page;
}

test("\"what are we waiting for?\" is the first thing on every page (0 clicks)", { skip }, async () => {
  const page = await open(atTheStop());
  assert.match(await page.textContent("#waiting"), /Waiting on you.*server-survives-bad-input · 03-fix-parser-error-handler-nesting/);
  await page.click("text=Missions");
  assert.match(await page.textContent("#waiting"), /Waiting on you/);
  const idle = await open(gym);
  assert.match(await idle.textContent("#waiting"), /Idle.*no open mission/);
});

test("the ticket 03 stop is a card on the home page: question, the rounds, the command to copy (0 clicks)", { skip }, async () => {
  const page = await open(atTheStop());
  const card = page.locator(`[data-card="${MISSION}:ticket:${T03}"]`);
  assert.match(await card.textContent(), /failed 3 review rounds/);
  assert.equal(await card.locator(".ev li").count(), 3);
  assert.equal(await card.locator(".opt.sug code").textContent(), `/factory-rereview ${MISSION} ${T03} "<what changed since the review, or why it judged nothing>"`);
});

test("\"where are we?\": a mission with mr.url is Closed, whatever step it last showed (1 click)", { skip }, async () => {
  const page = await open(gym);
  await page.click("text=Missions");
  await page.waitForSelector(".board");
  const closed = page.locator(".col", { has: page.locator("h2", { hasText: "Closed" }) });
  for (const name of ["server-survives-bad-input", "pin-destroy-during-search", "end-issue-845-tests-on-end"]) {
    assert.equal(await closed.locator(`[data-m="${name}"]`).count(), 1, `${name} under Closed`);
  }
  assert.doesNotMatch(await page.textContent(".board"), /needs you\b.*health/i);
});

test("\"why did ticket 03 take four rounds?\": the guard's refusals on the run that made them (2 clicks)", { skip }, async () => {
  const page = await open(gym);
  await page.click("text=Missions");
  await page.waitForSelector(".board");
  await page.click(`[data-m="${MISSION}"]`);
  // The board's strips are svg.tl too: wait for the mission's own timeline.
  const tl = page.locator(".panel", { has: page.locator("h2", { hasText: "Timeline by role" }) }).locator("svg.tl");
  await tl.waitFor();
  assert.equal(await tl.locator("rect.run").count(), 29, "every archived run is a bar");
  const titles = await tl.locator("rect > title").allTextContents();
  const refused = titles.filter((t) => t.startsWith("refused"));
  assert.equal(refused.length, 8);
  assert.ok(titles.some((t) => /^reviewer 8779b383/.test(t) && /3 refused/.test(t)), "the reviewer of ticket 01 carries its 3 refusals");
  assert.ok(titles.some((t) => /^review-axis/.test(t) && /0 refused/.test(t)), "the axes beside it carry none");
});

test("\"which refusals were the guard's fault?\": judged again today, by rule (1 click)", { skip }, async () => {
  const page = await open(gym);
  await page.keyboard.press("h");
  await page.waitForSelector("text=Guard refusals by rule");
  const row = page.locator("tr", { has: page.locator("td", { hasText: /^scratch$/ }) });
  const cells = await row.locator("td").allTextContents();
  assert.deepEqual(cells.slice(0, 3), ["scratch", "8", "4"], "8 scratch refusals, 4 allowed by today's guard (E33, fixed)");
});

test("every page renders in under 100 ms with 50 missions", { skip }, async () => {
  const fifty = structuredClone(gym);
  fifty.missions = Array.from({ length: 50 }, (_, i) => ({ ...structuredClone(gym.missions[i % 3]), name: `${gym.missions[i % 3].name}-${i}` }));
  const page = await open(fifty);
  const times = await page.evaluate(async (name) => {
    const out = {};
    for (const hash of ["#/", "#/missions", `#/m/${name}`, "#/health", "#/committee"]) {
      const runs = [];
      for (let i = 0; i < 5; i++) { history.replaceState(null, "", hash); const t = performance.now(); render(); runs.push(performance.now() - t); }
      out[hash] = runs.sort((a, b) => a - b)[2];
    }
    return out;
  }, `${MISSION}-2`);
  for (const [hash, ms] of Object.entries(times)) assert.ok(ms < 100, `${hash} rendered in ${ms.toFixed(1)} ms`);
  console.log(`render, median of 5, 50 missions: ${Object.entries(times).map(([h, ms]) => `${h} ${ms.toFixed(1)} ms`).join(" · ")}`);
});

// D193: a steering committee's questions, on the gym's real numbers (D192).
test("\"which mission needed the most steps by a person?\": the committee table, most steps first (1 click)", { skip }, async () => {
  const page = await open(gym);
  await page.click('a[href="#/committee"]');
  const first = page.locator("tr[data-cm]").first();
  assert.equal(await first.getAttribute("data-cm"), MISSION);
  assert.match(await first.locator('[data-c="steps"]').textContent(), /^7amend 1, approve 1, approve-tickets 2, decide 3 · 0 automatic$/);
  assert.equal(await page.locator(".caveats li").count(), 7, "each number says what it misleads about");
  assert.match(await page.textContent(".caveats"), /Production lines, read beside test lines: size context, not output/);
});

test("\"what did it cost, which role cost most, how many reviews?\": in the table and on the mission's page (1 and 2 clicks)", { skip }, async () => {
  const page = await open(gym);
  await page.click('a[href="#/committee"]');
  const row = page.locator(`tr[data-cm="${MISSION}"]`);
  assert.equal(await row.locator('[data-c="cost"]').textContent(), "$4.22review $1.95");
  assert.equal(await row.locator('[data-c="reviews"]').textContent(), "6");
  await page.click('button[data-csort="cost"]');
  assert.equal(await page.locator("tr[data-cm]").first().getAttribute("data-cm"), MISSION, "dearest first");
  await page.click('button[data-csort="cost"]');
  assert.equal(await page.locator("tr[data-cm]").first().getAttribute("data-cm"), "pin-destroy-during-search", "a second click turns the order");
  await row.locator("a").click();
  const block = page.locator("#committee");
  await block.waitFor();
  assert.match(await block.textContent(), /Cost · most: review\$4\.22/);
  assert.match(await block.textContent(), /Review runs6/);
  assert.match(await block.textContent(), /size, not output/);
});

test("the committee's rows download as a file with the columns of `metrics.sh --all --tsv`", { skip }, async () => {
  const page = await open(gym, "#/committee");
  const href = await page.getAttribute("#ctsv", "href");
  assert.equal(await page.getAttribute("#ctsv", "download"), "committee.tsv");
  const lines = decodeURIComponent(href.replace(/^data:[^,]*,/, "")).trimEnd().split("\n");
  assert.equal(lines[0], COLS.join("\t"));
  assert.equal(lines.length, 1 + gym.missions.length);
  assert.equal(lines[1], tsvRow(MISSION, gym.missions.find((m) => m.name === MISSION).committee), "the page writes a row as the command does");
});

test("\"what does the critic say, and about which assertion?\": the G1 card opens a page to read, not a file name (1 click)", { skip }, async () => {
  const page = await open(atG1());
  const card = page.locator('[data-card="eslint-10:step:approve"]');
  assert.match(await card.textContent(), /the critic found 2 blocking and 1 non-blocking/);
  await card.locator("text=Read contract and critique").click();
  await page.waitForSelector(".finding");
  assert.equal(await page.locator(".finding.blocking").count(), 2);
  assert.equal(await page.locator(".finding.non-blocking").count(), 1);
  const f1 = page.locator("#f-1");
  assert.match(await f1.locator(".callout.wrong").textContent(), /"warn" for lib\/url\.js only/);
  assert.match(await f1.locator(".callout.fix").textContent(), /every linted file outside test\//);
  // The fix is said once, in its box, not again in the finding's prose.
  assert.doesNotMatch(await f1.locator(":scope > .md").textContent(), /retain the exception/);
  assert.match(await page.textContent(".banner"), /older than the contract/);
  assert.equal(await page.locator(".opt.sug code").first().textContent(), '/factory-amend eslint-10 "<the change>"');
  // Formatted, not raw Markdown: no ** or ### left anywhere on the page.
  assert.doesNotMatch(await page.textContent("#app"), /\*\*|###/);
});

test("\"which assertion does finding 1 mean?\": a VAL id opens it on the contract tab, Given/When/Then as text (2 clicks)", { skip }, async () => {
  const page = await open(atG1(), "#/m/eslint-10/gate");
  await page.waitForSelector("#f-1");
  await page.locator("#f-1 .chips .vref", { hasText: "VAL-CONF-001" }).click();
  const a = page.locator("#a-VAL-CONF-001");
  await a.waitFor();
  assert.match(await page.locator(".gate-tabs a.on").textContent(), /Contract/);
  assert.equal(await a.locator(".chip.bad").count(), 2, "findings 1 and 2 point at it");
  assert.equal(await a.locator(".gwt .md li").count(), 6, "the six exact options are a list");
  assert.match(await a.locator(".gwt").textContent(), /AmendedThe|Amended2026-11-10/);
  assert.equal(await page.locator(".assertion").count(), 14);
  await page.click("button[data-gf=findings]");
  assert.deepEqual(await page.locator(".assertion .id").allTextContents(), ["VAL-CONF-001", "VAL-CONF-002", "VAL-CONF-003"], "the three the findings name");
  await page.click(".gate-tabs >> text=Spec");
  assert.equal(await page.locator(".md h1").textContent(), "eslint-10");
  await page.click(".gate-tabs >> text=History");
  assert.match(await page.textContent("#app"), /Critique findings 1 and 2/);
});

test("the Markdown renderer escapes HTML and never links to javascript:", { skip }, async () => {
  const page = await open(atG1());
  const html = await page.evaluate(() => md("<img src=x onerror=alert(1)> **b** `<i>` [x](javascript:alert(1)) [ok](https://example.org)"));
  assert.doesNotMatch(html, /<img|<i>|href="javascript/);
  assert.match(html, /<b>b<\/b>/);
  assert.match(html, /<code>&lt;i&gt;<\/code>/);
  assert.match(html, /href="https:\/\/example.org"/);
});

test("\"what did the critic say?\": a finished agent's report reads as a report, the raw log one click away (0 clicks)", { skip }, async () => {
  const s = atG1(), m = s.missions[0];
  const report = parseReport("Wrote the critique.\n```json\n" + JSON.stringify({
    reviewFindings: ["blocking: Unsampled source files can use no-shadow warning severity.", "non-blocking: Target-tool commands remain unchecked."],
    manualNotes: "Reviewed the required documents. No implementation edits." }, null, 2) + "\n```\n");
  m.workers = [{ run: "r1", agent: "factory-contract-critic", ticket: "", ageSec: 5220, done: true, quiet: false,
    last: ["{", "  \"reviewFindings\": [", "    \"blocking: Unsampled …\""], report: { fields: report.fields, after: report.after } }];
  const page = await open(s, "#/m/eslint-10");
  const panel = page.locator(".panel", { has: page.locator("h2", { hasText: "Active worker" }) });
  await panel.locator(".report").waitFor();
  assert.equal(await panel.locator(".report .rl li.bad").count(), 1);
  assert.equal(await panel.locator(".report .rl li.warn").count(), 1);
  assert.equal(await panel.locator("pre.term").isVisible(), false, "the raw lines are folded");
  assert.match(await panel.locator(".report").textContent(), /No implementation edits/);
});

test("the page reads a report exactly as the snapshot does (one parser in two places)", { skip }, async () => {
  const text = readFileSync(new URL("./fixtures/reports/worker-heavy.md", import.meta.url), "utf8");
  const page = await open(gym);
  assert.deepEqual(await page.evaluate((t) => parseReportClient(t), text), parseReport(text));
});

// D194: the shadcn look. One file, no inline style, two themes, the keyboard.
const PAGES = ["#/", "#/missions", `#/m/${MISSION}`, `#/m/${MISSION}/t/${T03}`, "#/health", "#/committee"];
async function each(page, fn) {
  const out = {};
  for (const hash of PAGES) {
    await page.evaluate((h) => { location.hash = h; }, hash);
    await page.waitForFunction((h) => location.hash === h && document.querySelector("#app").children.length > 0, hash);
    out[hash] = await page.evaluate(fn);
  }
  return out;
}

test("no style attribute is left, in the file or on a rendered page, except a computed width", { skip }, async () => {
  assert.deepEqual(html.match(/style="(?!width:\$\{)[^"]*"/g) || [], [], "in cockpit.html");
  const page = await open(atTheStop());
  const left = await each(page, () => [...document.querySelectorAll("[style]")].map((el) => el.getAttribute("style")).filter((v) => !/^width:\s*[\d.]+%;?$/.test(v)));
  assert.deepEqual(Object.values(left).flat(), []);
});

test("both themes render, and every text has a contrast of at least 4.5 to 1", { skip }, async () => {
  const audit = () => {
    const parse = (c) => {
      let m = c.match(/^rgba?\(([^)]+)\)/); if (m) { const p = m[1].split(/[,\s/]+/).filter(Boolean).map(Number); return [p[0], p[1], p[2], p[3] ?? 1]; }
      m = c.match(/^color\(srgb ([^)]+)\)/); if (m) { const p = m[1].split(/[\s/]+/).filter(Boolean).map(Number); return [p[0] * 255, p[1] * 255, p[2] * 255, p[3] ?? 1]; }
      return null;
    };
    const lum = ([r, g, b]) => { const f = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }; return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b); };
    const bgOf = (el) => { for (let e = el; e; e = e.parentElement) { const c = parse(getComputedStyle(e).backgroundColor); if (c && c[3] > 0.99) return c; if (c && c[3] > 0.01) return null; } return null; };
    const bad = []; let seen = 0;
    for (const el of document.querySelectorAll("body *")) {
      if (el.closest("svg") || !el.offsetParent || ![...el.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim())) continue;
      const fg = parse(getComputedStyle(el).color), bg = bgOf(el); if (!fg || !bg) continue;
      seen++;
      const a = lum(fg), b = lum(bg), ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
      if (ratio < 4.5) bad.push(`${ratio.toFixed(2)} ${el.tagName.toLowerCase()}.${el.className} "${el.textContent.trim().slice(0, 30)}"`);
    }
    return { bg: getComputedStyle(document.body).backgroundColor, seen, bad: [...new Set(bad)] };
  };
  const bgs = {};
  for (const scheme of ["light", "dark"]) {
    const page = await open(atTheStop(), "", scheme);
    const res = await each(page, audit);
    for (const [hash, r] of Object.entries(res)) { assert.ok(r.seen > 5, `${scheme} ${hash} has text`); assert.deepEqual(r.bad, [], `${scheme} ${hash}`); }
    bgs[scheme] = res["#/"].bg;
    // The gate page reads another file (gate.json): the critique, then the contract.
    const gate = await open(atG1(), "#/m/eslint-10/gate", scheme);
    await gate.waitForSelector(".finding");
    assert.deepEqual((await gate.evaluate(audit)).bad, [], `${scheme} gate, critique`);
    await gate.click(".gate-tabs a >> text=Contract");
    await gate.waitForSelector(".assertion");
    assert.deepEqual((await gate.evaluate(audit)).bad, [], `${scheme} gate, contract`);
  }
  assert.notEqual(bgs.light, bgs.dark, "the two themes differ");
});

test("every control is reachable by keyboard, shows its focus, and Enter opens what a click opens", { skip }, async () => {
  const page = await open(atTheStop());
  const unreachable = await each(page, () => [...document.querySelectorAll('a[href],button,select,summary,[data-m],[data-t],[data-dir]:not([data-dir=""]),.vref[data-a]')]
    .filter((el) => el.tabIndex < 0).map((el) => el.outerHTML.slice(0, 80)));
  assert.deepEqual(Object.values(unreachable).flat(), []);
  await page.evaluate(() => { location.hash = "#/missions"; });
  await page.waitForSelector(".board");
  await page.keyboard.press("Tab");
  assert.notEqual(await page.evaluate(() => getComputedStyle(document.activeElement).outlineStyle), "none", "the focused control has an outline");
  await page.focus(`[data-m="${MISSION}"]`);
  await page.keyboard.press("Enter");
  await page.waitForFunction((m) => location.hash === `#/m/${m}`, MISSION);
  await page.focus(`[data-t="${T03}"]`);
  await page.keyboard.press("Enter");
  await page.waitForFunction((t) => location.hash.endsWith(`/t/${t}`), T03);
});

// D258: what a person read wrongly on server-split's page while it ran.
function atReview() {
  const s = structuredClone(gym), m = s.missions.find((x) => x.name === MISSION), t = m.tickets;
  const base = { ...t[0], history: [], verdict: null, integrated: "", stuck: false, piece: 2 };
  m.tickets = [{ ...base, name: "01-a", num: "01", title: "A", state: "review", round: 0, integrated: "abc1234", piece: 1, again: "the sandbox refused a socket" },
    { ...base, name: "02-b", num: "02", title: "B", state: "build", round: 1, verdict: { result: "FAIL", round: 1, blocking: "the new test fails", commit: "", model: "", file: "" } },
    { ...base, name: "03-c", num: "03", title: "C", state: "blocked", round: 0, blockedBy: ["02"] }];
  Object.assign(m, { step: "review", human: false, mr: "", otherBranch: "", workers: [], needs: [], counts: { total: 3, review: 1, build: 1, blocked: 1 },
    running: { doing: "review-wave", tickets: ["01-a"], since: new Date().toISOString(), folder: "" }, behavior: { result: "PASS", round: null },
    pieces: { limit: 400, stop: 480, list: [{ n: 1, lines: 430, built: true }, { n: 2, lines: 120, built: false }] },
    interventions: { human: 6, redo: 3, auto: 0, target: 5 } });
  return s;
}
test("a mission at work: what runs, what was sent back, which pieces to review, and no false alarm (1 click)", { skip }, async () => {
  const page = await open(atReview(), `#/m/${MISSION}`);
  assert.match(await page.textContent("#waiting"), /Working.*reviewing 01/);
  const text = (await page.textContent("#app")).replace(/\s+/g, " ");
  assert.match(text, /Nothing\. The factory is reviewing 01/);
  assert.match(text, /01.*reviewed again: the sandbox refused a socket/);
  assert.match(text, /02.*round 1 failed.*the new test fails/);
  assert.match(text, /Piece 1.*430.*Piece 2.*about 120/);
  assert.equal(await page.locator("#pieces .t-bad").count(), 0, "430 built lines are fine when the plan aims for 400 (D259)");
  assert.doesNotMatch(text, /No agent run seen|round \?|6\/5|your decision/i);
  assert.equal(await page.locator("#tickets .pill", { hasText: "waiting" }).count(), 1);
  assert.equal(await page.locator(".bar i").count(), 0, "0 of 3 pass: the bar is empty");
  assert.equal(await page.locator(".needs .t-bad").count(), 0, "three of the six only redo a ticket");
});

test("\"Needs you\" says what to do in words, then the command", { skip }, async () => {
  const s = structuredClone(gym), m = s.missions.find((x) => x.name === MISSION);
  Object.assign(m, { step: "pr", human: true, mr: "", otherBranch: "", next: "human: /pr, then scripts/factory/mr.sh x", needs: [{ kind: "pr", text: "human: /pr, then scripts/factory/mr.sh x" }] });
  const page = await open(s, `#/m/${MISSION}`);
  const text = (await page.textContent(".needs")).replace(/\s+/g, " ");
  assert.match(text, /passed its gates\. Open the merge request\?/);
  assert.doesNotMatch(text, /scripts\/factory\/mr\.sh x/);
});
