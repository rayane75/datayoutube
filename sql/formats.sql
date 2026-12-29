-- Clusters de formats (couche B, run 05). Tables ecrites par bin/formats.py et
-- bin/miniatures.py, vues ci-dessous. cluster_id est RENUMEROTE a chaque calcul :
-- ne jamais le garder ailleurs que dans ces tables.
--
-- format_cluster(video_id, cluster_id, model_version)  sans ligne = bruit
-- cluster_info(cluster_id, model_version, n_videos, n_channels, mots, exemples, n_regions)
-- doublon(video_id, original_id, distance, meme_chaine)  miniature quasi identique

-- cluster_spread : meme forme que entity_spread, par cluster. Une vue : elle suit
-- les nouvelles passes sans recalcul des clusters.
CREATE OR REPLACE VIEW cluster_spread AS
SELECT f.cluster_id, e.region, min(e.premiere) AS first_ts,
       count(*) AS n_videos, count(DISTINCT c.channel_id) AS n_channels,
       count(DISTINCT c.channel_id) FILTER (ch.pays = e.region) AS n_local_channels,
       sum(e.points)::BIGINT AS points
FROM format_cluster f JOIN entrees e ON e.id = f.video_id
JOIN (SELECT id, arg_max(channel_id, ts) channel_id FROM snap GROUP BY id) c ON c.id = f.video_id
LEFT JOIN ch ON ch.channel_id = c.channel_id
GROUP BY ALL;
