#!/usr/bin/env bash
# Permeabilite linguistique -> web/data/permeabilite.json. Recree aussi les vues
# de sql/langues.sql. Lance par export.sh, apres export-tree.sh qui alimente la
# table video_tax. Aucun appel API.
set -uo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
cd "$ROOT"
. "$ROOT/bin/_common.sh"
DUCKDB=$(find_duckdb) || exit 1
OUT="${DYT_WEB:-$ROOT/web}/data"
TMP="$OUT/.permeabilite.partial"
verrou_export || exit 1
trap 'rm -f "$TMP"' EXIT

# Une region sans langue ferait passer tout son chart pour des traversees.
sans_langue=$(comm -23 <(grep -oE '^[A-Z]{2}' etc/regions.txt | sort) \
                       <(cut -f1 etc/regions_lang.tsv | sort) | xargs)
[[ -z "$sans_langue" ]] || echo "export-langues: a ajouter a etc/regions_lang.tsv : $sans_langue" >&2

# Une langue n'a sa colonne qu'a partir de 100 videos mesurees : en dessous, une
# seule video deplace le taux de plus d'un point. Mediane des cibles, et non
# minimum : une region neuve, encore sans mesure, eliminerait toutes les langues.
MIN_VIDEOS=100
# Une region n'a sa ligne qu'a partir de 50 videos dans chaque langue affichee.
MIN_CELLULE=50

"$DUCKDB" "$ROOT/data/yt.duckdb" -init /dev/null -batch -bail -noheader <<SQL || { echo "export-langues: duckdb KO" >&2; exit 1; }
.read sql/langues.sql
CREATE TEMP TABLE p AS SELECT * FROM permeabilite WHERE periode = 'tout';
CREATE TEMP TABLE langues AS
SELECT lang_source lang FROM p WHERE classe = 'Toutes'
GROUP BY 1 HAVING median(videos) >= $MIN_VIDEOS;
CREATE TEMP TABLE cibles AS
SELECT region_cible region FROM p SEMI JOIN langues ON langues.lang = p.lang_source
WHERE classe = 'Toutes' GROUP BY 1 HAVING min(videos) >= $MIN_CELLULE;
COPY (
  WITH c AS (
    SELECT lang_source l, region_cible r, any_value(region_source) s,
           any_value(videos) FILTER (classe = 'Toutes') n,
           any_value(entrees) FILTER (classe = 'Toutes') e,
           any_value(pct) FILTER (classe = 'Toutes') t,
           any_value(pct) FILTER (classe = 'Gaming') g,
           any_value(pct) FILTER (classe = 'Musique') m,
           any_value(pct) FILTER (classe = 'Autres') a
    FROM p SEMI JOIN langues ON langues.lang = p.lang_source
    SEMI JOIN cibles ON cibles.region = p.region_cible GROUP BY 1, 2)
  SELECT coalesce((SELECT list(c ORDER BY l, r) FROM c), []) cellules,
         (SELECT sum(bloquees)::BIGINT FROM p WHERE classe = 'Toutes') couples_bloques,
         (SELECT round(100.0 * sum(hors_fenetre) / sum(videos + bloquees + hors_fenetre), 1)
          FROM p WHERE classe = 'Toutes') pct_hors_fenetre,
         (SELECT count(*) FROM barriere_fr) barriere_fr,
         (SELECT strftime(max(ts), '%Y-%m-%dT%H:%M') FROM snap) fin
) TO '$TMP' (FORMAT json, ARRAY true);
SQL

# Aucune cellule n'est pas une erreur : il faut plusieurs semaines de collecte
# pour en avoir, et la page masque alors la section.
jq -e '.[0] | .fin != null and (.cellules | type == "array")' "$TMP" >/dev/null \
  || { echo "export-langues: fichier invalide, ancien garde" >&2; exit 1; }
mv -f "$TMP" "$OUT/permeabilite.json"
echo "export-langues OK"
