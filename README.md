# datayoutube

Snapshots horaires du chart `mostPopular` de l'API YouTube Data v3, par pays.

## Semantique — a ne pas confondre
- `rank` : seul signal NATIONAL. Position dans le chart du pays.
- `views` : compteur GLOBAL de la video. Identique quel que soit `region`.
  Ne jamais l'interpreter comme des vues dans le pays.
  Verifie en continu : bloc 1 de `sql/analysis.sql` (98,9 % de couples
  multi-pays strictement identiques ; le reste est de la derive d'horloge).
- Depuis le 21/07/2025 le chart est fortement pondere Gaming/Music
  (~75% du top 50 FR). Peu d'actu, d'education ou de politique.

## Usage
    set -a; . ~/.config/yt/env; set +a
    bin/collect.sh                       # une passe : 42 regions -> data/raw/
    bin/collect-meta.sh                  # chaines, categories, regions (1x/jour)
    bin/export.sh                        # agregats -> web/data/*.json + arbre
    bin/serve.sh                         # dashboard sur http://127.0.0.1:8099
    bin/db.sh -c "SELECT count(*) FROM s;"

`bin/collect.sh` et `bin/export.sh` prennent chacun leur verrou : deux passes
simultanees sont impossibles.

## Dashboard
`web/` est statique — pas de build, pas de dependance, pas de CDN. Les modules
ES imposent un serveur : `file://` ne marche pas, d'ou `bin/serve.sh`.

Deux pages :
- `index.html` — l'analyse, dix sections, lecture lineaire.
- `explorer.html` — l'explorateur : pays > categorie > genre > jeu/artiste > videos.

La page d'analyse relit `web/data/meta.json` toutes les 60 s et ne recharge
l'ensemble que si l'horodatage de la derniere passe a bouge. Chaque graphique a
une vue tableau (bouton en bas de carte) : aucune valeur n'est accessible
uniquement au survol. Cliquer une barre pays ou un segment de categorie ouvre
l'explorateur sur la rubrique correspondante.

    web/
      index.html          prose editoriale, un chiffre lie aux donnees par [data-stat]
      explorer.html       navigation arborescente, etat dans l'URL
      css/tokens.css      palette data-viz validee (clair + sombre), echelle typo
      css/hero.css        le mur et le registre typographique de l'ouverture
      fonts/archivo.woff2 Archivo variable, SIL OFL 1.1 (licence jointe)
      js/charts/          barres, empilees, matrice, haltere, points, aire
      js/sections.js      une fonction par section
      js/app.js           chargement, veille, cablage
      js/explorer/        arbre, niveaux, cartes video, routage par hash

## Taxonomie — ce qui vient de l'API et ce qui est derive
L'API ne fournit qu'un `categoryId` PLAT. Il n'existe aucune sous-categorie
« Gaming > action > aventure » cote YouTube. Les niveaux sous la categorie sont
donc derives, et le dashboard le dit explicitement :

| Niveau | Origine |
|---|---|
| Categorie | API (`categoryId`), factuel |
| Genre | lexique curatif, `etc/taxonomy/` |
| Jeu | reconnu dans le titre, puis propage par chaine |
| Artiste | chaine `— Topic`, chaine VEVO, ou motif `Artiste - Titre` |

Regles d'attribution, dans l'ordre :
1. alias trouve dans le titre — l'alias le PLUS LONG gagne, sinon
   « Mario Kart » serait avale par « Mario » ;
2. chaine listee explicitement dans `jeux_chaines.tsv` ;
3. inference : une chaine dont >= 60 % des titres reconnus (et >= 3) pointent
   le meme jeu transmet ce jeu a ses autres videos ;
4. sinon « Non identifie » — jamais reparti au hasard, et le taux de
   rattachement est affiche sur la page.

Les fichiers `etc/taxonomy/*.tsv` sont versionnes et editables a la main.
Corriger un alias faux ne demande qu'un `bin/export-tree.sh`.

    etc/taxonomy/jeux.tsv           jeu, genre, alias   (une ligne par alias)
    etc/taxonomy/jeux_chaines.tsv   chaine, jeu, genre
    etc/taxonomy/artistes.tsv       artiste, genre

`bin/taxonomy-build.py <journal.jsonl> [...]` regenere ces trois fichiers depuis
les journaux d'un run d'analyse de titres. Il applique deux garde-fous
deterministes que ne remplace aucun jugement :
- un alias de moins de 4 caracteres est refuse ;
- un alias revendique par plusieurs jeux n'est garde que pour celui dont le nom
  le contient reellement (« fc 27 » -> EA Sports FC 27, pas FC 26), sinon il est
  supprime partout. Sans cela le departage se ferait par ordre alphabetique.

Controle de sante du lexique, a relancer apres toute edition :

    bin/db.sh -c "SELECT alias, count(DISTINCT jeu) n
                  FROM read_csv('etc/taxonomy/jeux.tsv', delim='\t', header=true)
                  GROUP BY alias HAVING n > 1;"   -- doit etre vide

## L'ouverture : le mur
Le heros de `index.html` est le chart rendu tel qu'il est : 50 slots en hauteur,
une colonne par passe horaire, la teinte encodant depuis combien d'heures la
video est au classement.

La tenue se calcule sur TOUT l'historique, pas sur la fenetre affichee. Sinon
toutes les videos « entrent » a la colonne 0 et le mur ne montre qu'un degrade
gauche-droite : un artefact de bord, pas une structure.

Ce qu'il donne a voir : la correlation entre rang et anciennete vaut **0,009**.
La tenue mediane est de 14 h dans le top 10 et de 12 h aux dix derniers rangs.
Le rang ne dit rien de la duree — il n'y a pas de sommet qui colle.

Typographie : Archivo variable (SIL OFL 1.1, licence dans `web/fonts/`), axe de
chasse conserve et regle a 78 % sur les titres. Sous-ensemble latin, 72 Ko, auto-
hebergee — aucun CDN. Le corps reste en pile systeme.

## Classement national
`points = somme sur les passes de (51 - rang)`. Purement national : une video
longtemps bien placee dans un pays marque plus qu'une video tres vue ailleurs.
Ne jamais classer par `views` — la correlation de rangs entre les deux
classements n'est que de 0,55, ils repondent a des questions differentes.

## Analyses
`sql/analysis.sql` : 19 blocs autonomes, executables un par un.
`bin/export.sh` en est la version qui alimente le dashboard.

## Ce que l'API donne, et ce qu'on en prend

**Le quota se compte PAR APPEL, pas par `part`.** `videos.list` coute 1 unite
qu'on demande un champ ou six parts. Le collecteur initial demandait
`snippet,statistics` et jetait tout le reste de la reponse. On demande
desormais six parts pour le meme prix.

Champs tires du MEME appel, taux de remplissage mesures sur 250 videos :

| Champ | Remplissage | Ce qu'il debloque |
|---|---|---|
| `contentDetails.duration` | 100 % | format, detection des Shorts |
| `snippet.defaultAudioLanguage` | 97 % | langue reelle du chart |
| `topicDetails.topicCategories` | 94 % | taxonomie de genres de YouTube |
| `snippet.tags` | 84 % | mots-cles de l'auteur |
| `contentDetails.licensedContent` | 91 % | contenu d'ayant droit vs amateur |
| `liveStreamingDetails` | 18 % | direct et premieres |
| `contentDetails.caption` | 13 % | sous-titres |
| `contentDetails.regionRestriction` | 9 % | blocage geographique |

`regionRestriction` n'est pas stocke brut (la liste `allowed` fait souvent
1,5 Ko) mais reduit a `rr_blocked_here` : les pays DE NOTRE LISTE ou la video
est injouable. Sans ce champ, une absence du chart est ambigue — un trailer
bloque dans 39 pays sur 42 y paraitrait simplement impopulaire.

