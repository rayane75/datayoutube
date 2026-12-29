// Chronologie d'arrivee d'un jeu, d'un artiste ou d'un genre, pays par pays.
// Le fichier couvre tous les pays : il n'est charge qu'une fois, a la demande.

import { figure } from "../figure.js";
import { dots } from "../charts/dots.js";
import { n, n1, regionName, parseTs, clock } from "../format.js";
import { catLabel, gutter } from "../scale.js";

// Avant cette date, « premiere vue » est le debut de la collecte, pas une
// arrivee (sql/entites.sql, entity_first).
const DEBUT = parseTs("2026-08-25T00:00");
const JOUR = 86_400_000;
const VISIBLES = 15;

let index = null;

async function charger() {
  const r = await fetch("data/entites.json", { cache: "no-store" });
  if (!r.ok) throw new Error(`entites: HTTP ${r.status}`);
  return new Map((await r.json()).map((x) => [`${x.t}|${x.e}`, x.r]));
}

const ligne = ([region, ts, ordre, dejaLa, apresTrou, videos, chaines, locales, points]) => ({
  region, ts: parseTs(ts), ordre: Number(ordre), dejaLa: dejaLa === "1", apresTrou: apresTrou === "1",
  videos: Number(videos), chaines: Number(chaines), locales: Number(locales), points: Number(points),
});

const locales = (d) => `${n(d.locales)} locale${d.locales > 1 ? "s" : ""}`;
const arrivee = (d) => (d.dejaLa ? "déjà là le 25 août" : `${clock(d.ts)}${d.apresTrou ? " *" : ""}`);

/** @returns la figure, ou null si l'entite touche moins de 3 pays ou n'a aucune arrivee datee. */
export async function diffusion(type, nom) {
  index ??= charger().catch((err) => { index = null; throw err; });
  const brut = (await index).get(`${type}|${nom}`);
  if (!brut) return null;
  const rows = brut.map(ligne);
  if (rows.every((d) => d.dejaLa)) return null;

  const origine = rows.some((d) => d.dejaLa) ? DEBUT : rows[0].ts;
  const jours = (d) => Math.max(0, (d.ts - origine) / JOUR);
  // Les pays ou l'entite etait deja la ne sont pas des arrivees : comptes dans le
  // sous-titre, listes dans le tableau.
  const datees = rows.filter((d) => !d.dejaLa);
  const deja = rows.length - datees.length;
  const tete = datees.slice(0, VISIBLES).map((d) => ({ ...d, value: jours(d) }));
  const max = Math.max(1, ...tete.map((d) => d.value));
  const depuis = origine === DEBUT ? "le 25 août" : `l’arrivée dans le premier pays, le ${clock(origine)}`;

  return figure({
    title: `${nom} : dans quel ordre les pays l’ont vu arriver`,
    sub: `Première entrée au classement, en jours depuis ${depuis} · à droite, les chaînes du pays qui en parlent`
      + (deja ? ` · déjà là dans ${n(deja)} pays` : "")
      + (datees.length > VISIBLES ? ` · ${VISIBLES} premières arrivées sur ${n(datees.length)}` : ""),
    plot: (w) => dots(w, {
      data: tete.map((d) => ({ ...d, label: catLabel(w, d.region, regionName(d.region)) })),
      domain: [0, max],
      gutter: gutter(w),
      padR: 128,
      fmt: (v) => `${n(v)} j`,
      note: (d) => `+${n1(d.value)} j · ${locales(d)}`,
      tip: (d) => ({
        cat: regionName(d.region),
        rows: [
          { label: "première entrée", value: arrivee(d), color: "var(--series-1)" },
          { label: "chaînes du pays", value: `${n(d.locales)} sur ${n(d.chaines)}` },
          { label: "vidéos", value: n(d.videos) },
          { label: "points", value: n(d.points) },
        ],
      }),
    }),
    table: {
      caption: "Ordre d’arrivée par pays. * : la passe précédente manque, l’arrivée a pu être plus tôt",
      columns: [
        { label: "Pays", get: (d) => regionName(d.region) },
        { label: "Ordre", get: (d) => n(d.ordre) },
        { label: "Première entrée", get: arrivee },
        { label: "Vidéos", get: (d) => n(d.videos) },
        { label: "Chaînes", get: (d) => n(d.chaines) },
        { label: "Dont du pays", get: (d) => n(d.locales) },
        { label: "Points", get: (d) => n(d.points) },
      ],
      rows,
    },
  });
}
