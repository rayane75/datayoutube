-- 1. Empreinte nationale : populaire dans un seul pays
WITH l AS (SELECT * FROM s WHERE ts=(SELECT max(ts) FROM s))
SELECT region, rank, title, channel FROM l
WHERE id IN (SELECT id FROM l GROUP BY id HAVING count(DISTINCT region)=1)
ORDER BY region, rank;

-- 2. Hits transnationaux
WITH l AS (SELECT * FROM s WHERE ts=(SELECT max(ts) FROM s))
SELECT any_value(title) titre, count(DISTINCT region) pays, round(avg(rank),1) rang_moyen
FROM l GROUP BY id HAVING pays>=8 ORDER BY rang_moyen;

-- 3. Velocite 24h  (views = compteur GLOBAL, pas national)
SELECT any_value(title) titre,
       (max(views)-min(views))
       / greatest(date_diff('hour', min(ts::TIMESTAMP), max(ts::TIMESTAMP)),1) vues_h
FROM s WHERE ts::TIMESTAMP > now() - INTERVAL 24 HOUR
GROUP BY id HAVING count(DISTINCT ts)>=2 ORDER BY vues_h DESC LIMIT 20;

-- 4. Corridor : ordre d'apparition pays par pays
--    duckdb ... -c "SET VARIABLE vid='XXXX'; <requete>"
SELECT region, min(ts) entree, min(rank) meilleur_rang
FROM s WHERE id=getvariable('vid') GROUP BY region ORDER BY entree;
