#!/usr/bin/env python3
"""Materialise etc/taxonomy/*.tsv depuis le journal d'un run de taxonomie.

Rejoue la meme fusion que le workflow, mais depuis les resultats bruts des
agents : le lexique est ainsi reconstructible sans relancer le run.

    bin/taxonomy-build.py <journal.jsonl> [autre-journal.jsonl ...]

Plusieurs journaux se cumulent : un run complementaire (tranche d'artistes
restants, audit rejoue) s'ajoute sans refaire le premier.
"""
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
TAX = RACINE / "etc" / "taxonomy"
ALIAS_MIN = 4

# Les enums du workflow sont en ASCII ; les libelles, eux, sont affiches tels
# quels dans l'interface et doivent porter leurs accents.
ACCENTS = {
    "Bac a sable": "Bac à sable",
    "MOBA / Strategie": "MOBA / Stratégie",
    "Retro / Plateforme": "Rétro / Plateforme",
    "Actualite & eSport": "Actualité & eSport",
    "Variete / Chanson": "Variété / Chanson",
    "Electro / Dance": "Électro / Dance",
    "Rock / Metal": "Rock / Métal",
}


def libelle(genre):
    return ACCENTS.get(genre, genre)


def norm(s):
    return str(s or "").strip().lower()


def lire(journaux):
    """Classe les resultats d'agents par forme, l'ordre du journal etant
    l'ordre d'achevement et non celui du script."""
    lots = defaultdict(list)
    lignes = []
    for j in journaux:
        lignes += Path(j).read_text().splitlines()
    for ligne in lignes:
        try:
            d = json.loads(ligne)
        except json.JSONDecodeError:
            continue
        if d.get("type") != "result":
            continue
        r = d.get("result")
        if not isinstance(r, dict):
            continue
        e = r.get("entries")
        if e and "jeu" in e[0]:
            lots["jeux"].append(r)
        elif e and "artiste" in e[0]:
            lots["artistes"].append(r)
        elif "fusions" in r:
            lots["consolidation"].append(r)
        elif "corrections" in r:
            lots["fix_artistes"].append(r)
        elif "alias_dangereux" in r:
            lots["audits"].append(r)
    return lots


def fusionner_jeux(lots):
    acc = {}
    for r in lots["jeux"]:
        for e in r["entries"]:
            if not e.get("jeu"):
                continue
            k = norm(e["jeu"])
            cur = acc.setdefault(k, {"jeu": e["jeu"], "alias": set(),
                                     "genres": [], "chaines": set()})
            for a in e.get("alias") or []:
                if len(norm(a)) >= ALIAS_MIN:
                    cur["alias"].add(norm(a))
            if len(k) >= ALIAS_MIN:
                cur["alias"].add(k)
            if e.get("genre"):
                cur["genres"].append(e["genre"])
            for c in e.get("chaines") or []:
                cur["chaines"].add(c)

    jeux = {}
    for k, g in acc.items():
        genre = Counter(g["genres"]).most_common(1)
        jeux[k] = {"jeu": g["jeu"], "alias": g["alias"], "chaines": g["chaines"],
                   "genre": genre[0][0] if genre else "Monde ouvert / Action"}
    return jeux


