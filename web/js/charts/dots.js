// Nuage de points sur un axe qui ne part pas de zero (rang moyen d'entree).
// Une barre partirait de 0 et suggererait une grandeur additive : ce n'en est
// pas une.

import { svg } from "../dom.js";
import { linear, ticks } from "../scale.js";
import { bindMark } from "../tooltip.js";

const ROW = 30;
const RAD = 5;

export function dots(width, opts) {
  const { data, fmt, domain, gutter = 116, tip, axisLabel = "", split = null,
    padR = 58, note = (d) => fmt(d.value) } = opts;
  const top = 10;
  const foot = axisLabel ? 42 : 26;
  const height = data.length * ROW + top + foot;
  const x = linear(domain, [gutter, width - padR]);
  const root = svg("svg", { width, height, viewBox: `0 0 ${width} ${height}` });
  const plotBottom = height - foot + 4;

  for (const t of ticks(domain[1], 4, domain[0])) {
    root.appendChild(svg("line", {
      class: "gridline", x1: x(t), x2: x(t), y1: top - 4, y2: plotBottom,
    }));
    root.appendChild(svg("text", {
      class: "tick", x: x(t), y: plotBottom + 14, "text-anchor": "middle", text: fmt(t, true),
    }));
  }
  if (axisLabel) {
    root.appendChild(svg("text", {
      class: "tick", x: width - padR, y: height - 2, "text-anchor": "end", text: axisLabel,
    }));
  }

  // Separateur entre groupes de tete et de queue, s'il y a lieu.
  if (split !== null && split > 0 && split < data.length) {
    const y = top + split * ROW;
    root.appendChild(svg("line", {
      class: "baseline", x1: 0, x2: width - padR + 20, y1: y, y2: y,
    }));
  }

  data.forEach((d, i) => {
    const y = top + i * ROW + ROW / 2 - 4;
    const g = svg("g", {});
    g.appendChild(svg("text", {
      class: "tick--cat", x: gutter - 10, y: y + 4, "text-anchor": "end", text: d.label,
    }));
    const hit = svg("rect", { class: "hit", x: 0, y: y - ROW / 2, width, height: ROW });
    g.appendChild(hit);
    // Tige jusqu'au point : elle guide l'oeil sans encoder de grandeur.
    g.appendChild(svg("line", {
      class: "mark", x1: gutter, x2: x(d.value), y1: y, y2: y,
      stroke: "var(--grid)", "stroke-width": 2,
    }));
    g.appendChild(svg("circle", {
      class: "mark", cx: x(d.value), cy: y, r: RAD, fill: "var(--series-1)",
      stroke: "var(--surface)", "stroke-width": 2,
    }));
    g.appendChild(svg("text", {
      class: "vlabel", x: x(d.value) + 10, y: y + 4, text: note(d),
    }));
    const t = tip(d);
    bindMark(hit, t.cat, t.rows);
    root.appendChild(g);
  });

  return root;
}
