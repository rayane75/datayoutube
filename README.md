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
    bin/collect-meta.sh                  # chaines nouvelles et anciennes (1x/jour)
    bin/collect-track.sh                 # suivi 7 jours -> data/track/
    bin/export.sh                        # agregats -> web/data/*.json + arbre
    bin/serve.sh                         # dashboard sur http://127.0.0.1:8099
    bin/health.sh                        # controle des dernieres 24 h (notifie)
    bin/db.sh -c "SELECT count(*) FROM s;"

`bin/collect.sh` et `bin/export.sh` prennent chacun leur verrou : deux passes
simultanees sont impossibles. `bin/db.sh` prend celui de `export.sh` : une
session laissee ouverte fait sauter les exports, la passe suivante rattrape.
Une relance de `collect.sh` dans la meme heure ecrit un second fichier ; aucun
fichier de `data/raw/` n'est jamais ecrase.

## Dashboard
`web/` est statique — pas de build, pas de dependance, pas de CDN. Les modules
ES imposent un serveur : `file://` ne marche pas, d'ou `bin/serve.sh`.

Deux pages :
- `index.html` — l'analyse, douze sections, lecture lineaire.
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
      js/sante.js         section « sante de la collecte »
      js/langues.js       section « langues et barrieres »
      js/app.js           chargement, veille, cablage
      js/explorer/        arbre, niveaux, cartes video, chronologie d'arrivee, routage par hash

## Taxonomie — ce qui vient de l'API et ce qui est derive
L'API ne fournit qu'un `categoryId` PLAT. Il n'existe aucune sous-categorie
« Gaming > action > aventure » cote YouTube. Les niveaux sous la categorie sont
donc derives, et le dashboard le dit explicitement :

| Niveau | Origine |
|---|---|
| Categorie | API (`categoryId`), factuel |
| Genre | lexique curatif, `etc/taxonomy/` |
| Jeu | reconnu dans le titre, puis propage par chaine |
| Artiste | chaine `— Topic`, chaine VEVO, ou motif `Artiste - Titre` ; les graphies d'un meme nom sont fusionnees |

Regles d'attribution, dans l'ordre :
1. alias trouve dans le titre — l'alias le PLUS LONG gagne, sinon
   « Mario Kart » serait avale par « Mario » ;
2. chaine listee explicitement dans `jeux_chaines.tsv`, sauf si elle y est
   rattachee a plusieurs jeux : elle ne dit alors pas lequel ;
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

Le lexique vieillit : il ne reconnait que les jeux qu'on y a mis. Etabli le
18/08/2026, il laissait 24 % des videos de jeux non identifiees en aout et 38 % en
decembre. 59 jeux ajoutes le 29/12/2026 ramenent ce chiffre a 31 %. Or ce sont les
jeux NEUFS dont on peut dater l'arrivee : a refaire tous les mois.

    .venv/bin/python bin/jeux-candidats.py 30   -- expressions frequentes non reconnues
    # ajouter jeu, genre, alias a etc/taxonomy/jeux.tsv, puis bin/export-tree.sh

`bin/taxonomy-build.py` regenere `jeux.tsv` et effacerait ces ajouts.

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
le **pays de la chaine** (60 % de remplissage sur 27 434 chaines au 28/12/2026), son nombre d'abonnes et sa date
de creation. C'est la mesure directe de « produit ici » contre « importe » ;
le recouvrement de catalogues n'en etait qu'un proxy. Voir `bin/collect-meta.sh`.

`videoCategories.list` expose 31 categories avec libelles localises, contre les
15 que le projet codait en dur. `i18nRegions.list` en liste 111 supportees.

## Suivi 7 jours
Une video n'est observee que tant qu'elle est dans un chart ; or 96 % en
sortent avant 7 jours (`docs/ETAT.md`, point 4). `bin/collect-track.sh` releve
les statistiques (`videos.list?part=statistics`, 50 ids = 1 unite) de toute
video vue pour la premiere fois au chart (toutes regions) il y a moins de
7 jours, qu'elle y soit encore ou non.

Cadence selon l'age depuis la premiere observation : chaque heure avant 24 h,
toutes les 3 h avant 72 h, toutes les 12 h jusqu'a 7 jours, soit 48 releves par
video. Une video est due quand son dernier releve depasse ce pas, moins
15 min de tolerance. Ce dernier releve est lu dans `data/track/`, pas dans la
base : relancer le script dans l'heure ne coute rien.

    data/track/AAAAMMJJTHH.ndjson   ts, video_id, views, likes, comments, status

