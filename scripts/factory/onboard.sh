#!/usr/bin/env bash
# Onboards a project on the factory installed once per machine (P11, D92).
# Writes only what belongs to the project and links the rest. It never
# commits; with --migrate it stages the removal of the copied files (git rm).
#   project-owned, created once: .factory/commands.env, behavior-paths,
#     model-families.json, docs/agents/quality-bar.md, GLOSSARY.md (stub),
#     instrument/scenarios/, the AGENTS.md pointer, .gitignore lines,
#     the .pi/settings.json subagents block
#   refreshed: .factory/VERSION (the factory version this project expects),
#     .factory/package-sha (the factory commit CI fetches and checks),
#     .factory/ci/factory.gitlab-ci.yml
#   linked, untracked: scripts/factory, briefs, skills pin, the factory's
#     docs/agents files (link.sh); agents, prompts, skills and the command
#     guard load from the package itself
#
# Usage, from the project folder (a monorepo project: its own folder):
#   <package>/scripts/factory/onboard.sh [--ci mr|child] [--migrate] [--no-setup]
#   --no-setup  skip factory setup (D102): discovery and rehearsal of the
#               project's commands, run at the end by default
#   --migrate   the factory was copied in by install-into.sh: remove the copies
#               (git rm), keep the project's own files, then onboard. One MR.
# Run again after upgrading the package: it bumps .factory/VERSION and the CI.
set -euo pipefail
here="$(cd -P "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"
pkg="$FACTORY_PACKAGE_ROOT"

ci_mode=mr; migrate=0; setup=1
while [ $# -gt 0 ]; do
  case "$1" in
    --ci) case "${2:-}" in mr|child) ci_mode="$2"; shift 2 ;; *) die "--ci takes mr or child" ;; esac ;;
    --migrate) migrate=1; shift ;;
    --no-setup) setup=0; shift ;;
    *) die "unknown option: $1" ;;
  esac
done
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "not in a git repository"
[ "$(cd -P . && pwd)" != "$pkg" ] || die "this is the factory itself: run from the project to onboard"
prefix="$(git rev-parse --show-prefix)"; prefix="${prefix%/}"
version="$(cat "$pkg/.factory/VERSION")"
note() { printf '  %s\n' "$*"; }

