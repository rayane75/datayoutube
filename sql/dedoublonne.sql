-- Execute par bin/export.sh dans la transaction d'ingestion de snap, apres
-- l'insertion. Deux fichiers peuvent couvrir la meme (region, heure) : second
-- collecteur, ou relance manuelle. Une seule passe reste dans snap ; les
-- fichiers de data/raw/ ne sont pas touches.
--
-- Ordre : la plus complete, puis la plus ancienne, puis le nom de fichier. Un
-- chart compte 44 a 50 videos selon YouTube : au-dela de 45 (seuil d'alerte de
-- collect.sh) une passe est complete. Sans ce palier, une video de plus ou de
-- moins ferait alterner les deux collecteurs d'une heure a l'autre.
DELETE FROM snap USING (
  SELECT region, src, date_trunc('hour', ts) h
  FROM snap WHERE date_trunc('hour', ts) IN (SELECT date_trunc('hour', ts) FROM neuf)
  GROUP BY region, src, date_trunc('hour', ts)
  QUALIFY row_number() OVER (PARTITION BY region, date_trunc('hour', ts)
                             ORDER BY least(count(*), 45) DESC, min(ts), src) > 1) d
WHERE snap.region = d.region AND snap.src = d.src AND date_trunc('hour', snap.ts) = d.h;