`topicCategories` renvoie `Action_game`, `Role-playing_video_game`,
`Simulation_video_game`... : c'est la taxonomie de genres de YouTube, et elle
recoupe le lexique de `etc/taxonomy/`. Les deux sont complementaires — le topic
donne le GENRE, le lexique donne le JEU, que les topics ne nomment pas.

### Ce que videos.list ne donne pas
`channels.list` (1 unite pour 50 chaines) est le seul endroit ou l'on apprend
le **pays de la chaine** (78 % de remplissage), son nombre d'abonnes et sa date
de creation. C'est la mesure directe de « produit ici » contre « importe » ;
le recouvrement de catalogues n'en etait qu'un proxy. Voir `bin/collect-meta.sh`.

`videoCategories.list` expose 31 categories avec libelles localises, contre les
15 que le projet codait en dur. `i18nRegions.list` en liste 111 supportees.

## Cle API
Hors depot : ~/.config/yt/env (mode 600). Jamais dans ce dossier.

## Quota et volume
| Poste | Cout |
|---|---|
| `collect.sh` | 42 regions x 24 passes = **1 008 u/j** |
| `collect-meta.sh` | ~80 u/j (3 200 chaines, categories, regions) |
| **Total** | **~1 090 u/j sur 10 000, soit 11 %** |

