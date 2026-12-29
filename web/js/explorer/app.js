// Explorateur : pays > categorie > genre > entite > videos.
// L'etat de navigation vit dans l'URL — un niveau est partageable, et les
// boutons precedent/suivant du navigateur fonctionnent.

import { el, clear } from "../dom.js";
import { n, pct, regionName, parseTs, clock, ago } from "../format.js";
import { installerTheme } from "../theme.js";
import { construire, resoudre, videosSous, chercher, couverture, PIVOTS } from "./tree.js";
import { ruban, liste } from "./level.js";
import { diffusion } from "./diffusion.js";
import { grille, resultatVideo, TRIS } from "./videos.js";

const PAS = 12;
const cache = new Map();

const etat = {
  region: null,
  chemin: [],
  pivot: "taxonomie",
  tri: "points",
  miniatures: localStorage.getItem("dyt-minia") !== "0",
  limite: PAS,
  q: "",
  index: null,
  arbre: null,
};

// ── Route ──────────────────────────────────────────────────────────────────

function lireRoute() {
  const [chemin, requete] = location.hash.replace(/^#\/?/, "").split("?");
  // Decouper AVANT de decoder : un genre peut contenir « / » (« RPG / Aventure »).
  const segs = chemin.split("/").filter(Boolean).map(decodeURIComponent);
  const p = new URLSearchParams(requete ?? "");
  return {
    region: segs[0] ?? null,
    chemin: segs.slice(1),
    pivot: PIVOTS[p.get("pivot")] ? p.get("pivot") : "taxonomie",
    tri: TRIS[p.get("tri")] ? p.get("tri") : "points",
    q: p.get("q") ?? "",
  };
}

function ecrireRoute({ region = etat.region, chemin = etat.chemin, pivot = etat.pivot,
  tri = etat.tri, q = etat.q } = {}) {
  const p = new URLSearchParams();
  if (pivot !== "taxonomie") p.set("pivot", pivot);
  if (tri !== "points") p.set("tri", tri);
  if (q) p.set("q", q);
  const suffixe = p.toString() ? `?${p}` : "";
  const cible = `#/${[region, ...chemin].filter(Boolean).map(encodeURIComponent).join("/")}${suffixe}`;
  if (location.hash !== cible) location.hash = cible;
  else appliquer();
}

const aller = (chemin) => ecrireRoute({ chemin });

// ── Chargement ─────────────────────────────────────────────────────────────

const charger = async (nom) => {
  const r = await fetch(`data/${nom}.json`, { cache: "no-store" });
  if (!r.ok) throw new Error(`${nom}: HTTP ${r.status}`);
  return r.json();
};

async function lignes(region) {
  if (!cache.has(region)) cache.set(region, await charger(`tree/${region}`));
  return cache.get(region);
}

// ── Rendu ──────────────────────────────────────────────────────────────────

function fildAriane(pile) {
  const items = [
    el("button", { class: "fil__seg", type: "button", text: regionName(etat.region),
      onclick: () => aller([]) }),
  ];
  pile.slice(1).forEach((p, i) => {
    items.push(el("span", { class: "fil__sep", "aria-hidden": "true", text: "›" }));
    const chemin = pile.slice(1, i + 2).map((x) => x.nom);
    const dernier = i === pile.length - 2;
    items.push(dernier
      ? el("span", { class: "fil__seg fil__seg--ici", "aria-current": "page", text: p.nom })
      : el("button", { class: "fil__seg", type: "button", text: p.nom, onclick: () => aller(chemin) }));
  });
  return el("nav", { class: "fil", "aria-label": "Fil d’Ariane" }, items);
}

function enTeteNoeud(pile, rows) {
  const cur = pile[pile.length - 1].noeud;
  const cat = pile.length > 1 ? pile[1].noeud : null;
  const parent = pile.length > 1 ? pile[pile.length - 2].noeud : null;
  const partParent = parent && parent.points ? (100 * cur.points) / parent.points : null;

  const stats = el("div", { class: "noeud__stats" },
    el("span", { class: "st" }, el("strong", { text: n(cur.vids ?? 0) }), el("span", { text: "vidéos" })),
    el("span", { class: "st" }, el("strong", { text: n(cur.points ?? 0) }), el("span", { text: "points" })),
    el("span", { class: "st" }, el("strong", { text: `${n(cur.heures ?? 0)} h` }), el("span", { text: "cumulées au classement" })),
    partParent !== null
      ? el("span", { class: "st" }, el("strong", { text: pct(partParent) }),
          el("span", { text: `de ${parent.nom || regionName(etat.region)}` }))
      : null);

  const bloc = el("header", { class: "noeud" },
    el("h1", { class: "noeud__titre", text: pile.length === 1 ? regionName(etat.region) : cur.nom }),
    stats);

  // Couverture du rattachement : dite explicitement, jamais masquee.
  if (cat && (cat.cat === "20" || cat.cat === "10") && pile.length === 2) {
    const c = couverture(rows, cat.cat);
    if (c) {
      bloc.appendChild(el("p", { class: "noeud__couv" },
        el("span", { text: `${pct(c.pct)} des vidéos de cette catégorie sont rattachées à un `
          + `${cat.cat === "20" ? "jeu" : "artiste"} identifié. ` }),
        el("span", { class: "noeud__couv-detail", text: `Le reste est regroupé sous « Non identifié ».` })));
    }
  }
  return bloc;
}

function barreOutils() {
  const selPays = el("select", { class: "ctl", "aria-label": "Pays",
    onchange: (e) => ecrireRoute({ region: e.target.value, chemin: [] }) },
    (etat.index?.pays ?? []).map((p) => el("option", {
      value: p.region, selected: p.region === etat.region ? "" : null,
      text: `${regionName(p.region)} — ${n(p.vids)} vidéos`,
    })));

  const selPivot = el("select", { class: "ctl", "aria-label": "Regroupement",
    onchange: (e) => ecrireRoute({ pivot: e.target.value, chemin: etat.chemin.slice(0, 1) }) },
    Object.entries(PIVOTS).map(([k, v]) => el("option", {
      value: k, selected: k === etat.pivot ? "" : null, text: v.nom,
    })));

  const selTri = el("select", { class: "ctl", "aria-label": "Trier les vidéos",
    onchange: (e) => ecrireRoute({ tri: e.target.value }) },
    Object.entries(TRIS).map(([k, v]) => el("option", {
      value: k, selected: k === etat.tri ? "" : null, text: `Trier : ${v.nom}`,
    })));

  const rech = el("input", {
    class: "ctl ctl--rech", type: "search", value: etat.q,
    placeholder: "Chercher un jeu, un artiste, une vidéo…", "aria-label": "Rechercher",
  });
  let t = null;
  rech.addEventListener("input", () => {
    clearTimeout(t);
    t = setTimeout(() => ecrireRoute({ q: rech.value }), 220);
  });

  const minia = el("button", {
    class: "tbtn", type: "button", "aria-pressed": String(etat.miniatures),
    text: etat.miniatures ? "Miniatures activées" : "Miniatures désactivées",
    onclick: () => {
      etat.miniatures = !etat.miniatures;
      localStorage.setItem("dyt-minia", etat.miniatures ? "1" : "0");
      appliquer();
    },
  });

  return el("div", { class: "outils" }, selPays, selPivot, selTri, rech, minia);
}

function vueRecherche(hote) {
  const { noeuds, videos } = chercher(etat.arbre, etat.q);
  hote.appendChild(el("header", { class: "noeud" },
    el("h1", { class: "noeud__titre", text: `« ${etat.q} »` }),
    el("div", { class: "noeud__stats" },
      el("span", { class: "st" }, el("strong", { text: n(noeuds.length) }), el("span", { text: "rubriques" })),
      el("span", { class: "st" }, el("strong", { text: n(videos.length) }), el("span", { text: "vidéos" })),
      el("span", { class: "st" }, el("strong", { text: regionName(etat.region) }), el("span", { text: "pays" })))));

  if (!noeuds.length && !videos.length) {
    hote.appendChild(el("p", { class: "vide", text: "Aucun résultat dans ce pays. "
      + "Essayez un autre pays : les catalogues nationaux se recouvrent peu." }));
    return;
  }
  if (noeuds.length) {
    hote.appendChild(el("h2", { class: "sous", text: "Rubriques" }));
    hote.appendChild(el("ul", { class: "res__ul" }, noeuds.map((nd) =>
      el("li", { class: "res" },
        el("button", { class: "res__chemin", type: "button", text: nd.chemin.join(" › "),
          onclick: () => aller(nd.chemin) }),
        el("span", { class: "res__meta", text: `${n(nd.vids)} vidéos · ${n(nd.points)} points` })))));
  }
  if (videos.length) {
    hote.appendChild(el("h2", { class: "sous", text: "Vidéos" }));
    hote.appendChild(el("ul", { class: "res__ul" },
      videos.map((v) => resultatVideo(v, aller))));
  }
}

/** Chronologie d'arrivee par pays, sous un genre, un jeu ou un artiste. */
function poserDiffusion(hote, pile, cat) {
  const entite = { 10: "artiste", 20: "jeu" }[cat?.cat];
  if (!entite || etat.pivot !== "taxonomie" || pile.length < 3) return;
  const place = el("div", {});
  hote.appendChild(place);
  diffusion(pile.length === 3 ? "genre" : entite, pile[pile.length - 1].nom)
    .then((fig) => {
      // L'utilisateur a pu changer de niveau pendant le chargement.
      if (!fig || !place.isConnected) return;
      place.appendChild(fig.node);
      fig.redraw({});
    })
    // Facultatif : sans ce fichier, le reste de la page marche.
    .catch((err) => console.warn(err.message));
}

function vueNoeud(hote, rows) {
  const pile = resoudre(etat.arbre, etat.chemin);
  // Chemin invalide (lexique change) : on retombe sur le niveau connu.
  if (pile.length - 1 !== etat.chemin.length) {
    etat.chemin = pile.slice(1).map((p) => p.nom);
  }
  const cur = pile[pile.length - 1].noeud;

  hote.appendChild(fildAriane(pile));
  hote.appendChild(enTeteNoeud(pile, rows));

  const enfants = pile.length === 1 ? etat.arbre.cats : cur.enfants;
  const cat = pile.length > 1 ? pile[1].noeud : null;
  const niveaux = cat?.niveaux ?? ["Catégorie"];
  const libelle = pile.length === 1
    ? "Catégorie"
    : (niveaux[pile.length - 2] ?? "Rubrique");

  if (enfants.size) {
    const total = [...enfants.values()].reduce((s, e) => s + e.points, 0);
    const r = ruban(enfants, total, (nom) => aller([...etat.chemin, nom]));
    if (r) hote.appendChild(r);
    hote.appendChild(liste(enfants, (nom) => aller([...etat.chemin, nom]), libelle));
  }

  poserDiffusion(hote, pile, cat);

  const vids = enfants.size ? videosSous(cur, 200) : cur.videos;
  if (vids.length) {
    hote.appendChild(el("div", { class: "vids__head" },
      el("h2", { class: "sous", text: pile.length === 1
        ? `Ce que ${regionName(etat.region)} a le plus vu passer`
        : (enfants.size ? "Meilleures vidéos de cette rubrique" : "Vidéos") }),
      el("span", { class: "sous__note", text: `classées par ${TRIS[etat.tri].nom.toLowerCase()}` })));
    hote.appendChild(grille(vids, {
      tri: etat.tri, miniatures: etat.miniatures, limite: etat.limite,
    }, () => { etat.limite += 20; appliquer(); }));
  }
}

function appliquer() {
  const hote = document.getElementById("vue");
  if (!hote || !etat.arbre) return;
  clear(hote);
  const rows = cache.get(etat.region) ?? [];
  if (etat.q.trim().length >= 2) vueRecherche(hote);
  else vueNoeud(hote, rows);
  document.title = `${[regionName(etat.region), ...etat.chemin].join(" › ")} — explorateur datayoutube`;
}

// ── Cycle ──────────────────────────────────────────────────────────────────

async function router() {
  const r = lireRoute();
  const outils = document.getElementById("outils");
  const changementDeDonnees = r.region !== etat.region || r.pivot !== etat.pivot;

  Object.assign(etat, r);
  if (!etat.region) {
    etat.region = etat.index?.pays?.[0]?.region ?? "FR";
    return ecrireRoute({ region: etat.region });
  }
  if (r.chemin.join("/") !== etat.chemin.join("/")) etat.limite = PAS;

  if (changementDeDonnees || !etat.arbre) {
    const rows = await lignes(r.region);
    // Un autre pays a pu etre choisi pendant le chargement.
    if (r.region !== etat.region || r.pivot !== etat.pivot) return;
    etat.arbre = construire(rows, etat.pivot);
  }
  clear(outils).appendChild(barreOutils());
  appliquer();
}

async function demarrer() {
  try {
    const idx = await charger("tree/index");
    etat.index = idx[0];
    const fin = parseTs(etat.index.fin);
    document.getElementById("maj").textContent =
      `${etat.index.jeux ? `${n(etat.index.jeux)} jeux · ` : ""}`
      + `${etat.index.artistes ? `${n(etat.index.artistes)} artistes · ` : ""}`
      + `dernière passe ${clock(fin)} (${ago(fin)})`;
    window.addEventListener("hashchange", () => router().catch(panne));
    await router();
  } catch (err) {
    panne(err);
  }
}

function panne(err) {
  console.error(err);
  const hote = document.getElementById("vue");
  clear(hote).appendChild(el("p", { class: "vide" },
    el("strong", { text: "Données de l’explorateur indisponibles. " }),
    el("span", { text: `${err.message}. Lancez bin/export-tree.sh puis rechargez.` })));
}

installerTheme(document.getElementById("theme"));
demarrer();
