// Writes srt's settings for sandbox.sh (P42, D252), and prints the names of the
// environment variables that hold Pi's model keys: the agents keep them, a check loses them.
// usage: sandbox-policy.mjs <kind> <file> <top> <gitdir> <common> <worktrees> <tmp> <package> <cwd> [deps]
//   deps: the checkout that <top>'s dependency links lead to, when <top> is a temporary copy of it
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const [kind, file, top, gitdir, common, worktrees, tmp, pkg, cwd, deps] = process.argv.slice(2);
const agents = kind === "agents", linux = process.platform === "linux";
const home = os.homedir(), real = (p) => { try { return fs.realpathSync(p); } catch { return p; } };
const agentDir = real(process.env.PI_CODING_AGENT_DIR || path.join(home, ".pi/agent"));
const stop = (why) => { console.log(why); process.exit(1); };

// Where the models are: the hosts in Pi's models.json and the project's gateway.
let providers = [];
try { providers = Object.values(JSON.parse(fs.readFileSync(path.join(agentDir, "models.json"), "utf8")).providers || {}); } catch {}
const hosts = [...new Set([process.env.FACTORY_GATEWAY_URL, ...providers.map((p) => p.baseUrl)].filter(Boolean)
  .map((u) => { try { return new URL(u).hostname; } catch { return ""; } }).filter(Boolean))];
if (agents && !hosts.length) stop(`no model gateway: set FACTORY_GATEWAY_URL, or a baseUrl in ${agentDir}/models.json`);

// On Linux the sandbox has a localhost of its own: a gateway on this machine is out of reach.
const here = linux && agents && hosts.find((h) => /^(localhost|127\..*|\[::1\])$/.test(h));
if (here) stop(`the model gateway is on this machine (${here}), which the sandbox can't reach on Linux`);

// Tools that live in the home folder (nvm's node, Pi): readable, never writable.
const tools = [];
for (const dir of (process.env.PATH || "").split(":")) {
  if (!dir.startsWith(home + "/")) continue;
  for (const name of agents ? ["node", "npm", "pi"] : ["node", "npm"]) {
    const p = path.join(dir, name);
    if (!fs.existsSync(p)) continue;
    tools.push(p, real(p));
    // …/versions/node/v24/bin/node → that version's folder; never ~, ~/.local or Pi's folder as a whole.
    const prefix = path.dirname(path.dirname(real(p)));
    if (prefix.startsWith(home + "/") && prefix !== path.join(home, ".local") && prefix !== agentDir) tools.push(prefix);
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

// What is closed to reading: everyone's homes, other disks, other programs' temp files.
const homes = path.dirname(home) === "/" ? home : path.dirname(home);       // root's home is /root
const closed = linux ? [homes, "/tmp", "/var/tmp", "/mnt", "/media", "/run/user"].filter((d) => fs.existsSync(d))
  : [homes, "/Volumes", "/private/tmp", "/private/var/folders"];

// On Linux a path under a closed folder is closed with it, and naming it again
// stops the sandbox: it can't make the missing file it wants to cover.
const under = (p) => trusted.some((t) => p !== t && p.startsWith(t + "/"));
const noWrite = linux ? trusted.filter((p) => !under(p) && p !== path.join(common, "gitdir")) : trusted;

// Pi makes its locks (settings.json.lock) in its own folder. On macOS a pattern
// allows them. Linux takes no pattern, but there a closed folder is an empty one
// of the run's own, gone when it ends: close Pi's, and show what is in it.
const others = ["sessions", "missions"];
const piWrites = path.join(agentDir, "pi-subagents");
if (linux && agents) fs.mkdirSync(piWrites, { recursive: true });
const piReads = !linux ? [agentDir]
  : fs.existsSync(agentDir) ? fs.readdirSync(agentDir).filter((f) => !others.includes(f) && !f.endsWith(".lock")).map((f) => path.join(agentDir, f)) : [];
const piClosed = linux ? [agentDir] : others.map((f) => path.join(agentDir, f));

const settings = {
  network: { allowedDomains: agents ? hosts : [], deniedDomains: [], allowLocalBinding: true, allowUnixSockets: [path.join(tmp, kind)] },
  filesystem: {
    denyRead: [...closed, ...(agents ? piClosed : [])],
    allowRead: [top, main, ...(deps ? [deps] : []), common, pkg, ...tools, path.join(tmp, kind), ...(linux ? [path.join(tmp, "srt")] : []), ...(agents ? [worktrees, ...piReads] : [])],
    allowWrite: [top, path.join(tmp, kind), ...(agents ? [common, worktrees, piWrites, ...(linux ? [] : [path.join(agentDir, "*.lock")])] : [])],
    denyWrite: [...noWrite, "/private/tmp/claude", "/tmp/claude", ...(agents ? [] : [common, gitdir])],
  },
};
fs.writeFileSync(`${file}.${process.pid}`, JSON.stringify(settings, null, 2));
fs.renameSync(`${file}.${process.pid}`, file);

const named = providers.map((p) => /^\$\{?([A-Za-z_]\w*)\}?$|^([A-Z][A-Z0-9_]*)$/.exec(p.apiKey || "")).map((m) => m?.[1] || m?.[2]);
console.log([process.env.FACTORY_GATEWAY_KEY_ENV, ...named].filter(Boolean).join(" "));