# Copied by install-into.sh: those files must go first, or they shadow the package.
copied=(scripts/factory .factory/briefs .factory/skills-pin .pi/agents/factory .pi/extensions/factory-guard.ts docs/factory)
mapfile -t -O "${#copied[@]}" copied < <(grep '^docs/agents/' "$pkg/scripts/factory/package-links.txt")
for f in "$pkg"/.pi/prompts/factory*.md; do copied+=(".pi/prompts/$(basename "$f")"); done
for d in "$pkg"/.pi/skills/*/; do copied+=(".pi/skills/$(basename "$d")"); done
tracked="$(git ls-files -- "${copied[@]}" | sed -n 1p)"
if [ -n "$tracked" ]; then
  [ "$migrate" -eq 1 ] || die "the factory is copied into this project ($tracked …): run with --migrate to remove the copies, on its own branch"
  [ -z "$(git status --porcelain -- .)" ] || die "uncommitted changes: commit or stash them first"
  git rm -r -q --ignore-unmatch -- "${copied[@]}"
  note "removed the copied factory files (git rm); the project's own files stay"
fi

echo "Onboarding ${prefix:-this repository} on pi-factory $version ($pkg)"
put() {                                   # <relative path> [source path in the package]
  local rel="$1" from="$pkg/${2:-$1}"
  [ -e "$rel" ] && return 0
  mkdir -p "$(dirname "$rel")"; cp "$from" "$rel"; note "+ $rel"
}
put .factory/commands.env
# A project onboarded on an older factory never saw the settings added since:
# append the template's block (blank-line separated) for each setting its
# commands.env doesn't name yet, commented, so nothing changes until set.
have=" $(grep -oE 'FACTORY_[A-Z0-9_]+' .factory/commands.env | sort -u | tr '\n' ' ')"
blocks="$(awk -v have="$have" 'BEGIN { RS = "" } {
  new = ""; n = split($0, l, "\n")
  for (i = 1; i <= n; i++) if (match(l[i], /^#?[ \t]*(export[ \t]+)?FACTORY_[A-Z0-9_]+=/)) {
    s = substr(l[i], RSTART, RLENGTH); sub(/^#?[ \t]*(export[ \t]+)?/, "", s); sub(/=$/, "", s)
    if (index(have, " " s " ") == 0 && index(new, " " s " ") == 0) new = new " " s " "
  }
  if (new == "") next
  names = names new; printf "\n"
  for (i = 1; i <= n; i++) print (l[i] ~ /^#/ ? l[i] : "# " l[i])
} END { gsub(/  +/, " ", names); if (names != "") printf "NAMES:%s\n", names }' "$pkg/.factory/commands.env")"
if [ -n "$blocks" ]; then
  [ -z "$(tail -c1 .factory/commands.env)" ] || printf '\n' >> .factory/commands.env
  { printf '\n# Added by factory onboard (pi-factory %s): settings this file did not name yet, all commented.\n' "$version"
    sed '$d' <<<"$blocks"; } >> .factory/commands.env
  note ".factory/commands.env += commented:$(tail -1 <<<"$blocks" | sed 's/^NAMES://; s/ $//')"
fi
put .factory/behavior-paths
put .factory/model-families.json
put docs/agents/quality-bar.md
mkdir -p instrument/scenarios
[ -n "$(ls -A instrument/scenarios)" ] || { : > instrument/scenarios/.gitkeep; note "+ instrument/scenarios/"; }
[ -e GLOSSARY.md ] || { printf '# Glossary\n\nThe domain terms of this project, one per line: **Term**: what it means here.\n' > GLOSSARY.md; note "+ GLOSSARY.md (stub)"; }
# CI fetches the factory at this commit and checks it before running it (D92).
if sha="$(git -C "$pkg" rev-parse HEAD 2>/dev/null)"; then
  [ -z "$(git -C "$pkg" status --porcelain --untracked-files=no -- .)" ] || note "WARNING: the factory checkout has local changes; CI runs $sha without them"
  printf '%s\n' "$sha" > .factory/package-sha
  # D102: the factory can be a folder of another repository (an internal
  # mirror holding it as pi-factory/); CI then links that folder of the clone.
  pdir="$(git -C "$pkg" rev-parse --show-prefix 2>/dev/null)"; pdir="${pdir%/}"
  if [ -n "$pdir" ]; then printf '%s\n' "$pdir" > .factory/package-dir; note ".factory/package-dir: $pdir (the factory is a folder of its repository)"
  else rm -f .factory/package-dir; fi
else
  note "the factory is not a git checkout: write the pi-factory commit CI must run into .factory/package-sha"
fi
old="$(cat .factory/VERSION 2>/dev/null || true)"
printf '%s\n' "$version" > .factory/VERSION
[ "$old" = "$version" ] || note ".factory/VERSION: ${old:-none} → $version"
node "$pkg/scripts/factory/project-files.cjs" settings "$pkg/.pi/settings.json" .pi/settings.json "$prefix" --package
mkdir -p .factory/ci
node "$pkg/scripts/factory/project-files.cjs" ci "$pkg/templates/gitlab/factory.gitlab-ci.yml" .factory/ci/factory.gitlab-ci.yml "$prefix" "$ci_mode" --package
touch .gitignore
# A last line without its newline would swallow the first appended line
# ("coverageinstrument/results/"), breaking both, and the next run appends again.
[ -n "$(tail -c1 .gitignore)" ] && printf '\n' >> .gitignore
# D138: a mission's PR body, private retro and MR link stay out of git.
for line in "instrument/results/" ".env.factory" ".pi-subagents/" ".scratch/*/tmp/copies/" ".scratch/*/pr.md" ".scratch/*/retro.md" ".scratch/*/mr.url"; do
  grep -qxF "$line" .gitignore || { printf '%s\n' "$line" >> .gitignore; note ".gitignore += $line"; }
done
# D240: a PR shows the code first; GitHub and GitLab collapse the mission's record.
line=".scratch/** linguist-generated gitlab-generated"; touch .gitattributes
grep -qxF "$line" .gitattributes || { [ -n "$(tail -c1 .gitattributes)" ] && printf '\n' >> .gitattributes; printf '%s\n' "$line" >> .gitattributes; note ".gitattributes += $line"; }
touch AGENTS.md
if ! grep -q 'docs/agents/factory.md' AGENTS.md; then
  { echo; sed '/^<!--/,/-->$/d' "$pkg/AGENTS.factory.md"; } >> AGENTS.md; note "AGENTS.md += pointer to docs/agents/factory.md"
fi
if [ -n "$prefix" ] && ! grep -q '^## Monorepo project' AGENTS.md; then
  printf '\n## Monorepo project\n\nThis project is the folder `%s` of a larger git repository. Wherever an instruction or a skill says "repo root" or "project root", it means this folder, not the git root: create `GLOSSARY.md`, `docs/`, `.scratch/` and any new file under it, and never change files outside it.\n' "$prefix" >> AGENTS.md
  note "AGENTS.md += monorepo project note (repo root = $prefix)"
fi

bash "$here/link.sh" | sed 's/^/  /'
if [ ! -f .factory/health-baseline.json ]; then
  bash scripts/factory/health.sh baseline >/dev/null 2>&1 && note "+ .factory/health-baseline.json (ratchet starts from today's code)" || true
fi
unset_agents="$(node "$here/effective-models.mjs" | awk -F'\t' '$2 ~ /[<>]/ || $2 == "" { printf "%s%s", sep, $1; sep = ", " }')"
if [ -n "$unset_agents" ]; then
  note "models: no model on this machine for $unset_agents. Add them to ~/.pi-factory/models.json, then: factory models apply --user"
fi

# D102: the project's commands, found and rehearsed as a worker would run them.
if [ "$setup" -eq 1 ]; then echo; echo "factory setup runs this project's tests (twice, offline, credential variables unset) and its lint; --no-setup skips it."; node "$here/setup.mjs" || true; fi

# Only point at setup --write while the test or lint command is still empty.
if grep -qE '^FACTORY_TEST_CMD=".+"' .factory/commands.env 2>/dev/null && grep -qE '^FACTORY_LINT_CMD=".+"' .factory/commands.env 2>/dev/null; then
  setup_next=""
else
  setup_next="the decisions in .factory/setup.md, then factory setup --write (it writes
the commands that passed into .factory/commands.env; run it again after each
decision),"
fi
# get-port-7: the person committed this by hand on the base branch, as
# "chore(factory): record pi-factory <version>", and the local base branch
# no longer matched its remote once the mission's PR was squash-merged.
# The exact commands: the version filled in, on a branch of its own.
files="$(git status --short -- . | cut -c4- | while IFS= read -r f; do printf ' %q' "$f"; done)"
if [ -z "$files" ]; then commit_steps="Nothing to commit: the project already records pi-factory $version."
else commit_steps="Review, then commit on a branch of its own, never on the base branch, and open its MR (D48):
$(git status --short -- . | sed 's/^/  /')
  git switch -c chore/pi-factory-$version
  git add --$files
  git commit -m \"chore(factory): onboard pi-factory $version\""
fi
cat <<MSG

$( [ -z "$files" ] || printf 'Nothing committed%s. ' "$( [ "$migrate" -eq 1 ] && printf ' (the removals of the copied files are staged)')")$commit_steps
Then: ${setup_next:+$setup_next }the CI variable FACTORY_PACKAGE_GIT
(the URL your CI may fetch pi-factory from, no default), the CI include
  include: [{ local: ${prefix:+$prefix/}.factory/ci/factory.gitlab-ci.yml }]
and, in Pi from here: scripts/factory/doctor.sh.
MSG
