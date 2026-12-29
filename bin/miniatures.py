#!/usr/bin/env python3
"""Doublons par miniature : separe la video re-uploadee du vrai remake local.

    .venv/bin/python bin/miniatures.py [max]

Telecharge les miniatures des videos classees dans un cluster (2 requetes par
seconde au plus, hors quota API), calcule leur empreinte pHash, puis refait la
table `doublon`. Interruptible : les images et les empreintes sont en ajout seul
dans data/thumbs/, une relance reprend ou elle en etait.
"""
import collections
import http.client
import io
import signal
import sys
import time
import urllib.error
import urllib.request

import imagehash
import numpy as np
from PIL import Image

from formats import RACINE, base

CACHE = RACINE / "data/thumbs"
EMPREINTES = CACHE / "phash.tsv"         # id, empreinte ; vide = miniature absente
PAUSE = 0.5
ECART_MAX = 6                            # bits differents sur 64
ESSAIS_KO = 10                           # echecs reseau de suite avant d'abandonner


class Refus(Exception):
    """YouTube demande d'arreter : ne pas insister."""


def telecharger(video):
    """Chemin de l'image, ou None si YouTube n'en a plus (video supprimee)."""
    chemin = CACHE / video[:2] / f"{video}.jpg"
    if chemin.exists():
        return chemin
    url = f"https://i.ytimg.com/vi/{video}/mqdefault.jpg"
    try:
        time.sleep(PAUSE)
        with urllib.request.urlopen(url, timeout=15) as r:
            octets = r.read()
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        if e.code in (403, 429):
            raise Refus(f"HTTP {e.code}") from e
        raise
    Image.open(io.BytesIO(octets)).verify()      # une image illisible n'entre pas au cache
    chemin.parent.mkdir(parents=True, exist_ok=True)
    tmp = chemin.with_suffix(".partial")
    tmp.write_bytes(octets)
    tmp.rename(chemin)
    return chemin


def lire_empreintes():
    if not EMPREINTES.exists():
        return {}
    paires = (x.split("\t") for x in EMPREINTES.read_text().splitlines())
    return {p[0]: p[1] for p in paires if len(p) == 2}


def completer(videos, maxi):
    faites = lire_empreintes()
    reste = [v for v in videos if v not in faites][:maxi]
    print(f"{len(videos)} videos classees, {len(reste)} empreintes a calculer", flush=True)
    CACHE.mkdir(parents=True, exist_ok=True)
    ko = 0
    with open(EMPREINTES, "a", encoding="ascii") as f:
        for k, v in enumerate(reste, 1):
            try:
                chemin = telecharger(v)
                h = str(imagehash.phash(Image.open(chemin))) if chemin else ""
            except Refus as e:
                print(f"arret : {e}, relancer plus tard", file=sys.stderr)
                return False
            # reseau, HTTP 5xx, coupure de lecture ou image illisible
            except (OSError, http.client.HTTPException, SyntaxError) as e:
                ko += 1
                print(f"KO {v} : {e}", file=sys.stderr)
                if ko >= ESSAIS_KO:
                    print("trop d'echecs de suite, arret ; relancer plus tard", file=sys.stderr)
                    return False
                continue
            ko = 0
            f.write(f"{v}\t{h}\n")
            f.flush()
            if k % 500 == 0:
                print(f"{k}/{len(reste)}", flush=True)
    return True


def doublons(videos, empreintes):
    """(video, original, distance, meme chaine). original : parmi les videos publiees
    avant, celle dont la miniature est la plus proche."""
    par_cluster = collections.defaultdict(list)
    for v, (cluster, chaine, publie) in videos.items():
        if empreintes.get(v):
            par_cluster[cluster].append((publie, v, chaine, int(empreintes[v], 16)))
    sortie = []
    for groupe in par_cluster.values():
        groupe.sort()
        h = np.array([g[3] for g in groupe], dtype=np.uint64)
        for i in range(1, len(groupe)):
            d = np.bitwise_count(h[:i] ^ h[i])
            j = int(d.argmin())
            if d[j] <= ECART_MAX:
                sortie.append((groupe[i][1], groupe[j][1], int(d[j]), groupe[i][2] == groupe[j][2]))
    return sortie


def main():
    maxi = int(sys.argv[1]) if len(sys.argv) > 1 else None
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    with base() as con:
        videos = {r[0]: r[1:] for r in con.execute("""
          SELECT f.video_id, f.cluster_id, arg_max(s.channel_id, s.ts), min(s.published)
          FROM format_cluster f JOIN snap s ON s.id = f.video_id GROUP BY ALL""").fetchall()}
    complet = completer(sorted(videos), maxi)
    empreintes = lire_empreintes()
    paires = doublons(videos, empreintes)
    with base(ecriture=True) as con:
        con.execute("BEGIN")
        con.execute("CREATE OR REPLACE TABLE doublon(video_id VARCHAR, original_id VARCHAR,"
                    " distance INTEGER, meme_chaine BOOLEAN)")
        if paires:
            con.executemany("INSERT INTO doublon VALUES (?, ?, ?, ?)", paires)
        con.execute("COMMIT")
    n = sum(1 for v in videos if empreintes.get(v))
    autres = sum(1 for p in paires if not p[3])
    print(f"{n} miniatures comparees, {len(paires)} doublons ({100 * len(paires) / max(1, n):.1f} %), "
          f"dont {autres} entre chaines differentes")
    if not complet:
        sys.exit(1)


if __name__ == "__main__":
    main()
