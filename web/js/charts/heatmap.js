// Matrice de proximite — magnitude sur une grille : rampe sequentielle,
// une seule teinte, clair -> fonce. Valeur ecrite dans chaque cellule, donc
// la couleur ne porte jamais seule l'information.

import { svg } from "../dom.js";
import { seqStep } from "../scale.js";
import { bindMark } from "../tooltip.js";

export function heatmap(width, opts) {
  const { labels, value, fmt, max, diagonal = null, tip } = opts;
  const n = labels.length;
  const gutter = 40;
  const head = 22;
  const avail = width - gutter - 6;
  const cell = Math.max(26, Math.min(58, Math.floor(avail / n)));
  const w = gutter + cell * n + 6;
  const height = head + cell * n + 8;
  const root = svg("svg", { width: w, height, viewBox: `0 0 ${w} ${height}` });

  labels.forEach((c, j) => {
    root.appendChild(svg("text", {
      class: "tick--cat", x: gutter + j * cell + cell / 2, y: head - 8,
      "text-anchor": "middle", text: c,
    }));
  });

  labels.forEach((r, i) => {
    root.appendChild(svg("text", {
      class: "tick--cat", x: gutter - 8, y: head + i * cell + cell / 2 + 4,
      "text-anchor": "end", text: r,
    }));

    labels.forEach((c, j) => {
      const x = gutter + j * cell;
      const y = head + i * cell;
      const g = svg("g", {});

      if (i === j) {
        g.appendChild(svg("rect", {
          x: x + 1, y: y + 1, width: cell - 2, height: cell - 2,
          fill: "var(--surface-sunk)", rx: 2,
        }));
        if (diagonal) {
          g.appendChild(svg("text", {
            class: "tick", x: x + cell / 2, y: y + cell / 2 + 4,
            "text-anchor": "middle", text: diagonal(r),
          }));
        }
        root.appendChild(g);
        return;
      }

      const v = value(r, c);
      const step = seqStep(max ? v / max : 0);
      const hit = svg("rect", { class: "hit", x, y, width: cell, height: cell });
      g.appendChild(hit);
      // L'espace de 2px en couleur de surface separe les cellules.
      g.appendChild(svg("rect", {
        class: "mark", x: x + 1, y: y + 1, width: cell - 2, height: cell - 2,
        fill: step.fill, rx: 2,
      }));
      if (cell >= 34) {
        g.appendChild(svg("text", {
          class: "vlabel", x: x + cell / 2, y: y + cell / 2 + 4, "text-anchor": "middle",
          // Dans un aplat : encre ou surface selon la luminance du remplissage.
          style: `fill:${step.dark ? "var(--surface)" : "var(--ink)"}`,
          text: fmt(v, true),
        }));
      }
      const t = tip(r, c, v);
      bindMark(hit, t.cat, t.rows);
      root.appendChild(g);
    });
  });

  return root;
}
