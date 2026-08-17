// Haltere : deux points relies par item (mediane -> p90). Une seule teinte,
// deux nuances — c'est la meme grandeur a deux positions, pas deux series.

import { svg } from "../dom.js";
import { linear, niceScale } from "../scale.js";
import { bindMark } from "../tooltip.js";

const ROW = 30;
const RAD = 5;   // >= 8px de diametre

export function dumbbell(width, opts) {
  const { data, fmt, gutter = 116, labels: ends, tip, axisLabel = "" } = opts;
  const padR = 62;
  const top = 10;
  const foot = axisLabel ? 42 : 26;
  const height = data.length * ROW + top + foot;
  const sc = niceScale(Math.max(...data.map((d) => d.b)), 5);
  const x = linear([0, sc.max], [gutter, width - padR]);
  const root = svg("svg", { width, height, viewBox: `0 0 ${width} ${height}` });
  const plotBottom = height - foot + 4;

  for (const t of sc.ticks) {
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
  root.appendChild(svg("line", {
    class: "baseline", x1: gutter, x2: gutter, y1: top - 4, y2: plotBottom,
  }));

  data.forEach((d, i) => {
    const y = top + i * ROW + ROW / 2 - 4;
    const g = svg("g", {});
    g.appendChild(svg("text", {
      class: "tick--cat", x: gutter - 10, y: y + 4, "text-anchor": "end", text: d.label,
    }));
    const hit = svg("rect", { class: "hit", x: 0, y: y - ROW / 2, width, height: ROW });
    g.appendChild(hit);

    g.appendChild(svg("line", {
      class: "mark", x1: x(d.a), x2: x(d.b), y1: y, y2: y,
      stroke: "var(--series-1)", "stroke-width": 2, "stroke-linecap": "round", opacity: 0.32,
    }));
    // Anneau de 2px en couleur de surface : les points restent lisibles quand
    // ils se chevauchent.
    for (const [v, fill] of [[d.b, "var(--seq-200)"], [d.a, "var(--series-1)"]]) {
      g.appendChild(svg("circle", {
        class: "mark", cx: x(v), cy: y, r: RAD, fill,
        stroke: "var(--surface)", "stroke-width": 2,
      }));
    }
    g.appendChild(svg("text", {
      class: "vlabel", x: x(d.b) + 10, y: y + 4, text: fmt(d.b),
    }));

    const t = tip ? tip(d) : {
      cat: d.label,
      rows: [
        { label: ends[0], value: fmt(d.a), color: "var(--series-1)" },
        { label: ends[1], value: fmt(d.b), color: "var(--seq-200)" },
      ],
    };
    bindMark(hit, t.cat, t.rows);
    root.appendChild(g);
  });

  return root;
}
