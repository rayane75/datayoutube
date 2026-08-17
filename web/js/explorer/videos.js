// Cartes video. Les miniatures viennent de i.ytimg.com (URL derivable de l'id,
// rien a recollecter) ; referrerpolicy no-referrer pour ne pas transmettre la
// page d'origine. Le lien ouvre la video sur YouTube.

import { el } from "../dom.js";
import { n, compact, clock, parseTs } from "../format.js";

const URL_VIDEO = (id) => `https://www.youtube.com/watch?v=${encodeURIComponent(id)}`;
const URL_MINIA = (id) => `https://i.ytimg.com/vi/${encodeURIComponent(id)}/mqdefault.jpg`;
const URL_CHAINE = (q) => `https://www.youtube.com/results?search_query=${encodeURIComponent(q)}`;

export const TRIS = {
  points: { nom: "Points de classement", cle: (v) => -v.points },
  heures: { nom: "Heures au classement", cle: (v) => -v.heures },
  meilleur: { nom: "Meilleur rang", cle: (v) => v.meilleur },
  vues: { nom: "Vues (mondial)", cle: (v) => -v.vues },
  recent: { nom: "Publication récente", cle: (v) => -(parseTs(v.publie)?.getTime() ?? 0) },
};

function badge(cls, valeur, libelle) {
  return el("span", { class: `bdg ${cls}` },
    el("strong", { text: valeur }),
    el("span", { text: libelle }));
}

function carte(v, i, miniatures) {
  const media = miniatures
    ? el("a", {
        class: "vid__media", href: URL_VIDEO(v.id), target: "_blank",
        rel: "noopener noreferrer", tabindex: "-1", "aria-hidden": "true",
      },
      el("img", {
        src: URL_MINIA(v.id), alt: "", loading: "lazy", decoding: "async",
        referrerpolicy: "no-referrer", width: "320", height: "180",
      }),
      el("span", { class: "vid__play", "aria-hidden": "true", text: "▶" }))
    : el("span", { class: "vid__media vid__media--vide", "aria-hidden": "true",
        text: String(i + 1) });

  return el("li", { class: "vid" },
    media,
    el("div", { class: "vid__corps" },
      el("a", {
        class: "vid__titre", href: URL_VIDEO(v.id), target: "_blank", rel: "noopener noreferrer",
      }, el("span", { text: v.titre })),
      el("a", {
        class: "vid__chaine", href: URL_CHAINE(v.chaine), target: "_blank", rel: "noopener noreferrer",
        text: v.chaine,
      }),
      el("div", { class: "vid__bdgs" },
        badge("bdg--rang", `n° ${n(v.meilleur)}`, "meilleur rang"),
        badge("", n(v.points), "points"),
        badge("", `${n(v.heures)} h`, "au classement"),
        badge("bdg--mondial", compact(v.vues), "vues · mondial"),
        v.publie ? badge("bdg--date", v.publie, "publié") : null)));
}

/**
 * @param {Array<object>} videos
 * @param {{tri:string, miniatures:boolean, limite:number}} opts
 */
export function grille(videos, opts, onPlus) {
  const tri = TRIS[opts.tri] ?? TRIS.points;
  const ordonnees = [...videos].sort((a, b) => tri.cle(a) - tri.cle(b));
  const visibles = ordonnees.slice(0, opts.limite);

  return el("div", { class: "vids" },
    el("ol", { class: "vids__ol" },
      visibles.map((v, i) => carte(v, i, opts.miniatures))),
    ordonnees.length > visibles.length
      ? el("button", {
          class: "tbtn vids__plus", type: "button", onclick: onPlus,
          text: (() => {
            const reste = Math.min(20, ordonnees.length - visibles.length);
            return `Voir ${n(reste)} vidéo${reste > 1 ? "s" : ""} de plus `
              + `(${n(ordonnees.length)} au total)`;
          })(),
        })
      : null);
}

/** Ligne de resultat pour la recherche : contexte du chemin en plus. */
export function resultatVideo(v, onPick) {
  return el("li", { class: "res" },
    el("button", {
      class: "res__chemin", type: "button", text: v.chemin.join(" › "),
      onclick: () => onPick(v.chemin),
    }),
    el("a", {
      class: "res__titre", href: URL_VIDEO(v.id), target: "_blank", rel: "noopener noreferrer",
      text: v.titre,
    }),
    el("span", { class: "res__meta", text: `${v.chaine} · n° ${n(v.meilleur)} · ${n(v.points)} pts` }));
}
