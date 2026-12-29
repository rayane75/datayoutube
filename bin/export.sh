#!/usr/bin/env bash
# Agrege les ndjson en JSON pre-calcules pour le dashboard web/.
# Idempotent, sans effet de bord sur data/raw. Lance apres chaque passe.
set -uo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
cd "$ROOT"
OUT="${DYT_WEB:-$ROOT/web}/data"
TMP="$OUT/.tmp"
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/_common.sh"
. "$ROOT/bin/lib/quota.sh"
DUCKDB=$(find_duckdb) || exit 1

mkdir -p "$TMP"
exec 201>"$OUT/../.export.lock"
flock -n 201 || { echo "export deja en cours"; exit 0; }
trap 'rm -rf "$TMP"' EXIT

# Ingestion incrementale des ndjson dans yt.duckdb. Relire tout data/raw a
# chaque heure coutait ~4 min de CPU et ~5 Go de RAM, en croissance. Seuls les
# fichiers modifies depuis le dernier passage (repere STAMP) sont relus ; gzip
# conserve le mtime, donc la compression a J+2 ne declenche pas de relecture.
# Un fichier reecrit remplace ses lignes : cle = src (nom sans .ndjson[.gz]).
# Repere absent = reconstruction complete de la table, schema compris : c'est
# ainsi qu'une colonne ajoutee a COLONNES se remplit sur tout l'historique.
# -bail : sans lui, le CLI continue apres une erreur et le COMMIT valide la
# suite. Une reconstruction (DROP) suivie d'un echec de lecture viderait la
# table. Avec lui, la transaction est abandonnee et la table reste intacte.
#   ingest TABLE DIR STAMP COLONNES [SQL_APRES]
ingest() {
  local table=$1 dir=$2 stamp=$3 cols=$4 apres=${5:-} newer=() files list
  [[ -d "$dir" ]] || return 0
  touch "$stamp.next"
  [[ -f "$stamp" ]] && newer=(-newer "$stamp")
  # ! -name '.*' : fichiers temporaires de rsync. awk : un .ndjson et son .gz
  # cote a cote (gzip interrompu) ne comptent qu'une fois, en clair.
  mapfile -t files < <(find "$dir" -maxdepth 1 -name '*.ndjson*' ! -name '.*' "${newer[@]}" \
    | sort | awk '{k = $0; sub(/\.gz$/, "", k)} !vu[k]++')
  if (( ${#files[@]} )); then
    list=$(printf "'%s'," "${files[@]}")
    "$DUCKDB" "$ROOT/data/yt.duckdb" -init /dev/null -batch -bail <<SQL || return 1
BEGIN;
CREATE TEMP TABLE neuf AS
SELECT regexp_extract(filename, '([^/]+)\.ndjson', 1) src, * EXCLUDE (filename)
FROM read_json([${list%,}], format = 'newline_delimited', filename = true, columns = {$cols});
$([[ -f "$stamp" ]] || echo "DROP TABLE IF EXISTS $table;")
CREATE TABLE IF NOT EXISTS $table AS FROM neuf LIMIT 0;
DELETE FROM $table WHERE src IN (SELECT DISTINCT src FROM neuf);
INSERT INTO $table BY NAME SELECT * FROM neuf;
$apres
COMMIT;
SQL
  fi
  mv -f "$stamp.next" "$stamp"
}

# Base absente : toutes les tables sont a reconstruire, quel que soit le repere.
[[ -f data/yt.duckdb ]] || rm -f data/.ingest data/.ingest-track

ingest snap data/raw data/.ingest \
  "ts: 'TIMESTAMP', region: 'VARCHAR', rank: 'BIGINT', id: 'VARCHAR',
   title: 'VARCHAR', channel_id: 'VARCHAR', channel: 'VARCHAR', cat: 'VARCHAR',
   published: 'TIMESTAMP', views: 'BIGINT', likes: 'BIGINT',
   duration_s: 'BIGINT', lang: 'VARCHAR', licensed: 'BOOLEAN',
   rr_blocked_here: 'VARCHAR[]', topics: 'VARCHAR[]'" ".read sql/dedoublonne.sql" \
  || { echo "export: ingestion KO" >&2; exit 1; }

# Suivi 7 jours (bin/collect-track.sh). Un echec ici ne bloque pas le
# dashboard : le repere n'avance pas, la passe suivante reessaie.
# Reconstruction de la seule table track : rm data/.ingest-track
ingest track data/track data/.ingest-track \
  "ts: 'TIMESTAMP', video_id: 'VARCHAR', views: 'BIGINT', likes: 'BIGINT',
   comments: 'BIGINT', status: 'VARCHAR'" ".read sql/track.sql" \
  || echo "export: ingestion track KO, nouvel essai a la prochaine passe" >&2

# Journal de quota : lu s'il existe, vide sinon. auto_detect = false avec
# ignore_errors : un fichier abime (coupure de courant) perd ses lignes
# illisibles, il ne bloque pas le dashboard.
QUOTA_SQL="SELECT NULL::VARCHAR jour, NULL::VARCHAR script, NULL::BIGINT unites WHERE false"
compgen -G 'data/quota/*.tsv' >/dev/null && QUOTA_SQL="
  SELECT regexp_extract(filename, '([0-9-]{10})[^/]*\.tsv', 1) jour, script, unites
  FROM read_csv('data/quota/*.tsv', delim = '\t', header = false, quote = '', filename = true,
    null_padding = true, ignore_errors = true, auto_detect = false,
    columns = {ts: 'VARCHAR', script: 'VARCHAR', unites: 'BIGINT', note: 'VARCHAR'})
  WHERE unites IS NOT NULL"

"$DUCKDB" "$ROOT/data/yt.duckdb" -init /dev/null -batch -noheader <<SQL || { echo "export: duckdb KO" >&2; exit 1; }
-- Vues passes, completude, trous_cumul et macro fenetre_propre.
.read sql/passes.sql

-- Regions assez anciennes pour entrer dans les comparaisons entre pays.
-- Une region ajoutee hier n'a vu passer que quelques videos : elle paraitrait
-- ultra-exclusive et jamais premiere. Elle rejoint les classements d'elle-meme
-- au bout de 7 jours.
CREATE TEMP TABLE reg_ok AS
SELECT region, date_diff('day', min(ts), max(ts)) jours, min(ts) depuis
FROM snap GROUP BY region
HAVING date_diff('day', min(ts), max(ts)) >= 7;

CREATE TEMP VIEW comp AS SELECT snap.* FROM snap SEMI JOIN reg_ok USING (region);

-- Chaines : derniere observation de chacune. Absent = pas encore collecte.
CREATE TEMP TABLE ch AS
SELECT * FROM read_json_auto('data/ref/channels-*.ndjson', union_by_name = true)
QUALIFY row_number() OVER (PARTITION BY channel_id ORDER BY ts DESC) = 1;
CREATE TEMP TABLE cats AS SELECT * FROM (VALUES
  ('1','Film & Animation'),('2','Autos'),('10','Musique'),('15','Animaux'),
  ('17','Sport'),('19','Voyage'),('20','Gaming'),('22','People & Blogs'),
  ('23','Comedie'),('24','Divertissement'),('25','Actu & Politique'),
  ('26','Howto & Style'),('27','Education'),('28','Science & Tech'),
  ('29','Associatif')) t(cat, nom);

-- Etat de la collecte -------------------------------------------------------
COPY (
  WITH k AS (
    SELECT count(*) n_lignes, count(DISTINCT date_trunc('hour', ts)) passes, count(DISTINCT id) vids,
           count(DISTINCT region) regions, min(ts) debut, max(ts) fin
    FROM snap),
  attendu AS (SELECT date_diff('hour', debut, fin) + 1 h FROM k),
  sem AS (
    SELECT count(*) paires,
           round(100.0 * count(*) FILTER (WHERE ecart = 0) / count(*), 2) pct_identiques,
           max(ecart) ecart_max
    -- min/max plutot que count(DISTINCT) : meme resultat, 3x moins de CPU.
    FROM (SELECT max(views) - min(views) ecart
          FROM snap GROUP BY ts, id HAVING min(region) <> max(region)))
  SELECT k.*, attendu.h passes_attendues,
         round(100.0 * k.passes / attendu.h, 1) completude,
         sem.paires, sem.pct_identiques, sem.ecart_max,
         strftime(current_localtimestamp(), '%Y-%m-%dT%H:%M:%S') genere_le
  FROM k, attendu, sem
) TO 'web/data/.tmp/meta.json' (FORMAT json, ARRAY true);

COPY (
  WITH h AS (SELECT DISTINCT date_trunc('hour', ts) hh FROM snap),
       g AS (SELECT unnest(generate_series((SELECT min(hh) FROM h),
                                           (SELECT max(hh) FROM h), INTERVAL 1 HOUR)) hh)
  SELECT strftime(g.hh, '%Y-%m-%dT%H:00') heure
  FROM g LEFT JOIN h USING (hh) WHERE h.hh IS NULL ORDER BY 1
) TO 'web/data/.tmp/trous.json' (FORMAT json, ARRAY true);

-- 1. Cadence de rafraichissement cote YouTube --------------------------------
COPY (
  WITH sets AS (SELECT region, ts, list_sort(list(id)) ids FROM comp GROUP BY 1, 2),
       lg AS (SELECT region, ts, ids,
                     lag(ids) OVER (PARTITION BY region ORDER BY ts) prev FROM sets),
       chg AS (SELECT region, ts, coalesce(ids <> prev, false) c FROM lg),
       runs AS (SELECT region, count(*) gel FROM (
                  SELECT region, sum(c::INT) OVER (PARTITION BY region ORDER BY ts) grp
                  FROM chg) GROUP BY region, grp),
       fige AS (SELECT region, max(gel) max_gel, median(gel) med_gel FROM runs GROUP BY region)
  SELECT lg.region,
         round(100.0 * avg(CASE WHEN ids <> prev THEN 1 ELSE 0 END), 1) pct_modifiees,
         round(avg(len(list_filter(ids, lambda x: NOT list_contains(prev, x)))), 2) entrees_h,
         any_value(fige.max_gel) max_gel_h, any_value(fige.med_gel) med_gel_h
  FROM lg JOIN fige USING (region) WHERE prev IS NOT NULL
  GROUP BY lg.region ORDER BY 2 DESC
) TO 'web/data/.tmp/cadence.json' (FORMAT json, ARRAY true);

-- 2. Regimes de marche : exclusifs vs importes -------------------------------
COPY (
  WITH v AS (SELECT id, count(DISTINCT region) nreg FROM comp GROUP BY id),
       r AS (SELECT DISTINCT region, id FROM comp),
       j AS (SELECT greatest(date_diff('day', min(ts), max(ts)), 1) d FROM comp)
  SELECT region, count(*) vids,
         round(count(*) / (SELECT d FROM j)::DOUBLE, 1) nouveaux_j,
         round(100.0 * count(*) FILTER (WHERE nreg = 1) / count(*), 1) pct_exclusifs,
         round(100.0 * count(*) FILTER (WHERE nreg >= 6) / count(*), 1) pct_transnat
  FROM r JOIN v USING (id) GROUP BY region ORDER BY 4 DESC
) TO 'web/data/.tmp/regimes.json' (FORMAT json, ARRAY true);

-- 3. Matrice de proximite (Jaccard, symetrique + diagonale) ------------------
COPY (
  WITH r AS (SELECT DISTINCT region, id FROM comp),
       c AS (SELECT region, count(*) n FROM r GROUP BY 1)
  SELECT a.region r1, b.region r2, count(*) inter,
         round(100.0 * count(*) / (ca.n + cb.n - count(*)), 1) jaccard,
         round(100.0 * count(*) / least(ca.n, cb.n), 1) pct_petit
  FROM r a JOIN r b ON a.id = b.id
  JOIN c ca ON ca.region = a.region JOIN c cb ON cb.region = b.region
  GROUP BY 1, 2, ca.n, cb.n ORDER BY 1, 2
) TO 'web/data/.tmp/proximite.json' (FORMAT json, ARRAY true);

-- 4. Corridors de diffusion --------------------------------------------------
COPY (
  WITH v AS (SELECT id FROM comp GROUP BY id HAVING count(DISTINCT region) >= 6),
       e AS (SELECT id, region, min(ts) entree FROM comp SEMI JOIN v USING (id) GROUP BY 1, 2),
       rg AS (SELECT id, region, rank() OVER (PARTITION BY id ORDER BY entree) r FROM e)
  SELECT region, count(*) hits, round(avg(r), 2) rang_moyen,
         round(100.0 * count(*) FILTER (WHERE r = 1) / count(*), 1) pct_premier
  FROM rg GROUP BY region ORDER BY 3
) TO 'web/data/.tmp/corridors.json' (FORMAT json, ARRAY true);

-- 5. Mix editorial (5 classes + Autres) --------------------------------------
COPY (
  WITH t AS (
    SELECT region,
           CASE WHEN cats.nom IN ('Gaming','Musique','Divertissement','Film & Animation')
                THEN cats.nom ELSE 'Autres' END nom,
           count(*) n
    FROM comp LEFT JOIN cats USING (cat) GROUP BY 1, 2)
  SELECT region, nom, round(100.0 * n / sum(n) OVER (PARTITION BY region), 1) pct
  FROM t ORDER BY region, nom
) TO 'web/data/.tmp/mix.json' (FORMAT json, ARRAY true);

COPY (
  SELECT region,
         round(100.0 * count(*) FILTER (WHERE cat IN ('25','27')) / count(*), 2) pct_actu_edu,
         round(100.0 * count(*) FILTER (WHERE cat IN ('20','10')) / count(*), 1) pct_gaming_musique
  FROM comp GROUP BY region ORDER BY 3 DESC
) TO 'web/data/.tmp/serieux.json' (FORMAT json, ARRAY true);

-- 6. Vitesse : duree de vie et delai d'entree --------------------------------
COPY (
  WITH b AS (SELECT region, id, min(ts) e, max(ts) x, arg_max(published, (ts, published)) pub FROM comp GROUP BY 1, 2),
       bornes AS (SELECT min(ts) t0, max(ts) t1 FROM comp),
       vie AS (SELECT region,
                      round(median(date_diff('hour', e, x)), 1) vie_med,
                      round(quantile_cont(date_diff('hour', e, x), 0.9), 1) vie_p90
               FROM b, bornes
               WHERE e > t0 + INTERVAL 6 HOUR AND x < t1 - INTERVAL 6 HOUR
               GROUP BY region),
       ttc AS (SELECT region,
                      round(median(date_diff('hour', pub::TIMESTAMP, e)), 1) entree_med,
                      round(quantile_cont(date_diff('hour', pub::TIMESTAMP, e), 0.9), 1) entree_p90
               FROM b, bornes WHERE e > t0 + INTERVAL 12 HOUR GROUP BY region)
  SELECT * FROM vie JOIN ttc USING (region) ORDER BY vie_med DESC
) TO 'web/data/.tmp/vitesse.json' (FORMAT json, ARRAY true);

-- 7. Croissance de vues (compteur GLOBAL, dedoublonne par ts) ----------------
COPY (
  WITH g AS (SELECT id, ts, max(views) v FROM snap GROUP BY 1, 2),
       d AS (SELECT id, max(v) - min(v) gain, max(v) vmax FROM g GROUP BY id HAVING count(*) >= 4),
       -- arg_max(x, ts) : la version la plus recente du titre, pas une au hasard.
       p AS (SELECT id, arg_max(title, ts) titre, arg_max(channel, ts) chaine,
                    count(DISTINCT region) pays, min(rank) meilleur FROM snap GROUP BY id)
  SELECT p.id, p.titre, p.chaine, p.pays, p.meilleur, d.gain, d.vmax
  FROM p JOIN d USING (id) ORDER BY d.gain DESC LIMIT 20
) TO 'web/data/.tmp/croissance.json' (FORMAT json, ARRAY true);

-- 7bis. Origine de production -----------------------------------------------
-- Le pays de la CHAINE, pas celui du chart. C'est la mesure directe de
-- « produit ici » contre « importe » ; le recouvrement de catalogues n'en
-- etait qu'un proxy.
COPY (
  WITH dv AS (SELECT DISTINCT region, id, channel_id FROM comp),
       j AS (SELECT dv.region, ch.pays FROM dv LEFT JOIN ch USING (channel_id))
  SELECT region,
         round(100.0 * count(*) FILTER (WHERE pays = region) / count(*), 1) locale,
         round(100.0 * count(*) FILTER (WHERE pays = 'US' AND region <> 'US') / count(*), 1) etats_unis,
         round(100.0 * count(*) FILTER (WHERE pays IS NOT NULL AND pays <> region
                                          AND NOT (pays = 'US' AND region <> 'US')) / count(*), 1) autre,
         round(100.0 * count(*) FILTER (WHERE pays IS NULL) / count(*), 1) inconnue,
         count(*) vids
  FROM j GROUP BY region ORDER BY locale DESC
) TO 'web/data/.tmp/production.json' (FORMAT json, ARRAY true);

COPY (
  WITH dv AS (SELECT DISTINCT region, id, channel_id FROM comp),
       j AS (SELECT dv.region, ch.pays FROM dv JOIN ch USING (channel_id) WHERE ch.pays IS NOT NULL),
       t AS (SELECT region, pays, count(*) n,
                    sum(count(*)) OVER (PARTITION BY region) tot FROM j GROUP BY 1, 2)
  SELECT region, pays, n, round(100.0 * n / tot, 1) pct
  FROM t WHERE 100.0 * n / tot >= 3 ORDER BY region, n DESC
) TO 'web/data/.tmp/origines.json' (FORMAT json, ARRAY true);

-- 7ter. Le mur : le chart rendu tel qu'il est ------------------------------
-- 50 slots x 72 heures pour un pays. Une colonne = une heure ; comme les rangs
-- vont de 1 a 50 dans l'ordre, elle se reduit a 50 index de video.
--
-- La TENUE se compte sur tout l'historique, pas sur la fenetre affichee. Sinon
-- toutes les videos « entrent » a la colonne 0 et le mur ne montre plus qu'un
-- degrade gauche-droite : un artefact de bord, pas une structure.
COPY (
  WITH fr AS (SELECT ts, rank, id, title, channel FROM snap WHERE region = 'FR' AND rank <= 50),
       tenue AS (SELECT ts, id, row_number() OVER (PARTITION BY id ORDER BY ts) t FROM fr),
       bornes AS (SELECT max(ts) t1 FROM fr),
       f AS (SELECT fr.*, tenue.t FROM fr JOIN tenue USING (ts, id), bornes
             WHERE fr.ts > bornes.t1 - INTERVAL 71 HOUR),
       h AS (SELECT ts, dense_rank() OVER (ORDER BY ts) - 1 col FROM (SELECT DISTINCT ts FROM f)),
       v AS (SELECT id, arg_max(title, ts) t, arg_max(channel, ts) c,
                    dense_rank() OVER (ORDER BY id) - 1 vi
             FROM f GROUP BY id),
       cel AS (SELECT h.col, f.rank, v.vi, f.t FROM f JOIN h USING (ts) JOIN v USING (id)),
       col AS (SELECT col, list(vi ORDER BY rank) ids, list(t ORDER BY rank) tenues
               FROM cel GROUP BY col)
  SELECT (SELECT list(struct_pack(id := id, t := t, c := c) ORDER BY vi) FROM v) videos,
         (SELECT list(ids ORDER BY col) FROM col) cols,
         (SELECT list(tenues ORDER BY col) FROM col) tenues,
         (SELECT list(strftime(ts, '%d/%m %Hh') ORDER BY col) FROM h) heures,
         (SELECT round(corr(rank, t), 3) FROM tenue JOIN fr USING (ts, id)) corr_rang_tenue,
         (SELECT round(median(t)) FROM tenue JOIN fr USING (ts, id) WHERE rank <= 10) tenue_top10,
         (SELECT round(median(t)) FROM tenue JOIN fr USING (ts, id) WHERE rank > 40) tenue_bas10
) TO 'web/data/.tmp/mur.json' (FORMAT json, ARRAY true);

-- 8. Pouls : entrees nouvelles par heure, tous pays --------------------------
COPY (
  WITH f AS (SELECT region, id, min(ts) e FROM snap GROUP BY 1, 2),
       p AS (SELECT DISTINCT ts FROM snap)
  SELECT strftime(p.ts, '%Y-%m-%dT%H:%M') ts,
         count(f.id) entrees
  FROM p LEFT JOIN f ON f.e = p.ts
  GROUP BY p.ts ORDER BY p.ts
) TO 'web/data/.tmp/pouls.json' (FORMAT json, ARRAY true);

-- 9. Dernier chart par pays (top 10) -----------------------------------------
COPY (
  SELECT region, rank, id, title, channel, views
  FROM snap WHERE date_trunc('hour', ts) = (SELECT date_trunc('hour', max(ts)) FROM snap) AND rank <= 10
  ORDER BY region, rank
) TO 'web/data/.tmp/dernier.json' (FORMAT json, ARRAY true);

-- 10. Sante de la collecte ---------------------------------------------------
-- trous : heures consecutives ou il manque au moins une region, 30 jours.
COPY (
  WITH h AS (SELECT heure, sum(trou) manquantes, count(*) attendues FROM passes
             WHERE heure > (SELECT max(heure) FROM passes) - INTERVAL 30 DAY
             GROUP BY heure HAVING sum(trou) > 0),
       g AS (SELECT *, heure - INTERVAL 1 HOUR * row_number() OVER (ORDER BY heure) grp FROM h),
       t AS (SELECT min(heure) debut, max(heure) fin, count(*) heures,
                    max(manquantes)::INT regions, max(attendues) attendues FROM g GROUP BY grp),
       q AS (SELECT jour, script, sum(unites)::BIGINT unites FROM ($QUOTA_SQL)
             WHERE jour > strftime(current_localtimestamp() - INTERVAL 15 DAY, '%Y-%m-%d') GROUP BY ALL),
       j AS (SELECT jour, sum(unites)::BIGINT total,
                    list(struct_pack(script := script, unites := unites) ORDER BY script) scripts
             FROM q GROUP BY jour ORDER BY jour DESC LIMIT 14)
  SELECT (SELECT list(c ORDER BY jours_30, region) FROM completude c) completude,
         coalesce((SELECT list(struct_pack(
             debut := strftime(debut, '%Y-%m-%dT%H:00'), fin := strftime(fin, '%Y-%m-%dT%H:00'),
             heures := heures, regions := regions, attendues := attendues) ORDER BY debut DESC) FROM t), []) trous,
         coalesce((SELECT list(j ORDER BY jour) FROM j), []) quota,
         $QUOTA_MAX quota_max
) TO 'web/data/.tmp/sante.json' (FORMAT json, ARRAY true);
SQL

n=$(ls -1 "$TMP"/*.json 2>/dev/null | wc -l)
(( n < 16 )) && { echo "export incomplet ($n/16 fichiers)" >&2; exit 1; }

# meta.json publie en dernier : c'est le point de bascule vu par le front.
for f in "$TMP"/*.json; do
  [[ "$(basename "$f")" == meta.json ]] && continue
  mv -f "$f" "$OUT/"
done
mv -f "$TMP/meta.json" "$OUT/"
echo "export OK ($n fichiers)"

# Arbre de navigation, langues, puis entites. Chacun publie ses propres fichiers : l'echec
# de l'un n'empeche pas les autres. Le verrou est deja pris ici.
export DYT_VERROU=1
rc=0
"$ROOT/bin/export-tree.sh" || rc=1
"$ROOT/bin/export-langues.sh" || rc=1
"$ROOT/bin/export-entites.sh" || rc=1
exit $rc
