#!/usr/bin/env bash
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
export PORT

# This game is dependency-free; its build step packages the static game into dist/.
/usr/bin/time -p mkdir -p "$PROJECT_DIR/dist"
/usr/bin/time -p cp "$PROJECT_DIR/app/index.html" "$PROJECT_DIR/dist/index.html"
/usr/bin/time -p mkdir -p /home/runner/work/_temp/omgithub-web
PROJECT_DIR="$PROJECT_DIR" /usr/bin/time -p node -e 'const fs=require("node:fs"); fs.writeFileSync("/home/runner/work/_temp/omgithub-web/deployment-output.json", JSON.stringify({project:process.env.PROJECT_DIR,directory:process.env.PROJECT_DIR+"/dist"}))'
cd "$PROJECT_DIR/dist"
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0
