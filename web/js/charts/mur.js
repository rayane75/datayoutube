// Le mur : le chart rendu tel qu'il est. 50 slots en hauteur, une heure par
// colonne. Une cellule = un slot occupe.
//
// La teinte encode la TENUE — depuis combien d'heures la video est dans le
// chart — sur la rampe sequentielle deja validee. L'orange est reserve aux
// entrees de l'heure : c'est la seule chose chaude de la page, et elle veut
// dire « nouveau ».
//
// Pas de rectangle de saisie par cellule : 3 300 cibles pour rien. Un seul
// calque au-dessus, et la position du pointeur donne la colonne et le rang.

import { svg, el } from "../dom.js";
import { seqStep } from "../scale.js";
import { show, hide, place } from "../tooltip.js";

const SLOTS = 50;
const PLAFOND = 24;   // au-dela, la rampe sature et ne dit plus rien
const H_MIN = 7;
const H_MAX = 13;

/** Trajectoire de chaque video : la liste de ses cases. */
function trajectoires(cols) {
  const t = new Map();
  cols.forEach((col, c) => col.forEach((v, i) => {
    if (!t.has(v)) t.set(v, []);
    t.get(v).push([c, i]);
  }));
  return t;
}

export function mur(width, { cols, videos, heures, tenues }) {
  const trajets = trajectoires(cols);
  const nc = cols.length;
  const cw = width / nc;
  const ch = Math.max(H_MIN, Math.min(H_MAX, Math.round(width / 90)));
  const height = SLOTS * ch;

  const root = svg("svg", {
    width, height, viewBox: `0 0 ${width} ${height}`, class: "mur__svg",
    role: "img",
    "aria-label": `Le chart français slot par slot sur ${nc} heures, de ${heures[0]} `
      + `à ${heures[nc - 1]}. La teinte marque depuis combien d’heures chaque vidéo `
      + `est au classement. Le détail chiffré est dans la vue tableau.`,
  });

  // Bornes entieres : a cette densite, un ecart fractionnaire produit des
  // coutures blanches irregulieres qui se lisent comme une grille inexistante.
  const bx = (c) => Math.round(c * cw);
  cols.forEach((col, c) => {
    const x = bx(c);
    const w = bx(c + 1) - x;
    col.forEach((v, i) => {
      const t = tenues[c][i];
      root.appendChild(svg("rect", {
        class: "mur__c", x, y: i * ch, width: w, height: ch,
        fill: t === 1 ? "var(--series-2)" : seqStep(Math.min(t, PLAFOND) / PLAFOND).fill,
      }));
    });
  });

  // Calque de mise en avant : on redessine la trajectoire survolee par-dessus,
  // plutot que d'attenuer 3 300 cellules.
  const trace = svg("g", { class: "mur__trace" });
  root.appendChild(trace);

  const hit = svg("rect", {
    class: "hit", x: 0, y: 0, width, height, tabindex: "0",
  });

  const eteindre = () => { trace.replaceChildren(); hide(); };

  const allumer = (c, i, at) => {
    const v = cols[c]?.[i];
    if (v === undefined) return eteindre();
    const info = videos[v];
    const traj = trajets.get(v);
    trace.replaceChildren(...traj.map(([tc, ti]) => svg("rect", {
      x: bx(tc), y: ti * ch, width: bx(tc + 1) - bx(tc), height: ch,
      fill: "var(--ink)",
    })));
    show(at, info.t, [
      { label: `au rang ${i + 1}`, value: `${heures[c]}`, color: "var(--ink)" },
      { label: "heures au chart", value: String(tenues[c][i]) },
      { label: "meilleur rang atteint", value: `n° ${Math.min(...traj.map((p) => p[1])) + 1}` },
      { label: info.c, value: "" },
    ]);
  };

  const depuis = (e) => {
    const r = root.getBoundingClientRect();
    const sx = r.width / width;
    return [
      Math.floor((e.clientX - r.left) / sx / cw),
      Math.floor((e.clientY - r.top) / sx / ch),
    ];
  };

  hit.addEventListener("pointermove", (e) => {
    const [c, i] = depuis(e);
    allumer(c, i, { x: e.clientX, y: e.clientY });
    place({ x: e.clientX, y: e.clientY });
  });
  hit.addEventListener("pointerleave", eteindre);
  hit.addEventListener("blur", eteindre);
  // Au clavier, on parcourt le rang 1 heure par heure : c'est la lecture utile.
  let c = nc - 1;
  hit.addEventListener("keydown", (e) => {
    const d = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
    if (!d) return;
    e.preventDefault();
    c = Math.max(0, Math.min(nc - 1, c + d));
    const r = root.getBoundingClientRect();
    allumer(c, 0, { x: r.left + c * cw, y: r.top + 20 });
  });
  root.appendChild(hit);

  return root;
}

/** Echelle du mur : ce que la teinte veut dire. */
export function murLegende() {
  const pas = [1, 4, 8, 16, 24];
  return el("div", { class: "mur__key" },
    el("span", { class: "mur__key-item" },
      el("span", { class: "mur__key-sw", style: "background:var(--series-2)" }),
      el("span", { text: "entrée cette heure" })),
    el("span", { class: "mur__key-ramp" },
      pas.map((t) => el("span", {
        class: "mur__key-step",
        style: `background:${seqStep(Math.min(t, PLAFOND) / PLAFOND).fill}`,
        title: `${t} h`,
      }))),
    el("span", { class: "mur__key-lab", text: "1 h de présence → 24 h et plus" }));
}
