#!/usr/bin/env python3
"""Clusters de formats pour les videos sans jeu ni artiste (couche B, run 05).

    .venv/bin/python bin/formats.py vecteurs    calcule les vecteurs manquants
    .venv/bin/python bin/formats.py clusters    refait format_cluster, cluster_info
    .venv/bin/python bin/formats.py revue       ecrit docs/revue-clusters-AAAAMMJJ.md

Aucun appel API. Les vecteurs sont en ajout seul dans data/embeddings/ : une video
deja calculee ne l'est plus jamais, meme si son titre change.
"""
import datetime as dt
import fcntl
import os
import pathlib
import sys
import time
from contextlib import contextmanager

import duckdb
import numpy as np

RACINE = pathlib.Path(__file__).resolve().parent.parent
BASE = RACINE / "data/yt.duckdb"
VERROU = pathlib.Path(os.environ.get("DYT_WEB", RACINE / "web")) / ".export.lock"
MODELE = RACINE / "data/models/minilm-l12-v2"
# Change des que le modele ou le texte represente change : les vecteurs de deux
# versions ne sont pas comparables.
VERSION = "minilm-l12-v2_titre-tags_1"
VECTEURS = RACINE / "data/embeddings" / VERSION
MAX_TOKENS = 96
MAX_TAGS = 200          # caracteres
LOT = 64
PAR_FICHIER = 10_000
MIN_TAILLE = 5          # videos par cluster
MIN_VOISINS = 3         # plus haut : moins de clusters, plus de bruit
MIN_CHAINES = 3         # sinon c'est la serie d'une chaine, pas un format
COEURS = max(1, (os.cpu_count() or 2) // 2)

# Videos « Non identifie », plus les categories hors Gaming et Music.
PERIMETRE = """
  SELECT v.id, arg_max(v.title, v.ts) titre, min(v.ts) premiere
  FROM snap v JOIN video_tax t USING (id)
  GROUP BY v.id, t.src HAVING t.src = 'aucun' OR arg_max(v.cat, v.ts) NOT IN ('10', '20')"""


@contextmanager
def base(ecriture=False):
    """yt.duckdb sous le verrou de export.sh, tenu le moins longtemps possible."""
    with open(VERROU, "a") as f:
        limite = time.time() + 300
        while True:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.time() > limite:
                    sys.exit("base occupee depuis 5 min (web/.export.lock)")
                time.sleep(1)
        con = duckdb.connect(str(BASE), read_only=not ecriture)
        try:
            yield con
        finally:
            con.close()


def tags_des(ids, depuis):
    """Tags des videos, lus dans data/raw : snap ne les porte pas."""
    jour = (depuis - dt.timedelta(hours=1)).strftime("%Y-%m-%dT%H")
    fichiers = [str(p) for p in (RACINE / "data/raw").glob("*.ndjson*")
                if not p.name.startswith(".") and p.name[:13] >= jour]
    con = duckdb.connect(config={"threads": COEURS})
    con.execute("CREATE TABLE voulu(id VARCHAR)")
    con.execute("INSERT INTO voulu SELECT unnest(?)", [ids])
    return dict(con.execute("""
      SELECT id, array_to_string(arg_max(tags, ts), ', ')
      FROM read_json(?, format = 'newline_delimited',
                     columns = {id: 'VARCHAR', ts: 'TIMESTAMP', tags: 'VARCHAR[]'})
      SEMI JOIN voulu USING (id) WHERE len(tags) > 0 GROUP BY id""", [fichiers]).fetchall())


def encodeur():
    import onnxruntime as ort
    from tokenizers import Padding, Tokenizer, Truncation
    if not (MODELE / "model.onnx").exists():
        sys.exit(f"modele absent de {MODELE} : voir README, « Formats »")
    tok = Tokenizer.from_file(str(MODELE / "tokenizer.json")).compile()
    coupe, bourre = Truncation(MAX_TOKENS), Padding(pad_id=1, pad_token="<pad>")
    opt = ort.SessionOptions()
    opt.intra_op_num_threads = COEURS
    ses = ort.InferenceSession(str(MODELE / "model.onnx"), opt, providers=["CPUExecutionProvider"])
    entrees = {i.name for i in ses.get_inputs()}

    def encoder(textes):
        lot = tok.encode_batch(textes, truncation=coupe, padding=bourre)
        ids = np.array([e.ids for e in lot], dtype=np.int64)
        masque = np.array([e.attention_mask for e in lot], dtype=np.int64)
        x = {"input_ids": ids, "attention_mask": masque, "token_type_ids": np.zeros_like(ids)}
        h = ses.run(None, {k: v for k, v in x.items() if k in entrees})[0]
        m = masque[:, :, None]
        v = (h * m).sum(1) / m.sum(1)      # moyenne des tokens, comme le modele d'origine
        return (v / np.linalg.norm(v, axis=1, keepdims=True)).astype(np.float32)
    return encoder


def ecrire_parquet(ids, mat, chemin):
    """Un fichier par bloc, renomme une fois complet : une coupure ne perd que lui."""
    con = duckdb.connect()
    n, dim = mat.shape
    plat = {"k": np.repeat(np.arange(n), dim), "j": np.tile(np.arange(dim), n), "x": mat.ravel()}
    noms = {"k": np.arange(n), "video_id": np.array(ids, dtype=object)}
    con.register("plat", plat)
    con.register("noms", noms)
    tmp = chemin.with_suffix(".partial")
    con.execute(f"""
      COPY (SELECT video_id, vecteur FROM noms JOIN
              (SELECT k, list(x ORDER BY j)::FLOAT[{dim}] vecteur FROM plat GROUP BY k) USING (k))
      TO '{tmp}' (FORMAT parquet, COMPRESSION zstd)""")
    tmp.rename(chemin)


def lire_vecteurs():
    """(ids, matrice) de toutes les videos calculees."""
    fichiers = sorted(str(p) for p in VECTEURS.glob("*.parquet"))
    if not fichiers:
        return [], np.empty((0, 0), np.float32)
    # any_value : deux calculs lances en meme temps ecriraient les memes videos.
    t = duckdb.execute("""SELECT video_id, any_value(vecteur) vecteur FROM read_parquet(?)
                          GROUP BY video_id ORDER BY video_id""", [fichiers]).fetchnumpy()
    return list(t["video_id"]), np.stack(t["vecteur"]).astype(np.float32)


def vecteurs():
    debut = time.time()
    with base() as con:
        videos = con.execute(PERIMETRE).fetchall()
    faits = set(lire_vecteurs()[0])
    a_faire = [v for v in videos if v[0] not in faits]
    print(f"perimetre {len(videos)}, deja calcules {len(faits)}, a calculer {len(a_faire)}", flush=True)
    if not a_faire:
        return
    encoder = encodeur()
    tags = tags_des([v[0] for v in a_faire], min(v[2] for v in a_faire))
    print(f"tags lus : {len(tags)} videos en ont ({time.time() - debut:.0f} s)", flush=True)
    VECTEURS.mkdir(parents=True, exist_ok=True)
    marque = f"{dt.datetime.now(dt.UTC):%Y%m%dT%H%M%S}"
    for k in range(0, len(a_faire), PAR_FICHIER):
        bloc = sorted(((f"{titre}. {tags.get(i, '')[:MAX_TAGS]}", i)
                       for i, titre, _ in a_faire[k:k + PAR_FICHIER]), key=lambda b: len(b[0]))
        mat = np.concatenate([encoder([t for t, _ in bloc[j:j + LOT]])
                              for j in range(0, len(bloc), LOT)])
        ecrire_parquet([i for _, i in bloc], mat, VECTEURS / f"{marque}-{k:06d}.parquet")
        print(f"{k + len(bloc)}/{len(a_faire)} ({time.time() - debut:.0f} s)", flush=True)


def mots_cles(titres, groupes):
    """{cluster: mots} : frequents dans le cluster, rares dans les autres (TF-IDF)."""
    from sklearn.feature_extraction.text import TfidfVectorizer
    cles = sorted(set(groupes))
    texte = {c: [] for c in cles}
    for t, c in zip(titres, groupes):
        # Un mot compte une fois par titre : pas de prime aux titres repetitifs.
        texte[c].append(" ".join(dict.fromkeys(t.lower().split())))
    tv = TfidfVectorizer(token_pattern=r"(?u)[^\W\d_][\w'’]+", sublinear_tf=True, max_df=0.2)
    m = tv.fit_transform(" ".join(texte[c]) for c in cles)
    noms = tv.get_feature_names_out()
    sortie = {}
    for k, c in enumerate(cles):
        ligne = m[k].toarray().ravel()
        sortie[c] = [str(noms[j]) for j in ligne.argsort()[::-1][:6] if ligne[j] > 0]
    return sortie


def grouper(mat, min_taille, min_voisins):
    """Etiquettes HDBSCAN, -1 = bruit. ACP a 50 axes : au-dela, trop lent."""
    from sklearn.cluster import HDBSCAN
    from sklearn.decomposition import PCA
    x = PCA(n_components=min(50, *mat.shape), random_state=0).fit_transform(mat)
    x /= np.linalg.norm(x, axis=1, keepdims=True)
    return HDBSCAN(min_cluster_size=min_taille, min_samples=min_voisins, n_jobs=COEURS,
                   cluster_selection_method="leaf", copy=True).fit_predict(x)


def clusters():
    debut = time.time()
    ids, mat = lire_vecteurs()
    with base() as con:
        meta = {r[0]: r[1:] for r in con.execute(f"""
          WITH p AS ({PERIMETRE})
          SELECT p.id, p.titre, c.chaine FROM p JOIN
            (SELECT id, arg_max(channel_id, ts) chaine FROM snap GROUP BY id) c USING (id)
          """).fetchall()}
    # Une video rattachee depuis a un jeu a garde son vecteur mais sort du perimetre.
    garde = [k for k, i in enumerate(ids) if i in meta]
    if not garde:
        sys.exit("aucun vecteur : lancer d'abord « vecteurs »")
    ids, mat = [ids[k] for k in garde], mat[garde]
    brut = grouper(mat, MIN_TAILLE, MIN_VOISINS)
    print(f"HDBSCAN : {brut.max() + 1} groupes en {time.time() - debut:.0f} s", flush=True)

    membres = {}
    for k, c in enumerate(brut):
        if c >= 0:
            membres.setdefault(int(c), []).append(k)
    valides = [m for _, m in sorted(membres.items())
               if len({meta[ids[k]][1] for k in m}) >= MIN_CHAINES]
    lignes = [(ids[k], c, VERSION) for c, m in enumerate(valides) for k in m]
    if not lignes:
        sys.exit("aucun cluster valide, tables inchangees")
    mots = mots_cles([meta[i][0] for i, _, _ in lignes], [c for _, c, _ in lignes])
    infos = []
    for c, m in enumerate(valides):
        centre = mat[m].mean(0)
        exemples, vues = [], set()
        for k in sorted(m, key=lambda k: -float(mat[k] @ centre)):
            titre, chaine = meta[ids[k]]
            if chaine not in vues:
                vues.add(chaine)
                exemples.append(titre)
        infos.append((c, VERSION, len(m), len(vues), mots[c], exemples[:3]))

    tailles = sorted(len(m) for m in valides)
    print(f"{len(valides)} clusters valides (>= {MIN_CHAINES} chaines), taille mediane "
          f"{tailles[len(tailles) // 2]}, {len(lignes)}/{len(ids)} videos classees, "
          f"bruit HDBSCAN {100 * (brut < 0).mean():.1f} %, "
          f"ecartes faute de chaines {100 * (1 - len(lignes) / max(1, (brut >= 0).sum())):.1f} %")
    with base(ecriture=True) as con:
        con.execute("BEGIN")
        con.execute("CREATE OR REPLACE TABLE format_cluster"
                    "(video_id VARCHAR, cluster_id INTEGER, model_version VARCHAR)")
        con.register("l", {"v": np.array([x[0] for x in lignes], dtype=object),
                           "c": np.array([x[1] for x in lignes], dtype=np.int32)})
        con.execute("INSERT INTO format_cluster SELECT v, c, ? FROM l", [VERSION])
        con.execute((RACINE / "sql/formats.sql").read_text())
        con.execute("CREATE OR REPLACE TABLE cluster_info(cluster_id INTEGER, model_version VARCHAR,"
                    " n_videos INTEGER, n_channels INTEGER, mots VARCHAR[], exemples VARCHAR[],"
                    " n_regions INTEGER)")
        con.executemany("INSERT INTO cluster_info VALUES (?, ?, ?, ?, ?, ?, NULL)", infos)
        con.execute("""UPDATE cluster_info i SET n_regions = s.n FROM
                       (SELECT cluster_id, count(*) n FROM cluster_spread GROUP BY 1) s
                       WHERE s.cluster_id = i.cluster_id""")
        con.execute("COMMIT")
    print(f"tables ecrites ({time.time() - debut:.0f} s)")


def revue():
    """20 clusters au hasard, au moins 3 regions, 5 titres de chaines differentes."""
    with base() as con:
        tires = con.execute("""
          SELECT cluster_id, n_videos, n_channels, n_regions, mots FROM cluster_info
          WHERE n_regions >= 3 ORDER BY hash(cluster_id, ?) LIMIT 20""", [VERSION]).fetchall()
        titres = {c[0]: con.execute("""
          WITH t AS (SELECT s.id, arg_max(s.title, s.ts) titre, arg_max(s.channel, s.ts) chaine
                     FROM snap s JOIN format_cluster f ON f.video_id = s.id
                     WHERE f.cluster_id = ? GROUP BY s.id),
          u AS (SELECT * FROM t QUALIFY row_number() OVER (PARTITION BY chaine ORDER BY hash(id)) = 1)
          SELECT titre, chaine, id FROM u ORDER BY hash(id) LIMIT 5""", [c[0]]).fetchall()
            for c in tires}
    propre = lambda t: " ".join(t.split()).replace("|", "/").replace("[", "(").replace("]", ")")
    corps = [f"# Revue des clusters de formats, {dt.date.today():%d/%m/%Y}", "",
             f"Modele : `{VERSION}`. 20 clusters tires au hasard parmi ceux qui touchent au",
             "moins 3 regions, 5 titres au hasard par cluster, de chaines differentes.", "",
             "Pour chaque cluster, cocher UNE case. « Coherent » : au moins 4 titres sur 5",
             "partagent un sujet ou un format que l'on pourrait refaire en francais.", "",
             "La couche B n'alimente le run 07 qu'a partir de 14 clusters coherents sur 20 (70 %).", ""]
    for rang, (c, nv, nc, nr, mots) in enumerate(tires, 1):
        corps += [f"## {rang}. {', '.join(mots) or 'sans mot-cle'}", "",
                  f"{nv} videos, {nc} chaines, {nr} regions (cluster {c})", ""]
        corps += [f"- [{propre(t)}](https://www.youtube.com/watch?v={i}) — {propre(ch)}"
                  for t, ch, i in titres[c]]
        corps += ["", "- [ ] coherent", "- [ ] bruit", ""]
    sortie = RACINE / "docs" / f"revue-clusters-{dt.date.today():%Y%m%d}.md"
    if sortie.exists():
        sys.exit(f"{sortie} existe deja : il porte peut-etre des reponses, rien n'est ecrase")
    sortie.write_text("\n".join(corps), encoding="utf-8")
    print(sortie)


COMMANDES = {"vecteurs": vecteurs, "clusters": clusters, "revue": revue}

if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in COMMANDES:
        sys.exit(__doc__)
    os.chdir(RACINE)      # la vue ch lit data/ref/ par chemin relatif
    COMMANDES[sys.argv[1]]()
