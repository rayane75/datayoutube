# Runs Claude Code - datayoutube : prediction et asymetrie de formats

Objectif : passer d'un observatoire du chart `mostPopular` a un systeme qui repere
(1) les videos qui vont devenir virales, avant qu'elles soient evidentes, et
(2) les **jeux, artistes et formats** qui ont fait leurs preuves a l'etranger
et ne sont pas encore produits par des chaines francaises, pour les produire en premier.

## Ce que l'existant change au plan

- Langue (`lang`), duree (`duration_s`), `topics`, `tags`, `licensedContent`,
  `rr_blocked_here` et pays de chaine sont DEJA collectes. Le run 04 ne coute
  aucun appel API : il ne fait que deriver.
- Le quota est a 11 % (~1 090 u/j). Le suivi 7 jours (run 01) a de la marge.
- Le chart est a ~75 % Gaming + Music en FR. L'asymetrie exploitable passe
  d'abord par la taxonomie existante (jeu, artiste, genre), deterministe et
  deja versionnee. Les embeddings ne servent qu'au reste (« Non identifie »).
- **Aucune purge, jamais.** L'historique est irrecuperable : rien dans ces runs
  ne supprime ni ne reecrit `data/raw/`. Le seul risque de perte, c'est la
  machine : d'ou le run 03 (sauvegarde).
- Un snapshot de chart ne se rattrape pas : une passe manquee est perdue pour
  toujours. La robustesse (run 02) consiste a marquer les trous et a doubler
  le collecteur, pas a rattraper.
- `views` est GLOBAL. Toute cible de viralite se definit sur le compteur
  mondial et le nombre de pays, jamais sur des « vues par pays ».

## Mode d'emploi

1. Regles : deja ajoutees a `CLAUDE.md` ; runs : skills dans `.claude/skills/run-XX/` ;
   relecture : sous-agent `.claude/agents/relecteur.md`.
2. Un run = une branche = une session :
   ```
   cd ~/Documents/ME/Projet/datayoutube
   git switch -c run-01-suivi-7j
   ```
   Dans VS Code : nouvelle conversation Claude, mode **Plan**, taper `/run-01`,
   relire le plan, valider. Claude Code execute ensuite.
3. Ne jamais enchainer deux runs dans la meme session.

## Ordre et dependances

| Run | Contenu | Depend de | Quand |
|---|---|---|---|
| 00 | Audit lecture seule, chiffres de dimensionnement -> `docs/ETAT.md` | - | Maintenant |
| 01 | Suivi des stats de toute video detectee pendant 7 jours | 00 | Maintenant : chaque jour perdu l'est pour les tests |
| 02 | Trous de collecte, journal de quota, alertes, dedoublonnage | 00 | Cette semaine |
| 03 | Sauvegarde de l'historique : chiffree, hors machine, restauration testee | 00 | Cette semaine, en priorite |
| 04 | Permeabilite linguistique : traversees et barrieres entre pays | 00 | Semaine 2 |
| 05 | Diffusion des jeux/artistes + clusters de formats pour le reste | 04 | Semaine 2-3 |
| 06 | Backtest prediction virale | 01 + 3-4 semaines de suivi | ~mi-janvier 2027 |
| 07 | Carte de diffusion + backtest « absent en France » | 05 | Semaine 3 |
| 08 | `gap_score`, brief quotidien, roles, memoire des resultats | 07 REUSSI | Seulement si 07 passe |

## Points de decision (a toi, pas a Claude Code)

1. **Destination hors site de la sauvegarde (run 03).** Disque externe,
   autre machine via Tailscale, ou stockage objet (B2, S3...). Le run met en
   place le disque local et prepare la destination distante ; le choix et le
   mot de passe de chiffrement sont a toi.
2. **Apres le run 06.** Si la precision@1 ne depasse pas la base naive de plus
   de 10 % : abandonner l'angle « je l'avais predit » et garder l'angle formats.
3. **Apres le run 07.** Si moins de 10 % des opportunites signalees ont ete
   produites ensuite par une chaine francaise : ne pas construire le run 08.

## Budget de quota (10 000 u/j par defaut ; plafond interne 7 000)

| Poste | Aujourd'hui | Apres les runs |
|---|---|---|
| collect.sh + collect-meta.sh | ~1 090 | ~1 090 |
| Suivi 7 jours (run 01) | - | a dimensionner au run 00, cible <= 3 000 |
| search.list de verification (run 08) | - | <= 1 000 (10 appels) |

Priorite si depassement : chart > suivi 7 jours > channels.list > search.list.

## Plus tard

Le generateur de shorts (`bin/shorts.py`) consommera `web/data/opportunites.json`
et les predictions plutot que le top 10 brut. A rediscuter apres le run 07.
