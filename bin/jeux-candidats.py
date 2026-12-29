#!/usr/bin/env python3
"""Expressions frequentes des titres de jeux non identifies : les jeux sortis
depuis la derniere mise a jour de etc/taxonomy/jeux.tsv.

    .venv/bin/python bin/jeux-candidats.py [jours, 60 par defaut]

Lecture seule. Affiche : chaines qui l'emploient, 1re apparition, expression, un
titre. A relire a la main : un tournoi ou une formule courante sort aussi.
"""
import collections
import re
import sys

from formats import base

MIN_CHAINES = 6

jours = int(sys.argv[1]) if len(sys.argv) > 1 else 60
with base() as con:
    videos = con.execute("""
      SELECT arg_max(title, ts) titre, arg_max(channel_id, ts), min(ts)::DATE, any_value(t.src)
      FROM snap JOIN video_tax t USING (id) GROUP BY id
      HAVING arg_max(cat, ts) = '20' AND min(ts) > (SELECT max(ts) FROM snap) - to_days(?)""",
                         [jours]).fetchall()

inconnus, connus, vue = collections.defaultdict(set), collections.defaultdict(set), {}
for titre, chaine, jour, src in videos:
    mots = re.findall(r"[^\W_]+(?:['’][^\W_]+)?", titre.lower())
    for n in (1, 2, 3, 4):
        for k in range(len(mots) - n + 1):
            e = " ".join(mots[k:k + n])
            (inconnus if src in ("aucun", "inference") else connus)[e].add(chaine)
            if e not in vue or jour < vue[e][0]:
                vue[e] = (jour, titre)

poids = {e: len(c) for e, c in inconnus.items()
         if len(e) >= 4 and len(c) >= MIN_CHAINES and len(c) > 1.5 * len(connus[e])}
# « moon » disparait si « moon sweepers » porte l'essentiel de ses chaines.
for e, n in sorted(poids.items(), key=lambda x: -x[1]):
    if not any(e != f and f" {e} " in f" {f} " and m >= 0.7 * n for f, m in poids.items()):
        print(f"{n:4d}  {vue[e][0]}  {e}  |  {vue[e][1][:90]}")
