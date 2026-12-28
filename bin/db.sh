#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
cd "$ROOT"
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/_common.sh"
DUCKDB=$(find_duckdb) || exit 1
# Meme verrou que export.sh, garde jusqu'a la fin de duckdb : une session ouverte
# fait sauter les exports, la passe suivante rattrape.
exec 201>web/.export.lock
flock -w 300 201 || { echo "base occupee depuis 5 min (web/.export.lock)" >&2; exit 1; }
exec "$DUCKDB" data/yt.duckdb -init sql/init.sql "$@"
