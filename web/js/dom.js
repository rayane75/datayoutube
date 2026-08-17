// Fabriques d'elements. Le texte passe toujours par textContent : les libelles
// viennent de l'API YouTube, ce sont des donnees non fiables.

const SVG_NS = "http://www.w3.org/2000/svg";

function apply(node, attrs) {
  for (const [k, v] of Object.entries(attrs)) {
    if (v === null || v === undefined || v === false) continue;
    if (k === "text") node.textContent = String(v);
    else if (k === "class") node.setAttribute("class", v);
    else if (k === "dataset") for (const [dk, dv] of Object.entries(v)) node.dataset[dk] = dv;
    else if (k === "style") node.setAttribute("style", v);
    else if (k.startsWith("on")) node.addEventListener(k.slice(2).toLowerCase(), v);
    else node.setAttribute(k, String(v));
  }
}

function append(node, kids) {
  for (const kid of kids.flat(Infinity)) {
    if (kid === null || kid === undefined || kid === false) continue;
    node.appendChild(typeof kid === "string" ? document.createTextNode(kid) : kid);
  }
}

export function el(tag, attrs = {}, ...kids) {
  const node = document.createElement(tag);
  apply(node, attrs);
  append(node, kids);
  return node;
}

export function svg(tag, attrs = {}, ...kids) {
  const node = document.createElementNS(SVG_NS, tag);
  apply(node, attrs);
  append(node, kids);
  return node;
}

export function clear(node) {
  while (node.firstChild) node.removeChild(node.firstChild);
  return node;
}

/**
 * Rend une fois puis a chaque redimensionnement utile du conteneur.
 * Le rendu est repousse hors du callback de l'observateur : le modifier depuis
 * l'interieur relance une observation et le navigateur signale une boucle.
 */
export function responsive(host, render) {
  let last = 0;
  let planifie = false;

  const dessiner = () => {
    planifie = false;
    const w = Math.round(host.clientWidth);
    if (w < 200 || Math.abs(w - last) < 12) return;
    last = w;
    clear(host).appendChild(render(w));
  };

  // Premier trace synchrone : le conteneur vient d'entrer dans le document et
  // doit etre peint tout de suite. Les redimensionnements suivants sont
  // repousses d'une frame pour ne pas muter depuis le callback.
  const planifier = () => {
    if (last === 0) { dessiner(); return; }
    if (planifie) return;
    planifie = true;
    requestAnimationFrame(dessiner);
  };

  new ResizeObserver(planifier).observe(host);
  dessiner();
  return () => { last = 0; dessiner(); };
}
