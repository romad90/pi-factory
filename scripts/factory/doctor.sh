#!/usr/bin/env bash
# Local health check for the factory on this machine (run from the repo root).
# CI covers the repo itself (skills pin, models, gates); this covers the laptop.
#
# Usage: scripts/factory/doctor.sh            full check (after install, model changes)
#        scripts/factory/doctor.sh --quick [mission] [--lead]   (--lead: asked by /factory, D263)
#                                             pre-flight before every /factory run (D46);
#                                             with a mission, also its name and branch (D67)
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
want_pkg="pi-subagents@0.90.0"
want_pi="1.11.0"   # the oldest Pi whose file tools read a path as the guard does (D242)
fail=0
ok()  { printf '  ✓ %s\n' "$*"; }
bad() { printf '  ✗ %s\n' "$*"; fail=1; }

cache_warnings() {
  local root; root="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/pi-factory/archive"
  [ -d "$root" ] && node "$here/cache.mjs" --warn "$root" 2>/dev/null | sed 's/^/  ! /'
  return 0
}

# B8: every prompt the docs name exists, and pi was started after the prompts
# changed (pi reads them at start): /factory-deps was documented and unknown.
prompts_check() {
  local pkg pd out
  pkg="$(cd -P "$here/../.." && pwd)"
  if [ -d .pi/prompts ]; then pd=.pi/prompts; else pd="$pkg/.pi/prompts"; fi
  out="$(node "$here/prompts-check.mjs" "$pkg" "$pd" 2>/dev/null)"
  while IFS=$'\t' read -r kind a b c; do
    case "$kind" in
      missing) bad "$b names $a, and $pd has no ${a#/}.md: the command is unknown to pi" ;;
      stale) printf '  ! %s changed at %s, after this pi started (%s): restart pi so it loads the prompts\n' "$pd/$a" "$b" "$c" ;;
    esac
  done <<<"$out"
  grep -q '^missing' <<<"$out" || ok "every prompt the docs name is in $pd"
}

