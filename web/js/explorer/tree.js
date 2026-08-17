// Construction de l'arbre a partir des lignes plates d'un pays.
// L'arbre est bati cote client : cela permet de repivoter (par genre, par
// chaine) sans re-exporter, et de chercher dans tout le pays d'un coup.

/** Profondeur et libelles de chaque niveau, par categorie. */
export const NIVEAUX = {
  20: ["Genre", "Jeu"],
  10: ["Genre", "Artiste"],
  DEFAUT: ["Chaîne"],
};

export const niveauxDe = (cat) => NIVEAUX[cat] ?? NIVEAUX.DEFAUT;

/** Un pivot = comment regrouper les videos d'une categorie. */
export const PIVOTS = {
  taxonomie: {
    nom: "Par genre",
    cles: (r) => [r.g1, r.g2].filter((v) => v !== null && v !== undefined),
    niveaux: (cat) => niveauxDe(cat),
  },
  chaine: {
    nom: "Par chaîne",
    cles: (r) => [r.chaine],
    niveaux: () => ["Chaîne"],
  },
};

function noeud(nom, profondeur) {
  return { nom, profondeur, points: 0, vids: 0, heures: 0, enfants: new Map(), videos: [] };
}

function poser(parent, chemin, row, profondeur = 0) {
  parent.points += row.points;
  parent.vids += 1;
  parent.heures += row.heures;
  if (profondeur === chemin.length) {
    parent.videos.push(row);
    return;
  }
  const cle = chemin[profondeur];
  if (!parent.enfants.has(cle)) parent.enfants.set(cle, noeud(cle, profondeur + 1));
  poser(parent.enfants.get(cle), chemin, row, profondeur + 1);
}

/** Trie recursivement enfants et videos par points decroissants. */
function ordonner(n) {
  n.enfants = new Map([...n.enfants.entries()].sort((a, b) => b[1].points - a[1].points));
  n.videos.sort((a, b) => b.points - a.points);
  for (const e of n.enfants.values()) ordonner(e);
  return n;
}

/**
 * @param {Array<object>} rows lignes plates du pays
 * @param {string} pivotKey  cle dans PIVOTS
 * @returns {{racine: object, categories: Map<string, object>}}
 */
export function construire(rows, pivotKey = "taxonomie") {
  const pivot = PIVOTS[pivotKey] ?? PIVOTS.taxonomie;
  const racine = noeud("", 0);
  racine.cats = new Map();

  for (const r of rows) {
    const cat = r.cat_nom || "Sans catégorie";
    if (!racine.cats.has(cat)) {
      const c = noeud(cat, 1);
      c.cat = r.cat;
      c.niveaux = pivot.niveaux(r.cat);
      racine.cats.set(cat, c);
    }
    const c = racine.cats.get(cat);
    racine.points += r.points;
    racine.vids += 1;
    racine.heures += r.heures;
    poser(c, pivot.cles(r), r, 0);
  }

  racine.cats = new Map([...racine.cats.entries()].sort((a, b) => b[1].points - a[1].points));
  for (const c of racine.cats.values()) ordonner(c);
  return racine;
}

/** Descend un chemin de libelles. Renvoie la pile de noeuds traverses. */
export function resoudre(racine, chemin) {
  const pile = [{ nom: "", noeud: racine }];
  if (!chemin.length) return pile;
  const cat = racine.cats.get(chemin[0]);
  if (!cat) return pile;
  pile.push({ nom: cat.nom, noeud: cat });
  let cur = cat;
  for (const seg of chemin.slice(1)) {
    const suivant = cur.enfants.get(seg);
    if (!suivant) break;
    pile.push({ nom: seg, noeud: suivant });
    cur = suivant;
  }
  return pile;
}

/** Toutes les videos sous un noeud, ordonnees. */
export function videosSous(n, max = Infinity) {
  const out = [...n.videos];
  // La racine porte ses categories dans .cats, pas dans .enfants.
  const pile = [...(n.cats ?? n.enfants).values()];
  while (pile.length) {
    const e = pile.pop();
    out.push(...e.videos);
    pile.push(...e.enfants.values());
  }
  out.sort((a, b) => b.points - a.points);
  return out.slice(0, max);
}

/**
 * Recherche sur tout le pays : noeuds dont le libelle correspond, et videos
 * dont le titre ou la chaine correspond. Insensible a la casse et aux accents.
 */
const pliage = (s) => String(s ?? "").normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

export function chercher(racine, q, maxi = 40) {
  const needle = pliage(q).trim();
  if (needle.length < 2) return { noeuds: [], videos: [] };

  const noeuds = [];
  const videos = [];
  const vus = new Set();

  for (const cat of racine.cats.values()) {
    const pile = [{ n: cat, chemin: [cat.nom] }];
    while (pile.length) {
      const { n, chemin } = pile.pop();
      if (chemin.length > 1 && pliage(n.nom).includes(needle)) {
        noeuds.push({ nom: n.nom, chemin, points: n.points, vids: n.vids, cat: cat.nom });
      }
      for (const v of n.videos) {
        if (vus.has(v.id)) continue;
        if (pliage(v.titre).includes(needle) || pliage(v.chaine).includes(needle)) {
          vus.add(v.id);
          videos.push({ ...v, chemin });
        }
      }
      for (const e of n.enfants.values()) pile.push({ n: e, chemin: [...chemin, e.nom] });
    }
  }

  noeuds.sort((a, b) => b.points - a.points);
  videos.sort((a, b) => b.points - a.points);
  return { noeuds: noeuds.slice(0, maxi), videos: videos.slice(0, maxi) };
}

/** Qualite du rattachement, pour l'affichage honnete de la couverture. */
export function couverture(rows, cat) {
  const sel = rows.filter((r) => r.cat === cat);
  if (!sel.length) return null;
  const ok = sel.filter((r) => r.src !== "aucun").length;
  const par = {};
  for (const r of sel) par[r.src] = (par[r.src] ?? 0) + 1;
  return { total: sel.length, identifies: ok, pct: (100 * ok) / sel.length, par };
}
