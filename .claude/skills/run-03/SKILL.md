---
name: run-03
description: Sauvegarde restic chiffree de l'historique, hors machine, restauration testee
disable-model-invocation: true
---

# RUN-03 - Sauvegarde de l'historique : chiffree, hors machine, restauration testee

## Pourquoi
L'historique des charts est irrecuperable : une passe perdue ne se rattrape
jamais, et tout le projet (backtests, diffusion, prediction) repose dessus.
Aujourd'hui il vit sur un seul disque. Ce run met en place une sauvegarde
3-2-1 (3 copies, 2 supports, 1 hors site) dont la restauration est PROUVEE.
Une sauvegarde jamais restauree n'est pas une sauvegarde.

## Lire d'abord
`README.md`, `CLAUDE.md` (regles), `docs/ETAT.md` (point 9 : volumes,
croissance, sauvegarde existante, disques).

## Ce qui est critique, par ordre
1. `data/raw/` : la source de tout, irrecuperable.
2. `data/track/`, `data/quota/` : irrecuperables aussi.
3. `etc/`, `sql/`, `bin/`, `web/`, `docs/` : deja dans git, mais le depot
   lui-meme doit etre pousse ou sauvegarde.
4. `data/yt.duckdb` : reconstructible depuis `data/raw/`
   (`rm data/.ingest && bin/export.sh`), mais contient les tables derivees
   des runs suivants. Sauvegarder une copie coherente, prise sous le verrou
   d'export (jamais une copie a chaud du fichier ouvert).
5. `data/embeddings/`, `data/thumbs/` (apres le run 05) : recalculables mais
   couteux.

## A construire

1. **Outil : restic** (paquet Debian `restic`) : deduplique, chiffre, verifie.
   Mot de passe dans `~/.config/yt/restic-pass` (mode 600), hors depot. Me
   dire explicitement que perdre ce mot de passe = perdre la sauvegarde, et
   me demander de le noter ailleurs (gestionnaire de mots de passe).
2. **Destination 1 (locale, maintenant)** : disque externe ou second disque
   si `docs/ETAT.md` en a trouve un ; sinon me demander avant de choisir.
3. **Destination 2 (hors site, preparee)** : script et variables prets pour
   un depot restic distant (SFTP vers une autre machine via Tailscale, ou
   stockage objet type B2/S3). Ne pas creer de compte ni saisir d'identifiant :
   me laisser renseigner `~/.config/yt/restic-remote.env` (mode 600).
4. **`bin/backup.sh`** :
   - prend le verrou d'export, copie coherente de `yt.duckdb`
     (`EXPORT DATABASE` ou copie fichier sous verrou), relache le verrou ;
   - `restic backup` des chemins critiques vers chaque destination configuree ;
   - `restic forget` avec politique large : `--keep-daily 14 --keep-weekly 12
     --keep-monthly 36`, sans `--prune` automatique plus d'une fois par mois.
     Les fichiers bruts etant en ajout seul, chaque instantane contient tout
     l'historique ; la politique ne fait perdre aucune donnee tant que les
     originaux sont intacts.
   - ecrit le resultat (succes, taille ajoutee, duree) dans `data/backup.log`.
5. **Detection de corruption silencieuse** : manifeste `data/raw.sha256`
   (empreinte de chaque fichier de `data/raw/` et `data/track/` une fois
   gzippe, donc fige). A chaque sauvegarde : tout fichier deja present dont
   l'empreinte change declenche une ALERTE et la sauvegarde ne doit pas
   l'ecraser silencieusement (le garder sous les deux versions dans restic,
   ce que restic fait naturellement, et le signaler). Un fichier qui
   disparait declenche aussi une alerte.
6. **systemd** : `yt-backup.service/.timer` quotidien a 03:40,
   `Persistent=true`, `OnFailure=yt-alert.service`. Plus une verification :
   si la derniere sauvegarde reussie a plus de 36 h, notification (brancher
   sur `yt-health` du run 02 s'il existe, sinon dans ce run).
7. **`bin/restore-test.sh`**, mensuel (timer) : restaure le dernier instantane
   dans un repertoire temporaire, reconstruit une base DuckDB temporaire depuis
   le `data/raw/` restaure, compare `count(*)` de `snap`, nombre de passes et
   premiere/derniere passe avec la base de production. Ecart = alerte.
   Ne touche jamais a `data/` de production.
8. **README** : section « Sauvegarde » (quoi, ou, comment restaurer pas a pas,
   ou est le mot de passe).

## Verification (montrer les sorties)
- Premiere sauvegarde complete : taille, duree.
- `restic check` sans erreur.
- `bin/restore-test.sh` : comptes identiques entre restauration et production.
- Simulation de corruption sur une COPIE de test d'un fichier brut, dans un
  repertoire de test (jamais sur `data/raw/`) : l'alerte se declenche.
- `systemctl --user start yt-backup.service` puis
  `journalctl --user -u yt-backup -n 30`.
- `yt-collect` passe toujours (le verrou pris par la sauvegarde ne bloque pas
  durablement l'export).

## Retour arriere
Desactiver les timers. Les depots restic restent intacts et utilisables.
