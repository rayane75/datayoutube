-- Langues et barrieres : quelles videos traversent une frontiere linguistique.
-- Vues derivees de snap, recreees par bin/export-langues.sh. Heures en UTC.
--
-- lang est DECLAREE par le createur, pas detectee : 1 a 2 % de codes sans sens.
-- lang, duration_s, licensed et les blocages n'existent que depuis la passe du
-- 17/08/2026 22h : toutes ces vues ignorent les videos disparues avant.
-- Rien ici ne classe par views, qui est un compteur GLOBAL.

-- lang2 : code ISO 639-1. Anciens codes et codes a 3 lettres equivalents
-- ramenes au code courant ; « sans langue » (zxx, und, mul) et le reste : NULL.
CREATE OR REPLACE MACRO lang2(l) AS (
  WITH c AS (SELECT lower(split_part(l, '-', 1)) k)
  SELECT CASE WHEN k = 'iw' THEN 'he' WHEN k = 'in' THEN 'id' WHEN k = 'mo' THEN 'ro'
              WHEN k = 'fil' THEN 'tl' WHEN k IN ('yue', 'cmn') THEN 'zh'
              WHEN k IN ('nb', 'nn') THEN 'no'
              WHEN regexp_full_match(k, '[a-z]{2}') THEN k END FROM c);

-- ch : les chaines, derniere observation de chacune. `pays` et `abonnes`
-- n'existent que la : videos.list ne les renvoie pas.
CREATE OR REPLACE VIEW ch AS
SELECT * FROM read_json_auto('data/ref/channels-*.ndjson', union_by_name = true)
QUALIFY row_number() OVER (PARTITION BY channel_id ORDER BY ts DESC) = 1;

-- regions_lang : une ligne par (region, langue principale), editable a la main.
CREATE OR REPLACE VIEW regions_lang AS
SELECT region, unnest(string_split(langues, ',')) AS lang
FROM read_csv('etc/regions_lang.tsv', delim = '\t', header = true, quote = '',
  columns = {region: 'VARCHAR', langues: 'VARCHAR', note: 'VARCHAR'});

-- entrees : une ligne par (video, region). points = somme de (51 - rang), le
-- classement national du projet.
CREATE OR REPLACE VIEW entrees AS
SELECT id, region, min(ts) AS premiere, min(ts) FILTER (rank <= 20) AS premiere_top20,
       sum(51 - rank)::BIGINT AS points, count(*) AS heures, min(rank) AS meilleur
FROM snap GROUP BY id, region;

-- video_dim : une ligne par video observee depuis le 17/08/2026 22h. Les champs
-- sont ceux de la derniere observation, sauf bloquees : tout pays ou la video a
-- ete bloquee au moins une fois.
CREATE OR REPLACE VIEW video_dim AS
WITH v AS (
  SELECT id, arg_max(title, ts) titre, arg_max(channel_id, ts) channel_id,
         arg_max(channel, ts) chaine, arg_max(cat, ts) cat,
         arg_max(published, ts) publie, lang2(arg_max(lang, ts)) lang,
         arg_max(duration_s, ts) duration_s, arg_max(licensed, ts) licensed
  FROM snap WHERE ts >= TIMESTAMP '2026-08-17 22:00' GROUP BY id),
b AS (SELECT id, list(DISTINCT r) bloquees
      FROM (SELECT id, unnest(rr_blocked_here) r FROM snap WHERE len(rr_blocked_here) > 0) GROUP BY id),
p AS (SELECT id, map_from_entries(list((region, premiere) ORDER BY premiere, region)) premieres
      FROM entrees GROUP BY id)
SELECT v.id, v.titre, v.channel_id, v.chaine, ch.pays AS pays_chaine, v.lang,
       v.duration_s, v.duration_s <= 180 AS is_short, v.licensed, v.cat,
       CASE v.cat WHEN '10' THEN 'Musique' WHEN '20' THEN 'Gaming' ELSE 'Autres' END AS classe,
       CASE WHEN v.cat = '20' AND t.src <> 'aucun' THEN t.g2 END AS jeu,
       CASE WHEN v.cat = '10' AND t.src <> 'aucun' THEN t.g2 END AS artiste,
       CASE WHEN v.cat IN ('10', '20') AND t.src NOT IN ('aucun', 'artiste-sans-genre') THEN t.g1 END AS genre,
       coalesce(b.bloquees, []) AS bloquees, v.publie, p.premieres
FROM v JOIN p USING (id) LEFT JOIN b USING (id) LEFT JOIN video_tax t USING (id)
LEFT JOIN ch USING (channel_id);

-- traversee : la video est au chart d'une region dont sa langue n'est pas une
-- langue principale. musique a part : elle traverse naturellement.
CREATE OR REPLACE VIEW traversee AS
SELECT v.id, e.region, v.lang, v.classe, v.classe = 'Musique' AS musique, v.titre,
       v.chaine, v.pays_chaine, e.premiere, e.points, e.heures, e.meilleur
FROM video_dim v JOIN entrees e USING (id)
WHERE v.lang IS NOT NULL
  AND NOT EXISTS (FROM regions_lang l WHERE l.region = e.region AND l.lang = v.lang);

