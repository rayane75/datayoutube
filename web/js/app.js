// Chargement, veille sur meta.json, cablage des sections.
// Les agregats sont recalcules apres chaque passe horaire ; la page compare
// l'horodatage de la derniere passe et ne recharge que s'il a bouge.

import { el, clear } from "./dom.js";
import { setLoading } from "./figure.js";
import { n, n1, n2, pct, compact, parseTs, clock, ago } from "./format.js";
import * as S from "./sections.js";
import * as Sante from "./sante.js";
import * as Langues from "./langues.js";
import { installerTheme } from "./theme.js";

const POLL_MS = 60_000;
const FILES = ["meta", "trous", "cadence", "regimes", "proximite", "corridors",
  "mix", "serieux", "vitesse", "croissance", "pouls", "production", "origines", "mur", "sante", "permeabilite"];

const MOUNTS = {
  cadence: "c-cadence", regimes: "c-regimes", proximite: "c-proximite",
  corridors: "c-corridors", mix: "c-mix", vitesse: "c-vitesse",
  production: "c-production",
  mur: "c-mur",
  croissance: "c-croissance", pouls: "c-pouls",
  permeabilite: "c-permeabilite",
  completude: "c-completude", trousRecents: "c-trous", quota: "c-quota",
};

const figs = {};
let lastPass = null;

const load = (name) =>
  fetch(`data/${name}.json`, { cache: "no-store" }).then((r) => {
    if (!r.ok) throw new Error(`${name}: HTTP ${r.status}`);
    return r.json();
  });

// Seul fichier facultatif : sans lui, sa section est masquee, pas la page.
const lire = (name) => (name !== "permeabilite" ? load(name) : load(name).catch((err) => {
  console.warn(err.message);
  return null;
}));

/** Remplit tous les [data-stat] — aucun chiffre n'est ecrit en dur dans la page. */
function bindStats(values) {
  for (const node of document.querySelectorAll("[data-stat]")) {
    const v = values[node.dataset.stat];
    if (v !== undefined) node.textContent = v;
  }
}

function statusFrom(fin) {
  const min = (Date.now() - fin) / 60000;
  if (min <= 95) return ["ok", "collecte à jour"];
  if (min <= 60 * 6) return ["stale", "passe en retard"];
  return ["down", "collecte interrompue"];
}

function paintStatus(fin) {
  const live = document.getElementById("live");
  const [state, text] = statusFrom(fin);
  live.dataset.state = state;
  document.getElementById("live-text").textContent = `${text} · ${ago(fin)}`;
}

function render(d) {
  const meta = d.meta[0];
  const fin = parseTs(meta.fin);
  const gel = Math.max(...d.cadence.map((c) => c.max_gel_h));
  const gm = d.serieux.map((s) => s.pct_gaming_musique);
  const langues = d.permeabilite?.[0].cellules.length ? d.permeabilite[0] : null;
  document.getElementById("langues").hidden = !langues;
  const actu = Math.max(...d.serieux.map((s) => s.pct_actu_edu));

  bindStats({
    vids: n(meta.vids),
    passes: n(meta.passes),
    lignes: compact(meta.n_lignes),
    regions: n(meta.regions),
    completude: pct(meta.completude),
    debut: clock(parseTs(meta.debut)),
    fin: clock(fin),
    fin_ago: ago(fin),
    genere: clock(parseTs(meta.genere_le)),
    sem_pct: pct(meta.pct_identiques, 2),
    sem_paires: n(meta.paires),
    sem_max: n(meta.ecart_max),
    gel_max: n(gel),
    gm_range: `${n1(Math.min(...gm))} → ${n1(Math.max(...gm))} %`,
    gb_locale: pct(d.production.find((p) => p.region === 'GB')?.locale ?? 0),
    inconnue_max: pct(Math.max(...d.production.map((p) => p.inconnue))),
    mur_fenetre: `${d.mur[0].heures.length} dernières heures`,
    mur_corr: n2(d.mur[0].corr_rang_tenue),
    mur_top: `${n(d.mur[0].tenue_top10)} h`,
    mur_bas: `${n(d.mur[0].tenue_bas10)} h`,
    actu_max: pct(actu, 2),
    ...(langues && Langues.chiffres(langues)),
  });
  paintStatus(fin);

  const specs = {
    cadence: () => S.cadence(d.cadence),
    regimes: () => S.regimes(d.regimes),
    proximite: () => S.proximite(d.proximite),
    corridors: () => S.corridors(d.corridors),
    production: () => S.production(d.production, d.origines),
    mix: () => S.mix(d.mix, d.serieux),
    vitesse: () => S.vitesse(d.vitesse),
    croissance: () => S.croissance(d.croissance),
    pouls: () => S.pouls(d.pouls, d.trous),
    mur: () => S.leMur(d.mur[0]),
    ...(langues && { permeabilite: () => Langues.permeabilite(langues) }),
    completude: () => Sante.completude(d.sante[0].completude),
    trousRecents: () => Sante.trousRecents(d.sante[0].trous),
    quota: () => Sante.quota(d.sante[0].quota, d.sante[0].quota_max),
  };

  for (const [key, build] of Object.entries(specs)) {
    const host = document.getElementById(MOUNTS[key]);
    if (!host) continue;
    // On remplace la carte entiere : le contenu est entierement derive des
    // donnees, il n'y a pas d'etat local a preserver hors bascule tableau.
    const fig = build();
    // Inserer d'abord, tracer ensuite : le conteneur doit avoir sa largeur.
    clear(host).appendChild(fig.node);
    fig.redraw({});
    figs[key] = fig;
  }

  const note = document.getElementById("trous-note");
  if (note) {
    const missing = d.trous.length;
    clear(note).appendChild(document.createTextNode(
      missing === 0
        ? "Aucune heure manquante sur toute la période : la collecte est complète."
        : `${n(missing)} heure${missing > 1 ? "s" : ""} sans passe sur `
          + `${n(meta.passes_attendues)} attendues, soit ${pct(meta.completude)} de complétude. `
          + `Les bandes en creux les marquent sur la courbe.`));
  }
}

function fail(err) {
  const live = document.getElementById("live");
  live.dataset.state = "down";
  document.getElementById("live-text").textContent = "données indisponibles";
  console.error(err);
  const main = document.getElementById("main");
  if (document.getElementById("loaderr")) return;
  main.prepend(el("div", { class: "col note note--warn", id: "loaderr" },
    el("p", { text: `Impossible de lire web/data/ — ${err.message}. `
      + `Lancez bin/export.sh, puis servez le dossier avec bin/serve.sh (les modules ES `
      + `ne se chargent pas depuis file://).` })));
}

async function refresh(first = false) {
  if (!first) Object.values(figs).forEach((f) => setLoading(f.node, true));
  try {
    const parts = await Promise.all(FILES.map(lire));
    render(Object.fromEntries(FILES.map((k, i) => [k, parts[i]])));
    lastPass = parts[0][0].fin;
  } catch (err) {
    fail(err);
  } finally {
    Object.values(figs).forEach((f) => setLoading(f.node, false));
  }
}

async function poll() {
  try {
    const meta = await load("meta");
    if (meta[0].fin !== lastPass) await refresh();
    else paintStatus(parseTs(meta[0].fin));
  } catch (err) {
    console.warn("veille:", err.message);
  }
}


installerTheme(document.getElementById("theme"));
refresh(true);
setInterval(poll, POLL_MS);
document.addEventListener("visibilitychange", () => { if (!document.hidden) poll(); });
