---
name: run-01
description: Suivi des statistiques de toute video detectee pendant 7 jours (collect-track, table track)
disable-model-invocation: true
---

# RUN-01 - Suivi des statistiques de toute video detectee pendant 7 jours

## Pourquoi
Aujourd'hui une video n'est observee que tant qu'elle est dans un chart. Celles
qui en sortent tot n'ont plus de statistiques : impossible de savoir si elles
ont « explose » ou cale. Tout backtest de prediction serait biaise (biais du
survivant). Ce run comble ce trou. Chaque jour sans lui est perdu.

## Lire d'abord
`README.md`, `CLAUDE.md` (regles), `docs/ETAT.md` (points 3, 4 et 5 : volume
de nouvelles videos et cout estime).

## A construire

1. **`bin/collect-track.sh`** (bash, meme style que `collect.sh`) :
   - Liste des ids a interroger : videos dont la premiere observation (toutes
     regions) date de moins de 7 jours, filtrees par cadence degressive selon
     l'age depuis la premiere observation : chaque heure si < 24 h, toutes les
     3 h si < 72 h, toutes les 12 h si < 7 jours. Determiner « du » a partir de
     la derniere observation de suivi de la video, pas de l'horloge murale seule.
   - Lecture de la liste depuis `yt.duckdb` en lecture seule, sous le verrou
     existant, en une requete courte.
   - `videos.list?part=statistics&id=<50 ids>` par lots de 50 (1 unite par lot).
   - Sortie : `data/track/AAAAMMJJTHH.ndjson`, une ligne par video :
     `ts, video_id, views, likes, comments, status`. `status = "ok"` si la
     video est dans la reponse, `"absent"` sinon (supprimee, privee, bloquee).
   - Plafond : variable `TRACK_MAX_UNITS` (defaut calcule depuis ETAT.md, au
     plus 300 unites par passe). Si depasse, servir d'abord les videos les
     plus jeunes et journaliser le nombre d'ids reportes.
   - Ecrire le nombre d'unites consommees dans le rapport de passe (le journal
     de quota commun arrive au run 02 : prevoir l'appel d'une fonction que le
     run 02 branchera, ou ecrire deja dans `data/quota/AAAA-MM-JJ.tsv`).
2. **Ingestion** dans `bin/export.sh` : table `track` alimentee
   incrementalement depuis `data/track/*.ndjson*`, comme `snap` depuis
   `data/raw/` (meme repere d'ingestion ou un repere dedie). Les fichiers de
   plus de 2 jours sont gzippes comme pour `raw`.
3. **Vue `track_last`** : derniere statistique connue par video, et vue
   `track_7d` : vues a J+1, J+3, J+7 apres premiere observation (valeur la plus
   proche, avec l'ecart en heures).
4. **systemd** : `yt-track.service` + `yt-track.timer`, horaire, decale de
   20 minutes par rapport a `yt-collect` pour ne pas se battre pour le verrou.
   `OnFailure=yt-alert.service`. Installation par `systemctl --user link`.
5. **README** : section « Suivi 7 jours » + ligne dans « Quota et volume ».

## Hors perimetre
Aucune modele, aucune prediction. Pas de detection avant entree dans un chart
(surveillance de chaines) : sera decidee apres le run 06.

## Verification (montrer les sorties)
- `bin/collect-track.sh` lance a la main : un fichier dans `data/track/`, nombre
  de lignes = nombre d'ids dus, unites consommees affichees.
- Relancer immediatement : 0 ou presque 0 id du (la cadence fonctionne).
- Apres `bin/export.sh` : `SELECT count(*), count(DISTINCT video_id) FROM track;`
- Preuve que le trou est comble : une video sortie de tous les charts depuis
  plus de 3 h a des lignes `track` posterieures a sa derniere ligne `snap`.
- `systemctl --user start yt-track.service` puis `journalctl --user -u yt-track -n 30`.
- `yt-collect` passe toujours (voir regles).

## Retour arriere
`systemctl --user disable --now yt-track.timer`, retirer l'ingestion de
`track` dans `export.sh`. `data/track/` peut etre conserve ou supprime :
aucune autre donnee n'en depend.
