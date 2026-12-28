-- s  : les snapshots horaires. union_by_name tolere l'evolution du schema —
--      les passes anterieures a un nouveau champ le portent a NULL.
--      Limite aux passes retenues dans snap (table de export.sh) : si deux
--      fichiers couvrent la meme (region, heure), un seul compte.
CREATE OR REPLACE VIEW s AS
SELECT r.* EXCLUDE (filename)
FROM read_json_auto('data/raw/*.ndjson*', union_by_name = true, filename = true) r
SEMI JOIN (SELECT DISTINCT src, region FROM snap) k
  ON k.region = r.region AND k.src = regexp_extract(r.filename, '([^/]+)\.ndjson', 1)
-- Un .gz dont le .ndjson existe encore est le meme fichier (gzip interrompu).
WHERE regexp_replace(r.filename, '\.gz$', '') = r.filename
   OR regexp_replace(r.filename, '\.gz$', '') NOT IN (SELECT file FROM glob('data/raw/*.ndjson'));

-- ch (chaines) et les vues de langue sont dans sql/langues.sql.

-- cat_ref : libelles officiels des categories, par pays. 31 entrees cote API
--           contre les 15 que le projet codait en dur.
CREATE OR REPLACE VIEW cat_ref AS
SELECT * FROM read_json_auto('data/ref/categories.ndjson');
