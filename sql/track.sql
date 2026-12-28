-- Vues du suivi 7 jours, recreees par bin/export.sh a chaque ingestion de
-- data/track/. Table track : src, ts, video_id, views, likes, comments, status.
-- views est le compteur GLOBAL de la video, comme dans snap : jamais des vues
-- dans un pays.

-- track_last : derniere statistique connue de chaque video suivie.
-- statut = celui du dernier releve ("absent" = supprimee, privee ou bloquee) ;
-- les compteurs sont ceux du dernier releve "ok". arg_max_null et non arg_max :
-- arg_max saute un NULL et rendrait un compteur masque par sa valeur d'avant.
CREATE OR REPLACE VIEW track_last AS
SELECT video_id,
       max(ts) AS dernier_releve,
       arg_max(status, ts) AS statut,
       max(ts) FILTER (WHERE status = 'ok') AS ts_ok,
       arg_max_null(views, ts) FILTER (WHERE status = 'ok') AS views,
       arg_max_null(likes, ts) FILTER (WHERE status = 'ok') AS likes,
       arg_max_null(comments, ts) FILTER (WHERE status = 'ok') AS comments,
       count(*) AS releves
FROM track GROUP BY video_id;

-- track_7d : vues a J+1, J+3 et J+7 apres la premiere observation au chart
-- (toutes regions). Pour chaque echeance, le releve "ok" le plus proche, et
-- ecart_jN_h = releve - echeance, en heures. Positif = donnee POSTERIEURE a
-- l'echeance : un backtest qui decide a l'echeance ne doit pas la voir.
-- Seuls comptent les releves a moins de 1,5 h (J+1), 3,5 h (J+3) ou 12,5 h
-- (J+7) de l'echeance, soit un demi-pas de cadence plus la gigue. Sans cette
-- borne, une video vue avant le debut du suivi aurait un « J+1 » pris des
-- jours plus tard. NULL aussi tant que l'echeance n'est pas passee. Une valeur
-- peut encore s'affiner pendant la tolerance qui suit l'echeance.
CREATE OR REPLACE VIEW track_7d AS
WITH p AS (SELECT id video_id, min(ts) premiere FROM snap GROUP BY id),
f AS (SELECT max(ts) t1 FROM track),
r AS (SELECT t.video_id, p.premiere, f.t1, t.views,
             (epoch(t.ts) - epoch(p.premiere)) / 3600.0 age_h
      FROM track t JOIN p USING (video_id), f
      WHERE t.status = 'ok' AND t.views IS NOT NULL)
SELECT video_id, premiere,
       arg_min(views, abs(age_h - 24))
         FILTER (WHERE premiere + INTERVAL 1 DAY <= t1 AND abs(age_h - 24) <= 1.5) vues_j1,
       round(arg_min(age_h - 24, abs(age_h - 24))
         FILTER (WHERE premiere + INTERVAL 1 DAY <= t1 AND abs(age_h - 24) <= 1.5), 1) ecart_j1_h,
       arg_min(views, abs(age_h - 72))
         FILTER (WHERE premiere + INTERVAL 3 DAY <= t1 AND abs(age_h - 72) <= 3.5) vues_j3,
       round(arg_min(age_h - 72, abs(age_h - 72))
         FILTER (WHERE premiere + INTERVAL 3 DAY <= t1 AND abs(age_h - 72) <= 3.5), 1) ecart_j3_h,
       arg_min(views, abs(age_h - 168))
         FILTER (WHERE premiere + INTERVAL 7 DAY <= t1 AND abs(age_h - 168) <= 12.5) vues_j7,
       round(arg_min(age_h - 168, abs(age_h - 168))
         FILTER (WHERE premiere + INTERVAL 7 DAY <= t1 AND abs(age_h - 168) <= 12.5), 1) ecart_j7_h
FROM r GROUP BY video_id, premiere;