- `status` vaut `ok` si la video est dans la reponse, `absent` sinon
  (supprimee, privee ou bloquee).
- Un compteur masque vaut null, pas 0.
- `views` est GLOBAL, comme dans `snap`.
- Une seconde passe dans la meme heure ecrit `AAAAMMJJTHHMMSS.ndjson` : aucun
  fichier n'est jamais ecrase.
- Les fichiers de plus de 2 jours (`find -mtime +2`) sont gzippes, comme ceux
  de `data/raw/`.
- Chaque lot est verifie avant ecriture : exactement une ligne JSON par id
  demande.

Plafonds :
- `TRACK_MAX_UNITS` unites par passe (defaut 120, au plus 300) ;
- `TRACK_MAX_UNITS_DAY` unites par jour de quota, toutes passes de
  `collect-track` confondues, d'apres le journal de quota (defaut 5 400, pour
  laisser leur place aux passes de chart). Il borne aussi les relances
  manuelles ;
- le plafond commun de 7 000 unites (section « Quota et volume »).

Au-dela, les videos les plus jeunes passent d'abord. Le nombre d'ids reportes
est journalise, et ces ids sont dus a la passe suivante. Pas de `--retry` : un
lot en echec est simplement du a la passe suivante. Un 403 (quota, cle) ou
3 echecs consecutifs arretent la passe.

Dans `yt.duckdb`, ingere par `export.sh` (repere `data/.ingest-track`) :

| Objet | Contenu |
|---|---|
| `track` | une ligne par releve ; `src` = nom du fichier |
| `track_last` | derniere statistique connue par video, et son dernier statut |
| `track_7d` | vues a J+1, J+3 et J+7 apres la premiere observation : releve le plus proche, a 1,5 h (J+1), 4 h (J+3) ou 13 h (J+7) au plus, et `ecart_jN_h` = releve - echeance ; NULL sinon, et tant que l'echeance n'est pas passee |

Un `ecart_jN_h` positif signale une donnee posterieure a l'echeance : un
backtest qui decide a l'echeance doit l'exclure. Une valeur peut encore
s'affiner pendant la tolerance qui suit l'echeance.

Les vues sont definies dans `sql/track.sql`. Un echec d'ingestion du suivi ne
bloque pas le dashboard : le repere n'avance pas et la passe suivante
reessaie. Pour reconstruire cette seule table :
`rm data/.ingest-track && bin/export.sh`.

`collect-track.sh` ouvre `yt.duckdb` en lecture seule, sous le verrou de
`export.sh` (`web/.export.lock`), pendant quelques dixiemes de seconde.

## Trous de collecte
Une passe manquee ne se rattrape pas : l'API ne donne que le chart de
l'instant. Environ 14 % des passes horaires manquent depuis le debut. Les trous
sont donc marques, dans `yt.duckdb` (`sql/passes.sql`, heures en UTC) :

| Objet | Contenu |
|---|---|
| `passes` | `region, heure, presente, nb_lignes, trou` : une ligne par heure attendue, de la premiere passe de la region a la derniere heure revolue |
| `completude` | `region, jours_7, jours_30, total`, en % des passes attendues |
| `fenetre_propre(debut, fin)` | macro : vrai si aucune passe d'aucune region ne manque entre ces deux heures, bornes incluses |
| `fenetre_propre(debut, fin, reg := 'FR')` | idem, pour une seule region |

Toute analyse de delai ou de duree filtre avec `fenetre_propre`. Pour une ENTREE
au chart, commencer la fenetre une heure avant : une entree vue juste apres un
trou a pu avoir lieu pendant le trou.

