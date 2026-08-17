#!/usr/bin/env bash
# Sert web/ en local. Les modules ES ne se chargent pas depuis file://.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
PORT="${1:-8099}"
[[ -f "$ROOT/web/data/meta.json" ]] || "$ROOT/bin/export.sh"
echo "http://127.0.0.1:$PORT"
exec python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$ROOT/web"
