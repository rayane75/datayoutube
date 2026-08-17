// Barres horizontales. Categories nominales => une seule teinte : la longueur
// porte deja la valeur, la couleur n'a pas a la re-encoder.

import { svg } from "../dom.js";
import { linear, niceScale, textWidth } from "../scale.js";
import { bindMark } from "../tooltip.js";

const BAR = 16;      // <= 24px : la barre ne remplit jamais sa bande
const ROW = 30;
const R = 4;         // bout arrondi cote donnee, carre a la ligne de base

/** Barre horizontale : arrondie a droite, d'aplomb sur la ligne de base. */
function barPath(x0, x1, y, h, r = R) {
  const w = x1 - x0;
  if (w <= 0.5) return `M${x0} ${y}H${x0 + 0.5}V${y + h}H${x0}Z`;
  const rr = Math.min(r, w);
  return `M${x0} ${y}H${x1 - rr}Q${x1} ${y} ${x1} ${y + rr}`
       + `V${y + h - rr}Q${x1} ${y + h} ${x1 - rr} ${y + h}H${x0}Z`;
}

export function bars(width, opts) {
  const {
    data, fmt, color = "var(--series-1)", gutter = 116,
    bands = [], strong = new Set(), axisLabel = "", tip, onSelect,
  } = opts;

  const padR = 58;
  const bandGap = bands.length ? 22 : 0;
  const rowsTop = 8;
  const groupOf = (i) => bands.findIndex((b) => i >= b.from && i <= b.to);

  const yOf = (i) => {
    const g = Math.max(0, groupOf(i));
    return rowsTop + bandGap * (g + (bands.length ? 1 : 0)) + i * ROW;
  };

  // L'etiquette d'axe prend sa propre ligne sous les graduations.
  const foot = axisLabel ? 42 : 26;
  const height = (data.length ? yOf(data.length - 1) + ROW : ROW) + foot;
  const sc = niceScale(opts.max ?? Math.max(...data.map((d) => d.value)), 5);
  const x = linear([0, sc.max], [gutter, width - padR]);

  const root = svg("svg", { width, height, viewBox: `0 0 ${width} ${height}` });
  const plotBottom = height - foot + 4;

  // Grille — filets pleins, en retrait, jamais en pointilles.
  for (const t of sc.ticks) {
    root.appendChild(svg("line", {
      class: "gridline", x1: x(t), x2: x(t), y1: rowsTop - 2, y2: plotBottom,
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
    class: "baseline", x1: gutter, x2: gutter, y1: rowsTop - 2, y2: plotBottom,
  }));

  bands.forEach((b) => {
    root.appendChild(svg("text", {
      class: "bandlabel", x: 0, y: yOf(b.from) - 9, text: b.text,
    }));
  });

  data.forEach((d, i) => {
    const y = yOf(i);
    const g = svg("g", {});

    g.appendChild(svg("text", {
      class: strong.has(d.label) ? "tick--cat-strong" : "tick--cat",
      x: gutter - 10, y: y + BAR / 2 + 4, "text-anchor": "end", text: d.label,
    }));

    const hit = svg("rect", {
      class: "hit", x: 0, y: y - (ROW - BAR) / 2, width, height: ROW,
    });
    g.appendChild(hit);
    g.appendChild(svg("path", {
      class: "mark", d: barPath(x(0), x(d.value), y, BAR), fill: color,
    }));

    // Etiquette directe au bout de la barre : la valeur ne depend pas du survol.
    g.appendChild(svg("text", {
      class: "vlabel", x: x(d.value) + 7, y: y + BAR / 2 + 4, text: fmt(d.value),
    }));

    const t = tip ? tip(d) : { cat: d.label, rows: [{ label: "", value: fmt(d.value) }] };
    bindMark(hit, t.cat, t.rows);
    if (onSelect) {
      hit.style.cursor = "pointer";
      hit.addEventListener("click", () => onSelect(d));
      hit.addEventListener("keydown", (e) => {
        if (e.key === "Enter" || e.key === " ") { e.preventDefault(); onSelect(d); }
      });
    }
    root.appendChild(g);
  });

  return root;
}

/** Barres a libelles longs : le libelle passe au-dessus de la barre. */
export function barsStacked(width, opts) {
  const { data, fmt, color = "var(--series-1)", tip } = opts;
  const rowH = 44;
  const padR = 66;
  const x0 = 4;
  const height = data.length * rowH + 24;
  const sc = niceScale(Math.max(...data.map((d) => d.value)), 4);
  const x = linear([0, sc.max], [x0, width - padR]);
  const root = svg("svg", { width, height, viewBox: `0 0 ${width} ${height}` });

  for (const t of sc.ticks) {
    root.appendChild(svg("line", { class: "gridline", x1: x(t), x2: x(t), y1: 0, y2: height - 20 }));
    root.appendChild(svg("text", {
      class: "tick", x: x(t), y: height - 6, "text-anchor": "middle", text: fmt(t, true),
    }));
  }

  data.forEach((d, i) => {
    const y = i * rowH;
    const g = svg("g", {});
    const maxChars = Math.floor((width - padR - 90) / 6.4);
    g.appendChild(svg("text", {
      class: "tick--cat", x: x0, y: y + 14,
      text: d.label.length > maxChars ? `${d.label.slice(0, maxChars - 1)}…` : d.label,
    }));
    const hit = svg("rect", { class: "hit", x: 0, y, width, height: rowH });
    g.appendChild(hit);
    g.appendChild(svg("path", {
      class: "mark", d: barPath(x(0), x(d.value), y + 20, 14), fill: color,
    }));
    const lbl = fmt(d.value);
    g.appendChild(svg("text", {
      class: "vlabel", x: Math.min(x(d.value) + 7, width - textWidth(lbl) - 2),
      y: y + 31, text: lbl,
    }));
    const t = tip ? tip(d) : { cat: d.label, rows: [{ label: "", value: lbl }] };
    bindMark(hit, t.cat, t.rows);
    root.appendChild(g);
  });

  return root;
}
