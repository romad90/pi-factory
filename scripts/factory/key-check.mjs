#!/usr/bin/env node
// Is the key each gateway gets still good? (D253) Asks every provider the
// factory's agents use: no model runs, no token is spent. A key that changes
// every day fails here, before a mission starts, and tells a refused key from
// a worker's mistake when one dies during a wave.
// GET /models first. Some gateways list their models to anyone, so a made-up
// key is sent too: if it is taken, both keys go where models are called, with
// an empty request. The key is read before the request is refused as empty.
//
// Usage: node scripts/factory/key-check.mjs [--prove]
//   --prove  exit 2 when a gateway takes a made-up key in both places: its
//            answer proves nothing.
// Exit 0: every key is accepted (or its gateway has no /models to ask).
//      1: a gateway refuses the key (401, 403), or there is no key.
//      3: a gateway does not answer: this says nothing about the key.
//      2: no provider to ask, or an answer that proves nothing (--prove).
// Limit: without --prove, a gateway that takes any key in both places is "ok".
// Keys are never printed, nor what a key command prints.
import { execFileSync } from "node:child_process";
import { agentModels, gatewayOf, piProviders } from "./models-probe.mjs";

// Pi reads "apiKey": "!command" by running the command. So does this.
function commandKey(k) {
  try { return execFileSync("sh", ["-c", k.slice(1)], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], timeout: 30000 }).trim(); } catch { return ""; }
}
const all = piProviders(), providers = {};
for (const [n, p] of Object.entries(all)) providers[n] = p;
const seen = new Map(), skipped = new Set();
for (const { model } of agentModels()) {
  const name = model.includes("/") ? model.split("/")[0] : "", p = providers[name];
  if (p && String(p.apiKey || "").startsWith("!")) providers[name] = { ...p, apiKey: commandKey(p.apiKey) || "" };
  const gw = gatewayOf(model, providers);
  if (gw.skip) skipped.add(gw.skip); else seen.set(`${gw.name}@${gw.base}`, gw);
}
if (!seen.size) { console.log(`key: nothing to ask: ${[...skipped].join("; ") || "no agent model"}`); process.exit(2); }
const ask = async (gw, key, path = "/models", body) => {
  try { return (await fetch(gw.base + path, { method: body ? "POST" : "GET", body, headers: { authorization: `Bearer ${key}`, "content-type": "application/json" }, signal: AbortSignal.timeout(15000) })).status; } catch { return 0; }
};
const no = (status) => status === 401 || status === 403;
let refused = 0, silent = 0, open = 0;
for (const gw of seen.values()) {
  if (!gw.key) { console.log(`key: ${gw.name}: no key`); refused++; continue; }
  let status = await ask(gw, gw.key), proven = true;
  if (!no(status) && status && status < 500 && !no(await ask(gw, "made-up-key"))) {
    const chat = await ask(gw, gw.key, "/chat/completions", "{}");
    if (no(chat)) status = chat; else proven = no(await ask(gw, "made-up-key", "/chat/completions", "{}"));
  }
  if (no(status)) { console.log(`key: ${gw.name}: refused (${status})`); refused++; }
  else if (!status || status >= 500) { console.log(`key: ${gw.name}: no answer${status ? ` (${status})` : ""}`); silent++; }
  else if (!proven && process.argv.includes("--prove")) { console.log(`key: ${gw.name}: takes any key`); open++; }
  else console.log(`key: ${gw.name}: ok`);
}
process.exitCode = refused ? 1 : silent ? 3 : open ? 2 : 0;
