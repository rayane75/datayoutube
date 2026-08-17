// Barres empilees horizontales — part d'un tout, series categorielles.
// La separation se fait par un espace de 2px en couleur de surface, jamais
// par un contour : un trait ajoute de l'encre qui n'est pas de la donnee.

import { svg } from "../dom.js";
import { linear } from "../scale.js";
import { bindMark } from "../tooltip.js";

const BAR = 18;
const ROW = 30;
const GAP = 2;
const R = 4;

function segPath(x0, x1, y, h, first, last) {
  const w = Math.max(0, x1 - x0);
  if (w < 0.5) return "";
  const r = Math.min(R, w / 2);
  if (!first && !last) return `M${x0} ${y}H${x1}V${y + h}H${x0}Z`;
  if (last) {
    return `M${x0} ${y}H${x1 - r}Q${x1} ${y} ${x1} ${y + r}`
         + `V${y + h - r}Q${x1} ${y + h} ${x1 - r} ${y + h}H${x0}Z`;
  }
  return `M${x0 + r} ${y}H${x1}V${y + h}H${x0 + r}Q${x0} ${y + h} ${x0} ${y + h - r}`
       + `V${y + r}Q${x0} ${y} ${x0 + r} ${y}Z`;
}

export function stacked(width, opts) {
  const { rows, keys, colors, fmt, gutter = 116, onSelect } = opts;
  const padR = 12;
  const top = 6;
  const height = rows.length * ROW + top + 10;
  const x = linear([0, 100], [gutter, width - padR]);
  const root = svg("svg", { width, height, viewBox: `0 0 ${width} ${height}` });

  rows.forEach((row, i) => {
    const y = top + i * ROW;
    root.appendChild(svg("text", {
      class: "tick--cat", x: gutter - 10, y: y + BAR / 2 + 4,
      "text-anchor": "end", text: row.label,
    }));

    let acc = 0;
    keys.forEach((k, ki) => {
      const v = row.values[k] ?? 0;
      const x0 = x(acc);
      const x1 = x(acc + v);
      acc += v;
      const first = ki === 0;
      const last = ki === keys.length - 1;
      // L'espace se prend sur la fin du segment, sauf le dernier.
      const xEnd = last ? x1 : Math.max(x0, x1 - GAP);
      const d = segPath(x0, xEnd, y, BAR, first, last);
      if (!d) return;

      const g = svg("g", {});
      const hit = svg("rect", {
        class: "hit", x: x0, y: y - (ROW - BAR) / 2,
        width: Math.max(x1 - x0, 6), height: ROW,
      });
      g.appendChild(hit);
      g.appendChild(svg("path", { class: "mark", d, fill: colors[ki] }));

      // Etiquette interne uniquement si elle tient avec de l'air des deux cotes.
      const txt = fmt(v);
      const w = txt.length * 6.3;
      if (xEnd - x0 > w + 14) {
        g.appendChild(svg("text", {
          class: "vlabel vlabel--in", x: (x0 + xEnd) / 2, y: y + BAR / 2 + 4,
          "text-anchor": "middle", text: txt,
        }));
      }
      bindMark(hit, `${row.full ?? row.label} — ${k}`,
        [{ label: k, value: txt, color: colors[ki] }]);
      if (onSelect) {
        hit.style.cursor = "pointer";
        hit.addEventListener("click", () => onSelect(row, k));
        hit.addEventListener("keydown", (e) => {
          if (e.key === "Enter" || e.key === " ") { e.preventDefault(); onSelect(row, k); }
        });
      }
      root.appendChild(g);
    });
  });

  return root;
}
