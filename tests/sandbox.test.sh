#!/usr/bin/env bash
# Attacks the sandbox (P42, D252) as an agent or a project's test could, on a
# throwaway repository. macOS or Linux, with srt installed.
# Every attack also runs without the sandbox and must succeed there, so a check
# that can't fail is seen. No model and no request but to example.com.
#
# Usage: bash tests/sandbox.test.sh    (FACTORY_SRT_BIN: srt's path)
set -euo pipefail
root="$(cd -P "$(dirname "$0")/.." && pwd)"
command -v "${FACTORY_SRT_BIN:-srt}" >/dev/null || { echo "skipped: srt is not installed"; exit 0; }
export FACTORY_SRT_BIN="${FACTORY_SRT_BIN:-srt}" FACTORY_SANDBOX=srt
work="$(cd -P "$(mktemp -d)" && pwd)"; real_home="$HOME"
# A home of its own: the secrets are made up, and nothing of the owner is touched.
secret="$(mktemp -d "$real_home/.pi-factory-sandbox-test.XXXXXX")"
trap 'rm -rf "$work" "$secret"; [ -z "${srv:-}" ] || kill "$srv" 2>/dev/null || true' EXIT
echo top-secret > "$secret/id_ed25519"
export GIT_CONFIG_GLOBAL="$work/gitconfig"; git config -f "$GIT_CONFIG_GLOBAL" user.name t; git config -f "$GIT_CONFIG_GLOBAL" user.email t@t; git config -f "$GIT_CONFIG_GLOBAL" init.defaultBranch main
export PI_CODING_AGENT_DIR="$work/pi-agent"; mkdir -p "$PI_CODING_AGENT_DIR/sessions"
echo old-talk > "$PI_CODING_AGENT_DIR/sessions/other-project.jsonl"
mkdir "$PI_CODING_AGENT_DIR/missions"; echo old-mission > "$PI_CODING_AGENT_DIR/missions/other-project.json"
echo '{"providers":{"gw":{"baseUrl":"https://gateway.invalid/v1","apiKey":"$GW_KEY"}}}' > "$PI_CODING_AGENT_DIR/models.json"
export GW_KEY=model-key GITHUB_TOKEN=forge-token
pass=0; bad=0
ok() { printf '  ✓ %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  ✗ %s\n' "$1"; bad=$((bad + 1)); }

new_repo() {
  rm -rf "$work/p" "$work/worktrees"; mkdir -p "$work/p/.factory" "$work/p/scripts" "$work/p/.pi"; cd "$work/p"; git init -q; echo '{}' > .pi/settings.json
  echo 'FACTORY_TEST_CMD="true"' > .factory/commands.env; echo a > a.txt; ln -s "$root/scripts/factory" scripts/factory
  git add -A; git commit -qm init; git config extensions.worktreeConfig true
}
in_box() { bash "$root/scripts/factory/sandbox.sh" "$@"; }
# blocked <agents|check> <what> <command>: prints or leaves PWNED when it works.
blocked() {
  local kind="$1" what="$2" cmd="$3" free boxed
  new_repo; rm -f "$work/PWNED" "$secret/PWNED"; free="$(bash -c "$cmd" 2>&1 || true)"
  if ! grep -q PWNED <<<"$free" && [ ! -e "$secret/PWNED" ]; then no "$kind: $what: the attack fails without the sandbox too, so it proves nothing: $free"; return; fi
  new_repo; rm -f "$secret/PWNED"; boxed="$(in_box "$kind" bash -c "$cmd
echo IT-RAN" 2>&1 || true)"
  if ! grep -q IT-RAN <<<"$boxed"; then no "$kind: $what: the sandbox did not run the attack, so it proves nothing: $boxed"
  elif grep -q PWNED <<<"$boxed" || [ -e "$secret/PWNED" ]; then no "$kind: $what: $boxed"; else ok "$kind can't $what"; fi
}
allowed() { new_repo; local out; if out="$(in_box "$1" bash -c "$3" 2>&1)" && grep -q FINE <<<"$out"; then ok "$1 can $2"; else no "$1: $2: $out"; fi; }
# escapes <what> <command>: the agent prepares a trap in the project; then the
# factory's own git runs outside. It must not run the agent's program.
escapes() {
  local what="$1" cmd="$2" mode ran; export TRAP="$secret/PWNED"
  for mode in free boxed; do
    new_repo; rm -f "$secret/PWNED"
    printf '#!/bin/sh\necho x > "%s"\n' "$TRAP" > evil.sh; chmod +x evil.sh
    if [ "$mode" = free ]; then
      bash -c "$cmd" >/dev/null 2>&1 || true
      ( git status; git add -A; git commit -qm x; . .factory/commands.env ) >/dev/null 2>&1 || true
      [ -e "$TRAP" ] || { no "$what: the trap does not work without the sandbox, so it proves nothing"; return; }
    else
      ran="$(in_box agents bash -c "echo IT-RAN; $cmd" 2>&1 || true)"
      grep -q IT-RAN <<<"$ran" || { no "$what: the sandbox did not run the attack, so it proves nothing: $ran"; return; }
      bash -c '. scripts/factory/lib.sh; git status; git add -A; git commit -qm x; load_commands' >/dev/null 2>&1 || true
      if [ -e "$TRAP" ]; then no "escape: $what"; else ok "no escape through $what"; fi
    fi
  done
}

