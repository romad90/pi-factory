#!/usr/bin/env bash
# Everything between logging in and saying what you want (D254): the factory
# up to date and loaded in Pi, this mode's models, a key that works, the
# project onboarded.
#
# Usage: factory start [<mode>] [--login]
#   <mode>    which models and which key: a name with a models profile. Two are
#             usual: localuser (your own key, the models Pi reaches with it) and
#             gateway (a gateway with its own model list). Kept until changed.
#   --login   for a shell profile: the machine only, never the project.
#
# Reads, in ~/.pi-factory first, then in the team's folder (FACTORY_TEAM_DIR,
# default: pi-factory-team next to the factory, so one internal repo brings
# both; no key in either):
#   start.env           FACTORY_MODE        the mode when none was ever chosen
#                       FACTORY_STABLE_REF  the branch or tag on origin the team
#                                           runs. Unset: never updates itself.
#   modes/<mode>.json   the mode's models (a profile, as models-profile.mjs)
#   modes/<mode>.renew.sh  optional: a script that renews the key, run with bash.
#                       It returns when the key is in place, and puts it where
#                       Pi reads it: a variable it exports is lost.
#
# Moving FACTORY_STABLE_REF back rolls everyone back at their next start. A
# checkout with local changes, or a mission running here, is never updated.
# Exit 0 ready · 1 not ready, with what to do · 2 usage.
set -euo pipefail
here="$(cd -P "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"
home="${PI_FACTORY_HOME:-$HOME/.pi-factory}"; mkdir -p "$home"
pkg="$FACTORY_PACKAGE_ROOT"
# The step after an update runs the new version's own script.
updated="${FACTORY_START_UPDATED:-}"; unset FACTORY_START_UPDATED

mode=""; login=0
while [ $# -gt 0 ]; do case "$1" in
  --login) login=1 ;;
  -*) echo "start: unknown option $1 (usage: factory start [<mode>] [--login])" >&2; exit 2 ;;
  *) mode="$1" ;;
esac; shift; done

say() { printf '  %s\n' "$*"; }
not_ready() { printf 'Not ready: %s\n' "$*"; exit 1; }
top="$(git -C "$pkg" rev-parse --show-toplevel 2>/dev/null || true)"
team="${FACTORY_TEAM_DIR:-$(dirname "$pkg")/pi-factory-team}"
find_file() { local d; for d in "$home" "$team"; do [ -f "$d/$1" ] && { printf '%s\n' "$d/$1"; return 0; }; done; return 1; }
setting() {                             # <NAME>: environment, then each start.env
  local v="${!1:-}" f
  for f in "$home/start.env" "$team/start.env"; do
    [ -z "$v" ] && [ -f "$f" ] || continue
    v="$(sed -n "s/^[[:space:]]*$1=//p" "$f" | tail -1 | sed "s/[[:space:]]#.*//; s/[\"']//g; s/[[:space:]]*\$//")"
  done
  printf '%s' "$v"
}

busy=0
for f in "$home"/running/*; do
  [ -e "$f" ] || continue
  if running "${f##*/}"; then busy=1; else rm -f "$f"; fi
done

