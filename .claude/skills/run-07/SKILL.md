---
name: run-07
description: Carte de diffusion et backtest des sujets prouves ailleurs et absents en France
disable-model-invocation: true
---

# RUN-07 - Carte de diffusion et backtest « prouve ailleurs, absent en France »

## Question
Quand un jeu, un artiste ou un format est repris par des createurs locaux dans
plusieurs pays mais pas encore en France, une chaine francaise finit-elle par
le produire et entrer dans le chart FR ? En combien de temps ? Si oui, il
existe une fenetre d'action : produire le contenu francais avant les autres.

## Prerequis
Run 05 couche A termine. Couche B seulement si la revue humaine l'a validee
(>= 70 % de clusters coherents). Vue des trous du run 02.

## A construire

1. **Carte de diffusion** `diffusion(region_a, region_b, entity_type, n,
   p_30j, delai_median_h)` : pour les entites (et clusters valides) apparues
   d'abord en A, probabilite d'apparaitre en B sous 30 jours, et delai median.
   Exclure les fenetres touchees par un trou. Distinguer arrivee par chaine
   locale (`n_local_channels`) et arrivee de la video etrangere elle-meme.
2. **Export** `web/data/diffusion.json` + section du dashboard : pour une
   region cible choisie (FR par defaut), d'ou arrivent les sujets, en combien
   de temps. Vue tableau obligatoire.
3. **Backtest** dans `analysis/gap/` : a chaque date hebdomadaire d dans
   l'historique, lister les entites/clusters « prouves ailleurs » (au moins
   3 regions avec au moins 2 chaines locales chacune, dans les 30 jours avant
   d) et ABSENTS en France (aucune chaine francaise dans le chart FR sur ce
   sujet). Les classer par un score simple et documente (nombre de regions,
   points, permeabilite du run 04). Regarder ensuite si, sous 30 jours, une
   chaine francaise entre dans le chart FR sur ce sujet.
4. Separer les resultats Gaming, Music, couche B.

## Livrable
`docs/BACKTEST-GAP.md` : nombre d'opportunites signalees par semaine, taux de
conversion du top 10, delai median (la fenetre), exemples (identifiants et
etiquettes, titres), verdict selon :
- REUSSI : au moins 30 % du top 10 hebdomadaire est ensuite produit par une
  chaine francaise et entre dans le chart FR sous 30 jours ;
- RATE : moins de 10 %. Avant de conclure, verifier sur 20 cas a la main si
  le probleme vient du regroupement (bruit) ou d'une vraie absence d'interet
  du public francais.

## Verification
- Reproductible avec `python analysis/gap/run.py`.
- Controle de bon sens : les jeux sortis mondialement le meme jour ne
  doivent pas apparaitre comme « opportunites » (pas d'avance possible).
- Le sous-agent relecteur cherche les fuites temporelles (information
  posterieure a d utilisee pour signaler).

## Retour arriere
Vues et exports purement derives ; analyses dans `analysis/`.
