// Une fonction par section : elle recoit les donnees et rend la carte.

import { figure, legend, scaleKey } from "./figure.js";
import { bars, barsStacked } from "./charts/bars.js";
import { stacked } from "./charts/stacked.js";
import { heatmap } from "./charts/heatmap.js";
import { dumbbell } from "./charts/dumbbell.js";
import { dots } from "./charts/dots.js";
import { area } from "./charts/area.js";
import { mur, murLegende } from "./charts/mur.js";
import { SERIES, SEQ, gutter, catLabel } from "./scale.js";
import { n, n1, n2, pct, compact, regionName, truncate, parseTs, clock } from "./format.js";

/** Ouvre l'explorateur sur une rubrique. L'etat de navigation vit dans l'URL. */
const explorer = (region, categorie = null) => {
  const chemin = [region, categorie].filter(Boolean).map(encodeURIComponent).join("/");
  window.location.href = `explorer.html#/${chemin}`;
};

// Ordre fixe, choisi pour faire ressortir les blocs de la matrice.
const ORDER = ["US", "CA", "GB", "DE", "CH", "BE", "FR", "ES", "IT", "BR", "JP", "IN"];

const pctTick = (v, axis) => (axis ? `${n(Math.round(v))} %` : pct(v));
const hTick = (v, axis) => (axis ? `${n(Math.round(v))} h` : `${n1(v)} h`);

export function cadence(data) {
  return figure({
    title: "Part des passes où le classement a changé",
    sub: "Une passe par heure · comparaison du top 50 avec la passe précédente",
    plot: (w) => bars(w, {
      data: data.map((d) => ({ label: catLabel(w, d.region, regionName(d.region)), value: d.pct_modifiees, d })),
      max: 100,
      fmt: pctTick,
      gutter: gutter(w),
      axisLabel: "% des passes",
      strong: new Set(data.filter((d) => d.pct_modifiees < 50)
        .map((d) => catLabel(w, d.region, regionName(d.region)))),
      onSelect: ({ d }) => explorer(d.region),
      tip: ({ d }) => ({
        cat: regionName(d.region),
        rows: [
          { label: "des passes modifiées", value: pct(d.pct_modifiees), color: "var(--series-1)" },
          { label: "entrées par heure", value: n2(d.entrees_h) },
          { label: "h figé au maximum", value: n(d.max_gel_h) },
        ],
      }),
    }),
    table: {
      caption: "Cadence de rafraîchissement par pays",
      columns: [
        { label: "Pays", get: (r) => `${r.region} — ${regionName(r.region)}` },
        { label: "Passes modifiées", get: (r) => pct(r.pct_modifiees) },
        { label: "Entrées / h", get: (r) => n2(r.entrees_h) },
        { label: "Gel médian", get: (r) => `${n1(r.med_gel_h)} h` },
        { label: "Gel maximal", get: (r) => `${n(r.max_gel_h)} h` },
      ],
      rows: data,
    },
  });
}

export function regimes(data) {
  const sorted = [...data].sort((a, b) => b.pct_exclusifs - a.pct_exclusifs);
  const bands = [];
  const label = (w, d) => catLabel(w, d.region, regionName(d.region));
  const groups = [
    ["Circuits fermés", (d) => d.pct_exclusifs >= 80],
    ["Marchés mixtes", (d) => d.pct_exclusifs >= 40 && d.pct_exclusifs < 80],
    ["Satellites", (d) => d.pct_exclusifs < 40],
  ];
  for (const [text, test] of groups) {
    const idx = sorted.map((d, i) => (test(d) ? i : -1)).filter((i) => i >= 0);
    if (idx.length) bands.push({ from: idx[0], to: idx[idx.length - 1], text });
  }

  return figure({
    title: "Part du catalogue qu’aucun autre pays collecté n’a vue",
    sub: "Vidéos passées dans ce classement et dans aucun des onze autres",
    plot: (w) => bars(w, {
      data: sorted.map((d) => ({ label: label(w, d), value: d.pct_exclusifs, d })),
      max: 100,
      fmt: pctTick,
      gutter: gutter(w),
      bands,
      axisLabel: "% du catalogue",
      onSelect: ({ d }) => explorer(d.region),
      tip: ({ d }) => ({
        cat: regionName(d.region),
        rows: [
          { label: "exclusifs", value: pct(d.pct_exclusifs), color: "var(--series-1)" },
          { label: "vus dans 6 pays ou plus", value: pct(d.pct_transnat) },
          { label: "vidéos au total", value: n(d.vids) },
          { label: "nouvelles par jour", value: n1(d.nouveaux_j) },
        ],
      }),
    }),
    table: {
      caption: "Ouverture des marchés",
      columns: [
        { label: "Pays", get: (r) => `${r.region} — ${regionName(r.region)}` },
        { label: "Exclusifs", get: (r) => pct(r.pct_exclusifs) },
        { label: "≥ 6 pays", get: (r) => pct(r.pct_transnat) },
        { label: "Vidéos", get: (r) => n(r.vids) },
        { label: "Nouvelles / j", get: (r) => n1(r.nouveaux_j) },
      ],
      rows: sorted,
    },
  });
}

