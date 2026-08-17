// Infobulle unique. Elle enrichit, elle ne conditionne jamais l'acces a une
// valeur : tout ce qu'elle montre est aussi dans la vue tableau.

import { el, clear } from "./dom.js";

let node = null;

function ensure() {
  if (!node) {
    node = el("div", { class: "tip", role: "status", "aria-live": "polite" });
    document.body.appendChild(node);
  }
  return node;
}

/**
 * @param {{x:number,y:number}} at      position ecran
 * @param {string} cat                  libelle de la categorie survolee
 * @param {Array<{label:string,value:string,color?:string}>} rows
 */
export function show(at, cat, rows) {
  const tip = ensure();
  clear(tip);
  tip.appendChild(el("div", { class: "tip__cat", text: cat }));
  for (const r of rows) {
    tip.appendChild(el("div", { class: "tip__row" },
      r.color ? el("span", { class: "tip__key", style: `background:${r.color}` }) : null,
      el("span", { class: "tip__v", text: r.value }),
      el("span", { class: "tip__l", text: r.label })));
  }
  tip.dataset.open = "1";
  place(at);
}

export function place({ x, y }) {
  if (!node) return;
  const b = node.getBoundingClientRect();
  const pad = 12;
  let left = x + pad;
  let top = y + pad;
  if (left + b.width > window.innerWidth - 8) left = x - b.width - pad;
  if (top + b.height > window.innerHeight - 8) top = y - b.height - pad;
  node.style.left = `${Math.max(8, left)}px`;
  node.style.top = `${Math.max(8, top)}px`;
}

export function hide() {
  if (node) node.dataset.open = "0";
}

/**
 * Cable une marque : la zone de saisie est plus grande que le trait peint, et
 * le clavier donne exactement ce que donne la souris.
 */
export function bindMark(hit, cat, rows) {
  hit.setAttribute("tabindex", "0");
  hit.setAttribute("role", "img");
  hit.setAttribute("aria-label", `${cat} — ${rows.map((r) => `${r.value} ${r.label}`).join(", ")}`);
  const at = (e) => ({ x: e.clientX, y: e.clientY });
  hit.addEventListener("pointerenter", (e) => show(at(e), cat, rows));
  hit.addEventListener("pointermove", (e) => place(at(e)));
  hit.addEventListener("pointerleave", hide);
  hit.addEventListener("focus", () => {
    const b = hit.getBoundingClientRect();
    show({ x: b.left + b.width / 2, y: b.top }, cat, rows);
  });
  hit.addEventListener("blur", hide);
}