Dedoublonnage (`sql/dedoublonne.sql`, a l'ingestion) : si deux fichiers couvrent
la meme (region, heure), `snap` n'en garde qu'un. Ordre : la passe la plus
complete, puis la plus ancienne. A partir de 45 videos une passe compte comme
complete, car YouTube en renvoie 44 a 50 selon l'heure. Les fichiers de
`data/raw/` restent tous en place.

## Langues et barrieres
Ce qui traverse une frontiere linguistique, et ce qui n'y arrive pas. Tout est
derive de `snap` par `sql/langues.sql` ; `bin/export-langues.sh` recree les vues et
publie `web/data/permeabilite.json` a chaque export. Aucun appel API.

| Objet | Contenu |
|---|---|
| `regions_lang` | `region, lang` : langues principales, lues dans `etc/regions_lang.tsv` (editable) |
| `entrees` | une ligne par (video, region) : premiere observation, premier top 20, `points`, `heures`, meilleur rang |
| `video_dim` | une ligne par video vue depuis le 17/08/2026 22h : langue sur 2 lettres, duree, `is_short`, pays de la chaine, licence, categorie, jeu, artiste, genre, pays ou elle est bloquee, premiere observation par region |
| `traversee` | (video, region) ou la langue n'est pas une langue principale de la region ; `musique` a part |
| `permeabilite` | par langue, region cible, periode (`tout` ou `AAAA-MM`) et classe (`Toutes`, `Musique`, `Gaming`, `Autres`) : part des videos entrees dans le top 20 d'une region de leur langue qui sont au chart cible sous 7 jours |
| `barriere_fr` | videos non francaises fortes dans au moins 3 regions de leur langue, absentes du chart FR pendant 7 jours |

    bin/db.sh -c "SELECT titre, chaine, lang, classe, points, regions
                  FROM barriere_fr ORDER BY points DESC LIMIT 20;"

A savoir avant d'interpreter :
- `lang` est DECLAREE par le createur. Elle manque pour 1,8 % des videos.
- Entrer au chart est un signal national. `views` est global et n'intervient
  nulle part ici.
- `permeabilite` ecarte les videos bloquees dans la cible, et toute fenetre de
  7 jours touchee par un trou ou inachevee : 64 % des couples (video, cible).
  Sans filtrer les trous, les taux bougent de 0,1 point en moyenne, moins de 5 au plus.
- `region_source` = vrai : la langue est une langue de la cible. Le taux n'est
  alors pas une traversee.
- Deux cibles ne se comparent pas directement. Les charts belge et suisse se
  renouvellent environ 4 fois moins vite que le francais et laissent entrer
  moins de videos, y compris en francais (BE 26 %, CH 7 %).
- `barriere_fr` retient `points >= 3 600`, le quart superieur des videos presentes
  dans 3 regions de leur langue (P75 = 3 629 au 28/12/2026).
- Hors francais, seuls l'anglais, l'espagnol, l'arabe et l'allemand ont 3 regions
  parmi les 42 : le japonais, le coreen, le portugais ou l'hindi ne peuvent PAS
  apparaitre dans `barriere_fr`. Leur absence ne dit rien.
- Ces points sont cumules sur les regions de la langue : l'anglais en a 8,
  l'allemand et l'arabe 3. Le score ne se compare donc pas d'une langue a l'autre.
- `points` y couvre toute la vie de la video : ne pas s'en servir comme
  variable connue a l'avance dans un backtest.
- Le dashboard n'affiche une langue qu'a partir de 100 videos mesurees, et une
  region qu'a partir de 50 dans chacune de ces langues. Une region neuve met donc
  plusieurs semaines a y paraitre.
- Les vues lisent `etc/` et `data/ref/` par chemin relatif : ouvrir la base depuis
  la racine du projet, ce que fait `bin/db.sh`.

Retour arriere : l'ancien `export.sh` attend une table `snap` sans les colonnes
ajoutees. Apres le `git revert`, et une copie verifiee de la base :

    bin/db.sh -c "DROP TABLE snap;" && rm data/.ingest && bin/export.sh

## Diffusion des jeux et artistes
Dans quel ordre les pays voient arriver un jeu ou un artiste, et si des createurs
LOCAUX s'en emparent. `bin/export-entites.sh` joue `sql/entites.sql` a chaque export
et publie `web/data/entites.json` ; l'explorateur l'affiche sous chaque genre, jeu
ou artiste present dans au moins 3 pays. Aucun appel API.

| Objet | Contenu |
|---|---|
| `video_entite` | `id, entity_type, entity`, avec `entity_type` parmi `jeu`, `artiste`, `genre`, `topic` (sujets de l'API) |
| `entity_spread` | `entity_type, entity, region, first_ts, n_videos, n_channels, n_local_channels, points` |
| `entity_first` | `entity_type, entity, region, first_ts, deja_la, ordre, apres_trou` |

    bin/db.sh -c "SELECT * FROM entity_first JOIN entity_spread USING (entity_type, entity, region, first_ts)
                  WHERE entity = 'Suzy Says' ORDER BY ordre;"

A savoir avant d'interpreter :
- `deja_la` : l'entite etait la avant le 25/08/2026. Sa date est celle du debut de
  la collecte, pas une arrivee. Tous ces pays sont ex aequo.
- `apres_trou` : la passe precedente manque ; l'arrivee a pu etre plus tot.
- `n_local_channels` est un minorant : une chaine qui ne declare pas de pays n'est
  jamais comptee comme locale.
- Un jeu deduit de la chaine (`src = 'inference'`, 3,5 % des lignes du chart) est
  exclu : la chaine le reporterait sur ses videos d'avant la sortie du jeu.
- La date est celle de l'entree au CHART, pas de la premiere video sur le jeu. Une
  bande-annonce ou une actualite qui nomme le jeu compte : pour une grosse sortie,
  l'arrivee est souvent celle de l'annonce.

Retour arriere : `git revert`, puis retirer les objets derives (l'ancien `export.sh`
accepte la colonne `topics`, rien a reconstruire). Garder `data/embeddings/` et
`data/thumbs/`, longs a refaire.

    bin/db.sh -c "DROP VIEW entity_first; DROP TABLE entity_spread; DROP TABLE video_entite;
                  DROP VIEW cluster_spread; DROP TABLE format_cluster; DROP TABLE cluster_info;
                  DROP TABLE doublon;" && rm web/data/entites.json

## Formats
Couche experimentale, A VALIDER : regrouper par sujet les videos que la taxonomie
ne rattache a rien (« Non identifie », et tout ce qui n'est ni jeu ni musique).
Rien ici ne tourne tout seul et rien n'alimente le dashboard. Aucun appel API.

    .venv/bin/python bin/formats.py vecteurs   # videos nouvelles seulement
    .venv/bin/python bin/formats.py clusters   # ~90 s
    .venv/bin/python bin/formats.py revue      # docs/revue-clusters-AAAAMMJJ.md
    .venv/bin/python bin/miniatures.py         # 2 requetes/s, ~45 min la 1re fois

Installation (Python 3.13, 500 Mo de dependances, 470 Mo de modele) :

    python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
    mkdir -p data/models/minilm-l12-v2 && cd data/models/minilm-l12-v2
    B=https://huggingface.co/sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2/resolve/e8f8c211226b894fcb81acc59f3b34ba3efd5f42
    curl -fLO $B/tokenizer.json && curl -fL $B/onnx/model.onnx -o model.onnx

| Etape | Methode |
|---|---|
| Texte | titre + 200 caracteres de tags. La description n'est PAS collectee par `collect.sh` ; les tags n'existent que depuis le 17/08/2026 22h |
| Vecteurs | `paraphrase-multilingual-MiniLM-L12-v2`, poids d'origine executes par ONNX Runtime (evite PyTorch) ; 44 videos/s, 16 a 18 min pour tout l'historique (42 722 videos), 59 Mo |
| Clusters | ACP a 50 axes puis HDBSCAN (5 videos au moins, 3 voisins, mode `leaf`) ; un cluster de moins de 3 chaines est ecarte |
| Doublons | pHash des miniatures, 6 bits d'ecart au plus, a l'interieur d'un cluster |

Tables : `format_cluster(video_id, cluster_id, model_version)`, `cluster_info`
(tailles, mots-cles, 3 exemples), `doublon(video_id, original_id, distance,
meme_chaine)`, et la vue `cluster_spread`, de meme forme que `entity_spread`.

- `cluster_id` est renumerote a chaque calcul : ne pas le noter ailleurs.
- 447 clusters au 29/12/2026, 11 % des videos du perimetre. Le reste est du bruit
  ou la serie d'une seule chaine.
- Un cluster groupe des videos de meme SUJET. Beaucoup sont des sorties de films ou
  des chansons : un sujet commun n'est pas toujours un format a refaire.
- Tant que `docs/revue-clusters-*.md` n'atteint pas 14 clusters coherents sur 20,
  la couche B n'alimente pas le run 07.
- `data/embeddings/` et `data/thumbs/` sont en ajout seul : longs a refaire.

## Redondance (non deployee)
Un second collecteur sur une autre machine (VPS) comblerait les coupures de
courant et de reseau. La meme cle suffit : 1 008 u/j de plus.

Sur le VPS : le depot, `jq`, `curl`, la cle dans `~/.config/yt/env`, et la seule
unite `yt-collect`, modifiee ainsi :
- `Environment=DYT_SOURCE=vps` : les fichiers s'appellent
  `AAAA-MM-JJTHH-vps.ndjson`, sans collision possible avec ceux d'ici ;
- `OnCalendar=*-*-* *:30:00` : 30 min de decalage ;
- pas de `ExecStopPost` : l'export reste ici.

Ici, un timer horaire (a :45, par exemple) rapatrie les passes, puis le journal
de quota :

    ls data/raw | sed -n 's/\.gz$//p' \
      | rsync -r --ignore-existing --exclude-from=- \
          --include='*-vps.ndjson' --exclude='*' \
          vps:datayoutube/data/raw/ data/raw/
    rsync -r --include='*-vps.tsv' --exclude='*' \
      vps:datayoutube/data/quota/ data/quota/

- `-r` et non `-a` : le fichier doit prendre la date du transfert. Avec sa date
  d'origine, un fichier arrive en retard serait plus vieux que le repere
  `data/.ingest` et ne serait jamais ingere.
- `--exclude-from=-` ecarte les passes deja gzippees ici, que
  `--ignore-existing` ne reconnaitrait pas.
- Le VPS gzippe apres 2 jours. Apres une coupure plus longue, rapatrier une fois
  les `*-vps.ndjson.gz` manquants.
- `quota_today` additionne tous les fichiers du jour, donc les deux machines ici.
  Le VPS, lui, ne voit que sa propre consommation.
- Les passes du VPS ont un `ts` decale de 30 min. Elles ne servent que la ou la
  passe locale manque ou est incomplete. Une meme heure peut alors porter deux
  `ts` : avant de deployer, passer a `date_trunc('hour', ts)` les requetes qui
  comparent des `ts` exacts (`pouls` dans `export.sh`, `sql/analysis.sql`).

## Cle API
Hors depot : ~/.config/yt/env (mode 600). Jamais dans ce dossier.
Les collecteurs la passent en en-tete, via une config curl lue sur stdin
(`yt_get`, dans `bin/lib/quota.sh`) : elle n'apparait pas dans `ps`.

## Quota et volume
| Poste | Cout |
|---|---|
| `collect.sh` | 42 regions x 24 passes = **1 008 u/j** |
| `collect-meta.sh` | **3 a 13 u/j** (~136 chaines nouvelles et 500 anciennes au plus, par lots de 50), et 43 u une fois par mois (categories, regions) |
| `collect-track.sh` | 765 u/j en mediane, 830 le pire jour (mesure du 09 au 27/12/2026 ; la simulation de `docs/ETAT.md` point 5 donnait 761 et 838) ; plafond 120 u par passe = **2 880 u/j** |
| `health.sh` | 0 |
| **Total** | **~1 785 u/j sur 10 000, soit 18 %** ; pire cas ~3 950 u/j, hors nouvelles tentatives |

Journal : chaque passe d'un collecteur ajoute une ligne a
`data/quota/AAAA-MM-JJ.tsv` (`ts`, `script`, `unites`, `note`), un fichier par
jour de quota YouTube, qui commence a minuit heure du Pacifique. Les fonctions
sont dans `bin/lib/quota.sh` :
- `yt_get` : seul point d'appel de l'API ; compte chaque tentative, y compris les
  `--retry`, sauf si la requete n'est jamais partie (DNS, connexion refusee) ;
- `quota_log <script> <unites> [note]` et `quota_today [script] [jour]` ;
- `quota_guard <script> <cout>` : refuse une passe qui porterait le jour au-dela
  de **7 000 u**, et journalise le refus. `collect-track` se tronque au lieu de
  refuser. `QUOTA_GUARD=0` desactive le garde-fou.

Avant le 28/12/2026, seul `collect-track.sh` y ecrivait.

`export.sh`, `export-tree.sh`, `export-langues.sh` et `export-entites.sh` ne
consomment aucun quota. Ils travaillent sur
les tables `snap` et `track` de `data/yt.duckdb`, que `export.sh` alimente en
n'ingerant que les ndjson modifies depuis son dernier passage (reperes
`data/.ingest` et `data/.ingest-track`).
- Reconstruction complete de `snap` (~45 s) : `rm data/.ingest && bin/export.sh`,
  a faire apres avoir retire ou corrige un fichier de `data/raw/`.
- L'ingestion tourne en `-bail` : une erreur abandonne la transaction au lieu
  de valider la suite.

Volume : ~35 Mo/jour en clair, ~7 Mo/jour une fois compresse. Le suivi
ajoute ~38 000 lignes par jour d'environ 111 octets, soit ~4,2 Mo/jour en clair
et ~0,8 Mo/jour une fois compresse (mesure au 28/12/2026). Les passes de
plus de 2 jours sont gzippees automatiquement ; DuckDB lit le `.gz` de maniere
transparente via le glob `data/raw/*.ndjson*`.

Pour reduire : retirer des lignes de `etc/regions.txt`. Chaque ligne coute
24 unites par jour. Mais une region retiree resterait en trou permanent dans
`passes`, et `yt-health` notifierait chaque jour : lui donner d'abord une date de
fin dans `sql/passes.sql`.

## Evolution du schema
`read_json_auto(..., union_by_name = true)` tolere l'ajout de champs : les
passes anterieures les portent a NULL. Concretement, `duration_s`, `lang`,
`topics`, `rr_blocked_here` n'existent qu'a partir de la passe du 17/08/2026
22h ; toute requete dessus doit filtrer les NULL ou borner la periode.

La table `snap` porte aussi `duration_s`, `lang`, `licensed` et
`rr_blocked_here`, puis `topics`, depuis le 29/12/2026, NULL avant le 17/08/2026 22h. Ajouter une
colonne : la declarer dans l'appel a `ingest snap` de `bin/export.sh`, puis
`rm data/.ingest && bin/export.sh`, apres une copie de `data/yt.duckdb`.

Le pays de la chaine, lui, s'applique RETROACTIVEMENT a tout l'historique :
il se rattache par `channel_id`, pas par passe.

## Ajouter une region
Une ligne dans `etc/regions.txt`, et une dans `etc/regions_lang.tsv` pour ses
langues (`export-langues.sh` signale un oubli). Mais une region neuve n'a pas
d'historique : elle paraitrait ultra-exclusive et jamais premiere. Les
graphiques comparatifs de `web/` l'ecartent donc tant qu'elle n'a pas
**7 jours** d'observation (table `reg_ok` dans `bin/export.sh`). Elle y entre
ensuite d'elle-meme. L'explorateur, lui, l'affiche des la premiere passe :
il ne compare pas les pays entre eux.

## systemd
    systemctl --user daemon-reload
    systemctl --user enable --now yt-collect.timer yt-meta.timer

`yt-collect` enchaine collecte puis export ; `ExecStopPost` garantit que
l'export tourne meme quand une region a echoue. `yt-meta` tourne une fois par
jour (`systemctl --user link` d'abord, comme ci-dessous) :
- il releve les chaines jamais demandees, puis au plus 500 chaines vues au chart
  depuis 30 jours et dont le releve a plus de 30 jours (un releve peut donc
  atteindre ~50 jours) ;
- il refait les categories et la liste des regions une fois par mois ;
- il ecrit `data/ref/channels-AAAA-MM-JJ.ndjson` (`...JJTHHMMSS` pour une seconde
  passe le meme jour), sans rien ecraser. La vue `ch` garde le dernier releve de chaque chaine ;
- il note les chaines supprimees ou fermees dans `data/ref/absentes-*.ndjson`,
  pour ne pas les redemander chaque jour.

Suivi 7 jours, a installer une fois :

    systemctl --user link "$PWD/systemd/yt-track.service" "$PWD/systemd/yt-track.timer"
    systemctl --user enable --now yt-track.timer

`yt-track` passe a :20, apres l'export de `yt-collect`, qui part entre :00 et
:05.

Alerte : chaque echec de `yt-collect` lance `yt-alert` (`OnFailure=`), qui
envoie une notification bureau si le dashboard a plus de 3 h de retard
(`bin/alert.sh`). Une passe ratee isolee ne notifie donc pas. A installer une
fois : `systemctl --user link "$PWD/systemd/yt-alert.service"`. Sur un serveur
sans bureau, remplacer l'appel `busctl` par un envoi ntfy ou mail.
`yt-track` declenche le meme `OnFailure=`. Mais `alert.sh` ne regarde que
`meta.json` : tant que le dashboard est a jour, aucun echec du suivi ne
notifie sur le moment. Le controle quotidien le voit.

La notification passe par le bureau : sans session ouverte, elle ne reste que
dans le journal systemd.

Controle quotidien : `yt-health` (`bin/health.sh`, a 09:40) notifie si, sur les
dernieres 24 h, au moins 2 passes de chart manquent dans une region ou au moins
2 passes de suivi, si `yt-meta` n'a rien releve depuis 3 jours, ou si le quota du
jour ou de la veille depasse 7 000 u. A installer une fois :

    systemctl --user link "$PWD/systemd/yt-health.service" "$PWD/systemd/yt-health.timer"
    systemctl --user enable --now yt-health.timer