export function proximite(data) {
  const byPair = new Map(data.map((d) => [`${d.r1}|${d.r2}`, d]));
  const labels = ORDER.filter((r) => data.some((d) => d.r1 === r));
  const get = (a, b) => byPair.get(`${a}|${b}`);
  const off = data.filter((d) => d.r1 !== d.r2);
  const max = Math.max(...off.map((d) => d.jaccard));

  return figure({
    title: "Recouvrement des catalogues, deux à deux",
    sub: "Indice de Jaccard sur toute la période · la diagonale porte la taille du catalogue",
    plot: (w) => heatmap(w, {
      labels,
      max,
      value: (a, b) => get(a, b)?.jaccard ?? 0,
      fmt: (v) => (v >= 10 ? String(Math.round(v)) : n1(v)),
      diagonal: (r) => n(get(r, r)?.inter ?? 0),
      tip: (a, b, v) => ({
        cat: `${regionName(a)} ↔ ${regionName(b)}`,
        rows: [
          { label: "de recouvrement (Jaccard)", value: pct(v), color: "var(--seq-500)" },
          { label: `du catalogue du plus petit des deux`, value: pct(get(a, b)?.pct_petit ?? 0) },
          { label: "vidéos en commun", value: n(get(a, b)?.inter ?? 0) },
        ],
      }),
    }),
    key: scaleKey(SEQ, "0 %", `${Math.round(max)} %`),
    table: {
      caption: "Paires de pays, recouvrement décroissant",
      columns: [
        { label: "Paire", get: (r) => `${regionName(r.r1)} ↔ ${regionName(r.r2)}` },
        { label: "Jaccard", get: (r) => pct(r.jaccard) },
        { label: "% du plus petit", get: (r) => pct(r.pct_petit) },
        { label: "En commun", get: (r) => n(r.inter) },
      ],
      rows: off.filter((d) => d.r1 < d.r2).sort((a, b) => b.jaccard - a.jaccard),
    },
  });
}

export function corridors(data) {
  const sorted = [...data].sort((a, b) => a.rang_moyen - b.rang_moyen);
  // Coupure la ou l'ecart entre deux pays consecutifs est le plus grand.
  let split = null;
  let best = 0;
  for (let i = 1; i < sorted.length; i++) {
    const gap = sorted[i].rang_moyen - sorted[i - 1].rang_moyen;
    if (gap > best) { best = gap; split = i; }
  }
  const max = Math.ceil(Math.max(...sorted.map((d) => d.rang_moyen)));

  return figure({
    title: "Rang moyen d’entrée sur les hits transnationaux",
    sub: "Vidéos vues dans au moins 6 pays · 1 = toujours dans le premier lot",
    plot: (w) => dots(w, {
      data: sorted.map((d) => ({ label: catLabel(w, d.region, regionName(d.region)), value: d.rang_moyen, d })),
      domain: [1, max],
      fmt: (v, axis) => (axis ? n1(v) : n2(v)),
      gutter: gutter(w),
      axisLabel: "rang moyen",
      split,
      tip: ({ d }) => ({
        cat: regionName(d.region),
        rows: [
          { label: "rang moyen d’entrée", value: n2(d.rang_moyen), color: "var(--series-1)" },
          { label: "des hits vus dans le premier lot", value: pct(d.pct_premier) },
          { label: "hits transnationaux concernés", value: n(d.hits) },
        ],
      }),
    }),
    table: {
      caption: "Ordre d’entrée sur les hits vus dans 6 pays ou plus",
      columns: [
        { label: "Pays", get: (r) => `${r.region} — ${regionName(r.region)}` },
        { label: "Rang moyen", get: (r) => n2(r.rang_moyen) },
        { label: "Dans le 1er lot", get: (r) => pct(r.pct_premier) },
        { label: "Hits", get: (r) => n(r.hits) },
      ],
      rows: sorted,
    },
  });
}

const MIX_KEYS = ["Gaming", "Musique", "Divertissement", "Film & Animation", "Autres"];

