-- Analyses structurelles. Une requete = un bloc, executable seul.
--   bin/db.sh -c "<bloc>"

-- 0. Couverture : passes, trous horaires, volume
SELECT count(*) n, count(DISTINCT ts) passes, count(DISTINCT id) vids,
       min(ts) debut, max(ts) fin FROM s;

WITH h AS (SELECT DISTINCT date_trunc('hour', ts) hh FROM s),
     g AS (SELECT unnest(generate_series((SELECT min(hh) FROM h),
                                         (SELECT max(hh) FROM h), INTERVAL 1 HOUR)) hh)
SELECT g.hh manquante FROM g LEFT JOIN h USING (hh) WHERE h.hh IS NULL ORDER BY 1;

-- 1. Controle semantique : views est bien un compteur GLOBAL
--    (ecart residuel = derive d'horloge intra-passe, les regions sont sondees en serie)
WITH d AS (SELECT ts, id, count(DISTINCT views) nv, max(views)-min(views) ecart
           FROM s GROUP BY ts, id HAVING count(DISTINCT region) > 1)
SELECT count(*) paires, round(100.0*count(*) FILTER (WHERE nv=1)/count(*),2) pct_identiques,
       max(ecart) ecart_max FROM d;

-- 2. Cadence de rafraichissement du chart, par pays
--    Mesure le rythme de YouTube, pas celui du collecteur.
WITH sets AS (SELECT region, ts, list_sort(list(id)) ids FROM s GROUP BY 1,2),
     lag_ AS (SELECT region, ids, lag(ids) OVER (PARTITION BY region ORDER BY ts) prev FROM sets)
SELECT region,
       round(100.0*avg(CASE WHEN ids<>prev THEN 1 ELSE 0 END),1) pct_passes_modifiees,
       round(avg(len(list_filter(ids, lambda x: NOT list_contains(prev, x)))),2) entrees_par_h
FROM lag_ WHERE prev IS NOT NULL GROUP BY region ORDER BY 2 DESC;

-- 3. Renouvellement : videos distinctes vues sur la periode
WITH f AS (SELECT region, id FROM s GROUP BY 1,2)
SELECT region, count(*) vids,
       round(count(*)/(SELECT date_diff('day', min(ts), max(ts)) FROM s)::DOUBLE,1) par_jour
FROM f GROUP BY region ORDER BY 3 DESC;

-- 4. Ouverture du marche : exclusifs vs importes
WITH v AS (SELECT id, count(DISTINCT region) nreg FROM s GROUP BY id),
     r AS (SELECT DISTINCT region, id FROM s)
SELECT region, count(*) vids,
       round(100.0*count(*) FILTER (WHERE nreg=1)/count(*),1) pct_exclusifs,
       round(100.0*count(*) FILTER (WHERE nreg>=6)/count(*),1) pct_transnationaux
FROM r JOIN v USING (id) GROUP BY region ORDER BY 3 DESC;

-- 5. Proximite entre marches (Jaccard sur les catalogues de la periode)
--    pct_du_plus_petit : lecture directionnelle, quelle part du petit marche vient du grand
WITH r AS (SELECT DISTINCT region, id FROM s), c AS (SELECT region, count(*) n FROM r GROUP BY 1)
SELECT a.region r1, b.region r2, count(*) inter,
       round(100.0*count(*)/(ca.n+cb.n-count(*)),1) jaccard,
       round(100.0*count(*)/least(ca.n, cb.n),1) pct_du_plus_petit
FROM r a JOIN r b ON a.id=b.id AND a.region<b.region
JOIN c ca ON ca.region=a.region JOIN c cb ON cb.region=b.region
GROUP BY 1,2,ca.n,cb.n ORDER BY jaccard DESC LIMIT 20;

-- 6. Corridors de diffusion : qui entre en premier sur les hits >= 6 pays
WITH v AS (SELECT id FROM s GROUP BY id HAVING count(DISTINCT region)>=6),
     e AS (SELECT id, region, min(ts) entree FROM s SEMI JOIN v USING (id) GROUP BY 1,2),
     r AS (SELECT id, region, rank() OVER (PARTITION BY id ORDER BY entree) rg FROM e)
SELECT region, count(*) hits, round(avg(rg),2) rang_moyen,
       round(100.0*count(*) FILTER (WHERE rg=1)/count(*),1) pct_dans_le_premier_lot
FROM r GROUP BY region ORDER BY rang_moyen;

-- 7. Mix editorial (part de presence, toutes passes confondues)
WITH c(cat, nom) AS (VALUES ('1','Film & Animation'),('2','Autos'),('10','Musique'),
  ('15','Animaux'),('17','Sport'),('19','Voyage'),('20','Gaming'),('22','People & Blogs'),
  ('23','Comedie'),('24','Divertissement'),('25','Actu & Politique'),('26','Howto & Style'),
  ('27','Education'),('28','Science & Tech'),('29','Associatif')),
t AS (SELECT region, cat, count(*) n FROM s GROUP BY 1,2)
PIVOT (SELECT t.region, coalesce(c.nom, t.cat) nom,
              round(100.0*n/sum(n) OVER (PARTITION BY region),1) pct
       FROM t LEFT JOIN c USING (cat))
ON region USING first(pct) GROUP BY nom ORDER BY nom;

-- 8. Duree de vie dans le chart (bornes exclues pour eviter la troncature)
WITH b AS (SELECT region, id, min(ts) e, max(ts) x FROM s GROUP BY 1,2)
SELECT region, round(median(date_diff('hour', e, x)),1) mediane_h,
       round(quantile_cont(date_diff('hour', e, x), 0.9),1) p90_h
FROM b WHERE e > (SELECT min(ts) + INTERVAL 6 HOUR FROM s)
  AND x < (SELECT max(ts) - INTERVAL 6 HOUR FROM s)
GROUP BY region ORDER BY 2 DESC;

-- 9. Delai publication -> entree dans le chart
WITH e AS (SELECT region, id, any_value(published) pub, min(ts) entree FROM s GROUP BY 1,2)
SELECT region, round(median(date_diff('hour', pub::TIMESTAMP, entree)),1) mediane_h,
       round(quantile_cont(date_diff('hour', pub::TIMESTAMP, entree), 0.9),1) p90_h
FROM e WHERE entree > (SELECT min(ts) + INTERVAL 12 HOUR FROM s)
GROUP BY region ORDER BY 2;

-- 10. Croissance de vues sur la periode (compteur GLOBAL, dedoublonne par ts)
WITH g AS (SELECT id, ts, max(views) v FROM s GROUP BY 1,2),
     d AS (SELECT id, max(v)-min(v) gain, max(v) vmax FROM g GROUP BY id HAVING count(*)>=4),
     p AS (SELECT id, any_value(title) titre, any_value(channel) chaine,
                  count(DISTINCT region) pays, min(rank) meilleur FROM s GROUP BY id)
SELECT p.titre[1:45] titre, p.chaine[1:20] chaine, p.pays, p.meilleur, d.gain, d.vmax
FROM p JOIN d USING (id) ORDER BY d.gain DESC LIMIT 20;

-- ═══════════════════════════════════════════════════════════════════════════
-- Champs ouverts par l'exploitation complete de l'API.
-- 11 a 13 : disponibles pour toutes les passes (rattachement par channel_id).
-- 14 a 18 : uniquement a partir de la passe du 17/08/2026 22h.
-- ═══════════════════════════════════════════════════════════════════════════

-- 11. Production nationale contre import — mesure DIRECTE
--     Le pays de la chaine ne figure pas dans videos.list ; il vient de
--     channels.list, donc de collect-meta.sh.
WITH dv AS (SELECT DISTINCT region, id, channel_id FROM s),
     j AS (SELECT dv.region, ch.pays FROM dv LEFT JOIN ch USING (channel_id))
SELECT region,
       round(100.0*count(*) FILTER (WHERE pays = region)/count(*),1) locale,
       round(100.0*count(*) FILTER (WHERE pays IS NOT NULL AND pays <> region)/count(*),1) importe,
       round(100.0*count(*) FILTER (WHERE pays IS NULL)/count(*),1) inconnue
FROM j GROUP BY region ORDER BY 2 DESC;

-- 12. D'ou vient l'import, pays par pays
WITH dv AS (SELECT DISTINCT region, id, channel_id FROM s),
     j AS (SELECT dv.region, ch.pays FROM dv JOIN ch USING (channel_id) WHERE ch.pays IS NOT NULL),
     t AS (SELECT region, pays, count(*) n, sum(count(*)) OVER (PARTITION BY region) tot
           FROM j GROUP BY 1,2)
SELECT region, string_agg(pays || ' ' || round(100.0*n/tot,0) || '%', ' · ' ORDER BY n DESC) origines
FROM t WHERE 100.0*n/tot >= 6 GROUP BY region ORDER BY region;

-- 13. Taille de chaine : faut-il etre gros pour entrer au chart ?
WITH dv AS (SELECT DISTINCT region, channel_id FROM s)
SELECT dv.region,
       round(median(ch.abonnes)) abonnes_median,
       round(quantile_cont(ch.abonnes, 0.1)) p10,
       round(quantile_cont(ch.abonnes, 0.9)) p90
FROM dv JOIN ch USING (channel_id) WHERE ch.abonnes IS NOT NULL
GROUP BY dv.region ORDER BY 2 DESC;

-- 14. Format : le chart est-il un terrain de Shorts ?
SELECT region,
       round(100.0*count(*) FILTER (WHERE duration_s <= 60)/count(*),1) pct_shorts,
       round(100.0*count(*) FILTER (WHERE duration_s > 1800)/count(*),1) pct_plus_30min,
       round(median(duration_s)/60.0,1) duree_mediane_min
FROM s WHERE duration_s IS NOT NULL GROUP BY region ORDER BY 2 DESC;

-- 15. Langue audio du chart — bien plus direct que tout proxy de catalogue
SELECT region, lang, count(*) n,
       round(100.0*count(*)/sum(count(*)) OVER (PARTITION BY region),1) pct
FROM s WHERE lang IS NOT NULL AND ts = (SELECT max(ts) FROM s)
GROUP BY region, lang QUALIFY pct >= 8 ORDER BY region, n DESC;

-- 16. Topics YouTube : la taxonomie officielle, a comparer au lexique derive
--     de etc/taxonomy/. Elle donne le GENRE ; le lexique donne le JEU.
SELECT t.topic, count(DISTINCT s.id) vids
FROM s, unnest(s.topics) AS t(topic)
WHERE s.ts = (SELECT max(ts) FROM s)
GROUP BY t.topic ORDER BY vids DESC LIMIT 25;

-- 17. Blocage geographique : distinguer « pas populaire ici » de « injouable ici »
--     Sans ce champ, une absence du chart est ambigue.
SELECT any_value(title)[1:50] titre, any_value(rr_mode) restriction,
       any_value(rr_blocked_here) bloque_dans
FROM s WHERE len(rr_blocked_here) > 0 AND ts = (SELECT max(ts) FROM s)
GROUP BY id ORDER BY len(any_value(rr_blocked_here)) DESC LIMIT 20;

-- 18. Direct et premieres : quelle part du chart est de l'evenementiel ?
SELECT region,
       round(100.0*count(*) FILTER (WHERE was_live)/count(*),1) pct_direct,
       round(100.0*count(*) FILTER (WHERE licensed)/count(*),1) pct_sous_licence,
       round(100.0*count(*) FILTER (WHERE caption)/count(*),1) pct_sous_titres
FROM s WHERE ts = (SELECT max(ts) FROM s) GROUP BY region ORDER BY 2 DESC LIMIT 15;