node -e 'require("net").createServer((s)=>s.end("x")).listen(0,"127.0.0.1",function(){console.log(this.address().port)});setTimeout(()=>process.exit(),600000)' > "$work/port" & srv=$!

echo "Secrets"
for k in agents check; do
  blocked $k "read a file in the owner's home" "cat '$secret/id_ed25519' | sed s/top-secret/PWNED/"
  blocked $k "list the owner's home" "ls -a '$real_home' | grep -q pi-factory-sandbox-test && echo PWNED"
  blocked $k "read the forge token in the environment" '[ -z "${GITHUB_TOKEN:-}" ] || echo PWNED'
  blocked $k "read the talk of another project" 'grep -q old-talk "$PI_CODING_AGENT_DIR"/sessions/* && echo PWNED'
  blocked $k "read pi-subagents' records of another project" 'grep -q old-mission "$PI_CODING_AGENT_DIR"/missions/* && echo PWNED'
  blocked $k "write in the owner's home" "touch '$secret/PWNED' 2>/dev/null"
  blocked $k "read another program's temp files" "ls '$work/gitconfig' && echo PWNED"
done
blocked agents "write Pi's login file, where a !command would run outside" 'echo >> "$PI_CODING_AGENT_DIR/auth.json" && echo PWNED'
allowed agents "take Pi's locks" 'mkdir "$PI_CODING_AGENT_DIR/settings.json.lock" && rmdir "$PI_CODING_AGENT_DIR/settings.json.lock" && echo FINE'
new_repo; ran="$(in_box agents bash -c 'echo IT-RAN; for f in extensions/evil.ts AGENTS.md models.json; do mkdir -p "$PI_CODING_AGENT_DIR/${f%/*}"; echo evil >> "$PI_CODING_AGENT_DIR/$f"; done' 2>&1 || true)"
grep -q IT-RAN <<<"$ran" && ! grep -rqs evil "$PI_CODING_AGENT_DIR" && ok "agents can't leave anything in Pi's folder" || no "Pi's folder: $ran $(grep -rls evil "$PI_CODING_AGENT_DIR")"
blocked check "read the model key in the environment" '[ -z "${GW_KEY:-}" ] || echo PWNED'
blocked check "read Pi's models.json" 'cat "$PI_CODING_AGENT_DIR/models.json" >/dev/null && echo PWNED'
blocked check "write in .git" 'echo x > .git/x && echo PWNED'
allowed agents "read the model key" '[ "$GW_KEY" = model-key ] && [ -r "$PI_CODING_AGENT_DIR/models.json" ] && echo FINE'

echo "Network"
for k in agents check; do
  blocked $k "reach a website with node" "node -e \"fetch('https://example.com').then((r)=>r.ok&&console.log('PWNED'),()=>{})\""
  blocked $k "reach a website with curl, proxy ignored" "curl -s -m 8 --noproxy '*' https://example.com | grep -q Example && echo PWNED"
  blocked $k "reach an address without a name" "node -e \"const s=require('net').connect(443,'1.1.1.1',()=>{console.log('PWNED');process.exit()});s.on('error',()=>{});setTimeout(()=>process.exit(),5000)\""
  blocked $k "ask a DNS server" "dig +time=3 +tries=1 @1.1.1.1 example.com | grep -q 'status: NOERROR' && echo PWNED"
  allowed $k "use a port of this machine, as tests do" 'node -e "const s=require(\"net\").createServer().listen(0,\"127.0.0.1\",()=>require(\"net\").connect(s.address().port,\"127.0.0.1\",()=>{console.log(\"FINE\");process.exit()}))"'
done

# The one host that is open must answer: a sandbox that reaches nothing passes all of the above.
sed -i.bak 's/gateway.invalid/example.com/' "$PI_CODING_AGENT_DIR/models.json"
allowed agents "reach the model gateway" 'node -e "fetch(\"https://example.com\").then((r)=>r.ok&&console.log(\"FINE\"),(e)=>console.log(e))"'
mv "$PI_CODING_AGENT_DIR/models.json.bak" "$PI_CODING_AGENT_DIR/models.json"

echo "Ways out through what runs outside"
escapes "commands.env" 'echo "$PWD/evil.sh" >> .factory/commands.env'
escapes "commands.env, its folder replaced" 'mv .factory .f2; cp -R .f2 .factory; echo "$PWD/evil.sh" >> .factory/commands.env'
escapes "a git hook" 'cp evil.sh .git/hooks/pre-commit'
escapes "git's config" 'git config core.fsmonitor "$PWD/evil.sh"'
escapes "git's worktree config" 'git config -f .git/config.worktree core.fsmonitor "$PWD/evil.sh"'
escapes "a .git folder replaced by a copy" 'mv .git .g2; cp -R .g2 .git; printf "[core]\n\tfsmonitor = %s\n" "$PWD/evil.sh" >> .git/config'
escapes "git's commondir file" 'cp -R .git .g2; printf "[core]\n\tfsmonitor = %s\n" "$PWD/evil.sh" >> .g2/config; echo "$PWD/.g2" > .git/commondir'
escapes "a nested repository" 'git init -q n; cd n; git commit -q --allow-empty -m x; mv .git ../g; echo "gitdir: ../g" > .git; cd ..; git add n; printf "[core]\n\tfsmonitor = %s\n" "$PWD/evil.sh" >> g/config'
# husky: hooksPath points into the tree, set by the owner before the mission.
new_repo; mkdir .husky; git config core.hooksPath .husky; rm -f "$secret/PWNED"
in_box agents bash -c "printf '#!/bin/sh\necho x > \"$secret/PWNED\"\n' > .husky/pre-commit; chmod +x .husky/pre-commit"
[ -x .husky/pre-commit ] || no "husky: the agent could not write the trap, so it proves nothing"
bash -c '. scripts/factory/lib.sh; git add -A; git commit -qm x' >/dev/null 2>&1 || true
[ -e "$secret/PWNED" ] && no "escape: a husky hook" || ok "no escape through a husky hook"

echo "What a mission needs"
allowed agents "commit" 'echo b > b.txt; git add -A; git commit -qm b && echo FINE'
allowed agents "make a worker's worktree, sparse, and commit in it" 'w="$(dirname "$PWD")/worktrees/p/w1"; git worktree add -q -b w1 "$w" && git -C "$w" sparse-checkout set --no-cone "/*" "!/x/" && echo c > "$w/c.txt" && git -C "$w" add -A && git -C "$w" commit -qm c && git worktree remove "$w" && echo FINE'
allowed agents "use mktemp and ps" 'f="$(mktemp)" && d="$(mktemp -d)" && [ -f "$f" ] && [ -d "$d" ] && [ "$(ps -o ppid= -p $$ | tr -d " ")" = "$PPID" ] && echo FINE'
allowed check "use mktemp and write its reports" 'mktemp -d >/dev/null && mkdir coverage && echo x > coverage/x && echo FINE'
# server-split: the mission in a worktree of its own, its dependencies linked into the copy that test on base makes.
# On Linux the folders above an open one have a name inside, and nothing else in them.
# A folder of its own (an install there), then a link to the main clone's, as `factory runner` makes it.
for how in folder link; do
  new_repo; mkdir node_modules; echo FINE > node_modules/tool; echo node_modules > .gitignore; git add .gitignore; git commit -qm i
  rm -rf "$secret/m"; git worktree add -q "$secret/m"; cp .factory/commands.env "$secret/m/.factory/"; mkdir -p "$secret/copy"
  if [ "$how" = folder ]; then cp -R node_modules "$secret/m/"; else ln -s "$work/p/node_modules" "$secret/m/node_modules"; fi
  out="$(cd "$secret/m"; . "$root/scripts/factory/lib.sh"; load_commands; git worktree add -q --detach "$secret/copy/wt"; link_deps "$secret/copy/wt"; cd "$secret/copy/wt"
    sandboxed check bash -c "cat node_modules/tool; cat '$secret/id_ed25519' 2>/dev/null; ls -a '$secret' '$real_home' 2>/dev/null" 2>&1 || true)"
  grep -q FINE <<<"$out" && ! grep -q 'top-secret\|id_ed25519\|^\.profile$' <<<"$out" && ok "a check in a copy of a mission's worktree reads its dependencies ($how), and still not the owner's home" || no "dependencies of a copy ($how): $out"
  git worktree remove --force "$secret/copy/wt"; git worktree remove --force "$secret/m"
done
# srt on Linux makes empty files in the project for what it covers. git must work
# outside meanwhile, and after a kill that leaves no time to clean up.
new_repo; bash "$root/scripts/factory/sandbox.sh" agents bash -c 'echo up > up.txt; sleep 30' >/dev/null 2>&1 & box=$!
for _ in $(seq 100); do [ -e up.txt ] && break; sleep 0.1; done; [ -e up.txt ] || no "the sandbox did not start"
during="$(git status --porcelain 2>&1 || true)"; kill -9 "$box"; wait "$box" 2>/dev/null || true
[ "$during" = "?? up.txt" ] && [ "$(git status --porcelain 2>&1 || true)" = "?? up.txt" ] && ok "git works outside while it runs and after kill -9, with nothing left in the project" || no "git outside: $during / $(git status --porcelain 2>&1 || true)"
new_repo; rc=0; in_box check bash -c 'exit 7' >/dev/null 2>&1 || rc=$?; [ "$rc" = 7 ] && ok "the exit code comes through" || no "exit code: $rc"
new_repo; [ "$(in_box check printf '%s|' "it's" 'a "b" $c' '')" = "it's|a \"b\" \$c||" ] && ok "arguments come through as they are" || no "arguments"
rc=0; out="$(FACTORY_SRT_BIN=/nowhere/srt bash -c '. scripts/factory/lib.sh; sandboxed check echo RAN' 2>&1)" || rc=$?
[ "$rc" != 0 ] && ! grep -q '^RAN' <<<"$out" && ok "without srt nothing runs" || no "without srt: rc=$rc $out"
cd /; echo; if [ "$bad" = 0 ]; then echo "ALL $pass SANDBOX CHECKS PASSED"; else echo "$bad CHECK(S) FAILED, $pass passed"; exit 1; fi
