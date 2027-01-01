#!/usr/bin/env bash
# The cockpit (P10, D90): a read-only page over status.sh's snapshot.
# Serves only a temp folder holding the page and state.json (never the repo),
# on 127.0.0.1, and rewrites state.json every few seconds.
#
# Usage: scripts/factory/cockpit.sh            serve on http://127.0.0.1:$FACTORY_COCKPIT_PORT (7357)
#        FACTORY_COCKPIT_HOSTS="<ide host or .suffix>"   behind a cloud IDE's port forwarding
#        FACTORY_COCKPIT_BIND=0.0.0.0                    only if the forwarding can't reach loopback (warns)
#        scripts/factory/cockpit.sh --once DIR write cockpit.html and state.json to DIR, then exit
# Interval: $FACTORY_COCKPIT_EVERY seconds (default 3). Stop with Ctrl+C.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

snapshot() {                             # <dir>
  local tmp="$1/state.json.tmp"
  if bash "$here/status.sh" --all --json > "$tmp" 2>"$1/status.err"; then mv "$tmp" "$1/state.json"; else rm -f "$tmp"; fi
}

shared="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/pi-factory"
# D258: merged missions are read once and kept here, in the git folder.
export FACTORY_STATUS_CACHE="$shared/cockpit"; mkdir -p "$FACTORY_STATUS_CACHE" 2>/dev/null || unset FACTORY_STATUS_CACHE

if [ "${1:-}" = "--once" ]; then
  out="${2:?usage: cockpit.sh --once <dir>}"; mkdir -p "$out"
  cp "$here/cockpit.html" "$out/index.html"; snapshot "$out"
  [ -f "$out/state.json" ] || die "snapshot failed: $(cat "$out/status.err")"
  echo "cockpit: $out/index.html (state.json written)"; exit 0
fi

port="${FACTORY_COCKPIT_PORT:-7357}"; every="${FACTORY_COCKPIT_EVERY:-3}"
# Behind a cloud IDE's port forwarding, the browser sends the IDE's host name,
# not 127.0.0.1: list it (or a suffix starting with ".") in FACTORY_COCKPIT_HOSTS.
# The address stays loopback unless FACTORY_COCKPIT_BIND says otherwise.
bind="${FACTORY_COCKPIT_BIND:-127.0.0.1}"; extra="${FACTORY_COCKPIT_HOSTS:-}"
case "$bind" in
  127.*|localhost|::1) ;;
  *) echo "cockpit: WARNING: listening on $bind: anyone who can reach this machine on port $port can read the missions' state (specs, decisions, verdicts)." >&2
     [ -n "$extra" ] || echo "cockpit: and only the Host names in FACTORY_COCKPIT_HOSTS (plus localhost) are answered: set it, or every request is refused." >&2 ;;
esac
site="$(mktemp -d)"; cp "$here/cockpit.html" "$site/index.html"
# D121: one archived run on demand (run.json?m=<mission>&r=<run folder>), never in the snapshot.
archive="$shared/archive"
# D130: the gate page reads one mission's spec, critique and amendments (gate.json?m=<mission>).
missions="$(pwd)/$FACTORY_DIR"
# The page opens at once and says it is reading. The totals across missions take
# seconds and change slowly: every 10 minutes, on their own (D258).
export FACTORY_STATUS_METRICS="$site/metrics.json"
( while :; do snapshot "$site"; sleep "$every"; done ) & loop=$!
( while :; do if bash "$here/metrics.sh" --all --json > "$site/metrics.tmp" 2>/dev/null; then mv "$site/metrics.tmp" "$site/metrics.json"; fi; sleep 600; done ) & totals=$!
srv=""
trap 'kill $loop $totals $srv 2>/dev/null; rm -rf "$site"' EXIT
trap 'exit 0' INT TERM
echo "cockpit: http://127.0.0.1:$port  (on $bind; read-only; Ctrl+C to stop)${extra:+; also answers Host $extra}"
SITE="$site" ARCHIVE="${FACTORY_ARCHIVE_DIR:-$archive}" DETAIL="$here/run-detail.mjs" GATE="$here/gate-doc.mjs" MISSIONS="$missions" PORT="$port" BIND="$bind" EXTRA="$extra" node -e '
const http = require("http"), fs = require("fs"), path = require("path"), { execFile } = require("child_process");
const site = process.env.SITE, types = { ".html": "text/html; charset=utf-8", ".json": "application/json" };
const port = Number(process.env.PORT), hosts = [`127.0.0.1:${port}`, `localhost:${port}`];
// Extra names a forwarding proxy sends: exact (with or without the port), or a suffix starting with ".".
const extra = String(process.env.EXTRA || "").toLowerCase().split(/\s+/).filter(Boolean);
const allowed = (h) => { const name = h.replace(/:\d+$/, "");
  return hosts.includes(h) || extra.some((e) => e === h || e === name || (e.startsWith(".") && name.endsWith(e))); };
const refused = new Set();
http.createServer((req, res) => {
  // Only names we were told about: a page elsewhere cannot rebind a domain to us (DNS rebinding).
  const h = String(req.headers.host || "").toLowerCase();
  if (!allowed(h)) {
    if (!refused.has(h)) { refused.add(h); console.error(`cockpit: refused Host ${h || "(none)"}: if your IDE forwards from that name, add it to FACTORY_COCKPIT_HOSTS`); }
    res.writeHead(403); return res.end("cockpit: this Host is not allowed (FACTORY_COCKPIT_HOSTS)"); }
  const url = new URL(req.url, "http://x");
  if (url.pathname === "/run.json") {
    const m = url.searchParams.get("m") || "", r = url.searchParams.get("r") || "", safe = /^[\w.-]+$/;
    if (!safe.test(m) || !safe.test(r) || m.startsWith(".") || r.startsWith(".")) { res.writeHead(400); return res.end(); }
    return execFile(process.execPath, [process.env.DETAIL, process.env.ARCHIVE, m, r], { maxBuffer: 16 << 20, timeout: 10000 }, (err, out) => {
      if (err || !out.trim()) { res.writeHead(404); return res.end("no such archived run"); }
      res.writeHead(200, { "Content-Type": types[".json"], "Cache-Control": "no-store" }); res.end(out);
    });
  }
  if (url.pathname === "/gate.json") {
    const m = url.searchParams.get("m") || "";
    if (!/^[\w.-]+$/.test(m) || m.startsWith(".")) { res.writeHead(400); return res.end(); }
    return execFile(process.execPath, [process.env.GATE, process.env.MISSIONS, m], { maxBuffer: 16 << 20, timeout: 10000 }, (err, out) => {
      if (err || !out.trim()) { res.writeHead(404); return res.end("no such mission"); }
      res.writeHead(200, { "Content-Type": types[".json"], "Cache-Control": "no-store" }); res.end(out);
    });
  }
  const name = req.url.split("?")[0] === "/" ? "index.html" : path.basename(req.url.split("?")[0]);
  if (!["index.html", "state.json"].includes(name)) { res.writeHead(404); return res.end(); }
  fs.readFile(path.join(site, name), (err, data) => {
    if (err) { res.writeHead(503); return res.end("no snapshot yet"); }
    res.writeHead(200, { "Content-Type": types[path.extname(name)], "Cache-Control": "no-store" }); res.end(data);
  });
}).listen(port, process.env.BIND);
' & srv=$!
wait "$srv"
