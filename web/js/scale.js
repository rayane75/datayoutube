// Echelles et graduations. Les paliers d'axe sont arrondis a des nombres
// propres : ils portent les valeurs qu'on n'a pas etiquetees directement.

export function linear([d0, d1], [r0, r1]) {
  const span = d1 - d0 || 1;
  const f = (v) => r0 + ((v - d0) / span) * (r1 - r0);
  f.invert = (p) => d0 + ((p - r0) / (r1 - r0)) * span;
  f.domain = [d0, d1];
  f.range = [r0, r1];
  return f;
}

const STEPS = [1, 2, 2.5, 5, 10, 20];

/** Graduations sur des pas 1 / 2 / 2,5 / 5 x 10^k, entre min et max inclus. */
export function ticks(max, count = 5, min = 0) {
  const raw = (max - min) / count || 1;
  const mag = 10 ** Math.floor(Math.log10(raw));
  const step = (STEPS.find((m) => m * mag >= raw) ?? 20) * mag;
  const out = [];
  for (let v = Math.ceil(min / step) * step; v <= max + step * 1e-9; v += step) {
    out.push(Number(v.toFixed(10)));
  }
  return out;
}

/**
 * Borne haute de l'axe et ses graduations, garanties couvrantes : le dernier
 * pas est toujours >= max, sinon la marque la plus longue sort du trace.
 */
export function niceScale(max, count = 5) {
  if (!(max > 0)) return { max: 1, ticks: [0, 1] };
  const mag = 10 ** Math.floor(Math.log10(max / count));
  const step = STEPS.map((m) => m * mag)
    .find((s) => Math.ceil(max / s) <= count + 1) ?? max;
  const top = Math.ceil(max / step) * step;
  const out = [];
  for (let v = 0; v <= top + step * 1e-9; v += step) out.push(Number(v.toFixed(10)));
  return { max: top, ticks: out };
}

/** Fentes categorielles — ordre fixe, jamais recycle au-dela de 5. */
export const SERIES = ["var(--series-1)", "var(--series-2)", "var(--series-3)",
  "var(--series-4)", "var(--series-5)"];

/** Rampe sequentielle : une teinte, clair -> fonce (l'ancre bascule en sombre). */
export const SEQ = ["var(--seq-100)", "var(--seq-200)", "var(--seq-300)",
  "var(--seq-400)", "var(--seq-500)", "var(--seq-600)", "var(--seq-700)"];

/** t dans [0,1] -> pas de rampe. Renvoie aussi si le pas est fonce (texte clair). */
export function seqStep(t) {
  const i = Math.max(0, Math.min(SEQ.length - 1, Math.round(t * (SEQ.length - 1))));
  return { fill: SEQ[i], dark: i >= 4, index: i };
}

/** Gouttiere des libelles de categorie, proportionnee a la largeur disponible. */
export const gutter = (w) => (w < 560 ? 52 : Math.min(164, Math.max(124, w * 0.2)));

/** Sous 560px on tombe sur le code pays seul : le libelle long serait rogne. */
export const catLabel = (w, code, name) => (w < 560 ? code : `${code} · ${name}`);

/** Largeur de texte approchee — sert a decider si une etiquette tient. */
export function textWidth(s, size = 11.5, weight = 600) {
  const k = weight >= 600 ? 0.575 : 0.545;
  return String(s).length * size * k;
}
