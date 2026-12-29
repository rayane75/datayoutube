#!/usr/bin/env bash
# Diffusion des jeux, artistes et genres entre pays -> web/data/entites.json.
# Recree aussi les tables de sql/entites.sql. Lance par export.sh, en dernier :
# video_tax vient de export-tree.sh, ch et entrees de export-langues.sh.
set -uo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
cd "$ROOT"
. "$ROOT/bin/_common.sh"
DUCKDB=$(find_duckdb) || exit 1
OUT="${DYT_WEB:-$ROOT/web}/data"
TMP="$OUT/.entites.partial"
verrou_export || exit 1
trap 'rm -f "$TMP"' EXIT

# En dessous, il n'y a pas de diffusion a montrer, et le fichier decuplerait.
MIN_REGIONS=3

# Une entite par ligne de JSON ; `r` : une liste compacte par pays, dans l'ordre
# de web/js/explorer/diffusion.js.
"$DUCKDB" "$ROOT/data/yt.duckdb" -init /dev/null -batch -bail -noheader <<SQL || { echo "export-entites: duckdb KO" >&2; exit 1; }
BEGIN;
.read sql/entites.sql
COMMIT;
COPY (
  SELECT s.entity_type t, s.entity e,
         list([s.region, strftime(s.first_ts, '%Y-%m-%dT%H:%M'), f.ordre::VARCHAR, f.deja_la::INT::VARCHAR,
               f.apres_trou::INT::VARCHAR, s.n_videos::VARCHAR, s.n_channels::VARCHAR,
               s.n_local_channels::VARCHAR, s.points::VARCHAR] ORDER BY f.ordre, s.points DESC) r
  FROM entity_spread s JOIN entity_first f USING (entity_type, entity, region)
  WHERE s.entity_type <> 'topic'
  GROUP BY 1, 2 HAVING count(*) >= $MIN_REGIONS ORDER BY 1, 2
) TO '$TMP' (FORMAT json, ARRAY true);
SQL

jq -e 'type == "array"' "$TMP" >/dev/null \
  || { echo "export-entites: fichier invalide, ancien garde" >&2; exit 1; }
mv -f "$TMP" "$OUT/entites.json"
echo "export-entites OK"
