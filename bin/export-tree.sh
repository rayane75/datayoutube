#!/usr/bin/env bash
# Arbre de navigation par pays : categorie > genre > entite > videos.
# Emet un fichier plat par pays ; l'arbre est reconstruit cote client, ce qui
# permet de repivoter (par chaine, par genre) sans re-exporter.
#
# Metrique de classement : points = somme sur les passes de (51 - rang).
# Purement NATIONALE. Ne jamais classer par views, qui est mondial : la
# correlation de rangs entre les deux n'est que de 0,55.
set -uo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
cd "$ROOT"
OUT="${DYT_WEB:-$ROOT/web}/data/tree"
TMP="$OUT/.tmp"
TAX="$ROOT/etc/taxonomy"
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/_common.sh"
DUCKDB=$(find_duckdb) || exit 1
verrou_export || exit 1
mkdir -p "$TMP" "$TAX"
trap 'rm -rf "$TMP"' EXIT

# Lexiques absents = tout tombe dans « Non identifie ». Le pipeline reste vert.
lex() { [[ -s "$TAX/$1" ]] && echo "$TAX/$1" || echo ""; }
JEUX=$(lex jeux.tsv); CHAINES=$(lex jeux_chaines.tsv); ARTISTES=$(lex artistes.tsv)

# Les regions viennent des DONNEES, pas de la config : une region tout juste
# ajoutee a regions.txt n'a encore rien collecte et produirait un fichier vide.
REGIONS=$("$DUCKDB" "$ROOT/data/yt.duckdb" -noheader -list -c "
  SELECT DISTINCT region FROM snap ORDER BY region;" 2>/dev/null)
[[ -z "$REGIONS" ]] && { echo "aucune region dans les donnees" >&2; exit 1; }

{
# snap : table de yt.duckdb, alimentee incrementalement par export.sh.
cat <<'SQL'
CREATE TEMP TABLE cats AS SELECT * FROM (VALUES
  ('1','Film & Animation'),('2','Autos'),('10','Musique'),('15','Animaux'),
  ('17','Sport'),('19','Voyage'),('20','Gaming'),('22','People & Blogs'),
  ('23','Comedie'),('24','Divertissement'),('25','Actu & Politique'),
  ('26','Howto & Style'),('27','Education'),('28','Science & Tech'),
  ('29','Associatif')) t(cat, cat_nom);

-- Une ligne par video, tous pays confondus : sert aux rattachements.
CREATE TEMP TABLE dv AS
-- arg_max(x, ts) : derniere version connue. any_value changeait d'une heure a
-- l'autre pour les ~1 850 videos dont le titre a evolue.
SELECT id, arg_max(cat, ts) cat, arg_max(title, ts) titre, arg_max(channel, ts) chaine,
       arg_max(channel_id, ts) chaine_id, arg_max(published, (ts, published)) publie
FROM snap GROUP BY id;

CREATE TEMP TABLE lex_jeu(jeu VARCHAR, genre VARCHAR, alias VARCHAR);
CREATE TEMP TABLE lex_chaine(chaine VARCHAR, jeu VARCHAR, genre VARCHAR);
CREATE TEMP TABLE lex_artiste(artiste VARCHAR, genre VARCHAR);
SQL

[[ -n "$JEUX" ]] && echo "INSERT INTO lex_jeu SELECT * FROM read_csv('$JEUX', delim='\t', header=true,
  columns={'jeu':'VARCHAR','genre':'VARCHAR','alias':'VARCHAR'});"
[[ -n "$CHAINES" ]] && echo "INSERT INTO lex_chaine SELECT * FROM read_csv('$CHAINES', delim='\t', header=true,
  columns={'chaine':'VARCHAR','jeu':'VARCHAR','genre':'VARCHAR'})
  -- Une chaine rattachee a plusieurs jeux ne dit rien du jeu, et dupliquerait
  -- ses videos dans la jointure : le titre et l'inference decident.
  QUALIFY count(*) OVER (PARTITION BY chaine) = 1;"