# Pre-flight: everything that made a wave fail for avoidable reasons in
# mission 1 (network down, no tests configured, dirty tree, broken models),
# caught before any request is spent.
if [ "${1:-}" = "--quick" ]; then
  # shellcheck source=lib.sh
  . "$here/lib.sh"
  echo "Pre-flight"
  # D252: the first command in it, before any request is spent.
  if sandbox_on; then
    if out="$(sandboxed agents true 2>&1)"; then
      v="$("${FACTORY_SRT_BIN:-srt}" --version 2>/dev/null || true)"
      # D263: srt starts here, but a /factory lead's own agents are not in it.
      if [ "${3:-}" = --lead ]; then bad "sandbox: FACTORY_SANDBOX is on, and agents started from this Pi run outside it. Run the mission from a terminal: factory run ${2:-<mission>}"
      else ok "sandbox: with factory run, agents and the project's commands run in srt ${v:-?}"; fi
      [ "$v" = "$SRT_VERSION" ] || printf '  ! srt is %s, the factory was tried with %s\n' "${v:-unknown}" "$SRT_VERSION"
    else bad "sandbox: ${out:-srt could not start}"; fi
  fi
  prefix="$(git rev-parse --show-prefix 2>/dev/null)"; prefix="${prefix%/}"
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 && [ -d .factory ] \
    && ok "at the project root${prefix:+ (monorepo: $prefix)}" || bad "run from the project root (the folder with .factory/)"
  command -v node >/dev/null && ok "node" || bad "node not on PATH"
  # D92: a project on the installed package names the version it expects.
  inst="$(cat "$FACTORY_PACKAGE_ROOT/.factory/VERSION" 2>/dev/null || true)"; expect="$(cat .factory/VERSION 2>/dev/null || true)"
  if [ -n "$inst" ] && [ -n "$expect" ] && [ "$inst" != "$expect" ]; then
    case "$(version_cmp "$inst" "$expect")" in
      -1) bad "installed factory $inst is older than this project expects ($expect): upgrade the package, then factory link" ;;
      1) printf '  - installed factory %s, project expects %s: factory onboard moves the project up (its own MR)\n' "$inst" "$expect" ;;
    esac
  fi
  if [ -f .factory/package-sha ] && head="$(git -C "$FACTORY_PACKAGE_ROOT" rev-parse HEAD 2>/dev/null)" && [ "$head" != "$(cat .factory/package-sha)" ]; then
    printf '  - this machine runs factory %s, CI runs %s (.factory/package-sha): factory onboard records the new one\n' "${head:0:12}" "$(head -c 12 .factory/package-sha)"
  fi
  if [ -L scripts/factory ]; then bash "$FACTORY_LIB_DIR/link.sh" --check >/dev/null 2>&1 && ok "linked to the factory package ($FACTORY_PACKAGE_ROOT)" || bad "factory links missing or stale: factory link"; fi
  if [ -n "${2:-}" ]; then
    if why="$(mission_guard "$2")"; then ok "mission $2 on branch $(git branch --show-current)"; else bad "$why"; fi
  fi
  # verify.sh runs every text in backticks under "## Done when". One that is
  # not a command (an error text, an npm script's name) fails the mission at
  # its last step, after every model run (examples-passwd-v3). A bare first
  # word must be a command here; a path is left to verify.sh.
  if [ -n "${2:-}" ]; then
    while IFS= read -r c; do
      w="$(awk '{ for (i = 1; i <= NF; i++) if ($i !~ /^[A-Za-z_][A-Za-z0-9_]*=/) { print $i; exit } }' <<<"$c")"
      case "$w" in ''|*/*) continue ;; esac
      command -v -- "$w" >/dev/null 2>&1 \
        || bad "\"## Done when\" in $(mission_dir "$2")/spec.md has \`$c\` in backticks: \"$w\" is not a command, and verify.sh runs every backticked text there (use quotes for a text that is not a command)"
    done < <(done_commands "$(mission_dir "$2")/spec.md")
  fi
  # D196: a Known fact is a claim about the code as it is, and the contract is
  # built on it. Written from memory it can be wrong: two such facts cost
  # request-after-unbind-961 five steps by a person, and ps-error-names-type
  # said 29 assertions where a run gave 28. A fact may carry its proof, a
  # command in backticks after "$ " that exits 0 when the fact holds. Before
  # the contract exists, each one is run here: a failing fact stops the
  # mission before any model run. A fact with no command is only counted.
  if [ -n "${2:-}" ] && [ -f "$(mission_dir "$2")/spec.md" ] && ! has_contract "$(mission_dir "$2")/spec.md"; then
    facts="$(awk '/^## Known facts/ { on = 1; next } on && /^## / { exit } on && /^- /' "$(mission_dir "$2")/spec.md")"
    unproven=0
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      c="$(sed -n 's/.*`\$ \([^`]*\)`.*/\1/p' <<<"$f")"
      if [ -z "$c" ]; then unproven=$((unproven + 1)); continue; fi
      # Like verify.sh: the command guard reads it first, as a worker's command.
      if ! why="$(FACTORY_ROLE=worker node -e '
          import(process.argv[1]).then(({ check }) => {
            const hit = check({ tool: "bash", input: { command: process.argv[2] }, cwd: process.cwd() });
            if (hit) { console.log(hit.rule + ": " + hit.reason); process.exit(1); } });' "$here/guard-rules.mjs" "$c")"; then
        bad "a Known fact of $(mission_dir "$2")/spec.md carries a command the guard refuses: \`$c\` ($why)"; continue
      fi
      sandboxed check bash -c "$c" >/dev/null 2>&1 </dev/null || bad "a Known fact of $(mission_dir "$2")/spec.md does not hold: \`$c\` exits non-zero here. Correct the spec before the contract is written"
    done <<<"$facts"
    [ "$unproven" = 0 ] || printf '  ! %s Known fact(s) carry no command: add one in backticks after "$ " that exits 0 when the fact holds, and the pre-flight runs it\n' "$unproven"
  fi
  load_commands
  [ -n "$FACTORY_TEST_CMD" ] && ok "tests configured" || bad "FACTORY_TEST_CMD empty in .factory/commands.env"
  # Pi's worktrees (pi-subagents) refuse any change or untracked file in the
  # whole repository but .pi/subagents/. get-port-7 passed "clean tree outside
  # .scratch/" with another mission's untracked files, then the build wave was
  # refused. The mission's own folder is committed before each wave.
  dirty="$(worktree_dirty ${2:+"$(mission_dir "$2")"})"
  if [ -z "$dirty" ]; then ok "clean tree (Pi's worktrees refuse any change or untracked file)"
  else bad "Pi's worktrees refuse a tree with changes or untracked files: $(dirty_names "$dirty") (commit, remove or git-ignore them)"; fi
  if node "$here/models-lint.mjs" >/dev/null 2>&1; then ok "models: one per role, families separated"
  else bad "models-lint fails (node scripts/factory/models-lint.mjs)"; fi
  # D102: tools, models without a version, production routes, TLS checks off.
  ( export FACTORY_GATEWAY_URL; node "$here/env-check.mjs" ) || fail=1
  if [ -f "$(factory_res .pi/extensions/factory-guard.ts)" ] && node -e '
      import("./scripts/factory/guard-rules.mjs").then(({ check }) => {
        process.exit(check({ tool: "bash", input: { command: "git push" }, cwd: process.cwd() }) ? 0 : 1); });' 2>/dev/null; then
    ok "command guard present and blocking (trust the project in Pi so it loads)"
  else bad "command guard missing or broken (.pi/extensions/factory-guard.ts, scripts/factory/guard-rules.mjs)"; fi
  if git check-ignore -q "$FACTORY_DIR/x" 2>/dev/null; then
    bad "$FACTORY_DIR/ is git-ignored: mission state can't be committed (remove the rule from .gitignore, D3)"
  else ok "$FACTORY_DIR/ tracked by git"; fi
  [ -f "$FACTORY_HEALTH_BASELINE" ] && ok "health baseline present" || bad "no $FACTORY_HEALTH_BASELINE (scripts/factory/health.sh baseline, then commit)"
  if [ -n "$FACTORY_LINT_CMD" ]; then
    [ -f "$FACTORY_LINT_BASELINE" ] && ok "lint baseline present (only new lint errors fail, D62)" \
      || printf '  - no %s: every existing lint error fails integration (scripts/factory/health.sh baseline, then commit)\n' "$FACTORY_LINT_BASELINE"
  fi
  if [ -n "$FACTORY_GATEWAY_URL" ]; then
    if curl -sS -m 5 -o /dev/null "$FACTORY_GATEWAY_URL" 2>/dev/null; then ok "model gateway reachable"
    else bad "model gateway unreachable ($FACTORY_GATEWAY_URL): VPN or network down?"; fi
  fi
  # Models probed on their providers since the last model change (D59, D79):
  # each agent's provider from Pi's models.json, else FACTORY_GATEWAY_URL.
  if FACTORY_GATEWAY_URL="$FACTORY_GATEWAY_URL" node "$here/models-probe.mjs" --resolvable 2>/dev/null; then
    if [ "$(cat .factory/models-probe.ok 2>/dev/null)" = "$(FACTORY_GATEWAY_URL="$FACTORY_GATEWAY_URL" node "$here/models-probe.mjs" --hash 2>/dev/null)" ]; then
      ok "models probed on their providers (served, thinking level, tool turns)"
    else bad "models changed since the last probe: node scripts/factory/models-probe.mjs --stamp, then commit .factory/models-probe.ok"; fi
  else
    printf '  - model probe skipped (no agent model maps to a provider in Pi'"'"'s models.json, and FACTORY_GATEWAY_URL is empty)\n'
  fi
  # B13 (P20): a model whose archived runs never read from cache pays every
  # turn's whole conversation at the full price. A warning: the route's caching
  # is its owner's to change, never the factory's.
  cache_warnings
  prompts_check
  [ "$fail" -eq 0 ] && echo "PREFLIGHT: OK" || echo "PREFLIGHT: FAIL"
  exit "$fail"
