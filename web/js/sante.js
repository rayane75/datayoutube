// Section « Sante de la collecte » : completude, trous recents, quota.

import { figure } from "./figure.js";
import { bars } from "./charts/bars.js";
import { gutter, catLabel } from "./scale.js";
import { n, pct, regionName, parseTs, clock } from "./format.js";

const MAX_BARRES = 10;

const jourCourt = (iso) => new Intl.DateTimeFormat("fr-FR", {
  day: "2-digit", month: "short", timeZone: "UTC",
}).format(new Date(`${iso}T00:00:00Z`));

const etendue = (t) => (t.regions === t.attendues
  ? "tous les pays" : `${n(t.regions)} pays sur ${n(t.attendues)}`);

export function completude(data) {
  const pires = data.slice(0, MAX_BARRES);
  return figure({
    title: "Pays les moins complets sur 30 jours",
    sub: `Part des passes horaires attendues et présentes · ${MAX_BARRES} pays sur ${n(data.length)}, tous dans le tableau`,
    plot: (w) => bars(w, {
      data: pires.map((d) => ({
        label: catLabel(w, d.region, regionName(d.region)), value: d.jours_30, d,
      })),
      max: 100,
      fmt: (v, axis) => (axis ? `${n(v)} %` : pct(v)),
      gutter: gutter(w),
      axisLabel: "% des passes",
      tip: ({ d }) => ({
        cat: regionName(d.region),
        rows: [
          { label: "sur 30 jours", value: pct(d.jours_30), color: "var(--series-1)" },
          { label: "sur 7 jours", value: pct(d.jours_7) },
          { label: "depuis le début", value: pct(d.total) },
        ],
      }),
    }),
    table: {
      caption: "Complétude de la collecte par pays",
      columns: [
        { label: "Pays", get: (r) => `${r.region} — ${regionName(r.region)}` },
        { label: "7 jours", get: (r) => pct(r.jours_7) },
        { label: "30 jours", get: (r) => pct(r.jours_30) },
        { label: "Depuis le début", get: (r) => pct(r.total) },
      ],
      rows: data,
    },
  });
}

export function trousRecents(data) {
  return figure({
    title: "Trous des 30 derniers jours",
    sub: data.length
      ? `Heures consécutives où il manque au moins un pays · ${n(Math.min(data.length, MAX_BARRES))} plus récents`
      : "Aucune passe manquante",
    plot: (w) => bars(w, {
      data: data.slice(0, MAX_BARRES).map((t) => ({
        label: clock(parseTs(t.debut)), value: t.heures, d: t,
      })),
      max: Math.max(1, ...data.slice(0, MAX_BARRES).map((t) => t.heures)),
      fmt: (v, axis) => (axis ? n(v) : `${n(v)} h`),
      gutter: Math.max(gutter(w), 108),
      axisLabel: "heures",
      tip: ({ d }) => ({
        cat: clock(parseTs(d.debut)),
        rows: [
          { label: "sans passe complète", value: `${n(d.heures)} h`, color: "var(--series-1)" },
          { label: "touchés au plus", value: etendue(d) },
        ],
      }),
    }),
    table: {
      caption: "Trous de collecte des 30 derniers jours",
      columns: [
        { label: "Première heure", get: (r) => clock(parseTs(r.debut)) },
        { label: "Dernière heure", get: (r) => clock(parseTs(r.fin)) },
        { label: "Durée", get: (r) => `${n(r.heures)} h` },
        { label: "Pays touchés", get: etendue },
      ],
      rows: data,
    },
  });
}

export function quota(data, plafond) {
  const jours = [...data].reverse();
  const scripts = [...new Set(data.flatMap((j) => j.scripts.map((s) => s.script)))].sort();
  const de = (j, script) => j.scripts.find((s) => s.script === script)?.unites ?? 0;
  return figure({
    title: "Quota consommé par jour",
    sub: `Jour YouTube, de minuit à minuit heure du Pacifique · plafond interne : ${n(plafond)} unités`,
    plot: (w) => bars(w, {
      data: jours.map((j) => ({ label: jourCourt(j.jour), value: j.total, d: j })),
      max: Math.max(plafond, ...jours.map((j) => j.total)),
      fmt: (v) => n(v),
      gutter: 72,
      axisLabel: "unités",
      tip: ({ d }) => ({
        cat: jourCourt(d.jour),
        rows: [
          { label: "unités", value: n(d.total), color: "var(--series-1)" },
          ...d.scripts.map((s) => ({ label: s.script, value: n(s.unites) })),
        ],
      }),
    }),
    table: {
      caption: "Unités de quota par jour et par script, 14 derniers jours",
      columns: [
        { label: "Jour", get: (j) => jourCourt(j.jour) },
        ...scripts.map((s) => ({ label: s, get: (j) => n(de(j, s)) })),
        { label: "Total", get: (j) => n(j.total) },
        { label: "Du plafond", get: (j) => pct((100 * j.total) / plafond) },
      ],
      rows: jours,
    },
  });
}
