// Formats francais. Les grands nombres isoles gardent les chiffres
// proportionnels ; tabular-nums est reserve aux colonnes (voir chart.css).

const nf = new Intl.NumberFormat("fr-FR");
const nf1 = new Intl.NumberFormat("fr-FR", { minimumFractionDigits: 1, maximumFractionDigits: 1 });
const nf2 = new Intl.NumberFormat("fr-FR", { minimumFractionDigits: 2, maximumFractionDigits: 2 });

export const n = (v) => nf.format(v);
export const n1 = (v) => nf1.format(v);
export const n2 = (v) => nf2.format(v);
export const pct = (v, d = 1) => `${d === 0 ? nf.format(Math.round(v)) : (d === 2 ? nf2 : nf1).format(v)} %`;
export const hours = (v) => `${nf1.format(v)} h`;

/** Compact : 1 284 / 12,9 k / 4,2 M. */
export function compact(v) {
  const a = Math.abs(v);
  if (a >= 1e9) return `${nf1.format(v / 1e9)} Md`;
  if (a >= 1e6) return `${nf1.format(v / 1e6)} M`;
  if (a >= 1e4) return `${nf.format(Math.round(v / 1e3))} k`;
  return nf.format(v);
}

export const REGIONS = {
  FR: "France", BE: "Belgique", CH: "Suisse", CA: "Canada", US: "Ètats-Unis",
  GB: "Royaume-Uni", DE: "Allemagne", ES: "Espagne", IT: "Italie",
  JP: "Japon", BR: "Brésil", IN: "Inde",
};

export const regionName = (code) => REGIONS[code] ?? code;

/** "2026-08-17 19:03:12" (UTC, tel que stocke) -> Date. */
export function parseTs(s) {
  if (!s) return null;
  return new Date(`${String(s).replace(" ", "T").replace(/Z$/, "")}Z`);
}

export function clock(d) {
  if (!d) return "—";
  return new Intl.DateTimeFormat("fr-FR", {
    day: "2-digit", month: "short", hour: "2-digit", minute: "2-digit",
  }).format(d);
}

export function ago(d, now = new Date()) {
  if (!d) return "—";
  const min = Math.round((now - d) / 60000);
  if (min < 1) return "à l'instant";
  if (min < 60) return `il y a ${min} min`;
  const h = Math.floor(min / 60);
  if (h < 24) return `il y a ${h} h`;
  return `il y a ${Math.floor(h / 24)} j`;
}

export function truncate(s, max) {
  const t = String(s ?? "");
  return t.length <= max ? t : `${t.slice(0, max - 1).trimEnd()}…`;
}
