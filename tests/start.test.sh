#!/usr/bin/env bash
# factory start (D254) and the key that expires during a mission (D253): a new
# person's empty home, an internal repo that holds the factory and the team's
# folder, and a gateway whose key changes. No model, no network but localhost.
set -euo pipefail
root="$(cd -P "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"; work="$(cd -P "$work" && pwd)"; gw=""
trap '[ -z "$gw" ] || kill "$gw" 2>/dev/null; chmod -R u+w "$work" 2>/dev/null; rm -rf "$work"' EXIT
n=0; bad=0
t() { n=$((n + 1)); printf '  ✓ %s\n' "$1"; }
fail() { bad=$((bad + 1)); printf '  ✗ %s\n%s\n' "$1" "${2:-}" | sed '2,$s/^/      /'; }
export GIT_CONFIG_GLOBAL="$work/gitconfig" GIT_CONFIG_NOSYSTEM=1 FACTORY_NOTIFY=0
printf '[user]\n name = T\n email = t@example.com\n[init]\n defaultBranch = main\n' > "$GIT_CONFIG_GLOBAL"
export HOME="$work/home"; mkdir -p "$HOME"; unset PI_CODING_AGENT_DIR PI_FACTORY_HOME FACTORY_MODE FACTORY_STABLE_REF FACTORY_TEAM_DIR

# --- the gateway: takes the key in $work/key, 401 to any other. $work/open: it
# takes any key. $work/open-list: it lists its models to anyone, and only a call
# to a model needs the key.
printf 'monday' > "$work/key"
cat > "$work/gw.mjs" <<'E'
import http from "node:http"; import fs from "node:fs"; import path from "node:path";
const [keyFile, portFile] = process.argv.slice(2);
const s = http.createServer((q, r) => { const on = (f) => fs.existsSync(path.join(path.dirname(keyFile), f)), ok = on("open") || (on("open-list") && q.url === "/models") || q.headers.authorization === "Bearer " + fs.readFileSync(keyFile, "utf8"); r.statusCode = !ok ? 401 : q.method === "POST" ? 400 : 200; r.end(ok ? '{"data":[]}' : '{"error":"no"}'); });
s.listen(0, "127.0.0.1", () => fs.writeFileSync(portFile, String(s.address().port)));
E
node "$work/gw.mjs" "$work/key" "$work/port" & gw=$!
for _ in $(seq 100); do [ -s "$work/port" ] && break; sleep 0.05; done
port="$(cat "$work/port")"