[[ -n "$ARTISTES" ]] && echo "INSERT INTO lex_artiste SELECT * FROM read_csv('$ARTISTES', delim='\t', header=true,
  columns={'artiste':'VARCHAR','genre':'VARCHAR'});"

cat <<'SQL'
-- 1. Jeu depuis le titre. L'alias le PLUS LONG gagne : « mario kart » doit
--    battre « mario », sinon la specialisation est perdue.
CREATE TEMP TABLE jeu_titre AS
SELECT id, jeu, genre FROM (
  SELECT d.id, l.jeu, l.genre,
         row_number() OVER (PARTITION BY d.id ORDER BY length(l.alias) DESC, l.jeu) rn
  FROM (SELECT id, lower(titre) t FROM dv WHERE cat = '20') d
  JOIN lex_jeu l ON position(l.alias IN d.t) > 0
) WHERE rn = 1;

-- 2. Propagation par chaine majoritaire : une chaine dont les titres nomment un
--    jeu dans >= 60 % des cas (et au moins 3 fois) transmet ce jeu a ses autres
--    videos. C'est ce qui rattrape les titres qui ne nomment pas le jeu.
CREATE TEMP TABLE jeu_infere AS
WITH c AS (
  SELECT d.chaine_id, j.jeu, j.genre, count(*) n
  FROM dv d JOIN jeu_titre j USING (id) WHERE d.cat = '20'
  GROUP BY 1, 2, 3),
t AS (SELECT chaine_id, sum(n) tot FROM c GROUP BY 1)
SELECT c.chaine_id, c.jeu, c.genre
FROM c JOIN t USING (chaine_id)
WHERE c.n >= 3 AND c.n::DOUBLE / t.tot >= 0.6
QUALIFY row_number() OVER (PARTITION BY c.chaine_id ORDER BY c.n DESC) = 1;

-- 3. Artiste : chaine auto-generee « - Topic », chaine VEVO, ou « Artiste - Titre ».
--    Les graphies d'un meme nom (« KAROL G », « KarolG ») ne font qu'un artiste,
--    sous la plus frequente : cle = lettres et chiffres, sans casse ni accent.
CREATE TEMP MACRO cle(nom) AS coalesce(nullif(
  regexp_replace(lower(strip_accents(nom)), '[^\p{L}\p{N}]', '', 'g'), ''), nom);
CREATE TEMP TABLE artiste_vid AS
WITH b AS (SELECT id, artiste, cle(artiste) k FROM (
SELECT id, nullif(trim(a), '') artiste FROM (
  SELECT id, CASE
    -- « Release - Topic » : chaine generique de YouTube, pas un artiste.
    WHEN chaine LIKE '%- Topic' AND chaine <> 'Release - Topic' THEN regexp_replace(chaine, ' - Topic$', '')
    WHEN lower(chaine) LIKE '%vevo' THEN regexp_replace(chaine, '(?i)vevo$', '')
    WHEN regexp_matches(titre, '^[^-#][^-]{1,39} - ') THEN regexp_extract(titre, '^([^-]{2,40}) - ', 1)
    END a
  FROM dv WHERE cat = '10')) WHERE artiste IS NOT NULL),
nom AS (SELECT k, arg_max(artiste, (n, artiste)) artiste
        FROM (SELECT k, artiste, count(*) n FROM b GROUP BY ALL) GROUP BY k)
SELECT b.id, b.k, nom.artiste FROM b JOIN nom USING (k);