def consolider(jeux, lots):
    cons = lots["consolidation"][0] if lots["consolidation"] else {}
    retires = {norm(a) for a in cons.get("alias_retires") or []}
    vers = {}
    for f in cons.get("fusions") or []:
        for a in f.get("absorber") or []:
            vers[norm(a)] = f["garder"]
    corr = {norm(g["jeu"]): g["genre"] for g in cons.get("genres_corriges") or []}

    final = {}
    for k, g in jeux.items():
        canon = vers.get(k, g["jeu"])
        ck = norm(canon)
        cur = final.setdefault(ck, {"jeu": canon, "alias": set(),
                                    "chaines": set(), "genre": g["genre"]})
        cur["alias"] |= {a for a in g["alias"] if a not in retires and len(a) >= ALIAS_MIN}
        cur["chaines"] |= g["chaines"]
        if ck in corr:
            cur["genre"] = corr[ck]
        elif k in corr:
            cur["genre"] = corr[k]

    # Audit adversarial, quand il a tourne : chaque alias signale saute.
    signales = set()
    for a in lots["audits"]:
        for d in a.get("alias_dangereux") or []:
            signales.add((norm(d.get("jeu")), norm(d.get("alias"))))
    for ck, g in final.items():
        g["alias"] = {a for a in g["alias"] if (ck, a) not in signales}

    n_collisions = resoudre_collisions(final)
    return ({k: g for k, g in final.items() if g["alias"]},
            len(retires), len(signales), n_collisions)


def resoudre_collisions(jeux):
    """Un alias revendique par plusieurs jeux est ambigu : la regle du plus long
    ne tranche pas, elle departage alphabetiquement — donc au hasard.
    On ne le garde que pour le jeu dont le nom le contient reellement
    (« fc 27 » -> EA Sports FC 27, pas FC 26). Sinon on le supprime partout."""
    proprios = defaultdict(list)
    for k, g in jeux.items():
        for a in g["alias"]:
            proprios[a].append(k)

    n = 0
    for alias, ks in proprios.items():
        if len(ks) < 2:
            continue
        compact = alias.replace(" ", "")
        gagnants = [k for k in ks if compact in norm(jeux[k]["jeu"]).replace(" ", "")]
        garde = gagnants[0] if len(gagnants) == 1 else None
        for k in ks:
            if k != garde:
                jeux[k]["alias"].discard(alias)
                n += 1
    return n


def fusionner_artistes(lots):
    acc = {}
    for r in lots["artistes"]:
        for e in r["entries"]:
            if e.get("artiste") and e["artiste"] not in acc:
                acc[e["artiste"]] = e.get("genre", "Autre")
    fix = {}
    for r in lots["fix_artistes"]:
        for c in r.get("corrections") or []:
            fix[c["artiste"]] = c["genre"]
    acc.update({k: v for k, v in fix.items() if k in acc})
    return {a: g for a, g in acc.items() if g != "__NON_ARTISTE__"}


def ecrire(chemin, entetes, lignes):
    TAX.mkdir(parents=True, exist_ok=True)
    with (TAX / chemin).open("w", encoding="utf-8") as f:
        f.write("\t".join(entetes) + "\n")
        for l in lignes:
            f.write("\t".join(str(c).replace("\t", " ").replace("\n", " ") for c in l) + "\n")
    return len(lignes)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    lots = lire(sys.argv[1:])
    if not lots["jeux"]:
        sys.exit("aucun resultat de lexique jeux dans ce journal")

    jeux, n_retires, n_signales, n_coll = consolider(fusionner_jeux(lots), lots)
    artistes = fusionner_artistes(lots)

    n_alias = ecrire("jeux.tsv", ["jeu", "genre", "alias"], sorted(
        (g["jeu"], libelle(g["genre"]), a) for g in jeux.values() for a in sorted(g["alias"])))
    n_ch = ecrire("jeux_chaines.tsv", ["chaine", "jeu", "genre"], sorted(
        (c, g["jeu"], libelle(g["genre"])) for g in jeux.values() for c in sorted(g["chaines"])))
    n_art = ecrire("artistes.tsv", ["artiste", "genre"], sorted(
        (a, libelle(g)) for a, g in artistes.items()))

    print(f"jeux           : {len(jeux)}")
    print(f"alias          : {n_alias}  ({n_retires} retires en consolidation, "
          f"{n_signales} par l'audit, {n_coll} par resolution de collision)")
    print(f"chaines liees  : {n_ch}")
    print(f"artistes       : {n_art}")
    print(f"genres jeux    : {sorted({libelle(g['genre']) for g in jeux.values()})}")


if __name__ == "__main__":
    main()