# --- 1. the factory, at the version the team runs ------------------------------
update() {
  local ref new old
  ref="$(setting FACTORY_STABLE_REF)"; [ -n "$ref" ] && [ -n "$top" ] || return 0
  [[ "$ref" != -* ]] || not_ready "FACTORY_STABLE_REF is not a branch or a tag: $ref"
  [ "$busy" = 0 ] || { say "a mission is running: the factory stays at $(cat "$pkg/.factory/VERSION") until the next start"; return 0; }
  if [ -n "$(git -C "$top" status --porcelain --untracked-files=no)" ]; then say "not updated: $top has local changes"; return 0; fi
  if ! GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes -o ConnectTimeout=10}" \
      git -C "$top" -c http.lowSpeedLimit=1 -c http.lowSpeedTime=15 fetch -q --no-tags origin "$ref" 2>/dev/null; then
    say "not updated: origin did not answer, or has no $ref; going on with $(cat "$pkg/.factory/VERSION")"; return 0
  fi
  new="$(git -C "$top" rev-parse 'FETCH_HEAD^{commit}')"; old="$(git -C "$top" rev-parse HEAD)"
  [ "$new" != "$old" ] || return 0
  # Commits only this checkout has would be left behind, unnamed.
  if [ -z "$(git -C "$top" branch -r --contains "$old" 2>/dev/null)" ] && [ -z "$(git -C "$top" tag --contains "$old" 2>/dev/null)" ] \
    && [ "$(cat "$home/last-stable" 2>/dev/null)" != "$old" ]; then say "not updated: $top has commits origin does not have"; return 0; fi
  git -C "$top" checkout -q --detach "$new" || { say "not updated: git could not move $top to $ref"; return 0; }
  printf '%s\n' "$new" > "$home/last-stable"
  [ -f "$here/start.sh" ] || { git -C "$top" checkout -q --detach "$old"; say "not updated: $ref has no factory start; still at $(cat "$pkg/.factory/VERSION")"; return 0; }
  say "factory: now $(cat "$pkg/.factory/VERSION")"
  local args=(); [ -z "$mode" ] || args+=("$mode"); [ "$login" = 0 ] || args+=(--login)
  FACTORY_START_UPDATED=1 exec bash "$here/start.sh" ${args[@]+"${args[@]}"}
}
[ -n "$updated" ] || update

# --- Pi: installed, with the pinned pi-subagents and this factory ---------------
command -v "${FACTORY_PI_BIN:-pi}" >/dev/null 2>&1 || not_ready "Pi is not installed (the README names the version)"
pi() { command "${FACTORY_PI_BIN:-pi}" "$@"; }
if [ "$busy" = 0 ]; then
  subagents="$(sed -n 's/^want_pkg="\(.*\)"$/\1/p' "$here/doctor.sh")"; pkgs="$(pi list 2>/dev/null </dev/null || true)"
  for p in "npm:$subagents" "$pkg"; do
    if grep -qF -- "${p#npm:}" <<<"$pkgs"; then continue; fi
    out="$(pi install "$p" 2>&1 </dev/null)" || not_ready "Pi could not install ${p#npm:}: $(tail -2 <<<"$out")"
    say "Pi: installed ${p#npm:}"
  done
  grep -q factory-worktree-hook "$HOME/.pi/agent/extensions/subagent/config.json" 2>/dev/null || bash "$here/install-pi-config.sh" >/dev/null || not_ready "Pi's subagent settings could not be written"
fi

# --- 2. the mode's models -------------------------------------------------------
[ -n "$mode" ] || mode="$(cat "$home/mode" 2>/dev/null || true)"
[ -n "$mode" ] || mode="$(setting FACTORY_MODE)"
modes="$(for f in "$home"/modes/*.json "$team"/modes/*.json; do [ -f "$f" ] && basename "$f" .json; done | sort -u | paste -sd' ' - || true)"
[ -n "$mode" ] || not_ready "choose a mode: factory start <mode> (${modes:-none yet: add modes/<mode>.json to $home or $team})"
[[ "$mode" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] || not_ready "not a mode name: $mode"
profile="$(find_file "modes/$mode.json")" || not_ready "no models for the mode '$mode' (there are: ${modes:-none})"
# apply writes into the profile it is given: a copy, so the team's file, and
# the checkout it sits in, stay clean.
cp "$profile" "$home/active-models.json"
# An agent the mode forgets would keep the other mode's model, and its quota.
missing="$(cd "$home" && FACTORY_AGENTS_DIR="$pkg/.pi/agents/factory" node "$here/effective-models.mjs" | cut -f1 | node -e '
  const have = JSON.parse(require("fs").readFileSync("active-models.json", "utf8")).agents || {};
  const names = require("fs").readFileSync(0, "utf8").split("\n").filter(Boolean);
  console.log(names.filter((n) => !have[n]?.model || /[<>]/.test(have[n].model)).join(", "));' 2>/dev/null)" || not_ready "$profile is not a models profile"
[ -z "$missing" ] || not_ready "the mode '$mode' names no model for: $missing (in $profile)"
out="$(cd "$home" && node "$here/models-profile.mjs" apply --user "$home/active-models.json" 2>&1)" || not_ready "the models could not be applied: $out"
printf '%s\n' "$mode" > "$home/mode"
if key="$(find_file "modes/$mode.renew.sh")"; then printf '%s\n' "$key" > "$home/key-command"; else rm -f "$home/key-command"; fi

# --- 3. a key that works --------------------------------------------------------
check() { (cd "$home" && FACTORY_AGENTS_DIR="$pkg/.pi/agents/factory" node "$here/key-check.mjs" 2>&1); }
rc=0; said="$(check)" || rc=$?
if [ "$rc" = 1 ] && renew_key; then rc=0; said="$(check)" || rc=$?; [ "$rc" != 0 ] || say "key: renewed"; fi
case "$rc" in
  0) ;;
  1) not_ready "the key is refused. Renew it, then: factory start
