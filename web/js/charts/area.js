// Serie unique dans le temps : aire en lavis (~10%) + trait de 2px.
// Le reticule accroche l'abscisse la plus proche — on vise une date, pas un
// trait de 2px.

import { svg } from "../dom.js";
import { linear, niceScale } from "../scale.js";
import { show, hide, place } from "../tooltip.js";

export function area(width, opts) {
  const { data, fmt, fmtX, label, gaps = [] } = opts;
  const padL = 44;
  const padR = 10;
  const top = 10;
  const height = 220;
  const plotBottom = height - 26;
  if (!data.length) return svg("svg", { width, height });

  const x = linear([0, data.length - 1], [padL, width - padR]);
  const sc = niceScale(Math.max(...data.map((d) => d.y)), 4);
  const y = linear([0, sc.max], [plotBottom, top]);
  const root = svg("svg", { width, height, viewBox: `0 0 ${width} ${height}` });

  for (const t of sc.ticks) {
    root.appendChild(svg("line", {
      class: "gridline", x1: padL, x2: width - padR, y1: y(t), y2: y(t),
    }));
    root.appendChild(svg("text", {
      class: "tick", x: padL - 8, y: y(t) + 4, "text-anchor": "end", text: fmt(t, true),
    }));
  }

  // Trous de collecte : bandes en creux, pour ne pas les lire comme des zeros.
  for (const g of gaps) {
    const x0 = x(g.from);
    const x1 = x(g.to);
    root.appendChild(svg("rect", {
      x: x0, y: top, width: Math.max(2, x1 - x0), height: plotBottom - top,
      fill: "var(--surface-sunk)",
    }));
  }

  const line = data.map((d, i) => `${i ? "L" : "M"}${x(i).toFixed(1)} ${y(d.y).toFixed(1)}`).join("");
  root.appendChild(svg("path", {
    d: `${line}L${x(data.length - 1).toFixed(1)} ${y(0)}L${x(0).toFixed(1)} ${y(0)}Z`,
    fill: "var(--series-1)", opacity: 0.1,
  }));
  root.appendChild(svg("path", {
    d: line, fill: "none", stroke: "var(--series-1)", "stroke-width": 2,
    "stroke-linejoin": "round", "stroke-linecap": "round",
  }));

  const step = Math.max(1, Math.floor(data.length / Math.max(2, Math.floor(width / 110))));
  data.forEach((d, i) => {
    if (i % step) return;
    root.appendChild(svg("text", {
      class: "tick", x: x(i), y: height - 6, "text-anchor": "middle", text: fmtX(d.x, true),
    }));
  });
  root.appendChild(svg("line", {
    class: "baseline", x1: padL, x2: width - padR, y1: y(0), y2: y(0),
  }));

  const cross = svg("line", {
    class: "baseline", y1: top, y2: plotBottom, stroke: "var(--axis)", opacity: 0,
  });
  const dot = svg("circle", {
    r: 4.5, fill: "var(--series-1)", stroke: "var(--surface)", "stroke-width": 2, opacity: 0,
  });
  root.appendChild(cross);
  root.appendChild(dot);

  const overlay = svg("rect", {
    class: "hit", x: padL, y: top, width: Math.max(0, width - padR - padL),
    height: plotBottom - top, tabindex: "0", role: "img",
    "aria-label": `${label} — série de ${data.length} passes, maximum ${fmt(Math.max(...data.map((d) => d.y)))}`,
  });

  let idx = 0;
  const paint = (i, at) => {
    idx = Math.max(0, Math.min(data.length - 1, i));
    const d = data[idx];
    cross.setAttribute("x1", x(idx));
    cross.setAttribute("x2", x(idx));
    cross.setAttribute("opacity", "1");
    dot.setAttribute("cx", x(idx));
    dot.setAttribute("cy", y(d.y));
    dot.setAttribute("opacity", "1");
    show(at, fmtX(d.x), [{ label, value: fmt(d.y), color: "var(--series-1)" }]);
  };

  overlay.addEventListener("pointermove", (e) => {
    const r = root.getBoundingClientRect();
    const scale = r.width / width;
    paint(Math.round(x.invert((e.clientX - r.left) / scale)), { x: e.clientX, y: e.clientY });
    place({ x: e.clientX, y: e.clientY });
  });
  overlay.addEventListener("pointerleave", () => {
    cross.setAttribute("opacity", "0");
    dot.setAttribute("opacity", "0");
    hide();
  });
  overlay.addEventListener("keydown", (e) => {
    const d = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
    if (!d) return;
    e.preventDefault();
    const r = root.getBoundingClientRect();
    paint(idx + d, { x: r.left + x(idx + d), y: r.top + 20 });
  });
  overlay.addEventListener("blur", () => {
    cross.setAttribute("opacity", "0");
    dot.setAttribute("opacity", "0");
    hide();
  });
  root.appendChild(overlay);

  return root;
}
