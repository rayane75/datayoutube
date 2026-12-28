-- Passes horaires et trous de collecte. Vues derivees de snap, recreees par
-- bin/export.sh a chaque export. Heures en UTC, comme ts.

-- passes : une ligne par (region, heure) attendue, de la premiere passe de la
-- REGION (30 des 42 regions n'arrivent que le 17/08/2026) a la derniere heure
-- revolue. La borne haute suit l'horloge et non la derniere passe : une panne
-- en cours est un trou, pas une absence de ligne.
-- ponytail: une region retiree de etc/regions.txt resterait en trou ; ajouter
-- une date de fin par region le jour ou cela arrive.
CREATE OR REPLACE VIEW passes AS
WITH p AS (SELECT region, date_trunc('hour', ts) heure, count(*) nb FROM snap GROUP BY ALL),
r AS (SELECT region, min(heure) debut, max(heure) derniere FROM p GROUP BY region),
f AS (SELECT greatest(max(derniere),
                      date_trunc('hour', make_timestamp(epoch_us(now()))) - INTERVAL 1 HOUR) fin FROM r),
a AS (SELECT region, unnest(generate_series(debut, fin, INTERVAL 1 HOUR)) heure FROM r, f)
SELECT a.region, a.heure, p.nb IS NOT NULL AS presente,
       coalesce(p.nb, 0) AS nb_lignes, (p.nb IS NULL)::INT AS trou
FROM a LEFT JOIN p USING (region, heure);

-- completude : part des passes attendues qui sont presentes, en %.
CREATE OR REPLACE VIEW completude AS
WITH f AS (SELECT max(heure) fin FROM passes)
SELECT region,
       round(100.0 * avg(1 - trou) FILTER (heure > fin - INTERVAL 7 DAY), 1) AS jours_7,
       round(100.0 * avg(1 - trou) FILTER (heure > fin - INTERVAL 30 DAY), 1) AS jours_30,
       round(100.0 * avg(1 - trou), 1) AS total
FROM passes, f GROUP BY region;

-- trous_cumul : nombre de trous depuis le debut, par region ; region '*' = au
-- moins une region en trou a cette heure. Sert a fenetre_propre.
CREATE OR REPLACE VIEW trous_cumul AS
WITH t AS (SELECT region, heure, trou FROM passes
           UNION ALL SELECT '*', heure, max(trou) FROM passes GROUP BY heure)
SELECT region, heure, trou, sum(trou) OVER (PARTITION BY region ORDER BY heure) AS cumul FROM t;

-- fenetre_propre(ts_debut, ts_fin [, reg := 'FR']) : vrai si aucune passe ne
-- manque entre ces deux heures, bornes incluses. Sans region : aucune passe
-- d'aucune region. Faux aussi si la fenetre sort de la periode observee.
-- Pour une ENTREE au chart, commencer la fenetre une heure avant : une entree
-- vue juste apres un trou a pu avoir lieu pendant le trou.
CREATE OR REPLACE MACRO fenetre_propre(ts_debut, ts_fin, reg := '*') AS
  coalesce(ts_debut <= ts_fin
    AND (SELECT f.cumul FROM trous_cumul f
         WHERE f.region = reg AND f.heure = date_trunc('hour', ts_fin))
      = (SELECT d.cumul - d.trou FROM trous_cumul d
         WHERE d.region = reg AND d.heure = date_trunc('hour', ts_debut)), false);
