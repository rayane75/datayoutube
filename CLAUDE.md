## Regles pour les sessions Claude Code (runs datayoutube)

### Lire avant d'agir
- Lire `README.md` en entier avant toute modification. En particulier :
  `rank` est NATIONAL, `views` est GLOBAL. Ne jamais interpreter `views`
  comme des vues dans un pays. Ne jamais classer par `views` seul.
- Lire `docs/ETAT.md` s'il existe : il contient les chiffres mesures au run 00.

### Architecture a respecter
- Flux unique : API -> NDJSON dans `data/<flux>/` -> ingestion incrementale
  par `bin/export.sh` dans `data/yt.duckdb` -> agregats dans `web/data/*.json`.
  Un collecteur n'ecrit JAMAIS directement dans `yt.duckdb`.
- Tout script qui lit ou ecrit `yt.duckdb` reutilise le mecanisme de verrou
  existant de `collect.sh` / `export.sh`. Ne pas en inventer un autre.
- Schema : les champs nouveaux sont NULL sur l'historique. Toute requete sur
  `duration_s`, `lang`, `topics`, `rr_blocked_here` ou un champ ajoute par un
  run borne la periode ou filtre les NULL.
- Dashboard : statique, aucun build, aucune dependance JS, aucun CDN. Tout
  nouveau graphique a sa vue tableau.
- Conventions : suivre celles du depot (bash pour les collecteurs, noms de
  tables et fichiers existants, README sans accents).
- Python : `.venv/` local, dependances epinglees dans `requirements.txt`.
  Pas de nouvelle dependance sans la justifier dans le rapport.

### Securite et donnees
- La cle API est dans `~/.config/yt/env`. Ne jamais l'afficher, la journaliser,
  la copier dans le depot ou la passer en argument visible dans `ps`.
- AUCUNE purge, aucune expiration, aucune suppression de donnees collectees.
  `data/raw/` et `data/track/` sont en ajout seul : jamais supprimes, jamais
  reecrits (la compression gzip existante est la seule transformation admise).
  Les caches (embeddings, miniatures) sont conserves aussi.
- Toute operation qui modifie `data/yt.duckdb` hors ingestion normale exige
  une copie prealable verifiee.

### Quota
- Chaque nouvel appel API est chiffre en unites/jour dans le rapport ET ajoute
  au tableau « Quota et volume » du README.
- Plafond interne : 7 000 u/j au total. Un script qui risque de le depasser
  tronque son travail (les elements les plus jeunes d'abord) au lieu d'appeler.
- Chaque script qui appelle l'API ecrit sa consommation dans le journal de
  quota (cree au run 02 ; avant lui, l'indiquer dans le rapport).

### Ne pas casser l'existant
- Apres toute modification de `collect.sh`, `export.sh` ou d'une unite
  systemd : `systemctl --user start yt-collect.service`, puis verifier le
  journal (`journalctl --user -u yt-collect -n 50`) et que `web/data/meta.json`
  a avance.
- `sql/analysis.sql` bloc 1 doit toujours passer.

### Fin de chaque run (obligatoire)
1. Executer les commandes de verification du run et montrer leur sortie.
2. Mettre a jour la section concernee du `README.md`.
3. Relecture independante : deleguer au sous-agent `relecteur`
   (`.claude/agents/relecteur.md`) la relecture du diff de la branche.
   Corriger ses points BLOQUANTS, lister les autres dans le rapport.
4. Rapport court en francais : ce qui a change, cout en quota, risques
   restants, procedure de retour arriere.