-- permeabilite : parmi les videos de langue X entrees dans le top 20 d'au moins
-- une region de langue X, part de celles qui sont au chart de la region cible
-- au plus tard 7 jours apres cette entree (avant compte aussi).
--
-- Exclues, video par video et cible par cible, sans regarder le resultat :
--   - fenetre de 7 jours touchee par un trou de la cible, ou pas encore finie
--     (hors_fenetre) ;
--   - video bloquee dans la cible (bloquees) : ce n'est pas la langue.
-- Entrees avant le 25/08/2026 ignorees : 30 regions demarrent le 17/08, une
-- arrivee anterieure dans la cible y serait invisible.
-- region_source = vrai si X est une langue principale de la cible : la cible
-- fournit alors une partie du denominateur, et le taux n'est pas une traversee.
CREATE OR REPLACE VIEW permeabilite AS
WITH src AS (
  SELECT v.id, v.lang, v.classe, v.bloquees, min(e.premiere_top20) e0
  FROM video_dim v JOIN entrees e USING (id)
  JOIN regions_lang l ON l.region = e.region AND l.lang = v.lang
  WHERE e.premiere_top20 IS NOT NULL
  GROUP BY v.id, v.lang, v.classe, v.bloquees
  HAVING min(e.premiere_top20) >= TIMESTAMP '2026-08-25'),
cibles AS (SELECT DISTINCT region FROM regions_lang),
f AS (SELECT region, h, fenetre_propre(h, h + INTERVAL 7 DAY, reg := region) propre
      FROM (SELECT DISTINCT date_trunc('hour', e0) h FROM src), cibles),
j AS (
  SELECT src.lang, c.region, src.classe, strftime(src.e0, '%Y-%m') mois,
         f.propre, list_contains(src.bloquees, c.region) bloquee,
         coalesce(e.premiere <= src.e0 + INTERVAL 7 DAY, false) entree
  FROM src CROSS JOIN cibles c
  JOIN f ON f.region = c.region AND f.h = date_trunc('hour', src.e0)
  LEFT JOIN entrees e ON e.id = src.id AND e.region = c.region)
SELECT lang AS lang_source, region AS region_cible,
       coalesce(mois, 'tout') AS periode, coalesce(classe, 'Toutes') AS classe,
       count(*) FILTER (propre AND NOT bloquee) AS videos,
       count(*) FILTER (propre AND NOT bloquee AND entree) AS entrees,
       round(100.0 * count(*) FILTER (propre AND NOT bloquee AND entree)
             / nullif(count(*) FILTER (propre AND NOT bloquee), 0), 1) AS pct,
       count(*) FILTER (propre AND bloquee) AS bloquees,
       count(*) FILTER (NOT propre) AS hors_fenetre,
       EXISTS (FROM regions_lang l WHERE l.region = j.region AND l.lang = j.lang) AS region_source
FROM j GROUP BY GROUPING SETS ((lang, region, mois, classe), (lang, region, mois),
                               (lang, region, classe), (lang, region));

-- barriere_fr : ce qui marche fort dans sa langue et n'arrive pas en France.
--   - langue connue, autre que le francais, et au moins 3 regions de cette
--     langue touchees. Hors francais, seuls en, es, ar et de en ont 3 sur les 42 :
--     le japonais, le coreen ou le portugais ne peuvent pas y figurer ;
--   - points >= 3 600, cumules dans ces regions : le quart superieur des videos
--     qui en touchent au moins 3 (P75 = 3 629 au 28/12/2026) ;
--   - pas au chart FR dans les 7 jours qui suivent la premiere entree. fr_tardive
--     donne l'entree plus tardive s'il y en a une ;
--   - pas bloquee en FR ;
--   - 7 jours ecoules et au plus 16 passes FR manquantes sur 169 (10 %). Plus
--     souple que permeabilite, qui mesure un taux : ici une heure manquee ne
--     remet pas en cause une absence de 7 jours. trous_fr les compte.
-- points porte sur toute la vie de la video, au-dela des 7 jours : a ne pas
-- utiliser comme variable connue a l'avance dans un backtest.
CREATE OR REPLACE VIEW barriere_fr AS
WITH c AS (
  SELECT v.id, min(e.premiere) premiere, count(*) regions_langue, sum(e.points)::BIGINT points,
         arg_max(e.region, (e.points, e.region)) region_forte,
         list(e.region ORDER BY e.points DESC, e.region) regions
  FROM video_dim v JOIN entrees e USING (id)
  JOIN regions_lang l ON l.region = e.region AND l.lang = v.lang
  WHERE v.lang <> 'fr' AND NOT list_contains(v.bloquees, 'FR')
  GROUP BY v.id HAVING count(*) >= 3 AND sum(e.points) >= 3600)
SELECT c.id, v.titre, v.chaine, v.pays_chaine, v.lang, v.classe, v.jeu, v.artiste, v.genre,
       v.duration_s, v.is_short, c.points, c.regions_langue, c.region_forte, c.regions,
       c.premiere, fr.premiere AS fr_tardive, (b.cumul - a.cumul + a.trou)::INT AS trous_fr
FROM c JOIN video_dim v USING (id)
JOIN trous_cumul a ON a.region = 'FR' AND a.heure = date_trunc('hour', c.premiere)
JOIN trous_cumul b ON b.region = 'FR' AND b.heure = date_trunc('hour', c.premiere) + INTERVAL 7 DAY
LEFT JOIN entrees fr ON fr.id = c.id AND fr.region = 'FR'
WHERE b.cumul - a.cumul + a.trou <= 16
  AND (fr.premiere IS NULL OR fr.premiere > c.premiere + INTERVAL 7 DAY);
