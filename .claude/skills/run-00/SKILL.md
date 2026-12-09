---
name: run-00
description: Audit lecture seule de datayoutube et chiffres de dimensionnement (docs/ETAT.md)
disable-model-invocation: true
---

# RUN-00 - Audit lecture seule et chiffres de dimensionnement

## Contexte
Je veux faire evoluer datayoutube vers (1) la prediction des videos qui vont
devenir virales et (2) la detection de jeux, artistes et formats qui marchent
a l'etranger mais ne sont pas encore produits par des chaines francaises.
Les runs suivants ont besoin de chiffres mesures, pas estimes. Ce run ne
modifie RIEN, sauf la creation de `docs/ETAT.md`.

## Interdits
Aucune ecriture hors `docs/ETAT.md`. Aucun appel API. Aucune modification de
`data/`, `bin/`, `systemd/`, `web/`. Lecture DuckDB uniquement via `bin/db.sh`
(respecter le verrou ; si l'export tourne, attendre).

## A mesurer (chaque chiffre avec la requete SQL qui le produit)

1. **Schema** : tables et vues de `yt.duckdb`, colonnes de `snap`, date de
   premiere et derniere passe, nombre de passes.
2. **Completude** : par region, passes attendues vs presentes depuis le debut ;
   liste des heures entierement manquantes (toutes regions) ; top 10 des plus
   longs trous.
3. **Volume de nouvelles videos** : nombre de `video_id` vus pour la premiere
   fois (toutes regions), par jour, sur les 30 derniers jours : min, mediane, max.
   C'est le chiffre qui dimensionne le run 01.
4. **Sorties de chart** : pour les videos entrees il y a plus de 7 jours,
   distribution de la duree entre premiere et derniere observation (toutes
   regions). Part des videos qui sortent de tous les charts avant 7 jours :
   c'est l'ampleur du biais du survivant actuel.
5. **Estimation du cout du suivi 7 jours** avec la cadence degressive
   suivante : toutes les heures pendant les 24 premieres heures, toutes les
   3 h jusqu'a 72 h, toutes les 12 h jusqu'a 7 jours. Un appel `videos.list`
   = 50 ids = 1 unite. Donner le cout median et le pire jour en u/j.
6. **Composition** : part Gaming / Music / autres par region (dernier mois) ;
   taux « Non identifie » de la taxonomie jeu/artiste ; part de Shorts
   (`duration_s <= 180`).
7. **Remplissage** : `lang` (part NULL depuis le 17/08/2026), pays de chaine,
   `topics`, `tags`.
8. **Chaines locales** : par region, part des videos du chart dont la chaine
   declare ce meme pays. C'est la base du « produit ici vs importe ».
9. **Sauvegarde** : taille de `data/raw/`, `data/yt.duckdb` et du reste de
   `data/` ; croissance par jour ; sauvegarde existante ou non (chercher
   restic, borg, rsync, cron, timers) ; espace libre sur le disque ; disques
   externes montes (`lsblk`, lecture seule).

## Livrable
`docs/ETAT.md` : un tableau par point ci-dessus, la requete sous chaque
tableau, puis une section « Recommandations pour les runs 01 a 05 » qui
signale tout chiffre contredisant les hypotheses suivantes, et une recommandation de sauvegarde (volumes, croissance) :
- suivi 7 jours <= 3 000 u/j ;
- `lang` remplie a plus de 90 % ;
- au moins 30 % des videos sortent des charts avant 7 jours.

## Verification
- `git status` ne montre que `docs/ETAT.md`.
- Chaque chiffre du document est reproductible avec la requete jointe.

Pas de relecture par sous-agent pour ce run ; rapport court a la fin.