export function mix(data, serieux) {
  const byRegion = new Map();
  for (const d of data) {
    if (!byRegion.has(d.region)) byRegion.set(d.region, {});
    byRegion.get(d.region)[d.nom] = d.pct;
  }
  const gm = new Map(serieux.map((d) => [d.region, d.pct_gaming_musique]));
  const rows = [...byRegion.entries()]
    .sort((a, b) => (gm.get(b[0]) ?? 0) - (gm.get(a[0]) ?? 0))
    .map(([region, values]) => ({
      label: `${region} · ${regionName(region)}`, full: regionName(region), region, values,
    }));

  return figure({
    title: "Répartition par catégorie, en part de présence",
    sub: "Toutes les passes cumulées · cliquez un segment pour l’explorer",
    plot: (w) => stacked(w, {
      rows: rows.map((r) => ({ ...r, label: catLabel(w, r.region, regionName(r.region)) })),
      keys: MIX_KEYS, colors: SERIES, gutter: gutter(w),
      fmt: (v) => (v >= 4 ? `${Math.round(v)} %` : ""),
      // « Autres » n'est pas une categorie de l'API : on ouvre le pays.
      onSelect: (row, k) => explorer(row.region, k === "Autres" ? null : k),
    }),
    key: legend(MIX_KEYS.map((k, i) => ({ label: k, color: SERIES[i] }))),
    table: {
      caption: "Part de présence par catégorie et par pays",
      columns: [
        { label: "Pays", get: (r) => `${r.region} — ${regionName(r.region)}` },
        ...MIX_KEYS.map((k) => ({ label: k, get: (r) => pct(r.values[k] ?? 0) })),
      ],
      rows,
    },
  });
}

export function vitesse(data) {
  const sorted = [...data].sort((a, b) => b.vie_med - a.vie_med);
  return figure({
    title: "Durée de vie dans le classement",
    sub: "Médiane et neuvième décile, en heures entre première et dernière apparition",
    plot: (w) => dumbbell(w, {
      data: sorted.map((d) => ({
        label: catLabel(w, d.region, regionName(d.region)), a: d.vie_med, b: d.vie_p90, d,
      })),
      fmt: hTick,
      gutter: gutter(w),
      axisLabel: "heures",
      labels: ["médiane", "9e décile"],
      tip: ({ d }) => ({
        cat: regionName(d.region),
        rows: [
          { label: "durée de vie médiane", value: `${n1(d.vie_med)} h`, color: "var(--series-1)" },
          { label: "9e décile", value: `${n1(d.vie_p90)} h`, color: "var(--seq-200)" },
          { label: "délai médian publication → entrée", value: `${n1(d.entree_med)} h` },
        ],
      }),
    }),
    key: legend([
      { label: "Médiane", color: "var(--series-1)" },
      { label: "9e décile", color: "var(--seq-200)" },
    ]),
    table: {
      caption: "Durée de vie et délai d’entrée",
      columns: [
        { label: "Pays", get: (r) => `${r.region} — ${regionName(r.region)}` },
        { label: "Vie médiane", get: (r) => `${n1(r.vie_med)} h` },
        { label: "Vie 9e décile", get: (r) => `${n1(r.vie_p90)} h` },
        { label: "Entrée médiane", get: (r) => `${n1(r.entree_med)} h` },
        { label: "Entrée 9e décile", get: (r) => `${n1(r.entree_p90)} h` },
      ],
      rows: sorted,
    },
  });
}

export function croissance(data) {
  const top = data.slice(0, 12);
  return figure({
    title: "Vues gagnées depuis la première observation",
    sub: "Compteur mondial · dédoublonné par passe · recalculé à chaque collecte",
    plot: (w) => barsStacked(w, {
      data: top.map((d) => ({
        label: `${truncate(d.titre, 78)} — ${d.chaine}`, value: d.gain, d,
      })),
      fmt: (v) => compact(v),
      tip: ({ d }) => ({
        cat: truncate(d.titre, 60),
        rows: [
          { label: "vues gagnées", value: compact(d.gain), color: "var(--series-1)" },
          { label: "vues au total", value: compact(d.vmax) },
          { label: d.pays > 1 ? "pays touchés" : "pays touché", value: n(d.pays) },
          { label: "meilleur rang atteint", value: `n° ${n(d.meilleur)}` },
        ],
      }),
    }),
    table: {
      caption: "Vingt vidéos les plus en croissance sur la période",
      columns: [
        { label: "Vidéo", get: (r) => r.titre },
        { label: "Chaîne", get: (r) => r.chaine },
        { label: "Vues gagnées", get: (r) => n(r.gain) },
        { label: "Total", get: (r) => n(r.vmax) },
        { label: "Pays", get: (r) => n(r.pays) },
        { label: "Meilleur rang", get: (r) => n(r.meilleur) },
      ],
      rows: data,
    },
  });
}