# --- the internal repo: the factory as a folder, the team's folder beside it
up="$work/up"; mkdir -p "$up/pi-factory" "$up/pi-factory-team/modes"; git -C "$up" init -q
(cd "$root" && git ls-files -z -co --exclude-standard | while IFS= read -r -d '' f; do [ ! -e "$f" ] || printf '%s\0' "$f"; done | tar --null -T - -cf -) | tar -xf - -C "$up/pi-factory"
profile() { node -e '
  const fs = require("fs"), out = {}; for (const f of fs.readdirSync(process.argv[1])) { const m = fs.readFileSync(process.argv[1] + "/" + f, "utf8").match(/^name:\s*(\S+)/m); if (m) out[m[1]] = { model: process.argv[2] }; }
  if (process.argv[3]) delete out[process.argv[3]];
  console.log(JSON.stringify({ agents: out }));' "$root/.pi/agents/factory" "$1" "${2:-}"; }
profile local/m-1 > "$up/pi-factory-team/modes/localuser.json"
profile gate/m-2 > "$up/pi-factory-team/modes/gateway.json"
printf 'FACTORY_MODE=localuser\nFACTORY_STABLE_REF=stable  # what the team runs\n' > "$up/pi-factory-team/start.env"
# The key script: takes a moment, like a login, prints the key, writes it for Pi.
cat > "$up/pi-factory-team/modes/localuser.renew.sh" <<E
sleep 0.3; k="\$(cat "$work/key")"; echo "key is \$k"; echo renewed >> "$work/renewals"
[ ! -e "$work/no-renew" ] || exit 1
mkdir -p "\$HOME/.pi/agent"; printf '%s' "\$k" > "\$HOME/.pi/agent/day-key"
E
git -C "$up" add -A; git -C "$up" commit -qm "factory one"; git -C "$up" branch stable
mkdir -p "$HOME/.pi/agent"
printf '{"providers":{"local":{"baseUrl":"http://127.0.0.1:%s","apiKey":"!cat ~/.pi/agent/day-key"},"gate":{"baseUrl":"http://127.0.0.1:%s","apiKey":"${GATE_KEY}"}}}' "$port" "$port" > "$HOME/.pi/agent/models.json"
git clone -q "$up" "$work/mirror"; f="$work/mirror/pi-factory/scripts/factory/factory.sh"
# Pi, as far as start goes: a list, and install adds to it.
mkdir -p "$work/bin"; : > "$work/pi.list"
printf '#!/usr/bin/env bash\ncase "$1" in list) cat "%s" ;; install) echo "$2" >> "%s" ;; esac\n' "$work/pi.list" "$work/pi.list" > "$work/bin/pi"; chmod +x "$work/bin/pi"
PATH="$work/bin:$PATH"
start() { rc=0; out="$(bash "$f" start "$@" 2>&1 </dev/null)" || rc=$?; }
has() { grep -qF -- "$1" <<<"$out"; }
renewals() { wc -l < "$work/renewals" 2>/dev/null | tr -d ' ' || true; }

# --- the machine
cd "$work"; start --login
[ "$rc" = 0 ] && has 'key: renewed' && has 'ready, mode localuser.' && ! has monday && grep -q 'local/m-1' "$HOME/.pi/agent/settings.json" \
  && t "a new person, one command: the team's mode, its models, a key that works; the key is never shown" || fail "first login" "rc=$rc $out"
[ "$(wc -l < "$work/pi.list" | tr -d ' ')" = 2 ] || fail "pi installs" "$(cat "$work/pi.list")"
[ -z "$(git -C "$work/mirror" status --porcelain)" ] && t "the shared repo stays clean after a start" || fail "mirror dirty" "$(git -C "$work/mirror" status --porcelain)"
[ "$(wc -l < "$work/pi.list" | tr -d ' ')" = 2 ] && grep -q '^npm:pi-subagents@[0-9]' "$work/pi.list" && grep -qxF "$work/mirror/pi-factory" "$work/pi.list" && grep -q factory-worktree-hook "$HOME/.pi/agent/extensions/subagent/config.json" \
  && t "Pi gets the pinned pi-subagents, the factory and its settings, once" || fail "pi" "$(cat "$work/pi.list")"
mv "$work/bin/pi" "$work/pi.off"; rc=0; out="$(FACTORY_PI_BIN="$work/bin/pi" bash "$f" start --login 2>&1)" || rc=$?
[ "$rc" = 1 ] && has 'Pi is not installed' && t "no Pi: it says so first" || fail "no pi" "rc=$rc $out"
mv "$work/pi.off" "$work/bin/pi"
before="$(renewals)"; start --login
[ "$rc" = 0 ] && [ "$(renewals)" = "$before" ] && [ "$(wc -l <<<"$out" | tr -d ' ')" = 1 ] && t "with a good key the next login says one line and renews nothing" || fail "second login" "$out"
printf tuesday > "$work/key"; start --login
[ "$rc" = 0 ] && has 'key: renewed' && t "the key changed overnight: renewed before anyone notices" || fail "new day" "$out"
printf wednesday > "$work/key"; touch "$work/no-renew"; start --login
[ "$rc" = 1 ] && has 'Not ready: the key is refused' && ! has 'ready, mode' && t "a key that can't be renewed: not ready, and it says what to do" || fail "dead key" "rc=$rc $out"
rm "$work/no-renew"
GATE_KEY=wednesday start gateway --login
[ "$rc" = 0 ] && has 'mode gateway' && grep -q 'gate/m-2' "$HOME/.pi/agent/settings.json" && ! grep -q 'local/m-1' "$HOME/.pi/agent/settings.json" \
  && t "the other mode: every agent moves to its models, none keeps the first mode's" || fail "gateway mode" "rc=$rc $out"
for k in '$GATE_KEY' GATE_KEY; do sed -i.bak -E 's/"apiKey":"[^"!]*GATE_KEY[^"]*"/"apiKey":"'"$k"'"/' "$HOME/.pi/agent/models.json"
  GATE_KEY=wednesday start --login; g=$rc; GATE_KEY=old start --login; [ "$g$rc" = 01 ] || fail "key written $k" "$g $rc $out"; done
t "a key's variable is read however Pi's models.json writes it"
GATE_KEY=wednesday start --login; has 'mode gateway' && t "the mode chosen is kept" || fail "mode kept" "$out"
mkdir -p "$HOME/.pi-factory/modes"; profile gate/m-2 factory-reviewer > "$HOME/.pi-factory/modes/half.json"; GATE_KEY=wednesday start half --login
[ "$rc" = 1 ] && has 'names no model for: factory-reviewer' && t "a mode that forgets an agent is refused: it would run on the other mode's quota" || fail "half mode" "rc=$rc $out"
start nope --login; [ "$rc" = 1 ] && has 'there are: gateway half localuser' && t "an unknown mode: the ones that exist" || fail "unknown mode" "$out"
start localuser --login; [ "$rc" = 0 ] || fail "back to localuser" "$out"
kill "$gw"; wait "$gw" 2>/dev/null || true; start --login
[ "$rc" = 1 ] && has 'the gateway does not answer' && ! has 'key is refused' && t "a gateway that is down is not a bad key" || fail "gateway down" "rc=$rc $out"
sed -i.bak 's/listen(0,/listen(Number(process.argv[4]),/' "$work/gw.mjs"; node "$work/gw.mjs" "$work/key" "$work/port" "$port" & gw=$!
for _ in $(seq 100); do node "$root/scripts/factory/key-check.mjs" >/dev/null 2>&1 || [ $? != 3 ] && break; sleep 0.05; done

# --- the version
one="$(git -C "$up" rev-parse stable)"; at() { git -C "$work/mirror" rev-parse HEAD; }
echo 9.9.9 > "$up/pi-factory/.factory/VERSION"; git -C "$up" commit -qam "factory two"; two="$(git -C "$up" rev-parse HEAD)"
start --login; [ "$(at)" = "$one" ] && t "a new version on the main branch changes nothing until it is made stable" || fail "main moved" "$out"
git -C "$up" branch -f stable main; mkdir -p "$HOME/.pi-factory/running"; : > "$HOME/.pi-factory/running/$$"; start --login
[ "$(at)" = "$one" ] && has 'a mission is running' && t "never updated under a running mission" || fail "update while running" "$out"
mv "$HOME/.pi-factory/running/$$" "$HOME/.pi-factory/running/999999"; start --login
[ "$rc" = 0 ] && [ "$(at)" = "$two" ] && has 'Factory 9.9.9 ready' && t "stable moved: updated, a dead mission's mark does not block it" || fail "update" "rc=$rc $out"
git -C "$up" branch -f stable "$one"; start --login; [ "$(at)" = "$one" ] && t "stable moved back: everyone rolls back at the next start" || fail "rollback" "$out"
git -C "$up" branch -f stable main; echo x >> "$work/mirror/pi-factory/README.md"; start --login
[ "$rc" = 0 ] && [ "$(at)" = "$one" ] && has 'local changes' && t "a checkout with local changes is left alone, and still works" || fail "dirty mirror" "$out"
git -C "$work/mirror" checkout -q -- .; mv "$up" "$up.off"; start --login
[ "$rc" = 0 ] && has 'not updated: origin did not answer' && t "the internal repo is down: the current version goes on" || fail "origin down" "rc=$rc $out"
mv "$up.off" "$up"; start --login

# --- the project
mono="$work/mono"; mkdir -p "$mono/projects/api/src" "$mono/projects/api/test"; git -C "$mono" init -q; cd "$mono/projects/api"
printf '{"name":"api","scripts":{"test":"node --test"}}\n' > package.json; echo 'module.exports = (a, b) => a + b;' > src/a.js
printf 'require("node:test")("add", () => require("node:assert").equal(require("../src/a.js")(1, 2), 3));\n' > test/a.test.js
git add -A; git commit -qm init
cd "$mono"; start; [ "$rc" = 1 ] && has 'not a project' && [ -z "$(git status --porcelain)" ] && t "the top of a monorepo is never onboarded" || fail "monorepo top" "rc=$rc $out"
cd projects/api; echo x > notes; start; [ "$rc" = 1 ] && has 'commit or stash' && [ ! -d .factory ] && t "a new project with uncommitted work is not touched" || fail "dirty project" "rc=$rc $out"
rm notes; start --login; [ ! -d .factory ] && t "--login never touches the project it happens to be in" || fail "login onboarded" "$out"
start
[ "$rc" = 0 ] && has 'Open pi here' && [ -z "$(git status --porcelain)" ] && [ "$(git branch --show-current)" = chore/pi-factory-onboard ] && [ "$(git log --oneline main | wc -l | tr -d ' ')" = 1 ] \
  && grep -q '^FACTORY_TEST_CMD="npm test"' .factory/commands.env \
  && t "a new project: set up, its tests found, one commit on a branch, the base untouched" || fail "new project" "rc=$rc $out $(git status --porcelain)"
c="$(git rev-parse HEAD)"; start; [ "$rc" = 0 ] && [ "$(git rev-parse HEAD)" = "$c" ] && ! has 'new to the factory' && t "again: nothing to do" || fail "start twice" "$out"
git clone -q -b chore/pi-factory-onboard "$mono" "$work/mate"; cd "$work/mate/projects/api"; start
[ "$rc" = 0 ] && ! has 'new to the factory' && [ -e scripts/factory/next.sh ] && [ -z "$(git status --porcelain)" ] && t "the next person pulls it: ready, nothing to set up" || fail "teammate" "rc=$rc $out"

# --- the key dies during a mission
cd "$mono/projects/api"; m=.scratch/k; mkdir -p $m
printf '# K\n**Intent:** exploration\n\nDoes it happen?\n' > $m/spec.md; printf '# Issue\n\n````\nit breaks\n````\n' > $m/issue.md; git add -A; git commit -qm k
cat > "$work/agent" <<E
#!/usr/bin/env bash
echo ran >> "$work/ran"; m=$m
[ "\$(cat ~/.pi/agent/day-key)" = "\$(cat "$work/key")" ] || { echo "Error: 401 status code (no body)"; exit 1; }
[ ! -e "$work/own-401" ] || { cat "$work/own-401"; exit 1; }
mkdir -p \$m/probes; echo 'process.exit(0)' > \$m/probes/p.js
printf '# Investigation: k\n\n## Conclusion\n**Cause:** fixed.\n**Class:** already-fixed\n**Probe:** .scratch/k/probes/p.js\n' > \$m/investigation.md; echo '{}'
E
chmod +x "$work/agent"
mission() { : > "$work/ran"; rm -rf $m/investigation.md $m/probes $m/state; rc=0; out="$(FACTORY_RUNNER=fake FACTORY_FAKE_RUNNER="$work/agent" bash scripts/factory/run.sh k --no-preflight 2>&1)" || rc=$?; }
ran() { wc -l < "$work/ran" | tr -d ' '; }
printf thursday > "$work/key"; mission
[ "$rc" = 0 ] && [ "$(ran)" = 2 ] && has 'is renewed: going on' && has 'WAITING: human' && [ ! -e $m/state/PAUSED.md ] && ! has thursday \
  && t "run.sh: the key changed during the mission: renewed, the wave runs again, the mission goes on (D253)" || fail "key rotated" "rc=$rc ran=$(ran) $out"
printf friday > "$work/key"; touch "$work/no-renew"; mission
[ "$rc" = 3 ] && [ "$(ran)" = 1 ] && [ -e $m/state/PAUSED.md ] && has 'the key was refused' && t "run.sh: it can't be renewed: paused, exit 3, one wave paid" || fail "key dead" "rc=$rc ran=$(ran) $out"
rm "$work/no-renew"; start; printf "the project's test printed 401 Unauthorized" > "$work/own-401"; mission
[ "$rc" = 2 ] && [ "$(ran)" = 1 ] && ! has 'key was refused' && t "run.sh: a 401 the project's own code prints, with a good key, is not a key problem" || fail "own 401" "rc=$rc $out"
printf 'the project'"'"'s test printed Invalid API key' > "$work/own-401"; mission
[ "$rc" = 2 ] && [ "$(ran)" = 1 ] && ! has 'key was refused' && t "run.sh: nor is its own \"Invalid API key\", when the gateway takes our key and refuses a made-up one" || fail "own invalid key" "rc=$rc ran=$(ran) $out"
touch "$work/open-list"; mission
[ "$rc" = 2 ] && [ "$(ran)" = 1 ] && ! has 'key was refused' && t "run.sh: the same with a gateway that lists its models to anyone" || fail "own invalid key, open list" "rc=$rc ran=$(ran) $out"
rm "$work/own-401"; printf saturday > "$work/key"; mission
[ "$rc" = 0 ] && [ "$(ran)" = 2 ] && has 'is renewed: going on' && t "run.sh: that gateway refuses our old key: renewed, the mission goes on" || fail "key rotated, open list" "rc=$rc ran=$(ran) $out"
printf sunday > "$work/key"; touch "$work/no-renew"; start --login; rm "$work/no-renew"
[ "$rc" = 1 ] && has 'the key is refused' && t "start: and it says so before a mission" || fail "start, open list" "rc=$rc $out"
start --login; rm "$work/open-list"
printf 'the project'"'"'s test printed Invalid API key' > "$work/own-401"; touch "$work/open"; mission
[ "$(ran)" -gt 1 ] && has 'the key was refused' && t "run.sh: a gateway that takes any key proves nothing: the words count" || fail "open gateway" "rc=$rc ran=$(ran) $out"
rm "$work/open" "$work/own-401"
[ -z "$(ls "$HOME/.pi-factory/running")" ] && t "run.sh leaves no mark when it ends" || fail "marks" "$(ls "$HOME/.pi-factory/running")"
echo; if [ "$bad" = 0 ]; then echo "ALL $n CHECKS PASSED"; else echo "$bad CHECK(S) FAILED, $n passed"; exit 1; fi
