// Un niveau de l'arbre : ruban de composition + liste classee.
//
// Le ruban plafonne a 5 classes nommees + « Autres » : au-dela, des couleurs
// supplementaires ne distingueraient plus rien. La liste, elle, porte toute la
// profondeur avec une seule teinte — la longueur encode la valeur, la couleur
// n'a pas a la redire.

import { el, svg } from "../dom.js";
import { n, pct } from "../format.js";
import { SERIES } from "../scale.js";
import { bindMark } from "../tooltip.js";

const AUTRES = "var(--ink-muted)";
const MAX_RUBAN = 5;

export function ruban(enfants, total, onPick) {
  const liste = [...enfants.values()];
  if (liste.length < 2 || total <= 0) return null;

  const tete = liste.slice(0, MAX_RUBAN);
  const reste = liste.slice(MAX_RUBAN);
  const resteP = reste.reduce((s, e) => s + e.points, 0);
  const segments = [
    ...tete.map((e, i) => ({ nom: e.nom, points: e.points, couleur: SERIES[i], noeud: e })),
    ...(resteP > 0 ? [{ nom: `Autres (${n(reste.length)})`, points: resteP, couleur: AUTRES }] : []),
  ];

  const host = el("div", { class: "ruban" });
  const H = 14;
  const GAP = 2;

  const dessiner = (w) => {
    const root = svg("svg", { width: w, height: H, viewBox: `0 0 ${w} ${H}` });
    let x = 0;
    segments.forEach((s, i) => {
      const large = (s.points / total) * w;
      const dernier = i === segments.length - 1;
      const wSeg = Math.max(1, large - (dernier ? 0 : GAP));
      const g = svg("g", {});
      const hit = svg("rect", {
        class: "hit ruban__hit", x, y: 0, width: Math.max(large, 4), height: H,
        style: s.noeud ? "cursor:pointer" : "",
      });
      g.appendChild(hit);
      g.appendChild(svg("rect", {
        class: "mark", x, y: 0, width: wSeg, height: H, rx: 3, fill: s.couleur,
      }));
      bindMark(hit, s.nom, [
        { label: "de la catégorie", value: pct((100 * s.points) / total), color: s.couleur },
        { label: "points de classement", value: n(s.points) },
      ]);
      if (s.noeud && onPick) {
        hit.addEventListener("click", () => onPick(s.noeud.nom));
        hit.addEventListener("keydown", (e) => {
          if (e.key === "Enter" || e.key === " ") { e.preventDefault(); onPick(s.noeud.nom); }
        });
      }
      root.appendChild(g);
      x += large;
    });
    return root;
  };

  const plot = el("div", { class: "ruban__plot" });
  const redraw = () => {
    const w = Math.round(plot.clientWidth);
    if (w < 80) return;
    plot.replaceChildren(dessiner(w));
  };
  host.appendChild(plot);
  host.appendChild(el("div", { class: "legend ruban__legend" },
    segments.map((s) => el("span", { class: "legend__item" },
      el("span", { class: "legend__key", style: `background:${s.couleur}` }),
      el("span", { text: `${s.nom} · ${pct((100 * s.points) / total)}` })))));
  new ResizeObserver(redraw).observe(plot);
  queueMicrotask(redraw);
  return host;
}

/**
 * Liste classee. Chaque ligne porte sa barre de part — une seule teinte.
 * @param {Map} enfants
 * @param {(nom:string)=>void} onPick
 */
const VISIBLES = 12;

export function liste(enfants, onPick, libelleNiveau) {
  const items = [...enfants.values()];
  if (!items.length) return null;
  const max = Math.max(...items.map((e) => e.points)) || 1;
  const total = items.reduce((s, e) => s + e.points, 0) || 1;

  // Une longue liste repousserait les videos hors de l'ecran : on la plafonne
  // et on la deplie a la demande.
  const ol = el("ol", { class: "rangs__ol" });
  const rendre = (jusqua) => {
    ol.replaceChildren(...ligne(items.slice(0, jusqua)));
    if (jusqua < items.length) {
      ol.appendChild(el("li", { class: "rangs__plus" },
        el("button", {
          class: "tbtn", type: "button",
          text: items.length - jusqua === 1
            ? "Voir le dernier"
            : `Voir les ${n(items.length - jusqua)} autres`,
          onclick: () => rendre(items.length),
        })));
    }
  };

  const ligne = (sous) => sous.map((e, i) => {
      const part = (100 * e.points) / total;
      const btn = el("button", {
        class: "rang", type: "button",
        "aria-label": `${e.nom} — ${pct(part)} de la catégorie, ${n(e.vids)} vidéos`,
        onclick: () => onPick(e.nom),
      },
        el("span", { class: "rang__i", text: String(i + 1) }),
        el("span", { class: "rang__nom", text: e.nom }),
        el("span", { class: "rang__jauge" },
          el("span", { class: "rang__fill", style: `width:${(100 * e.points) / max}%` })),
        el("span", { class: "rang__v" },
          el("strong", { text: n(e.points) }),
          el("span", { class: "rang__n", text: n(e.vids) })),
        el("span", { class: "rang__go", "aria-hidden": "true", text: "›" }));
    return el("li", {}, btn);
  });

  rendre(VISIBLES);
  return el("div", { class: "rangs" },
    el("div", { class: "rangs__head" },
      el("span", { text: `${libelleNiveau} · ${n(items.length)}` }),
      el("span", { class: "rangs__unit", text: "points · vidéos" })),
    ol);
}
