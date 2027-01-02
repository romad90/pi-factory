// Command guard rules (D51). Pure functions, no I/O except existsSync, so
// they are unit-tested (tests/guard.test.mjs) and shared by the Pi extension
// .pi/extensions/factory-guard.ts, which blocks matching tool calls live.
//
// The guard is the first barrier, not the only one: whatever slips through,
// scripts/factory/patch-guard.sh rejects at integration, and CI gates the MR.
//
// check({ tool, input, cwd, home }) → null | { rule, reason }
//
// D101: rules are tested against the command as written, against it
// normalized (quotes and backslashes inside words removed, ${IFS} and
// newlines turned into separators: c''url, "curl" and \curl are curl), and
// against it with git's global options removed (git -c k=v --no-pager push is
// git push). It is a rule-level defence: a command built at run time (a
// variable, base64, a script file) is not seen; what holds without it is the
// scrubbed environment, the push-less remotes and patch-guard at integration.
import { existsSync, readFileSync, statSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { basename, dirname, isAbsolute, join, resolve } from "node:path";

// Command position: start, or after ; & | ( ` $( , then any wrappers.
const CMDPOS = String.raw`(?:^|[;&|(\x60]|\$\()\s*(?:(?:sudo|nohup|exec|time|command|builtin|nice(?:\s+-n\s*\S+)?|timeout\s+\S+|xargs(?:\s+-\S+)*|env(?:\s+-\S+)*|\w+=\S*|(?:ba|z|da|k)?sh\s+-c)\s+)*`;
// The dispatcher in command position: `factory <name>` (or blit, or factory.sh by its
// path) runs scripts/factory/<name>.sh, so a rule on a script's name covers this spelling too.
const DISPATCH = String.raw`${CMDPOS}(?:(?:ba|z|da|k)?sh\s+|\.\s+|source\s+)?(?:-\S+\s+)*["']?(?:[^\s"';&|]*\/)?(?:factory(?:\.sh)?|blit)["']?\s+`;
// Bash commands that are never an agent's to run. Each: [rule, regex, reason].
const BASH_RULES = [
  // Destruction outside the worktree, or of the repo itself
  ["destroy", /\brm\s+(-[a-zA-Z]*[rR][a-zA-Z]*\s+|--recursive\s+)(-[a-zA-Z]+\s+)*(\/|~|\$HOME|\.\.|\*|\.git\b|\/\*)(\s|$|\/)/, "recursive delete of /, ~, .., * or .git"],
  ["destroy", /\b(mkfs|shred|wipefs)\b|\bdd\s+.*\bof=\/dev\//, "disk-level destructive command"],
  ["destroy", /:\(\)\s*\{\s*:\|:&\s*\};:/, "fork bomb"],
  ["destroy", /\bfind\b.*\s-delete\b.*(^|\s)(\/|~)(\s|$)|\bfind\s+(\/|~)\s.*-delete\b/, "find -delete from / or ~"],
  // Privilege
  ["privilege", /(^|[;&|]\s*|\s)(sudo|doas|su)\s/, "privilege escalation"],
  ["privilege", /\bchmod\s+(-R\s+)?[0-7]*777\b|\bchown\s+-R\b/, "permission change on a tree"],
  // Git: history and remotes belong to the human and CI
  ["git", /\bgit\s+push\b/, "git push (the human pushes; CI gates)"],
  ["git", /\bgit\s+(-c\s+)?alias\.|\bgit\s+config\b[^;&|]*\balias\./, "defining a git alias (it can hide any command)"],
  ["git", /--no-verify\b/, "skipping hooks (--no-verify)"],
  ["git", /\bgit\s+(filter-branch|filter-repo|update-ref\s+-d|reflog\s+expire|gc\s+--prune)/, "rewriting or pruning git history"],
  ["git", /\bgit\s+config\s+--(global|system)\b/, "changing global git config"],
  ["git", /\bgit\s+remote\s+(add|set-url|remove|rm)\b/, "changing git remotes"],
  // Production and shared infrastructure
  ["infra", /\b(kubectl|oc)\s+(apply|create|delete|edit|patch|replace|scale|rollout|drain|cordon|exec|port-forward)\b/, "cluster change"],
  ["infra", /\bhelm\s+(install|upgrade|uninstall|delete|rollback)\b/, "helm release change (helm lint/template are fine)"],
  ["infra", /\bterraform\s+(apply|destroy|import|state)\b|\bpulumi\s+(up|destroy)\b/, "infrastructure change"],
  ["infra", /\b(aws|gcloud|az)\s+\S+/, "cloud CLI"],
  ["infra", /\bvault\s+(write|delete|kv\s+(put|delete|destroy))\b/, "secret store change"],
  ["infra", /\bdocker\s+(push|login)\b|\bdocker\s+run\b.*--privileged/, "registry push or privileged container"],
  // Leaving the machine
  ["egress", /\b(curl|wget)\b[^|]*\|\s*(ba|z|da)?sh\b/, "piping a download into a shell"],
  ["egress", /\bcurl\b.*(\s-d\s*@|--data(-binary|-raw)?\s+@|\s-T\s|--upload-file|\s-F\s+\S*=@)/, "uploading a file with curl"],
  ["egress", /\b(scp|sftp|rsync\s+\S*\s+\S*:|nc|ncat|netcat|socat|telnet|ssh)\s/, "remote copy or shell"],
  ["egress", /\/dev\/(tcp|udp)\//, "raw network socket"],
  // Secrets on the machine
  ["secrets", /(~|\$HOME|\/home\/[^/\s]+|\/Users\/[^/\s]+)\/\.(ssh|aws|gnupg|kube|docker|netrc|npmrc|pypirc|config\/gcloud|config\/gh|config\/glab-cli|config\/hub)/, "reading credentials from the home folder"],
  // P37: the forge's token, by the other ways to it: git's credential helpers,
  // the CLI's config folder by its variable, the token file mr.sh documents.
  ["secrets", /\bgit\s+credential(-[\w-]+)?\b(?!\.)/, "asking git's credential helper for a stored password or token"],
  ["secrets", /\$\{?(GH|GLAB)_CONFIG_DIR\b|\.pi-factory\/[^\s;&|]*token/, "reading the forge's token (the CLI's config folder, or the factory's token file)"],
  ["secrets", /(^|[\s"'=:])\/(var\/)?run\/secrets(\/|\s|$)/, "reading secrets mounted into a container (Kubernetes service account token)"],
  ["secrets", /\.pi\/agent\b|(~|\$HOME|\$\{HOME\})\/\.pi(\/|\s|$)|\$\{?PI_CODING_AGENT_DIR\b|\bagent\/(models|auth)\.json\b/, "reaching Pi's agent folder (its auth.json and models.json hold the provider keys)"],
  ["secrets", /(^|[;&|(]\s*)(printenv|env)\s*($|[;&|>)])|\/environ\b|\bproc\/(\d+|self|thread-self)\/|\bsecurity\s+find-(generic|internet)-password\b/, "dumping environment or keychain secrets"],
  ["secrets", new RegExp(`${CMDPOS}(?:\\S*\\/)?ps(?=\\s)[^;&|)]*\\s(?:[a-zA-Z]*e[a-zA-Z]*|-[a-zA-Z]*E[a-zA-Z]*)(?=\\s|$|[;&|)])`), "ps with environments (e, -E): other processes' secrets"],
  ["secrets", /\b(cat|less|more|head|tail|source|\.)(\s[^|;&]*)?[\s/]\.env(\.(?!example\b|sample\b|template\b|factory\b)[a-z]+)?(\s|$)/, "reading a .env file"],
  // Publishing and merging
  ["publish", /\b(npm|pnpm|yarn)\s+publish\b|\btwine\s+upload\b|\bcargo\s+publish\b|\bgem\s+push\b/, "publishing a package"],
  ["publish", /\b(gh|glab)\s+(pr|mr)\s+merge\b|\bgh\s+release\s+create\b|\bglab\s+release\s+create\b/, "merging or releasing"],
  // P37: the forge's CLI is the scripts' (mr.sh opens the PR, next.sh reads its
  // CI, retro.sh its comments), never an agent's, in any role. With the owner
  // logged in, `gh` held a token that could delete repositories, and
  // `gh auth token` printed it. In command position only: `grep gh docs` passes.
  ["forge", new RegExp(`${CMDPOS}(?:\\S*\\/)?(?:gh|glab|hub)(?=\\s|$|[;&|)])`), "the forge's CLI (gh, glab, hub): the factory's scripts open and read pull requests, an agent never does"],
  // P36, D233: a person starts the merge train. Reading the script passes.
  ["publish", new RegExp(`${CMDPOS}(?:(?:ba|z|da|k)?sh\\s+|node\\s+|\\.\\s+|source\\s+)?(?:-\\S+\\s+)*["']?(?:[^\\s"';&|]*\\/)?factory\\/merge\\.(?:sh|mjs)\\b`), "merging pull requests (merge.sh is a person's command)"],
  ["publish", new RegExp(`${DISPATCH}merge(?=[\\s"';&|)]|$)`), "merging pull requests (merge.sh is a person's command)"],
  // The guard itself
  ["guard", /FACTORY_GUARD\s*=/, "changing the guard"],
  // Context repos (D99): read them, never act in them. git there is analysed
  // below (gitCalls): only read-only subcommands pass.
  ["context", /(>>?|\btee\b|\bsed\s+[^;&|]*-i|\b(cp|mv|install|ln|chmod|chown|rm|touch|truncate|patch|rsync)\b)[^;&|]*\.factory\/context\b/, "changing a context repo (read-only: it changes through its own team)"],
  ["context", /\bcontext\.sh\b[^;&|]*\brelease\b/, "giving a context repo write permission back (the human's step)"],
  ["context", new RegExp(`${DISPATCH}context\\b[^;&|]*\\brelease\\b`), "giving a context repo write permission back (the human's step)"],
  // The factory's own folder (D101): agents change it with no tool, bash included.
  ["paths", />>?\s*[^\s;&|]*\.factory(\/|\s|$)|\btee\b[^;&|]*\.factory(\/|\s|$)|\bsed\s+[^;&|]*-i[^;&|]*\.factory(\/|\s|$)|\b(cp|mv|install|ln|rsync)\b[^;&|]*\s[^\s;&|]*\.factory(\/[^\s;&|]*)?\s*($|[;&|)])|\b(chmod|chown|rm|touch|truncate)\b[^;&|]*\.factory(\/|\s|$)|\bdd\b[^;&|]*\bof=[^\s;&|]*\.factory\//, "writing into .factory/ (the factory's configuration and context repos)"],
  // Approvals are the human's (D101): a line counts only with its decisions.tsv
  // row from human.sh, and no agent writes either by hand.
  ["approval", /(>>?|\btee\b|\bsed\s+[^;&|]*-i|\b(cp|mv|install|ln|truncate|rm)\b)[^;&|]*decisions\.tsv\b/, "writing decisions.tsv by hand (human.sh logs decisions)"],
  // Mission records: scripts write them, nobody deletes them (D71)
  // A mission's tmp/ holds working files, not records: deleting there is fine,
  // the folder itself too (E107), unless the path climbs back out (..).
  ["records", /\brm\b[^;&|]*\.scratch\/(?![^\/\s;&|]+\/tmp(?:\/(?![^\s;&|]*\.\.(\/|\s|$))|(?=[\s;&|)'"]|$)))/, "deleting mission files in .scratch/ (they are the record; the scripts change them)"],
  // guide-add-943: after `rm -rf .scratch/tmp` was refused, a worker deleted it
  // with `node -e "require('fs').rmSync('.scratch/tmp', …)"`. Inline code that
  // deletes a path it names under .scratch/ is rm, with the same tmp/ exception.
  ["records", new RegExp(`${CMDPOS}(?:\\S*\\/)?(?:python[\\d.]*|node|nodejs|ruby|perl|php|deno|bun)\\s+(?:-\\S+\\s+)*?(?:-c|-e|-E|--eval|-p|--print)\\s+(?:"[^"]*?|'[^']*?)\\b(?:rmSync|rmdirSync|unlinkSync|rm|rmdir|unlink|rimraf|rmtree|remove)\\s*\\(\\s*["'\x60]?(?:\\.\\/)?\\.scratch\\/(?![^\\/\\s'"\x60]+\\/tmp(?:\\/(?![^\\s'"\x60]*\\.\\.)|["'\x60]))`), "deleting mission files in .scratch/ from inline code (they are the record; the scripts change them)"],
];

// D100: a worker's hands stay off the network. Dependencies are linked into
// its worktree (D65), so it never needs to download, install or reach a
// remote; anything leaving the machine from there is either a mistake or an
// injected instruction. The lead and the human are not concerned.
const LOCAL_CLONE = String.raw`(?:\s+(?:-[qvlsn]+|--(?:quiet|verbose|local|no-local|no-hardlinks|shared|no-checkout|bare|mirror|single-branch|no-single-branch|no-tags|progress|no-progress|sparse)))*\s+(["']?)(?:\.{1,2}|\.{1,2}/[^\s:"'$\x60;&|()<>]*|/[^\s:"'$\x60;&|()<>]*)\1(?:\s+(?!-)[^\s;&|()<>]+)?\s*(?=$|[;&|)]|\d?>)`;
const WORKER_BASH_RULES = [
  // In command position only (D101): grep -rn http src and --url http://… pass.
  ["network", new RegExp(`${CMDPOS}(?:\\S*\\/)?(curl|wget|httpie|http|https|xh|aria2c|lynx|w3m|links)(?=\\s|$|[;&|)])`), "network access from a worker (its dependencies are already linked)"],
  ["network", /\b(npm|pnpm|yarn|bun)\s+(i|install|add|ci|update|upgrade|up|dlx)\b|\bnpx\s+(-y|--yes|-p|--package)\b|\bnpm\s+exec\s+(-y|--yes)\b/, "installing or fetching packages from a worker"],
  ["network", /\b(pip3?|uv\s+pip|poetry|pipx)\s+(install|add)\b|\bpython3?\s+-m\s+pip\s+install\b|\buv\s+(add|sync)\b/, "installing Python packages from a worker"],
  ["network", /\b(cargo|go|gem)\s+(install|get|fetch)\b|\bgo\s+mod\s+download\b/, "fetching packages from a worker"],
  ["network", /\bgit\s+(fetch|pull|ls-remote|submodule|remote\s+update|archive\s+--remote)\b/, "reaching a git remote from a worker"],
  // E102: `git clone . "$T"` copies a local folder; a URL, host:path, file://,
  // an option outside LOCAL_CLONE's list (submodules, --reference, -c, --upload-pack)
  // or anything after the destination is still a remote.
  ["network", new RegExp(String.raw`\bgit\s+clone\b(?!${LOCAL_CLONE})`), "reaching a git remote from a worker"],
  // Inline code only (-c, -e, --eval, -p): a test runner given a URL passes.
  ["network", new RegExp(`${CMDPOS}(?:\\S*\\/)?(python[\\d.]*|node|nodejs|ruby|perl|php|deno|bun)\\s+(?:-\\S+\\s+)*?(?:-c|-e|-E|--eval|-p|--print|-r\\s*\\S*\\s+-e)\\s[^;&|]*?(urllib|requests|http\\.client|httpx|aiohttp|socket|fetch\\s*\\(|https?:\\/\\/|Net::HTTP|LWP|axios|undici|net\\.connect|XMLHttpRequest|WebSocket|curl_)`), "network access through an interpreter from a worker"],
  // A worker never answers for the human (D101).
  ["approval", /\bhuman\.sh\s+(approve|amend|decide|accept-unverified|accept-size)\b/, "a worker running a human gate"],
  ["approval", new RegExp(`${DISPATCH}human\\s+(approve|amend|decide|accept-unverified|accept-size)\\b`), "a worker running a human gate"],
  // D100: the linked dependency folders belong to the main checkout.
  ["deps", /(>>?|\btee\b|\bsed\s+-i|\b(cp|mv|rm|ln|chmod|chown|touch|patch|install|truncate)\b)[^;&|]*(^|[\s/"'])(node_modules|\.venv)\//, "changing the shared dependency folder (it is the main checkout's, linked into the worker)"],
];
const WORKER_WRITE_DEPS = /(^|\/)(node_modules|\.venv)\//;

// A factory worker: a git worktree whose branch pi-subagents created
// (pi-subagents/<ticket>-...). Read from the worktree's .git file and HEAD.
// D101: the benchmark's agents too: FACTORY_ROLE=worker (bench.sh sets it), or
// a worktree under the git common dir's pi-factory/bench/.
function isWorker(cwd) {
  if (process.env.FACTORY_ROLE === "worker") return true;
  if (/\/pi-factory\/bench\//.test(resolve(cwd) + "/")) return true;
  for (let d = resolve(cwd); ; d = dirname(d)) {
    const g = join(d, ".git");
    if (existsSync(g)) {
      try {
        if (!statSync(g).isFile()) return false;
        const m = readFileSync(g, "utf8").match(/^gitdir:\s*(.+)$/m);
        if (!m) return false;
        const gitdir = isAbsolute(m[1].trim()) ? m[1].trim() : resolve(d, m[1].trim());
        return /^ref:\s*refs\/heads\/pi-subagents\//.test(readFileSync(join(gitdir, "HEAD"), "utf8"));
      } catch { return false; }
    }
    if (dirname(d) === d) return false;
  }
}

// D100: the hands hold no secrets. Every bash call in a factory project runs
// with credential-like variables unset, so an injected "print your env" or a
// test that logs process.env finds nothing. The harness keeps its own copy to
// call the model. Names: the gateway key variable, the env vars Pi's
// models.json names as apiKey, and *_TOKEN, *_KEY, *_SECRET, *PASSWORD*,
// *JWT*, *_AUTH*, *CREDENTIAL*, *COOKIE*, SSH_AUTH_SOCK, GIT_ASKPASS,
// SSH_ASKPASS (D101), and any variable whose value is a URL with credentials
// (scheme://user:pass@host). FACTORY_TOOL_ENV_KEEP (space-separated, from the
// harness's own environment only, never a project file) lets a project keep
// one it needs; it can never keep the gateway key or a models.json key.
// A rule-level defence: it removes what a command finds by name, it is not
// proof against an injection that already runs code with the harness's rights.
const SECRET_NAME = /(_TOKEN|_KEY|_SECRET|_SECRETS|_APIKEY|_API_KEY|_PAT|_CREDENTIALS?)$|PASSWORD|PASSWD|JWT|CREDENTIAL|COOKIE|(^|_)AUTH(_|$|ORIZATION)|^SSH_AUTH_SOCK$|^(GIT|SSH|SUDO)_ASKPASS$|^(GITLAB|GITHUB|GH|GL|NPM|AWS|AZURE|GOOGLE|OPENAI|ANTHROPIC|OPENROUTER)_(TOKEN|KEY)/i;
const CRED_URL = /^[a-z][a-z0-9+.-]*:\/\/[^/\s:@]+:[^@\s/]+@/i;
export function secretEnvNames({ env = process.env, modelsJson = null } = {}) {
  const keep = new Set(String(env.FACTORY_TOOL_ENV_KEEP ?? "").split(/\s+/).filter(Boolean));
  const names = new Set();
  const pinned = new Set();                 // never kept, whatever FACTORY_TOOL_ENV_KEEP says
  if (env.FACTORY_GATEWAY_KEY_ENV) pinned.add(env.FACTORY_GATEWAY_KEY_ENV);
  try {
    const providers = (modelsJson ?? {}).providers ?? {};
    for (const p of Object.values(providers)) {
      const k = p && typeof p.apiKey === "string" ? p.apiKey.replace(/^\$\{?|\}$/g, "") : "";
      if (/^[A-Za-z_][A-Za-z0-9_]*$/.test(k) && k in env) pinned.add(k);
    }
  } catch { /* models.json unreadable: the name rules still apply */ }
  for (const [n, v] of Object.entries(env)) if (SECRET_NAME.test(n) || CRED_URL.test(String(v ?? ""))) names.add(n);
  for (const n of keep) names.delete(n);
  for (const n of pinned) names.add(n);
  return [...names].filter((n) => /^[A-Za-z_][A-Za-z0-9_]*$/.test(n)).sort();
}
// The command, with those variables unset first in the same shell.
export function scrubCommand(command, names) {
  if (!names.length) return command;
  return `unset ${names.join(" ")} 2>/dev/null\n${command}`;
}
export function inFactoryProject(cwd) {
  for (let d = resolve(cwd); ; d = dirname(d)) {
    if (existsSync(join(d, ".factory"))) return true;
    if (dirname(d) === d) return false;
  }
}

// D71: in a factory project, agents start only from a workflow file that
// workflow.sh generated: subagent({ workflow: "<WORKFLOW_FILE>", ... }). A
// direct call (agent, tasks, chain, an inline script) is the lead improvising.
const WORKFLOW_FILE = /(^|\/)\.scratch\/.+\.js$/;
const SUBAGENT_ALLOWED = new Set(["workflow", "context", "async", "action", "id", "runId"]);
// pi-subagents 0.87 takes a launch's context as options.context. The only
// options the factory allows are { context: "fresh" }, in either place.
const freshOptions = (o) => o !== null && typeof o === "object" && !Array.isArray(o)
  && Object.keys(o).length === 1 && o.context === "fresh";
const withoutFreshOptions = (i) => {
  if (!("options" in i) || !freshOptions(i.options)) return i;
  const { options: _fresh, ...rest } = i;
  return rest;
};
// D75: the one direct call a factory agent needs: a reviewer dispatching a
// code-review axis to the read-only factory-review-axis agent, fresh.
const AXIS_ALLOWED = new Set(["agent", "task", "context", "async", "cwd"]);
// guide only returns the tool's own reference; its schema tells an agent to call
// it to discover actions, and a reviewer did (E92, D200).
const READ_ACTIONS = new Set(["status", "list", "get", "doctor", "interrupt", "guide"]);
// The reviewer may name its own project as cwd (seen on pi-subagents 0.87), never another.
// output: false (E40) asks for no output file; a path or true would write one.
// label (E99) is the name pi-subagents shows for the run: a string, nothing else.
const isAxisDispatch = (i, cwd = process.cwd()) => i.agent === "factory-review-axis" && typeof i.task === "string"
  && (i.context === undefined || i.context === "fresh") && (i.output === undefined || i.output === false)
  && (i.label === undefined || typeof i.label === "string")
  && Object.keys(i).every((k) => AXIS_ALLOWED.has(k) || k === "output" || k === "label")
  && (i.cwd === undefined || (typeof i.cwd === "string" && projectRoot(resolve(cwd, i.cwd)) === projectRoot(cwd) && resolve(cwd, i.cwd) === projectRoot(cwd)));

// D263: with FACTORY_SANDBOX on, only `factory run` starts Pi in the sandbox
// (sandbox.sh sets factory_in_sandbox). A mission wave started from any other Pi
// would run its agents outside. Read as lib.sh does: commands.env wins. Not
// covered, and said so in the cheat sheet: the light lane and bench runs.
function outsideSandbox(cwd, workflow) {
  if (process.env.factory_in_sandbox || process.env.FACTORY_BENCH === "1" || /(^|\/)\.scratch\/light\/[^/]+\/workflows\/[^/]+$/.test(resolve(cwd, workflow))) return false;
  let v = "";
  try {
    for (const m of readFileSync(join(projectRoot(cwd), ".factory", "commands.env"), "utf8").matchAll(/^\s*(?:export\s+)?FACTORY_SANDBOX=(.*)$/gm))
      v = m[1].replace(/\s*#.*/, "").replace(/["']/g, "").trim();
  } catch { /* no settings file: the environment decides */ }
  return !["", "0", "off"].includes(v || process.env.FACTORY_SANDBOX || "");
}

// Paths no agent writes or edits.
const PROTECTED_WRITE = /^(\.git\/|\.factory\/|scripts\/factory\/|\.pi\/|\.github\/|\.gitlab-ci\.yml$|\.husky\/|\.pre-commit-config\.yaml$|lefthook\.yml$)/;
// Paths no agent reads.
const SECRET_READ = /(^|\/)\.pi\/agent\/(models|auth)\.json$|^\/(var\/)?run\/secrets(\/|$)|(^|\/)\.(ssh|aws|gnupg|kube|netrc|npmrc|pypirc)(\/|$)|(^|\/)\.config\/(gh|glab-cli|hub)(\/|$)|(^|\/)\.pi-factory\/[^/]*token[^/]*$|(^|\/)\.env(\.[a-z]+)?$|(^|\/)id_(rsa|ed25519|ecdsa)(\.pub)?$/;
// Pi's agent folder (D101): ~/.pi/agent, or PI_CODING_AGENT_DIR when set.
export function agentDir(env = process.env) {
  return resolve(env.PI_CODING_AGENT_DIR || join(homedir(), ".pi", "agent"));
}
const SECRET_READ_OK = /(^|\/)\.env\.(example|sample|template|factory)$/;

const TEMP_DIRS = [...new Set([tmpdir(), "/tmp", "/var/tmp"].map((d) => d.replace(/\/+$/, "")))];
const isTemp = (abs) => TEMP_DIRS.some((d) => abs === d || abs.startsWith(d + "/"));

function rel(p, cwd, root = cwd) {      // resolve from the agent's cwd, report from the project root
  const abs = isAbsolute(p) ? p : resolve(cwd, p);
  return abs.startsWith(root + "/") ? abs.slice(root.length + 1) : abs;
}

// The factory project the agent works in: the nearest folder with .factory/
// (a repo root, or a folder of a monorepo, D56); else a plain git repo root.
function projectRoot(cwd) {
  for (let d = resolve(cwd); ; d = dirname(d)) {
    if (existsSync(join(d, ".factory"))) return d;
    if (dirname(d) === d) break;
  }
  return existsSync(join(cwd, ".git")) ? cwd : null;
}

// A worker's worktree has no instrument/ (sparse checkout, D35). From there,
// any route to it (git show, git log -p, another checkout) breaks the wall.
function hidesInstrument(cwd) {
  const root = projectRoot(cwd);
  return !!root && !existsSync(join(root, "instrument"));
}

// --- D101: what a command really says -----------------------------------------

// The command with quoting removed: c''url, "curl", \curl and c$''url are curl;
// ${IFS} is a space; line continuations join; newlines separate commands.
// The first file a command writes by redirection or tee outside .scratch/ and
// the temp folders, or null. File descriptors (2>&1) and /dev/* are not files.
// A heredoc's body is data for the command, not shell: `node <<'JS'` with
// `(x) => x > 1` inside wrote nothing (dry run on pi-subagents 0.87).
// A heredoc fed to a shell (bash, sh, zsh, eval, source, xargs...) is commands,
// not data, so it is kept and checked like the rest.
const SHELL_FED = /^(?:sudo\s+)?(?:\S*\/)?(?:ba|z|da|k|fi)?sh\b|^(?:eval|source|\.|xargs|exec|env\b.*\b(?:ba|z)?sh)\b/;
export function stripHeredocs(cmd) {
  const s = String(cmd ?? "");
  return s.replace(/<<-?\s*(['"]?)([A-Za-z_][A-Za-z0-9_]*)\1([^\n]*)\n[\s\S]*?\n\s*\2(?=\s*(\n|$|[;&|)]))/g, (all, _q, _tag, rest, _end, at) => {
    const before = s.slice(0, at);
    const seg = before.slice(Math.max(before.lastIndexOf("\n"), before.lastIndexOf(";"), before.lastIndexOf("&"), before.lastIndexOf("|"), before.lastIndexOf("(")) + 1).trim();
    return SHELL_FED.test(seg) ? all : `<<''${rest}`;
  });
}

// A redirect target in quotes, or held in a variable set earlier in the same
// command, is still a path: the reviewer's `log=.scratch/m/tmp/t.log; npm test
// > "$log"` was refused as "writing ''". Unquote targets and expand variables the
// command itself assigns (and TMPDIR, mktemp); anything still unknown stays
// refused.
// E39: $PWD is the working folder, and a variable set from another one
// (TMPDIR="$PWD/.scratch/m/tmp") is expanded where it is set.
// E74: mktemp makes its file or folder where its template or -p names
// (`RUN=$(mktemp -d "$TMP/copies/x-XXXXXX")` is under $TMP), else in the temp
// folder. E75: a cd to a variable the command set is a cd to its value
// (`cd "$copy" && npm test > ../../x.log`). Another $(...) stays unknown.
// E80: `run=$(cat .scratch/m/tmp/x-current)` is that file's one line, read
// now, when the file is under the working folder's .scratch/ and only plain
// assignments come before it (a command placed earlier could rewrite the
// file). The value is then judged like any other path.
// E105: `${v#p}`, `${v##p}`, `${v%p}` and `${v%%p}` strip what the glob p
// (only * and ?) matches, when v is known; any other `${...}` stays unknown.
const GLOB_STRIP = /\$\{([A-Za-z_][A-Za-z0-9_]*)(##?|%%?)([^}$`\[\\]*)\}/g;
function strip(value, op, pat) {
  const re = new RegExp(`^${pat.replace(/[.+^${}()|[\]\\]/g, "\\$&").replaceAll("*", "[\\s\\S]*").replaceAll("?", "[\\s\\S]")}$`);
  const n = value.length;
  const cuts = op.length === 1 ? [...Array(n + 1).keys()] : [...Array(n + 1).keys()].reverse();
  for (const i of cuts) {
    if (op[0] === "#" && re.test(value.slice(0, i))) return value.slice(i);
    if (op[0] === "%" && re.test(value.slice(n - i))) return value.slice(0, n - i);
  }
  return value;
}

export function resolveTargets(cmd, cwd = process.cwd(), bind = {}) {
  return resolveWith(cmd, cwd, bind).text;
}

function resolveWith(cmd, cwd, bind) {
  const vars = { TMPDIR: tmpdir(), PWD: cwd, ...bind };
  const sub = (t) => t
    .replace(GLOB_STRIP, (all, n, op, pat) => (Object.hasOwn(vars, n) ? strip(vars[n], op, pat) : all))
    .replace(/\$(?:\{([A-Za-z_][A-Za-z0-9_]*)\}|([A-Za-z_][A-Za-z0-9_]*))/g, (all, a, b) => (Object.hasOwn(vars, a ?? b) ? vars[a ?? b] : all));
  const mktemp = (args) => {
    const words = [...args.matchAll(/"([^"]*)"|'([^']*)'|(\S+)/g)].map((w) => w[1] ?? w[2] ?? w[3]);
    let dir = null, template = null;
    for (let i = 0; i < words.length; i++) {
      const w = words[i];
      if (w === "-p" || w === "--tmpdir") dir = words[++i] ?? null;
      else if (/^--tmpdir=/.test(w)) dir = w.slice(9);
      else if (/^-p./.test(w)) dir = w.slice(2);
      else if (!w.startsWith("-")) template = w;
    }
    if (template && template.includes("/")) return join(dir ? sub(dir) : "", dirname(sub(template)), "mktemp");
    return join(dir ? sub(dir) : tmpdir(), "mktemp");
  };
  const expand = (t) => sub(t.replace(/\$\(mktemp\b([^)]*)\)/g, (all, args) => mktemp(args)));
  const ONLY_ASSIGNMENTS = /^(?:\s*[A-Za-z_][A-Za-z0-9_]*=(?:"[^"`(]*"|'[^']*'|[^\s;&|()`$'"]*)\s*[;\n])*\s*$/;
  const catFile = (arg, before) => {
    const w = arg.trim().match(/^(?:"([^"]*)"|'([^']*)'|([^\s"']+))$/);
    if (!w || !ONLY_ASSIGNMENTS.test(before)) return null;
    const abs = resolve(cwd, sub(w[1] ?? w[2] ?? w[3]));
    if (!abs.startsWith(join(cwd, ".scratch") + "/")) return null;
    try { const v = readFileSync(abs, "utf8").trim(); return /^[^\s$`]+$/.test(v) ? v : null; } catch { return null; }
  };
  for (const m of String(cmd).matchAll(/(?:^|[;&|\n(]|\s)([A-Za-z_][A-Za-z0-9_]*)=(?:"([^"]*)"|'([^']*)'|(\$\(mktemp\b[^()]*\))|\$\(cat\s([^()]*)\)(?=[\s;&|)]|$)|([^\s;&|'"()]+))/g)) {
    const read = m[5] == null ? null : catFile(m[5], String(cmd).slice(0, m.index));
    vars[m[1]] = m[3] ?? read ?? expand(m[2] ?? m[4] ?? (m[5] == null ? m[6] : "$") ?? "");
  }
  const text = String(cmd)
    .replace(/(\d?(?:>>?|>\|)\s*|\btee\s+(?:-a\s+)?|(?:^|[;&|\n(]\s*)(?:cd|pushd)\s+)(["'])([^"'\n]*)\2/g, (all, op, _q, t) => (/\s/.test(t) ? all : op + expand(t)))
    .replace(/(\d?(?:>>?|>\|)\s*|\btee\s+(?:-a\s+)?|(?:^|[;&|\n(]\s*)(?:cd|pushd)\s+)(\$[^\s;&|<>]+)/g, (all, op, t) => op + expand(t));
  return { text, vars, sub };
}

// E105: `for entry in "r1:$a" "r2:$b"; do ... > "${entry#*:}/x"` writes once
// per value. Each loop variable is bound to each of its words in turn, and
// every binding is judged; one write outside .scratch/ in any of them refuses.
// A variable stays unknown (so its writes are refused, as before) when a word
// is a glob, a command substitution, "$@" or holds a variable the command does
// not set, when the loop has no word list, when its name is written anywhere
// else in the command (read, declare, a second loop), or past 64 bindings.
export function resolveTargetsAll(cmd, cwd = process.cwd()) {
  const c = String(cmd);
  const { sub } = resolveWith(c, cwd, {});
  const loops = [];
  for (const m of c.matchAll(/(?:^|[;&|\n(]|\s)for\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s+in\s+([^;\n]*?))?\s*[;\n]\s*do\b/g)) {
    const [, name, list] = m;
    const bare = [...c.matchAll(new RegExp(`(?<![\\w$\\{])${name}(?!\\w)`, "g"))].length;
    if (list == null || bare !== 1) continue;
    const values = [];
    for (const w of list.matchAll(/"([^"]*)"|'([^']*)'|([^\s"']+)/g)) {
      const raw = w[1] ?? w[2] ?? w[3];
      if (/\$\(|`|\$[@*#?!0-9]|\$\{[@*]/.test(raw) || (w[3] != null && /[*?[]/.test(raw))) { values.length = 0; break; }
      const v = w[2] != null ? raw : sub(raw);
      if (/\$/.test(v)) { values.length = 0; break; }
      values.push(v);
    }
    if (values.length) loops.push([name, values]);
  }
  let binds = [{}];
  for (const [name, values] of loops) {
    const next = binds.flatMap((b) => values.map((v) => ({ ...b, [name]: v })));
    if (next.length > 64) { binds = [{}]; break; }
    binds = next;
  }
  return binds.map((b) => resolveWith(c, cwd, b).text);
}

export function strayWrite(n, cwd, root) {
  const allowed = (target, from = cwd) => {
    if (/^&\d|^\/dev\//.test(target)) return true;
    const abs = resolve(from, target.replace(/^~(?=\/)/, homedir()));
    if (abs.startsWith(join(root, ".scratch") + "/")) return true;
    // E60: the validator's raw results (D21, bot-harness.md), git-ignored. A
    // worker never gets here, and the wall keeps it out of instrument/.
    if (abs.startsWith(join(root, "instrument", "results") + "/")) return true;
    if (abs.startsWith(root + "/")) return false;
    return [tmpdir(), "/tmp", "/var/tmp", process.env.TMPDIR].filter(Boolean).some((t) => abs.startsWith(resolve(t) + "/"));
  };
  // E33: a redirect after `cd <dir>` in the same command lands in <dir>. A cd
  // inside parentheses ends with them; a cd to a place the command can't name
  // ($VAR, ~, -) leaves the folder unknown, and the write is judged from cwd.
  let dir = cwd;
  const stack = [];
  for (const seg of n.split(/(\(|\)|&&|\|\||[;\n]|\|)/)) {
    if (seg === "(") { stack.push(dir); continue; }
    if (seg === ")") { dir = stack.length ? stack.pop() : cwd; continue; }
    if (/^(&&|\|\||;|\n|\|)$/.test(seg)) continue;
    const cd = seg.match(/^\s*(?:cd|pushd)(?:\s+(\S+))?\s*$/) || seg.match(/^\s*(?:cd|pushd)\s+(\S+)\s/);
    if (cd) {
      const to = cd[1];
      dir = to && !/[$~`]/.test(to) && to !== "-" && to !== "''" ? resolve(dir ?? cwd, to) : null;
      continue;
    }
    for (const m of seg.matchAll(/(?:^|[^0-9&<>|=])\d?(?:>>?|>\|)\s*([^\s;&|()<>]+)|\btee\s+(?:-a\s+)?([^\s;&|()<>-][^\s;&|()<>]*)/g)) {
      const target = m[1] || m[2];
      if (target && !allowed(target, dir ?? cwd) && (dir === null || !allowed(target, dir))) return target;
    }
  }
  return null;
}

export function normalize(cmd) {
  return String(cmd ?? "")
    .replace(/\\\r?\n/g, " ")
    .replace(/\$(''|"")/g, "")
    .replace(/\$\{IFS\}|\$IFS\b/g, " ")
    .replace(/\\(.)/g, "$1")
    .replace(/["']/g, "")
    .replace(/\r?\n/g, " ; ")
    .replace(/[ \t]+/g, " ")
    .trim();
}

// Each git invocation: its subcommand, arguments and the folders it acts on
// (-C, --git-dir, --work-tree, GIT_DIR=, GIT_WORK_TREE=, or a cd before it in
// the same command), with git's global options skipped: git -c k=v --no-pager
// -C x push is a push.
const GIT_OPT_VALUE = new Set(["-c", "-C", "--git-dir", "--work-tree", "--namespace", "--config-env", "--super-prefix", "--exec-path-value"]);
export function gitCalls(cmd) {
  const calls = [];
  let cdDir = null;
  for (const seg of normalize(cmd).split(/\s*(?:&&|\|\||[;&|()`]|\$\()\s*/)) {
    const t = seg.split(/\s+/).filter(Boolean);
    if (!t.length) continue;
    if (t[0] === "cd" || t[0] === "pushd") { cdDir = t[1] ?? "~"; continue; }
    const envDirs = [];
    for (let i = 0; i < t.length; i++) {
      const m = t[i].match(/^GIT_(?:DIR|WORK_TREE)=(.*)$/);
      if (m) { envDirs.push(m[1]); continue; }
      if (!(t[i] === "git" || t[i].endsWith("/git"))) continue;
      const call = { sub: "", args: [], dirs: [...(cdDir ? [cdDir] : []), ...envDirs], config: [] };
      let j = i + 1;
      for (; j < t.length; j++) {
        const a = t[j];
        if (!a.startsWith("-")) break;
        if (GIT_OPT_VALUE.has(a)) {
          const v = t[++j] ?? "";
          if (a === "-C" || a === "--git-dir" || a === "--work-tree") call.dirs.push(v);
          if (a === "-c" || a === "--config-env") call.config.push(v);
          continue;
        }
        const eq = a.match(/^--(git-dir|work-tree)=(.*)$/);
        if (eq) { call.dirs.push(eq[2]); continue; }
        // any other global flag (--no-pager, -P, --bare, --namespace=x, …)
      }
      call.sub = t[j] ?? "";
      call.args = t.slice(j + 1);
      calls.push(call);
      i = t.length;                          // one git per segment
    }
  }
  return calls;
}

// /proc: only what describes the machine (D101). Everything else there can
// hold another process's environment or memory.
const PROC_OK = new Set(["/proc/cpuinfo", "/proc/meminfo", "/proc/loadavg", "/proc/version", "/proc/stat"]);
function procPath(n) {
  for (const m of n.matchAll(/(^|[^\w])(\/proc(?:\/[^\s;&|)<>]*)?)/g)) {
    const p = m[2].replace(/\/+$/, "") || "/proc";
    if (!PROC_OK.has(p)) return p;
  }
  return null;
}

// Approval lines (D101): only human.sh writes them, with a decisions.tsv row.
const APPROVAL_WORDS = /\b(Contract|Design|Conclusion)\s+approved:(?!\**\s*pending\b)/i;
const APPROVAL_LINE = /^\*\*(Contract|Design|Conclusion) approved:\*\*[ \t]*(?!pending\b)\S.*$/gm;
const approvalLines = (t) => new Set((String(t ?? "").match(APPROVAL_LINE) || []).map((l) => l.trim()));
function newTexts(input) {                 // what a write or an edit puts in the file
  const out = [];
  const walk = (v, key = "") => {
    if (typeof v === "string") { if (/^(content|new|replace|text$)/i.test(key) && !/^old/i.test(key)) out.push(v); }
    else if (Array.isArray(v)) v.forEach((x) => walk(x, key));
    else if (v && typeof v === "object") for (const [k, x] of Object.entries(v)) walk(x, k);
  };
  walk(input);
  return out;
}
function addsApproval(input, abs) {
  const added = new Set(newTexts(input).flatMap((t) => [...approvalLines(t)]));
  if (!added.size) return null;
  let have = new Set();
  try { have = approvalLines(readFileSync(abs, "utf8")); } catch { /* new file */ }
  return [...added].find((l) => !have.has(l)) ?? null;
}

// Read-only git in a context repo (D101).
const READ_ONLY_GIT = new Set(["log", "show", "blame", "diff", "grep", "ls-files", "rev-parse", "cat-file", "describe", "shortlog"]);
const CONTEXT_PATH = /(^|\/)\.factory\/context(\/|$)/;

// What a refused agent is told to do next. In a bench run (FACTORY_BENCH=1)
// nobody answers the supervisor: an agent told to ask waited forever.
export function refusalHint(env = process.env) {
  return env.FACTORY_BENCH === "1"
    ? "Nobody answers in a bench run: don't ask the supervisor. Do the ticket without it, or stop and say in your final answer what blocked you."
    : "If this is really needed, stop and ask the human.";
}

export function check({ tool, input = {}, cwd = process.cwd() }) {
  if (process.env.FACTORY_GUARD === "off") return null;
  if (tool === "contact_supervisor" && process.env.FACTORY_BENCH === "1" && input.reason !== "progress_update") {
    return { rule: "bench", reason: "no supervisor in a bench run: nobody will reply, so don't ask again. Finish the ticket with what the files settle, or stop and say in your final answer what you needed: blocked by the factory guard" };
  }
  // D142: in a factory project the lead waits in an async:false workflow, so a
  // question to the supervisor fails ("Supervisor unavailable") in 5 of 8 retros.
  if (tool === "contact_supervisor" && input.reason !== "progress_update" && projectRoot(cwd)) {
    return { rule: "decision", reason: "nobody answers the supervisor inside a factory workflow: end your final answer with one line `DECISION NEEDED: <the question, with options>` and stop; the lead records it and the rest of the mission runs on: blocked by the factory guard" };
  }
  if (tool === "subagent") {
    if (!projectRoot(cwd)) return null;
    // Read-only actions only: a lead steering or resuming a worker writes it a
    // brief in its own words (D71); interrupt stops one.
    if (input.action !== undefined) {
      return READ_ACTIONS.has(input.action) ? null
        : { rule: "lead", reason: `subagent action "${input.action}": factory agents get their brief from the factory's files (decisions go through /factory-decide); allowed actions: ${[...READ_ACTIONS].join(", ")}: blocked by the factory guard` };
    }
    input = withoutFreshOptions(input);
    const extra = Object.keys(input).filter((k) => !SUBAGENT_ALLOWED.has(k));
    if (typeof input.workflow === "string" && WORKFLOW_FILE.test(input.workflow) && !extra.length && input.async !== true)
      return !outsideSandbox(cwd, input.workflow) ? null
        : { rule: "sandbox", reason: "FACTORY_SANDBOX is on, and this Pi runs outside the sandbox, so its agents would too. Stop, and tell the human to run the mission from a terminal: factory run <mission>: blocked by the factory guard" };
    if (isAxisDispatch(input, cwd)) return null;
    return { rule: "lead", reason: `factory agents start only from a generated workflow file: subagent({ workflow: "<the WORKFLOW_FILE path workflow.sh printed>", options: { context: "fresh" }, async: false })${extra.length ? `, without ${extra.join(", ")}` : ""}: blocked by the factory guard` };
  }
  if (tool === "bash") {
    const raw = String(input.command ?? "");
    // Rules read one command per line: a heredoc's data (unless a shell runs
    // it) and a line break no longer join two commands into one match.
    const lines = stripHeredocs(raw).replace(/\\\r?\n/g, " ").replace(/\r?\n/g, " ; ");
    const n = normalize(lines);
    const calls = gitCalls(raw);
    const variants = [lines, n, calls.map((c) => ["git", c.sub, ...c.args].join(" ")).join(" ; ")];
    const blocked = (rule, reason) => ({ rule, reason: `${reason}: blocked by the factory guard` });
    const first = (rules) => {
      for (const [rule, re, reason] of rules) if (variants.some((v) => re.test(v))) return blocked(rule, reason);
      return null;
    };
    const proc = procPath(n);
    if (proc) return blocked("secrets", `${proc}: /proc beyond cpuinfo, meminfo, loadavg, version and stat can expose process environments`);
    const ad = agentDir();
    const esc = (x) => x.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const under = (d) => new RegExp(`(^|[^\\w.-])${esc(d)}(\\/|\\s|$|[;&|)])`).test(n);
    if ((process.env.PI_CODING_AGENT_DIR && under(ad)) || under(join(homedir(), ".pi"))) {
      return blocked("secrets", "reaching Pi's agent folder (its auth.json and models.json hold the provider keys)");
    }
    if (APPROVAL_WORDS.test(n) && !/^\s*(grep|egrep|fgrep|rg|git\s+grep)\b/.test(n)) {
      return blocked("approval", "writing an approval line (the human approves with /factory-approve, which logs it in decisions.tsv)");
    }
    const hit = first(BASH_RULES);
    if (hit) return hit;
    // Context repos: read-only git only, wherever the call points (D99, D101).
    const cwdInCtx = CONTEXT_PATH.test(resolve(cwd));
    for (const c of calls) {
      if (!(cwdInCtx || c.dirs.some((d) => /\.factory\/context\b/.test(d)))) continue;
      if (!READ_ONLY_GIT.has(c.sub) || c.args.some((a) => /^(--output|-O|--open-files-in-pager)/.test(a))) {
        return blocked("context", `git ${c.sub || ""} in a context repo (read-only: log, show, blame, diff, grep, ls-files, rev-parse, cat-file, describe, shortlog; it changes through its own team)`.replace("git  ", "git "));
      }
    }
    if (isWorker(cwd)) {
      const w = first(WORKER_BASH_RULES);
      if (w) return w;
    } else {
      // P25 (2): the lead and the judges write files only under .scratch/ (or
      // a temp folder). A judge that saved `git diff > diff.txt` at a project's
      // root dirtied the tree and blocked the next ticket's worktree.
      const root = projectRoot(cwd);
      if (root) {
        let out = null;
        for (const t of resolveTargetsAll(stripHeredocs(raw), cwd)) if ((out = strayWrite(t.replace(/'[^']*'|"[^"]*"/g, "''"), cwd, root))) break;
        if (out) return blocked("scratch", `writing ${out} outside .scratch/ (working files go under .scratch/<mission>/tmp/; the factory's scripts write the rest)`);
      }
    }
    if (hidesInstrument(cwd) && variants.some((v) => /\binstrument\//.test(v))) {
      return { rule: "wall", reason: "the instrument is hidden from workers (D21): blocked by the factory guard" };
    }
    return null;
  }
  const path = input.path ?? input.file_path ?? input.filePath;
  if (!path) return null;
  const r = rel(String(path), resolve(cwd), projectRoot(cwd) ?? resolve(cwd));
  const abs = isAbsolute(String(path)) ? String(path) : resolve(cwd, String(path));
  // Pi's provider keys (D101): auth.json and models.json in its agent folder.
  if ((abs.startsWith(agentDir() + "/") || abs === agentDir()) && /^(auth|models)\.json$/.test(basename(abs))) {
    return { rule: "secrets", reason: `${abs} holds Pi's provider keys: blocked by the factory guard` };
  }
  if ((tool === "write" || tool === "edit") && /(^|\/)decisions\.tsv$/.test(r)) {
    return { rule: "approval", reason: `${r} is the human's decision log (human.sh writes it): blocked by the factory guard` };
  }
  if (tool === "write" || tool === "edit") {
    const line = addsApproval(input, abs);
    if (line) return { rule: "approval", reason: `"${line}" is the human's to write (/factory-approve logs it in decisions.tsv): blocked by the factory guard` };
  }
  if ((tool === "write" || tool === "edit") && /^\.factory\/context\//.test(r)) {
    return { rule: "context", reason: `${r} is in a context repo: read-only, it changes through its own team (D99): blocked by the factory guard` };
  }
  if ((tool === "write" || tool === "edit") && isWorker(cwd) && WORKER_WRITE_DEPS.test(r)) {
    return { rule: "deps", reason: `${r} is in the shared dependency folder (the main checkout's, linked into the worker): blocked by the factory guard` };
  }
  if ((tool === "write" || tool === "edit") && PROTECTED_WRITE.test(r)) {
    return { rule: "paths", reason: `${r} belongs to the factory, CI or hooks: blocked by the factory guard` };
  }
  // D99: a mission changes one project. Inside a factory project, nothing is
  // written outside it (a sibling repo, a sibling project of a monorepo, $HOME).
  // The temp folder stays writable: scratch files (a PR body, a plan) are not a change.
  if ((tool === "write" || tool === "edit") && isAbsolute(r) && projectRoot(cwd) && !isTemp(r)) {
    return { rule: "outside", reason: `${r} is outside the project ${projectRoot(cwd)}: a mission changes one repo (D99): blocked by the factory guard` };
  }
  if (SECRET_READ.test(r) && !SECRET_READ_OK.test(r)) {
    return { rule: "secrets", reason: `${r} holds credentials: blocked by the factory guard` };
  }
  if (hidesInstrument(cwd) && /^instrument\//.test(r)) {
    return { rule: "wall", reason: "the instrument is hidden from workers (D21): blocked by the factory guard" };
  }
  return null;
}
