# datayoutube

Snapshots horaires du chart `mostPopular` de l'API YouTube Data v3, par pays.

## Semantique — a ne pas confondre
- `rank` : seul signal NATIONAL. Position dans le chart du pays.
- `views` : compteur GLOBAL de la video. Identique quel que soit `region`.
  Ne jamais l'interpreter comme des vues dans le pays.
- Depuis le 21/07/2025 le chart est fortement pondere Gaming/Music
  (~75% du top 50 FR). Peu d'actu, d'education ou de politique.

## Usage
    set -a; . ~/.config/yt/env; set +a
    bin/collect.sh
    bin/db.sh -c "SELECT count(*) FROM s;"

## Cle API
Hors depot : ~/.config/yt/env (mode 600). Jamais dans ce dossier.

## Quota
1 unite/region/passe. 12 regions x 24 passes = 288 u/j sur 10 000.
