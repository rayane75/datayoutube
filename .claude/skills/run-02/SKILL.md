---
name: run-02
description: Trous de collecte, journal de quota, alertes, dedoublonnage
disable-model-invocation: true
---

# RUN-02 - Trous de collecte, journal de quota, alertes, dedoublonnage

## Pourquoi
~15 % des passes horaires manquent. Un snapshot de chart ne se rattrape pas :
une passe perdue l'est pour toujours. Les mesures de delai entre pays (runs 06
et 07) sont faussees si les trous ne sont pas marques. Et les runs suivants
ajoutent des appels API : il faut un journal de quota fiable.

## Lire d'abord
`README.md` (sections systemd, Alerte, Quota), `docs/ETAT.md` (point 2).

## A construire

1. **Journal de quota commun** : `bin/lib/quota.sh` (fonction `quota_log
   <script> <unites>`), qui ajoute une ligne horodatee a
   `data/quota/AAAA-MM-JJ.tsv`. Brancher `collect.sh`, `collect-meta.sh` et
   `collect-track.sh`. Fonction `quota_today` qui renvoie le total du jour.
   Chaque collecteur refuse de demarrer si `quota_today` + son cout prevu
   depasse 7 000, et le journalise.
2. **Table des passes** : vue `passes(region, heure, presente, nb_lignes)`
   derivee de `snap` pour chaque heure attendue depuis la premiere passe ;
   colonne `trou` = 1 si absente. Vue `completude(region, jours_7, jours_30,
   total)`. Toute analyse future de delai doit pouvoir exclure les fenetres
   qui touchent un trou : fournir une macro ou vue `fenetre_propre(ts_debut,
   ts_fin)`.
3. **Dedoublonnage a l'ingestion** : si deux fichiers couvrent la meme
   (region, heure) - cas d'un second collecteur - ne garder qu'une passe,
   deterministiquement (la plus complete, puis la plus ancienne). Prepare la
   redondance sans la deployer.
4. **Alerte de trous** : en plus de l'alerte existante (dashboard > 3 h de
   retard), une verification quotidienne qui notifie (via le meme mecanisme
   que `bin/alert.sh`) si au moins 2 passes manquent sur les dernieres 24 h,
   ou si le quota du jour depasse 7 000. Unite `yt-health.service/.timer`.
5. **Dashboard** : `web/data/sante.json` (completude par region, trous
   recents, quota des 14 derniers jours) et une section courte avec vue
   tableau, ou un bloc dans l'explorateur. Statique, sans dependance.
6. **Documentation de la redondance** (sans deployer) : section README
   decrivant un second collecteur sur une autre machine (VPS), meme cle ou cle
   (une seule cle suffit : le quota est a 11 % ; deux machines decalees de
   30 min), rapatriement par `rsync` dans `data/raw/`, le
   dedoublonnage faisant le reste.

## Verification (montrer les sorties)
- `quota_today` renvoie un total coherent avec le tableau du README.
- `SELECT * FROM completude ORDER BY total LIMIT 10;`
- Test du dedoublonnage : copier un fichier de passe sous un autre nom dans
  un repertoire de test, ingerer dans une base temporaire, verifier qu'une
  seule passe est comptee. Ne pas toucher a `data/yt.duckdb` pour ce test.
- `systemctl --user start yt-health.service` -> notification recue si des
  trous existent sur 24 h (sinon simuler avec une base de test).
- `yt-collect` passe toujours.

## Retour arriere
Desactiver `yt-health.timer` ; retirer les appels `quota_log` (ils sont
non bloquants sauf le refus au-dela de 7 000, desactivable par variable
`QUOTA_GUARD=0`). Les vues sont de pures derivations.
