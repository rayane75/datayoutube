---
name: run-05
description: Diffusion des jeux/artistes et clusters de formats multilingues
disable-model-invocation: true
---

# RUN-05 - Diffusion des jeux et artistes, puis clusters de formats pour le reste

## Pourquoi
On ne replique jamais une video (droit d'auteur) : on replique un SUJET ou un
FORMAT. Le chart etant a ~75 % Gaming + Music, la taxonomie existante (jeu,
artiste, genre) couvre deja l'essentiel, de facon deterministe. Les embeddings
ne servent qu'aux videos « Non identifie » et hors Gaming/Music.
Ce run tourne sur TOUT l'historique.

## Lire d'abord
`README.md` (section Taxonomie), `docs/ETAT.md` (taux « Non identifie »),
le rapport du run 04.

## Couche A - entites deterministes (a faire en premier)

1. Table `entity_spread(entity_type, entity, region, first_ts, n_videos,
   n_channels, n_local_channels, points)` pour `entity_type` dans
   {jeu, artiste, genre, topic}. `n_local_channels` = chaines dont le pays
   declare est la region elle-meme : c'est ce qui distingue « des createurs
   locaux s'emparent du jeu » de « une video etrangere voyage ».
2. Vue `entity_first(entity, region, first_ts)` et ordre d'arrivee par entite.
3. Export `web/data/entites.json` + vue dans l'explorateur ou une section :
   pour une entite, la chronologie d'arrivee par pays.

## Couche B - clusters de formats pour le reste

4. Perimetre : videos « Non identifie » + categories hors Gaming/Music.
5. Texte represente : titre + tags (tronques) + premiere ligne de description.
   Modele multilingue CPU : `sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2`
   (ou equivalent, justifier). Dans `.venv/`, dependances epinglees.
   Mesurer le temps de calcul sur l'historique et le documenter.
6. Clustering HDBSCAN (`min_cluster_size` a regler), avec contrainte : un
   cluster valide contient au moins 3 chaines distinctes. Les embeddings sont
   conserves dans `data/embeddings/` (Parquet, par `model_version`) pour ne
   jamais les recalculer ; calcul incremental pour les nouvelles videos.
   Table `format_cluster(video_id, cluster_id, model_version)` et, par
   cluster, mots-cles representatifs et 3 titres exemples.
7. Doublons : empreinte perceptuelle (pHash, bibliotheque `imagehash`) des
   miniatures `i.ytimg.com/vi/<id>/mqdefault.jpg`, pour separer ré-upload de
   la meme video et vrai remake local. Cache des miniatures conserve
   (`data/thumbs/`). Telechargement poli : 2 requetes/s maximum.
8. Table `cluster_spread` identique a `entity_spread` mais par cluster.

## Revue humaine (indispensable)
`docs/revue-clusters-AAAAMMJJ.md` : 20 clusters tires au hasard parmi ceux
qui ont au moins 3 regions, 5 titres par cluster, une
case « coherent / bruit » que je remplirai. Tant que je n'ai pas valide une
coherence d'au moins 70 %, la couche B n'alimente pas le run 07.

## Verification (montrer les sorties)
- Couverture : part des lignes du chart rattachees a une entite (couche A),
  a un cluster (couche B), a rien.
- Exemple de controle : 5 jeux avec leur ordre d'arrivee par pays et
  `n_local_channels`.
- Nombre de clusters, taille mediane, part de bruit HDBSCAN.
- Part de doublons pHash detectes.
- `yt-collect` passe toujours.

## Retour arriere
Retirer les tables derivees et l'export. Garder `data/embeddings/` et `data/thumbs/` (couteux a refaire).
