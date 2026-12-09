---
name: run-08
description: Opportunites quotidiennes : score, brief, roles, memoire des resultats
disable-model-invocation: true
---

# RUN-08 - Opportunites quotidiennes : score, brief, roles, memoire

## Prerequis
`docs/BACKTEST-GAP.md` au verdict REUSSI. Sinon, ne pas lancer ce run et me
le dire.

## Objectif
Chaque jour, un brief pret a tourner : 1 sujet retenu (et 4 en reserve) que
je peux produire en francais avant les autres, avec ses preuves. Le systeme
prepare le travail a ma place et apprend de ce que je produis.

## Roles (un script ou une etape chacun, sorties lisibles separement)

1. **Detecteur** (`bin/opps-detect`) : calcule `gap_score(sujet, FR)` =
   preuve ailleurs x absence en France x barriere de langue (run 04) x
   fenetre restante (delai median du run 07 moins anciennete du signal).
   Ponderations initiales issues du backtest, stockees dans
   `etc/opps_weights.tsv`. Ecarte les sujets bloques en FR (`rr_blocked_here`).
2. **Relecteur** (`bin/opps-review`), independant du detecteur : pour les
   5 premiers, verifie l'absence reelle en France par `search.list`
   (`regionCode=FR`, `relevanceLanguage=fr`, mots-cles du sujet ; 100 unites
   par appel, plafond 10 appels/jour = 1 000 u/j, journalises). Signale aussi
   les formats trop « signes » (plus de 80 % des vues d'origine sur une seule
   chaine : refaire le budget, pas le format) et les sujets ou une chaine
   francaise est apparue depuis le calcul. Peut retrograder, jamais promouvoir.
3. **Strategiste** (`bin/opps-brief`) : retient 1 sujet + 4 reserves et ecrit
   `data/briefs/AAAA-MM-JJ.md` : pays d'origine, chiffres de preuve, chaines
   locales (ids), fenetre estimee, angle propose (concept a refaire, duree
   cible, idee d'accroche), rappel « concept seulement, rien d'identique a
   l'original ». Briefs conserves (historique de ce qui a ete propose).
4. **Memoire** : `data/resultats.tsv` (date, sujet, score, produit oui/non,
   url de ma video, vues J+2, J+7 que je saisirai ou que le suivi peut
   recuperer si la video est sur YouTube). Rapport mensuel
   `docs/CALIBRATION-AAAA-MM.md` : correlation de rang entre score et
   resultat, propositions de nouvelles ponderations. Les ponderations ne
   changent qu'apres ma validation.

## Integration
- `yt-opps.service` + `.timer`, une fois par jour a 16:40, apres une
  ingestion ; notification « N opportunites, brief pret » via le meme
  mecanisme que `bin/alert.sh`.
- `web/data/opportunites.json` + page ou section statique (tableau des
  opportunites du jour, etat du relecteur).
- README : section « Opportunites » + quota.

## Verification (montrer les sorties)
- Un brief genere de bout en bout sur les donnees du jour.
- Le relecteur a bien retrograde au moins un cas lors d'un test (fournir un
  cas construit si aucun naturel).
- Quota du jour <= 7 000 dans le journal.
- `yt-collect` passe toujours.

## Retour arriere
Desactiver `yt-opps.timer`. Rien d'autre ne depend de ces sorties.
