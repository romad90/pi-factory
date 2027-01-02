#!/usr/bin/env bash
# The mission's retro, built from its record and kept private.
#
# Usage: scripts/factory/retro.sh pack <mission>   the raw record, as Markdown, on stdout
#        scripts/factory/retro.sh save <mission>   copy .scratch/<mission>/retro.md to this
#                                                  machine's data folder, outside every repository
#        scripts/factory/retro.sh close <mission>  after the merge (GitLab MR or GitHub PR): its review comments as
#                                                  candidate misses to label, reverts of the merged
#                                                  change, escaped defects (P23); run it again to update;
#                                                  then proposes project rules (as `rules` does)
#        scripts/factory/retro.sh rules <mission>  propose at most three project rules from what a person
#                                                  corrected since the mission forked (D198), in
#                                                  .scratch/<mission>/proposed-rules.md; AGENTS.md unchanged
#        scripts/factory/retro.sh rules-accept <mission>  copy the rules the person ticked there to
#                                                  AGENTS.md under "## Project rules"; for a ticked
#                                                  [lint candidate], print the command that starts
#                                                  a fix for its check instead (D266)
#
# Why: a retro written by the lead from its own session sees only that session
# (mission 4 on a real project: the retro covered the last day, missed the
# first two). The pack is what every session left behind: metrics, decisions,
# rounds per ticket, amendments, guard refusals, provider errors, request sizes.
#
# Where retros go: ${FACTORY_DATA_DIR:-~/.pi-factory/data}/<repo>[-<project>]/retros/<mission>.md,
# next to the mission's data pack (D103). Never the factory's own folder: it is a
# public repository's mirror. `blit learn` reads them from there.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

usage="usage: retro.sh pack|save|close|rules|rules-accept <mission>"
cmd="${1:?$usage}"; feature="${2:?$usage}"
dir="$(mission_dir "$feature")"
[ -f "$dir/spec.md" ] || die "no mission '$feature'"

data_dir() {
  local repo prefix
  prefix="$(project_prefix)"
  repo="$(repo_name)${prefix:+-${prefix//\//-}}"
  printf '%s/%s' "${FACTORY_DATA_DIR:-$HOME/.pi-factory/data}" "$repo"
}

# rules_run propose|print [<saved retro>]: a person's corrections as proposed
# project rules (D198). The target branch is the MR's, read from the remote
# when it has one (after a merge the local branch may be behind).
rules_run() {
  local t ref since
  t="$(mr_target "$(git branch --show-current 2>/dev/null || true)")"; ref=""
  if [ -n "$t" ]; then
    if git rev-parse -q --verify "refs/remotes/origin/$t" >/dev/null; then ref="origin/$t"
    elif git rev-parse -q --verify "refs/heads/$t" >/dev/null; then ref="$t"; fi
  fi
  since="$(mission_since "$dir" 2>/dev/null || true)"
  node "$here/project-rules.mjs" "$1" "$feature" "$dir" "$ref" "$since" ${2:+"$2"}
}

