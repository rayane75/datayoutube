-- Diffusion des jeux, artistes, genres et sujets entre pays (couche A, run 05).
-- Rejoue par bin/export-entites.sh a chaque export, apres export-tree.sh qui
-- alimente video_tax et export-langues.sh qui definit ch et entrees. Heures en UTC.

-- video_entite : une ligne par (video, type, entite). jeu, artiste et genre
-- viennent de la taxonomie du projet, topic de l'API (depuis le 17/08/2026 22h).
-- Les videos « Non identifie » n'ont pas de ligne jeu ou artiste. Celles dont le
-- jeu est INFERE de la chaine non plus : la chaine y rattache aussi ses videos
-- d'avant la sortie du jeu, ce qui fausserait la date d'arrivee.
CREATE OR REPLACE TABLE video_entite AS
SELECT id, 'artiste' AS entity_type, g2 AS entity FROM video_tax WHERE src LIKE 'artiste%'
UNION ALL
SELECT id, 'jeu', g2 FROM video_tax WHERE src IN ('titre', 'chaine') AND g2 IS NOT NULL
UNION ALL
SELECT id, 'genre', g1 FROM video_tax
WHERE src = 'artiste' OR (src IN ('titre', 'chaine') AND g2 IS NOT NULL)
UNION ALL
SELECT id, 'topic', unnest(list_distinct(topics))
FROM (SELECT id, arg_max(topics, ts) topics FROM snap WHERE topics IS NOT NULL GROUP BY id);

-- entity_spread : une ligne par (entite, region). points = somme de (51 - rang).
-- n_local_channels : chaines dont le pays declare est la region. C'est ce qui
-- distingue « des createurs locaux s'emparent du jeu » de « une video etrangere
-- voyage ». Une chaine sans pays declare n'est jamais locale : un minorant.
CREATE OR REPLACE TABLE entity_spread AS
SELECT v.entity_type, v.entity, e.region, min(e.premiere) AS first_ts,
       count(*) AS n_videos, count(DISTINCT c.channel_id) AS n_channels,
       count(DISTINCT c.channel_id) FILTER (ch.pays = e.region) AS n_local_channels,
       sum(e.points)::BIGINT AS points
FROM video_entite v JOIN entrees e USING (id)
JOIN (SELECT id, arg_max(channel_id, ts) channel_id FROM snap GROUP BY id) c USING (id)
LEFT JOIN ch ON ch.channel_id = c.channel_id
GROUP BY ALL;

-- entity_first : ordre d'arrivee d'une entite, pays par pays.
--   deja_la    l'entite etait la avant le 25/08/2026. 30 regions n'arrivent que le
--              17/08 : cette date est celle du debut de la collecte, pas une arrivee ;
--   ordre      1 = premier pays. Ex aequo : les pays ou elle etait deja la, et
--              ceux de la meme passe horaire ;
--   apres_trou la passe precedente manque dans la region : l'entite a pu arriver
--              pendant le trou, donc plus tot que first_ts.
CREATE OR REPLACE VIEW entity_first AS
SELECT s.entity_type, s.entity, s.region, s.first_ts,
       s.first_ts < TIMESTAMP '2026-08-25' AS deja_la,
       rank() OVER (PARTITION BY s.entity_type, s.entity
                    ORDER BY greatest(date_trunc('hour', s.first_ts), TIMESTAMP '2026-08-24 23:00')) AS ordre,
       coalesce(p.trou = 1, false) AS apres_trou
FROM entity_spread s
LEFT JOIN passes p ON p.region = s.region
                  AND p.heure = date_trunc('hour', s.first_ts) - INTERVAL 1 HOUR;