fi

echo "Tooling"
if command -v pi >/dev/null; then ok "pi $(pi --version 2>/dev/null | awk 'NR == 1')"; else bad "pi not on PATH"; fi
if command -v node >/dev/null; then ok "node $(node --version)"; else bad "node not on PATH (needed by models-lint and the worktree hook)"; fi
if command -v pi >/dev/null; then
  pi_v="$(pi --version 2>/dev/null | awk 'NR == 1')"
  [ "$(. "$here/lib.sh"; version_cmp "$pi_v" "$want_pi")" != -1 ] || printf '  ! pi %s is older than %s: run pi update (D242)\n' "$pi_v" "$want_pi"
  pkgs="$(pi list 2>/dev/null || true)"
  if grep -qE '(^|[^/])pi-subagents' <<<"$pkgs"; then ok "pi-subagents installed"
  else bad "install $want_pkg (D29)"; fi
  grep -q "@tintinweb/pi-subagents" <<<"$pkgs" && bad "@tintinweb/pi-subagents still installed: two orchestration tools confuse the lead"
  grep -qF "${want_pkg#*@}" <<<"$pkgs" || printf '  ! pinned version is %s; check "pi list" (D29)\n' "$want_pkg"
fi

echo "pi-subagents config (user level)"
cfg="$HOME/.pi/agent/extensions/subagent/config.json"
shim="$HOME/.pi/agent/extensions/subagent/factory-worktree-hook.mjs"
if [ -f "$cfg" ] && grep -q 'factory-worktree-hook.mjs' "$cfg"; then
  if [ -x "$shim" ]; then ok "worktree hook shim configured and executable"
  else bad "worktree hook shim is not executable: every worker fails with EACCES (chmod +x $shim, or rerun scripts/factory/install-pi-config.sh)"; fi
else bad "run scripts/factory/install-pi-config.sh (worktree hook hides the instrument, D35)"; fi

echo
echo "Machine and gateway (D102)"
( . "$here/lib.sh"; load_commands; export FACTORY_GATEWAY_URL; node "$here/env-check.mjs" --strict ) || fail=1

echo
bash "$here/skills-pin.sh" verify || fail=1
echo
bash "$here/skills-pin.sh" check-global
echo
node "$here/models-lint.mjs" || fail=1
cache_warnings
prompts_check
echo
# Probe the gateway with what the factory really sends (D59). Spends a few requests.
( . "$here/lib.sh"; load_commands
  FACTORY_GATEWAY_URL="$FACTORY_GATEWAY_URL" FACTORY_GATEWAY_KEY_ENV="${FACTORY_GATEWAY_KEY_ENV:-}" \
    node "$here/models-probe.mjs" --stamp ) || fail=1

cat <<MSG

Inside pi, finish with:
  /subagents-doctor            package health
  /subagents-models            each factory agent on its configured model?
  "list the available subagents"  only factory-* agents, no skills listed as agents
MSG
exit "$fail"