-- 4. Deux niveaux de regroupement, dependants de la categorie.
-- Table persistante : la vue video_dim (sql/langues.sql) s'en sert aussi.
CREATE OR REPLACE TABLE video_tax AS
SELECT d.id,
  CASE d.cat
    WHEN '20' THEN coalesce(jt.genre, lc.genre, ji.genre, 'Non identifié')
    WHEN '10' THEN coalesce(la.genre,
                            CASE WHEN av.artiste IS NOT NULL THEN 'Genre non déterminé' END,
                            'Non identifié')
    ELSE d.chaine END g1,
  CASE d.cat
    WHEN '20' THEN coalesce(jt.jeu, lc.jeu, ji.jeu, d.chaine)
    WHEN '10' THEN coalesce(av.artiste, d.chaine)
    ELSE NULL END g2,
  CASE d.cat
    WHEN '20' THEN CASE WHEN jt.id IS NOT NULL THEN 'titre'
                        WHEN lc.chaine IS NOT NULL THEN 'chaine'
                        WHEN ji.chaine_id IS NOT NULL THEN 'inference'
                        ELSE 'aucun' END
    WHEN '10' THEN CASE WHEN la.genre IS NOT NULL THEN 'artiste'
                        WHEN av.artiste IS NOT NULL THEN 'artiste-sans-genre'
                        ELSE 'aucun' END
    ELSE 'chaine' END src
FROM dv d
LEFT JOIN jeu_titre jt ON jt.id = d.id
LEFT JOIN lex_chaine lc ON lc.chaine = d.chaine
LEFT JOIN jeu_infere ji ON ji.chaine_id = d.chaine_id
LEFT JOIN artiste_vid av ON av.id = d.id
LEFT JOIN (SELECT cle(artiste) k, arg_max(genre, (n, genre)) genre
           FROM (SELECT artiste, genre, count(*) OVER (PARTITION BY cle(artiste), genre) n FROM lex_artiste)
           GROUP BY ALL) la ON la.k = av.k;

-- 5. Statistiques NATIONALES par video et par pays.
CREATE TEMP TABLE vid AS
SELECT region, id, sum(51 - rank)::BIGINT points, count(*) heures,
       min(rank) meilleur, max(views) vues, max(likes) likes
FROM snap GROUP BY region, id;
SQL

# Un fichier par pays. La page n'en charge qu'un a la fois.
for R in $REGIONS; do
cat <<SQL
COPY (
  SELECT v.id, d.titre, d.chaine, d.cat, c.cat_nom, t.g1, t.g2, t.src,
         v.points, v.heures, v.meilleur, v.vues, v.likes,
         strftime(d.publie::TIMESTAMP, '%Y-%m-%d') publie
  FROM vid v JOIN dv d USING (id) JOIN video_tax t USING (id) LEFT JOIN cats c ON c.cat = d.cat
  WHERE v.region = '$R' ORDER BY v.points DESC
) TO '$TMP/$R.json' (FORMAT json, ARRAY true);
SQL
done

cat <<SQL
COPY (
  WITH couv AS (
    SELECT d.cat, count(*) n, count(*) FILTER (WHERE t.src <> 'aucun') identifies
    FROM dv d JOIN video_tax t USING (id) GROUP BY d.cat)
  SELECT (SELECT list(struct_pack(region := region, vids := n))
          FROM (SELECT region, count(DISTINCT id) n FROM vid GROUP BY region ORDER BY region)) pays,
         (SELECT list(struct_pack(cat := cat, n := n, identifies := identifies) ORDER BY cat)
          FROM couv) couverture,
         (SELECT count(*) FROM lex_jeu) alias_jeux,
         (SELECT count(DISTINCT jeu) FROM lex_jeu) jeux,
         (SELECT count(*) FROM lex_artiste) artistes,
         (SELECT max(ts) FROM snap) fin
) TO '$TMP/index.json' (FORMAT json, ARRAY true);
SQL
} | "$DUCKDB" "$ROOT/data/yt.duckdb" -init /dev/null -batch -noheader || {
  echo "export-tree: duckdb KO" >&2; exit 1; }

n=$(ls -1 "$TMP"/*.json 2>/dev/null | wc -l)
(( n < 2 )) && { echo "export-tree incomplet ($n fichiers)" >&2; exit 1; }
for f in "$TMP"/*.json; do
  [[ "$(basename "$f")" == index.json ]] && continue
  mv -f "$f" "$OUT/"
done
mv -f "$TMP/index.json" "$OUT/"
echo "export-tree OK ($n fichiers)"
