-- s  : les snapshots horaires. union_by_name tolere l'evolution du schema —
--      les passes anterieures a un nouveau champ le portent a NULL.
CREATE OR REPLACE VIEW s AS
SELECT * FROM read_json_auto('data/raw/*.ndjson*', union_by_name = true);

-- ch : les chaines, une ligne par passe de collect-meta.sh. `pays` et
--      `abonnes` n'existent que la : videos.list ne les renvoie pas.
--      La derniere observation de chaque chaine fait foi.
CREATE OR REPLACE VIEW ch AS
SELECT * FROM read_json_auto('data/ref/channels-*.ndjson', union_by_name = true)
QUALIFY row_number() OVER (PARTITION BY channel_id ORDER BY ts DESC) = 1;

-- cat_ref : libelles officiels des categories, par pays. 31 entrees cote API
--           contre les 15 que le projet codait en dur.
CREATE OR REPLACE VIEW cat_ref AS
SELECT * FROM read_json_auto('data/ref/categories.ndjson');
