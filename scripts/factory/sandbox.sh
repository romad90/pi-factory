#!/usr/bin/env bash
# Runs one command in the sandbox (P42, D252). Called through `sandboxed` in
# lib.sh, only when FACTORY_SANDBOX=srt.
#
#   sandbox.sh agents <command...>   Pi and every run it starts: the project,
#       its workers' worktrees and the model gateway, nothing else
#   sandbox.sh check <command...>    the project's own lint, tests and "Done
#       when": no network, no model key, and .git can't be written
#
# Never falls back to running the command as it is: without srt it stops.
# srt (@anthropic-ai/sandbox-runtime) uses macOS's own sandbox. It also has a
# Linux mode, which the factory has not tried: refused until someone does.
set -euo pipefail
here="$(cd -P "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"
kind="${1:?usage: sandbox.sh agents|check <command...>}"; shift
case "$kind" in agents|check) ;; *) die "sandbox.sh: unknown kind '$kind' (agents or check)" ;; esac
[ $# -gt 0 ] || die "sandbox.sh: no command"
[ "$(uname -s)" = Darwin ] || die "FACTORY_SANDBOX=srt is only supported on macOS so far"
srt="$(command -v "${FACTORY_SRT_BIN:-srt}")" || die "FACTORY_SANDBOX=srt, and srt is not installed: npm install -g @anthropic-ai/sandbox-runtime@$SRT_VERSION (nothing was run)"
load_commands

abs() { git rev-parse --path-format=absolute "$1"; }
top="$(cd -P "$(abs --show-toplevel)" && pwd)"; gitdir="$(cd -P "$(abs --git-dir)" && pwd)"; common="$(cd -P "$(abs --git-common-dir)" && pwd)"

# The sandbox's own temp folder: short (a unix socket's path is limited to 104
# characters) and apart from $TMPDIR, where the factory's scripts keep theirs.
base="$(sandbox_tmp)"
mkdir -p "$base/$kind"
[ -O "${base%/*}" ] && [ ! -L "${base%/*}" ] || die "${base%/*} belongs to someone else: remove it"
chmod 700 "${base%/*}"
state="$common/pi-factory/sandbox"; mkdir -p "$state"

# git can't read the owner's ~/.gitconfig inside. Their name and ignore list are copied.
ignore="$(git config --path core.excludesFile || echo "${XDG_CONFIG_HOME:-$HOME/.config}/git/ignore")"
cat "$ignore" 2>/dev/null > "$state/ignore.$$" || true; mv "$state/ignore.$$" "$state/ignore"
rm -f "$state/gitconfig.$$"
git config -f "$state/gitconfig.$$" user.name "$(git config user.name || echo pi-factory)"
git config -f "$state/gitconfig.$$" user.email "$(git config user.email || echo pi-factory@localhost)"
git config -f "$state/gitconfig.$$" safe.directory '*'
git config -f "$state/gitconfig.$$" core.excludesFile "$state/ignore"
mv "$state/gitconfig.$$" "$state/gitconfig"

worktrees="${PI_SUBAGENTS_WORKTREE_DIR:-$(dirname "$top")/worktrees/$(basename "$top")}"
if [ "$kind" = agents ]; then
  mkdir -p "$worktrees"
  # Pi makes its login file when there is none, and stops if it can't. Inside it
  # is read-only: Pi runs a "!command" written there, outside the sandbox too.
  auth="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/auth.json"
  [ -e "$auth" ] || { mkdir -p "$(dirname "$auth")"; (umask 077; echo '{}' > "$auth"); }
  # A worker's worktree has a sparse checkout, which turns this on in
  # .git/config: done here, because inside that file can't be written.
  [ "$(git config extensions.worktreeConfig || true)" = true ] || git config extensions.worktreeConfig true
fi

policy="$state/$kind-$(printf '%s' "$top" | cksum | cut -d' ' -f1).json"
model_keys="$(node "$here/sandbox-policy.mjs" "$kind" "$policy" "$top" "$gitdir" "$common" "$worktrees" "$base" "$FACTORY_PACKAGE_ROOT" "$PWD")" || die "no sandbox policy: ${model_keys:-sandbox-policy.mjs failed}"

# Keys and tokens stay outside. Only the agents get the ones Pi's own models use.
while IFS= read -r v; do
  if [[ " $model_keys " == *" $v "* ]]; then [ "$kind" = agents ] || unset "$v"
  elif [[ "$v" =~ (TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL|API_?KEY|ACCESS_KEY|PRIVATE_KEY)|^SSH_AUTH_SOCK$ ]]; then unset "$v"; fi
done < <(compgen -e)
[ "$kind" = check ] || export NODE_USE_ENV_PROXY=1     # node's fetch goes through srt's proxy
export factory_in_sandbox=1 CLAUDE_CODE_TMPDIR="$base/$kind" GIT_CONFIG_GLOBAL="$state/gitconfig" PATH="$here/sandbox-bin:$PATH"
exec "$srt" -s "$policy" -- "$@"