export function pouls(data, trous) {
  // La premiere passe compte toutes les videos comme nouvelles : on l'ecarte.
  const series = data.slice(1).map((d) => ({ x: parseTs(d.ts), y: d.entrees }));
  const idxOf = (t) => series.findIndex((s) => s.x >= t);
  const gaps = trous.map((t) => {
    const at = parseTs(`${t.heure}:00`);
    const i = idxOf(at);
    return i <= 0 ? null : { from: i - 1, to: i };
  }).filter(Boolean);

  return figure({
    title: "Nouvelles entrées détectées par passe",
    sub: "Tous pays confondus · les bandes en creux marquent les heures sans passe",
    plot: (w) => area(w, {
      data: series,
      gaps,
      label: "nouvelles entrées",
      fmt: (v) => n(Math.round(v)),
      fmtX: (d) => clock(d),
    }),
    table: {
      caption: "Entrées par passe (30 dernières)",
      columns: [
        { label: "Passe", get: (r) => clock(r.x) },
        { label: "Nouvelles entrées", get: (r) => n(r.y) },
      ],
      rows: series.slice(-30).reverse(),
    },
  });
}

const ORIGINE_KEYS = ["Production locale", "États-Unis", "Autre pays identifié", "Origine inconnue"];
// Trois fentes categorielles + le gris de mise en retrait : « inconnue » n'est
// pas une serie, c'est une absence de donnee, et se lit comme telle.
const ORIGINE_COLORS = [SERIES[0], SERIES[1], SERIES[2], "var(--ink-muted)"];

export function production(data, origines) {
  const parPays = new Map();
  for (const o of origines) {
    if (!parPays.has(o.region)) parPays.set(o.region, []);
    parPays.get(o.region).push(o);
  }
  const rows = [...data]
    .sort((a, b) => b.locale - a.locale)
    .map((d) => ({
      region: d.region, full: regionName(d.region), d,
      values: {
        "Production locale": d.locale,
        "États-Unis": d.etats_unis,
        "Autre pays identifié": d.autre,
        "Origine inconnue": d.inconnue,
      },
    }));

  return figure({
    title: "Origine des vidéos, d’après le pays déclaré de la chaîne",
    sub: "Sur toute la période · source channels.list · cliquez un segment pour l’explorer",
    plot: (w) => stacked(w, {
      rows: rows.map((r) => ({ ...r, label: catLabel(w, r.region, regionName(r.region)) })),
      keys: ORIGINE_KEYS, colors: ORIGINE_COLORS, gutter: gutter(w),
      fmt: (v) => (v >= 7 ? `${Math.round(v)} %` : ""),
      onSelect: (row) => explorer(row.region),
    }),
    key: legend(ORIGINE_KEYS.map((k, i) => ({ label: k, color: ORIGINE_COLORS[i] }))),
    table: {
      caption: "Origine de production par pays",
      columns: [
        { label: "Pays", get: (r) => `${r.region} — ${regionName(r.region)}` },
        ...ORIGINE_KEYS.map((k) => ({ label: k, get: (r) => pct(r.values[k]) })),
        {
          label: "Principales origines",
          get: (r) => (parPays.get(r.region) ?? [])
            .slice(0, 4).map((o) => `${o.pays} ${pct(o.pct, 0)}`).join(" · "),
        },
      ],
      rows,
    },
  });
}

export function leMur(d) {
  const { cols, videos, heures } = d;
  // Jumeau tableau : les 3 300 cellules ne font pas un tableau lisible. Ce que
  // le mur montre, c'est que quelques videos tiennent et que le reste passe —
  // donc le tableau, c'est le palmares des tenues.
  const tenue = new Map();
  const meilleur = new Map();
  cols.forEach((col, c) => col.forEach((v, i) => {
    tenue.set(v, Math.max(tenue.get(v) ?? 0, d.tenues[c][i]));
    meilleur.set(v, Math.min(meilleur.get(v) ?? 99, i + 1));
  }));
  const rows = [...tenue.entries()]
    .sort((a, b) => b[1] - a[1])
    .slice(0, 20)
    .map(([v, h]) => ({ ...videos[v], heures: h, meilleur: meilleur.get(v) }));

  return figure({
    title: `Le chart français, ${heures[0]} → ${heures[heures.length - 1]}`,
    sub: "Une colonne par passe · 50 slots · la teinte marque la durée de présence",
    plot: (w) => mur(w, d),
    key: murLegende(),
    table: {
      caption: "Vidéos ayant tenu le plus longtemps sur la fenêtre",
      columns: [
        { label: "Vidéo", get: (r) => r.t },
        { label: "Chaîne", get: (r) => r.c },
        { label: "Heures au chart", get: (r) => n(r.heures) },
        { label: "Meilleur rang", get: (r) => `n° ${n(r.meilleur)}` },
      ],
      rows,
    },
  });
}
