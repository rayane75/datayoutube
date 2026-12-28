// Section « Langues et barrieres » : quelle langue entre dans quel pays.

import { figure, scaleKey } from "./figure.js";
import { heatmap } from "./charts/heatmap.js";
import { SEQ } from "./scale.js";
import { n, n1, pct } from "./format.js";

const noms = (type) => {
  const d = new Intl.DisplayNames("fr", { type });
  return (code) => d.of(code) ?? code;
};
const langue = noms("language");
const pays = noms("region");

const taux = (v) => (v === null || v === undefined ? "—" : pct(v));
const moyenne = (cs) => cs.reduce((s, c) => s + c.t, 0) / (cs.length || 1);

/** Cles triees par taux moyen hors langue du pays, decroissant. */
function parOuverture(etrangeres, cle) {
  const groupes = new Map();
  for (const c of etrangeres) groupes.set(c[cle], [...(groupes.get(c[cle]) ?? []), c]);
  return [...groupes.entries()]
    .map(([k, cs]) => [k, moyenne(cs)])
    .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
    .map(([k]) => k);
}

export function permeabilite(d) {
  const { cellules } = d;
  const par = new Map(cellules.map((c) => [`${c.r}|${c.l}`, c]));
  const get = (r, l) => par.get(`${r}|${l}`);
  // c.s : la langue est une langue principale du pays. Ce n'est pas une
  // traversee, et la cellule est mise en retrait.
  const etrangeres = cellules.filter((c) => !c.s);
  const max = Math.max(...etrangeres.map((c) => c.t));

  return figure({
    title: "Part des succès d’une langue qui entrent au classement d’un pays",
    sub: "Une ligne par pays, une colonne par langue · % des vidéos passées dans le top 20 d’un pays de leur langue · en gris, la langue du pays",
    plot: (w) => heatmap(w, {
      labels: parOuverture(etrangeres, "r"),
      cols: parOuverture(etrangeres, "l"),
      rowH: 26,
      max,
      value: (r, l) => get(r, l).t,
      fmt: (v) => (v >= 10 ? String(Math.round(v)) : n1(v)),
      retrait: (r, l) => get(r, l).s,
      diagonal: (r, l) => String(Math.round(get(r, l).t)),
      tip: (r, l) => {
        const c = get(r, l);
        return {
          cat: `${langue(l)} → ${pays(r)}`,
          rows: [
            { label: "des vidéos y entrent sous 7 jours", value: pct(c.t), color: "var(--seq-500)" },
            { label: "Gaming", value: taux(c.g) },
            { label: "Musique", value: taux(c.m) },
            { label: "Autres", value: taux(c.a) },
            { label: "vidéos mesurées", value: n(c.n) },
          ],
        };
      },
    }),
    key: scaleKey(SEQ, "0 %", `${Math.round(max)} %`),
    table: {
      caption: "Langue vers pays, hors langues principales du pays, taux décroissant",
      columns: [
        { label: "Langue → pays", get: (c) => `${langue(c.l)} → ${pays(c.r)}` },
        { label: "Toutes", get: (c) => pct(c.t) },
        { label: "Gaming", get: (c) => taux(c.g) },
        { label: "Musique", get: (c) => taux(c.m) },
        { label: "Autres", get: (c) => taux(c.a) },
        { label: "Entrées", get: (c) => n(c.e) },
        { label: "Vidéos", get: (c) => n(c.n) },
      ],
      rows: [...etrangeres].sort((a, b) => b.t - a.t || b.n - a.n),
    },
  });
}

/** Chiffres cites dans la prose de la section ([data-stat]). */
export function chiffres(d) {
  const vers = (l, r) => taux(d.cellules.find((c) => c.l === l && c.r === r)?.t);
  return {
    perm_en_fr: vers("en", "FR"),
    perm_es_fr: vers("es", "FR"),
    perm_ja_fr: vers("ja", "FR"),
    perm_ro_gb: vers("ro", "GB"),
    perm_fr_fr: vers("fr", "FR"),
    perm_hors: pct(d.pct_hors_fenetre),
    barriere_n: n(d.barriere_fr),
  };
}
