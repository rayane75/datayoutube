---
name: run-04
description: Permeabilite linguistique : traversees et barrieres entre pays
disable-model-invocation: true
---

# RUN-04 - Permeabilite linguistique : traversees et barrieres

## Pourquoi
L'asymetrie recherchee n'est pas « une video qui va arriver en France » (c'est
l'original qui arrive, donc de la concurrence) mais « un contenu qui marche
fort ailleurs et qui NE traverse PAS la barriere de la langue ». La demande est
prouvee, l'offre francaise absente. Ce run mesure qui traverse et qui ne
traverse pas. Aucun appel API : tout est derive des champs deja collectes.

## Lire d'abord
`README.md` (sections Semantique, Ce que l'API donne, Evolution du schema),
`docs/ETAT.md` (points 6, 7 et 8).

## A construire

1. **`etc/regions_lang.tsv`** (versionne, editable) : region, langues
   principales ISO 639-1 (ex. BE -> fr,nl ; CH -> de,fr,it ; CA -> en,fr ;
   IN -> hi,en,ta,te...). Pour les 42 regions de `etc/regions.txt`.
   Me lister les cas douteux dans le rapport plutot que trancher en silence.
2. **Vue `video_dim`** : une ligne par video, avec `lang` normalisee sur 2
   lettres (`fr-FR` -> `fr`, `zxx` et valeurs vides -> NULL), `duration_s`,
   `is_short` (`duration_s <= 180`), pays de chaine, `licensed`, categorie,
   jeu/artiste/genre (taxonomie existante), premiere observation par region.
   Periode bornee au 17/08/2026 22h pour les champs qui n'existent pas avant.
3. **Vue `traversee`** : (video, region) ou la video est dans le chart d'une
   region dont `lang` n'est pas une langue principale. Distinguer
   `musique` (la musique traverse naturellement) du reste.
4. **Matrice de permeabilite** `permeabilite(lang_source, region_cible,
   periode)` : parmi les videos de langue X entrees dans le top 20 d'au moins
   une region de langue X, part de celles qui entrent dans le chart de la
   region cible sous 7 jours. Exclure les videos ou la cible figure dans
   `rr_blocked_here` (absence due au blocage, pas a la langue). Exclure les
   fenetres touchees par un trou (vue du run 02 si elle existe, sinon le
   signaler). Calculer separement Music, Gaming, autres.
5. **Vue `barriere_fr`** : videos de langue non francaise, presentes dans au
   moins 3 regions de leur langue avec des `points` eleves (definir le seuil
   depuis la distribution, le documenter), absentes du chart FR apres 7 jours,
   FR non bloque. C'est la matiere premiere des runs 07 et 08.
6. **Export** : `web/data/permeabilite.json` et une section du dashboard
   (matrice + vue tableau), avec le rappel que `views` est global.
7. **README** : section « Langues et barrieres ».

## Verification (montrer les sorties)
- Part de `lang` NULL dans `video_dim` sur la periode valide.
- Controle de coherence : permeabilite `fr -> FR` tres elevee, `fr -> BE` et
  `fr -> CH` elevees, `ja -> FR` faible. Toute incoherence est expliquee.
- Les 10 premieres lignes de `barriere_fr` triees par score, avec le pays
  d'origine, la categorie et le titre.
- Nombre de videos exclues pour blocage geographique.
- `yt-collect` passe toujours ; dashboard sans erreur console.

## Retour arriere
Pures vues et un fichier TSV : les retirer de `export.sh`, supprimer le JSON
et la section.