$said" ;;
  3) not_ready "the gateway does not answer (network, VPN?)
$said" ;;
  *) say "key not checked: ${said#key: }" ;;
esac

version="$(cat "$pkg/.factory/VERSION")"
if [ "$login" = 1 ]; then printf 'Factory %s ready, mode %s.\n' "$version" "$mode"; exit 0; fi

# --- 4. the project -------------------------------------------------------------
manifest() { local f; for f in package.json pyproject.toml setup.py go.mod Cargo.toml pom.xml build.gradle build.gradle.kts composer.json Gemfile; do [ ! -f "$1/$f" ] || return 0; done; return 1; }
if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1 || [ "$(cd -P . && pwd)" = "$pkg" ]; then
  printf 'Factory %s ready, mode %s. Go to a project folder and run it again to work there.\n' "$version" "$mode"; exit 0
fi
if [ ! -f .factory/VERSION ]; then
  manifest . || not_ready "this folder is not a project (no package.json, pyproject.toml, go.mod...). In a monorepo, go to the project's own folder"
  if [ -z "$(git rev-parse --show-prefix)" ]; then
    inner="$(git ls-files -- '*/package.json' '*/pyproject.toml' '*/go.mod' '*/pom.xml' | grep -vE '(^|/)(node_modules|test|tests|examples?|fixtures)/' | sed -n '1,3p' | xargs -n1 dirname 2>/dev/null | paste -sd' ' - || true)"
    [ -z "$inner" ] || not_ready "this is the top of a repository with several projects ($inner ...). Go to the project's own folder"
  fi
  [ -z "$(git status --porcelain -- .)" ] || not_ready "commit or stash your changes first: this project is new to the factory, and its files get a commit of their own"
  say "new to the factory: setting it up (this runs the project's tests)"
  log="$home/onboard.log"
  bash "$here/onboard.sh" > "$log" 2>&1 || not_ready "the project could not be set up: $(tail -3 "$log") (all of it: $log)"
  node "$here/setup.mjs" --write >> "$log" 2>&1 || true
  # On a branch, never on the base (D48). The first mission starts from here, so
  # these files are in its merge request, and the next person pulls them.
  git switch -q -c chore/pi-factory-onboard 2>/dev/null || not_ready "a branch chore/pi-factory-onboard exists already: someone may have set this project up. Switch to it, or delete it"
  git add -A -- . && git commit -q -m "chore(factory): onboard pi-factory $version" || not_ready "the setup files are written, and git could not commit them on chore/pi-factory-onboard: git status"
  say "set up, committed on chore/pi-factory-onboard. Your first mission's merge request brings it to the team"
else
  bash "$here/link.sh" >/dev/null 2>&1 || true
fi
todo=""
grep -qE '^FACTORY_TEST_CMD=".+"' .factory/commands.env 2>/dev/null || todo="no test command found: the factory can't prove its work without one"
if [ -f package.json ] && [ ! -d node_modules ] && grep -qE '"(dev)?[dD]ependencies"' package.json; then todo="dependencies are not installed: npm ci"; fi
[ -z "$todo" ] || not_ready "$todo. Then: factory start${log:+ (what setup found: .factory/setup.md)}"
printf 'Factory %s ready, mode %s. Open pi here and say what you want:\n  /factory-job <name> "<what you want>"\n' "$version" "$mode"
