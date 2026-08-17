// Carte de graphique : titre, zone de trace, legende, jumeau tableau.
// Chaque graphique a sa vue tableau — c'est le canal d'acces garanti.

import { el, clear, responsive } from "./dom.js";

let uid = 0;

/** Legende : rectangle pour les aplats, trait pour les courbes. */
export function legend(items) {
  return el("div", { class: "legend", role: "list" },
    items.map((it) => el("span", { class: "legend__item", role: "listitem" },
      el("span", {
        class: `legend__key${it.shape === "line" ? " legend__key--line" : ""}`,
        style: `background:${it.color}`,
      }),
      el("span", { text: it.label }))));
}

/** Legende d'echelle pour une rampe sequentielle. */
export function scaleKey(steps, lo, hi) {
  return el("div", { class: "scalekey" },
    el("span", { text: lo }),
    el("span", { class: "scalekey__ramp" },
      steps.map((c) => el("span", { class: "scalekey__step", style: `background:${c}` }))),
    el("span", { text: hi }));
}

function buildTable({ caption, columns, rows }) {
  const t = el("table", { class: "data" },
    el("caption", { text: caption }),
    el("thead", {}, el("tr", {}, columns.map((c) => el("th", { scope: "col", text: c.label })))),
    el("tbody", {}, rows.map((r) => el("tr", {}, columns.map((c, i) => {
      const v = c.get ? c.get(r) : r[c.key];
      return i === 0
        ? el("th", { scope: "row", text: v })
        : el("td", { text: v });
    })))));
  return t;
}

/**
 * @param {object} spec
 * @param {string} spec.title
 * @param {string} [spec.sub]
 * @param {(width:number)=>SVGElement} spec.plot
 * @param {HTMLElement} [spec.key]   legende ou echelle
 * @param {object} spec.table        { caption, columns, rows }
 * @returns {{node: HTMLElement, redraw: (next:object)=>void}}
 */
export function figure(spec) {
  const id = `fig-${++uid}`;
  const plotHost = el("div", { class: "fig__plot", role: "img", "aria-labelledby": `${id}-t` });
  const tableHost = el("div", { class: "fig__table", hidden: "" });
  const keyHost = el("div", {});

  const toggle = el("button", {
    class: "fig__toggle", type: "button", "aria-pressed": "false",
    "aria-controls": `${id}-tb`, text: "Tableau",
  });
  tableHost.id = `${id}-tb`;

  toggle.addEventListener("click", () => {
    const on = toggle.getAttribute("aria-pressed") !== "true";
    toggle.setAttribute("aria-pressed", String(on));
    tableHost.hidden = !on;
    plotHost.hidden = on;
    toggle.textContent = on ? "Graphique" : "Tableau";
  });

  const head = el("div", { class: "fig__head" },
    el("div", {},
      el("div", { class: "fig__title", id: `${id}-t`, text: spec.title }),
      spec.sub ? el("div", { class: "fig__sub", text: spec.sub }) : null));

  const node = el("figure", { class: "fig" }, head, plotHost, tableHost,
    el("figcaption", { class: "fig__foot" }, keyHost, toggle));

  // Un seul observateur pour la vie de la carte : le recreer a chaque redessin
  // en accumulerait autant que de mises a jour.
  let dessin = spec.plot;
  let refit = null;

  const redraw = (next) => {
    const s = { ...spec, ...next };
    dessin = s.plot;
    clear(keyHost);
    if (s.key) keyHost.appendChild(s.key);
    clear(tableHost).appendChild(buildTable(s.table));
    plotHost.setAttribute("aria-label", `${s.title}. ${s.table.caption}`);
    // responsive() trace immediatement : appele apres insertion dans le
    // document, le conteneur a deja sa largeur et rien ne mute depuis le
    // callback de l'observateur.
    if (!refit) refit = responsive(plotHost, (w) => dessin(w));
    else refit();
    node.dataset.loading = "0";
  };

  window.addEventListener("themechange", () => refit?.());
  return { node, redraw };
}

export const setLoading = (node, on) => { node.dataset.loading = on ? "1" : "0"; };
