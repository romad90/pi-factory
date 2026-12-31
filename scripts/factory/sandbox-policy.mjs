// Writes srt's settings for sandbox.sh (P42, D252), and prints the names of the
// environment variables that hold Pi's model keys: the agents keep them, a check loses them.
// usage: sandbox-policy.mjs <kind> <file> <top> <gitdir> <common> <worktrees> <tmp> <package> <cwd>
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const [kind, file, top, gitdir, common, worktrees, tmp, pkg, cwd] = process.argv.slice(2);
const agents = kind === "agents";
const home = os.homedir(), real = (p) => { try { return fs.realpathSync(p); } catch { return p; } };
const agentDir = real(process.env.PI_CODING_AGENT_DIR || path.join(home, ".pi/agent"));
const stop = (why) => { console.log(why); process.exit(1); };

// Where the models are: the hosts in Pi's models.json and the project's gateway.
let providers = [];
try { providers = Object.values(JSON.parse(fs.readFileSync(path.join(agentDir, "models.json"), "utf8")).providers || {}); } catch {}
const hosts = [...new Set([process.env.FACTORY_GATEWAY_URL, ...providers.map((p) => p.baseUrl)].filter(Boolean)
  .map((u) => { try { return new URL(u).hostname; } catch { return ""; } }).filter(Boolean))];
if (agents && !hosts.length) stop(`no model gateway: set FACTORY_GATEWAY_URL, or a baseUrl in ${agentDir}/models.json`);

// Tools that live in the home folder (nvm's node, Pi): readable, never writable.
const tools = [];
for (const dir of (process.env.PATH || "").split(":")) {
  if (!dir.startsWith(home + "/")) continue;
  for (const name of agents ? ["node", "npm", "pi"] : ["node", "npm"]) {
    const p = path.join(dir, name);
    if (!fs.existsSync(p)) continue;
    tools.push(p, real(p));
    // …/versions/node/v24/bin/node → that version's folder; never ~ or ~/.local as a whole.
    const prefix = path.dirname(path.dirname(real(p)));
    if (prefix.startsWith(home + "/") && prefix !== path.join(home, ".local")) tools.push(prefix);
  }
}

const project = path.resolve(cwd), main = path.basename(common) === ".git" ? path.dirname(common) : common;
const links = fs.readFileSync(path.join(pkg, "scripts/factory/package-links.txt"), "utf8").split("\n").filter((l) => l && !l.startsWith("#"));

// Files the factory, git or Pi read outside the sandbox and act on. An agent
// that could write one would run its own commands there.
const trusted = [
  ...[...new Set([project, top, main])].flatMap((d) => [".factory", ...links,
    ...["settings.json", "extensions", "agents", "prompts", "skills", "npm", "git"].map((f) => `.pi/${f}`)].map((f) => path.join(d, f))),
  ...[...new Set([common, gitdir])].flatMap((d) => ["config", "config.worktree", "commondir", "gitdir", "hooks", "info"].map((f) => path.join(d, f))),
  path.join(common, "pi-factory/sandbox"),
  ...(fs.lstatSync(path.join(top, ".git")).isFile() ? [path.join(top, ".git")] : []),
];

const settings = {
  network: { allowedDomains: agents ? hosts : [], deniedDomains: [], allowLocalBinding: true, allowUnixSockets: [path.join(tmp, kind)] },
  filesystem: {
    denyRead: [path.dirname(home), "/Volumes", "/private/tmp", "/private/var/folders", ...(agents ? [path.join(agentDir, "sessions"), path.join(agentDir, "missions")] : [])],
    allowRead: [top, main, common, pkg, ...tools, path.join(tmp, kind), ...(agents ? [worktrees, agentDir] : [])],
    allowWrite: [top, path.join(tmp, kind), ...(agents ? [common, worktrees, path.join(agentDir, "pi-subagents"), path.join(agentDir, "*.lock")] : [])],
    denyWrite: [...trusted, "/private/tmp/claude", "/tmp/claude", ...(agents ? [] : [common, gitdir])],
  },
};
fs.writeFileSync(`${file}.${process.pid}`, JSON.stringify(settings, null, 2));
fs.renameSync(`${file}.${process.pid}`, file);

const named = providers.map((p) => /^\$\{?([A-Za-z_]\w*)\}?$|^([A-Z][A-Z0-9_]*)$/.exec(p.apiKey || "")).map((m) => m?.[1] || m?.[2]);
console.log([process.env.FACTORY_GATEWAY_KEY_ENV, ...named].filter(Boolean).join(" "));
