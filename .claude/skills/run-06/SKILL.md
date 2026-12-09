---
name: run-06
description: Backtest de prediction des videos virales
disable-model-invocation: true
---

# RUN-06 - Backtest : peut-on predire les videos virales avant qu'elles soient evidentes ?

## Prerequis
Au moins 3 a 4 semaines de donnees `track` completes (run 01). Le verifier en
premier et s'arreter si ce n'est pas le cas.

## Question
Au moment ou une video entre pour la premiere fois dans un chart (t0), les
signaux des premieres heures permettent-ils de designer, chaque jour, LA video
qui sera la plus virale a J+7, mieux que la simple lecture « celle qui a deja
le plus de vues » ? Et avec combien d'heures d'avance ?

## Lire d'abord
`README.md`, `docs/ETAT.md`, rapports des runs 01, 02 et 04.

## Construction du jeu de donnees (dans `analysis/viral/`)

- Unite : une video, a t0 + delta, delta dans {3 h, 6 h}.
- Variables, toutes calculees avec des donnees anterieures a t0 + delta :
  vitesse et acceleration des vues (globales), likes/vues, commentaires/vues,
  nombre de regions atteintes et vitesse de gain de regions, meilleur rang
  national, ecart a la mediane de la chaine (vues de ses videos precedentes
  au meme age), abonnes (collect-meta), categorie, langue, `is_short`,
  `licensed`, age de la video a t0.
- Cibles (deux variantes, rapportees separement) :
  (a) dans les 10 % de vues les plus elevees a J+7 parmi les videos detectees
  le meme jour ; (b) atteint au moins 10 regions sous 7 jours.
- Exclure les videos dont la fenetre [t0, t0+delta] touche un trou de collecte.

## Protocole
- Decoupage temporel strict (entrainement sur les semaines anciennes, test
  sur les 7 a 10 derniers jours). Jamais de decoupage aleatoire.
- Base naive : classer par vues a t0 + delta.
- Modeles : regression logistique, puis `HistGradientBoostingClassifier`
  (scikit-learn, pas de nouvelle grosse dependance).
- Metriques par jour de test : precision@1, precision@3, et avance mediane =
  instant ou la video devient « evidente » (top 3 dans au moins 10 regions,
  ou franchissement du seuil de vues de la cible) moins t0 + delta.
- Controle d'artefact : le delai d'entree d'une region a l'autre est-il
  constant quelle que soit la video ? Si oui, c'est la cadence de YouTube,
  pas une diffusion : le signaler.
- Liste explicite des fuites possibles verifiees (variables posterieures,
  chevauchement entre entrainement et test, normalisation calculee sur tout).

## Livrable
`docs/BACKTEST-VIRAL.md` : donnees utilisees, tableau modele vs base naive,
avance mediane, importance des variables, verdict selon :
- REUSSI : precision@1 >= 60 % ET >= 1,5 x la base naive ET avance mediane
  >= 12 h ;
- RATE : precision@1 <= base naive + 10 % ;
- entre les deux : INCERTAIN, avec ce qu'il faudrait de plus.
Si RATE : ecrire ce que changerait une detection avant entree en chart
(surveillance des mises en ligne d'un groupe de chaines via
`playlistItems.list`, 1 unite par chaine) et son cout en quota, sans
l'implementer.

## Verification
- Les chiffres du livrable se reproduisent avec `python analysis/viral/run.py`.
- Le sous-agent relecteur cherche specifiquement les fuites de donnees.

## Retour arriere
Rien en production : tout est dans `analysis/` et `docs/`.
