#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
export PORT
METADATA_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"

run() { /usr/bin/time -p "$@"; }

if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    run npm ci --no-audit --no-fund
  else
    run npm install --no-audit --no-fund
  fi
  if run node -e "const p=require('./package.json'); process.exit(p.scripts?.build ? 0 : 1)"; then
    run npm run build
  fi
fi

if [[ -f "$PROJECT_DIR/dist/index.html" ]]; then
  STATIC_DIR="$PROJECT_DIR/dist"
elif [[ -f "$PROJECT_DIR/public/index.html" ]]; then
  STATIC_DIR="$PROJECT_DIR/dist"
  run mkdir -p "$STATIC_DIR"
  run cp -a "$PROJECT_DIR/public/." "$STATIC_DIR/"
elif [[ -f "$PROJECT_DIR/index.html" ]]; then
  STATIC_DIR="$PROJECT_DIR"
else
  echo "No built index.html found in dist/, public/, or project root." >&2
  exit 1
fi

run mkdir -p "$METADATA_DIR"
run node - "$PROJECT_DIR" "$STATIC_DIR" "$METADATA_DIR/deployment-output.json" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const [project, directory, output] = process.argv.slice(2);
fs.writeFileSync(output, JSON.stringify({
  project: path.resolve(project),
  directory: path.resolve(directory)
}));
NODE

export STATIC_DIR
run node - "$STATIC_DIR" <<'NODE'
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(process.argv[2]);
const types = {
  '.html': 'text/html; charset=utf-8', '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8', '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg', '.webp': 'image/webp', '.ico': 'image/x-icon'
};
http.createServer((req, res) => {
  let pathname;
  try { pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname); }
  catch { res.writeHead(400).end('Bad request'); return; }
  let file = path.resolve(root, '.' + pathname);
  if (file !== root && !file.startsWith(root + path.sep)) { res.writeHead(403).end('Forbidden'); return; }
  try {
    if (fs.statSync(file).isDirectory()) file = path.join(file, 'index.html');
    const body = fs.readFileSync(file);
    res.writeHead(200, { 'Content-Type': types[path.extname(file).toLowerCase()] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
    res.end(req.method === 'HEAD' ? undefined : body);
  } catch {
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Not found');
  }
}).listen(Number(process.env.PORT || 3000), '0.0.0.0', () => {
  console.log(`Serving ${root} on port ${process.env.PORT || 3000}`);
});
NODE
