// Bascule de theme, partagee par les deux pages. Trois etats possibles cote
// systeme (clair, sombre, aucun) ; le choix explicite est stocke et gagne.

const CLE = "dyt-theme";

export function themeCourant() {
  return getComputedStyle(document.documentElement)
    .getPropertyValue("color-scheme").trim() === "dark" ? "dark" : "light";
}

export function installerTheme(btn) {
  const stocke = localStorage.getItem(CLE);
  if (stocke) document.documentElement.dataset.theme = stocke;
  if (!btn) return;

  const peindre = () => {
    const sombre = themeCourant() === "dark";
    btn.setAttribute("aria-label", sombre ? "Passer au thème clair" : "Passer au thème sombre");
    btn.textContent = sombre ? "Thème clair" : "Thème sombre";
  };

  btn.addEventListener("click", () => {
    const suivant = themeCourant() === "dark" ? "light" : "dark";
    document.documentElement.dataset.theme = suivant;
    localStorage.setItem(CLE, suivant);
    peindre();
    // Les couleurs SVG sont des var() et suivent seules ; les rampes calculees
    // en JS doivent etre reprojetees.
    window.dispatchEvent(new Event("themechange"));
  });
  peindre();
}