`export.sh` et `export-tree.sh` ne consomment aucun quota : ils travaillent sur
la table `snap` de `data/yt.duckdb`, que `export.sh` alimente en n'ingerant que
les ndjson modifies depuis son dernier passage (repere : `data/.ingest`).
Reconstruction complete (~30 s) : `rm data/.ingest && bin/export.sh`. A faire
apres avoir retire ou corrige un fichier de `data/raw/`.

Volume : ~35 Mo/jour en clair, ~7 Mo/jour une fois compresse. Les passes de
plus de 2 jours sont gzippees automatiquement ; DuckDB lit le `.gz` de maniere
transparente via le glob `data/raw/*.ndjson*`.

Pour reduire : retirer des lignes de `etc/regions.txt`. Chaque ligne coute
24 unites par jour.

## Evolution du schema
`read_json_auto(..., union_by_name = true)` tolere l'ajout de champs : les
passes anterieures les portent a NULL. Concretement, `duration_s`, `lang`,
`topics`, `rr_blocked_here` n'existent qu'a partir de la passe du 17/08/2026
22h ; toute requete dessus doit filtrer les NULL ou borner la periode.

Le pays de la chaine, lui, s'applique RETROACTIVEMENT a tout l'historique :
il se rattache par `channel_id`, pas par passe.

## Ajouter une region
Une ligne dans `etc/regions.txt` suffit. Mais une region neuve n'a pas
d'historique : elle paraitrait ultra-exclusive et jamais premiere. Les
graphiques comparatifs de `web/` l'ecartent donc tant qu'elle n'a pas
**7 jours** d'observation (table `reg_ok` dans `bin/export.sh`). Elle y entre
ensuite d'elle-meme. L'explorateur, lui, l'affiche des la premiere passe :
il ne compare pas les pays entre eux.

## systemd
    systemctl --user daemon-reload
    systemctl --user enable --now yt-collect.timer yt-meta.timer

`yt-collect` enchaine collecte puis export ; `ExecStopPost` garantit que
l'export tourne meme quand une region a echoue. `yt-meta` rafraichit une fois
par jour les chaines, les categories et la liste des regions.

Alerte : chaque echec de `yt-collect` lance `yt-alert` (`OnFailure=`), qui
envoie une notification bureau si le dashboard a plus de 3 h de retard
(`bin/alert.sh`). Une passe ratee isolee ne notifie donc pas. A installer une
fois : `systemctl --user link "$PWD/systemd/yt-alert.service"`. Sur un serveur
sans bureau, remplacer l'appel `busctl` par un envoi ntfy ou mail.