case "$cmd" in
  pack)
    bash "$here/archive.sh" collect "$feature" >/dev/null 2>&1 || true
    echo "# Raw record: $feature"
    echo
    echo "Built by scripts/factory/retro.sh from what every session left behind. Cite these lines as evidence."
    echo
    echo "## Metrics"
    bash "$here/metrics.sh" "$feature" 2>/dev/null | sed -n '/^|/p' || echo "(metrics unavailable)"
    echo
    echo "## Tickets: verdicts and rounds"
    echo '```'
    bash "$here/next.sh" "$feature" 2>/dev/null | sed -n '/round [0-9]/p' || true
    echo '```'
    echo
    echo "## Human decisions (decisions.tsv: date, ticket, kind, question, answer)"
    if [ -f "$dir/decisions.tsv" ]; then
      awk -F'\t' 'NR > 1 { q = substr($4, 1, 160); a = substr($5, 1, 200); printf "- %s %s %s: %s → %s\n", $1, $2, $3, q, a }' "$dir/decisions.tsv"
    else echo "- none"; fi
    echo
    echo "## Contract amendments and withdrawals"
    grep -n -E '^\s*- \*\*(Amended|Withdrawn):\*\*' "$dir/spec.md" | sed 's/^/- /' || echo "- none"
    echo
    echo "## Pauses and provider errors"
    git log --format='%ad %s' --date=format:'%F %R' -- "$dir" 2>/dev/null | grep -i -E 'paus|provider|429|rate limit' | head -20 | sed 's/^/- /' || true
    { [ -d "$dir/state" ] && grep -rh -i -E 'provider|429|rate limit' "$dir/state" 2>/dev/null | head -10 | sed 's/^/- /'; } || true
    echo
    echo "## Guard refusals, by rule (archive)"
    arch="$(dirname "$(dirname "$(dirname "$(draft_patch "$feature" x)")")")/archive/$feature"
    if [ -d "$arch" ]; then
      node -e '
        const fs = require("fs"), path = require("path"), n = {};
        for (const d of fs.readdirSync(process.argv[1])) {
          try { for (const g of JSON.parse(fs.readFileSync(path.join(process.argv[1], d, "run.json"), "utf8")).guard || []) n[g.rule] = (n[g.rule] || 0) + 1; } catch {}
        }
        const e = Object.entries(n).sort((a, b) => b[1] - a[1]);
        console.log(e.length ? e.map(([r, c]) => `- ${r}: ${c}`).join("\n") : "- none");' "$arch"
    else echo "- no archive"; fi
    echo
    echo "## Scores (scores.tsv: a judge of another family on a sample of runs, D97)"
    if [ -s "$dir/scores.tsv" ] && [ "$(wc -l < "$dir/scores.tsv")" -gt 1 ]; then
      awk -F'\t' 'NR > 1 { printf "%s- %s %s (%s, judge %s): %s \"%s\"\n", ($7 == "fail" ? "0" : "1"), $6, $7, $3, $5, $2, substr($8, 1, 200) }' "$dir/scores.tsv" | sort | cut -c2-
    else echo "- none (mr.sh judges a sample; FACTORY_SCORE_SAMPLE=0 turns it off)"; fi
    echo
    echo "## Request sizes (blit tokens)"
    echo '```'
    node "$here/tokens.mjs" "$arch" --top 8 2>/dev/null | head -40 || echo "(no archive)"
    echo '```'
    echo
    echo "## Frictions (failed, repeated and refused tool calls, from the transcripts)"
    echo '```'
    node "$here/frictions.mjs" "$arch" --top 8 2>/dev/null | head -40 || echo "(no archive)"
    echo '```'
    echo
    echo "## Corrections by a person (proposed project rules, D198: retro.sh rules, then rules-accept)"
    rules_run print 2>/dev/null || echo "- (unavailable)"
    echo
    echo "## Journals (what fix rounds tried)"
    ls "$dir/journal" 2>/dev/null | sed 's/^/- /' || echo "- none"
    ;;
  save)
    src="$dir/retro.md"
    [ -s "$src" ] || die "no $src: write the retro first (/skill:mission-retro)"
    out="$(data_dir)/retros"; mkdir -p "$out"
    cp "$src" "$out/$feature.md"
    bash "$here/metrics.sh" "$feature" --json > "$out/$feature.metrics.json" 2>/dev/null || rm -f "$out/$feature.metrics.json"
    echo "retro: saved to $out/$feature.md (private: outside every repository; blit learn reads it)"
    ;;
  close)
    # P23: what the factory's gates could not see, once the team has reviewed and merged.
    saved="$(data_dir)/retros/$feature.md"
    [ -s "$saved" ] || die "no saved retro at $saved: retro.sh save $feature first"
    url="${FACTORY_MR_URL:-$(head -1 "$dir/mr.url" 2>/dev/null || true)}"
    [ -n "$url" ] || die "no MR for $feature: $dir/mr.url is missing (mr.sh writes it; or set FACTORY_MR_URL)"
    tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
    gre='^https://github\.com/([^/]+/[^/]+)/pull/([0-9]+)'
    re='^https?://([^/]+)/(.+)/-/merge_requests/([0-9]+)'
    if [[ "$url" =~ $gre ]]; then
      # GitHub (get-port-7): the PR, its review and issue comments, read with gh
      # on the PR's own repository, in the shapes retro-close.mjs reads from GitLab.
      repo="${BASH_REMATCH[1]}"; num="${BASH_REMATCH[2]}"
      command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1 || die "no way to read the PR: log in with gh (gh auth login)"
      gh api "repos/$repo/pulls/$num" > "$tmp/pr.json" 2>/dev/null || die "could not read $url with gh"
      { gh api --paginate "repos/$repo/pulls/$num/comments" --jq '.[]' && gh api --paginate "repos/$repo/issues/$num/comments" --jq '.[]'; } > "$tmp/comments.ndjson" 2>/dev/null \
        || die "could not read the comments of $url with gh"
      node -e '
        const fs = require("fs"), [dir] = process.argv.slice(1), p = JSON.parse(fs.readFileSync(dir + "/pr.json", "utf8"));
        const who = (u) => u ? { username: u.login, bot: u.type === "Bot" } : null;
        fs.writeFileSync(dir + "/mr.json", JSON.stringify({ web_url: p.html_url, state: p.merged_at ? "merged" : p.state, merged_at: p.merged_at,
          merged_by: who(p.merged_by), author: who(p.user), merge_commit_sha: p.merge_commit_sha, sha: p.head && p.head.sha }));
        const notes = fs.readFileSync(dir + "/comments.ndjson", "utf8").split("\n").filter(Boolean).map((l) => JSON.parse(l)).map((c) => ({
          id: c.id, body: c.body, created_at: c.created_at, system: false, author: who(c.user),
          position: c.path ? { new_path: c.path, new_line: c.line || c.original_line } : undefined }));
        fs.writeFileSync(dir + "/notes.json", JSON.stringify(notes));' "$tmp"
    elif [[ "$url" =~ $re ]]; then
    host="${BASH_REMATCH[1]}"; path="${BASH_REMATCH[2]}"; iid="${BASH_REMATCH[3]}"
    enc="$(node -e 'process.stdout.write(encodeURIComponent(process.argv[1]))' "$path")"
    ep="projects/$enc/merge_requests/$iid"
    if command -v glab >/dev/null 2>&1 && glab auth status >/dev/null 2>&1; then
      glab api "$ep" > "$tmp/mr.json" 2>/dev/null || true
      glab api "$ep/notes?per_page=100&sort=asc" > "$tmp/notes.json" 2>/dev/null || true
    else
      tf="${FACTORY_GITLAB_TOKEN_FILE:-$HOME/.pi-factory/gitlab-token}"; token="${GITLAB_TOKEN:-}"
      if [ -z "$token" ] && [ -f "$tf" ] && [ -z "$(find "$tf" -perm /077 2>/dev/null)" ]; then token="$(tr -d '[:space:]' < "$tf")"; fi
      [ -n "$token" ] || die "no way to read the MR: log in with glab, or put a token in $tf (mode 600)"
      api="${FACTORY_GITLAB_API:-https://$host/api/v4}"
      TOKEN="$token" node -e '
        const [base, out] = process.argv.slice(1), h = { "PRIVATE-TOKEN": process.env.TOKEN };
        (async () => { for (const [p, f] of [["", "mr.json"], ["/notes?per_page=100&sort=asc", "notes.json"]]) {
          const r = await fetch(base + p, { headers: h }); if (!r.ok) { console.error(`GitLab ${r.status}`); process.exit(1); }
          require("fs").writeFileSync(out + "/" + f, await r.text()); } })().catch((e) => { console.error(e.message); process.exit(1); });' \
        "${api%/}/$ep" "$tmp" || die "could not read $url from the GitLab API"
    fi
    else die "not a GitLab MR or GitHub PR URL: $url"
    fi
    [ -s "$tmp/mr.json" ] || die "could not read $url"
    # Reverts: commits whose message says they revert the merged change (merge or squash commit).
    shas="$(node -e 'try{const m=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));console.log([m.merge_commit_sha,m.squash_commit_sha,m.sha].filter(Boolean).join(" "))}catch{}' "$tmp/mr.json")"
    git fetch -q origin 2>/dev/null || true
    : > "$tmp/reverts.tsv"
    for s in $shas; do
      git log --all --format='%H%x09%s' --grep="This reverts commit $s" 2>/dev/null | awk -v s="$s" '{ print $0 "\t" s }' >> "$tmp/reverts.tsv" || true
    done
    node "$here/retro-close.mjs" "$saved" "$tmp/mr.json" "$tmp/notes.json" "$tmp/reverts.tsv" "${FACTORY_MR_BOT_USERS:-}"
    echo "Label each review comment [miss] or [ok], and add escaped defects, in $saved"
    rules_run propose "$saved" || echo "rules: not proposed (project-rules.mjs failed); the retro is written"
    ;;
  rules) rules_run propose ;;
  rules-accept) node "$here/project-rules.mjs" accept "$feature" "$dir" ;;
  *) die "$usage" ;;
esac
