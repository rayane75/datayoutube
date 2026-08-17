#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
cd "$ROOT"
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/_common.sh"
DUCKDB=$(find_duckdb) || exit 1
exec "$DUCKDB" data/yt.duckdb -init sql/init.sql "$@"
