# Fonctions partagees. A sourcer, pas a executer.

# Resolution de duckdb.
#
# Un service systemd --user n'herite PAS du PATH interactif : ~/bin en est
# typiquement absent. Un script qui appelle « duckdb » nu marche donc au
# clavier et echoue silencieusement sous le timer. On resout explicitement.
find_duckdb() {
  if [[ -n "${DUCKDB:-}" ]]; then
    command -v "$DUCKDB" 2>/dev/null && return 0
    echo "DUCKDB=$DUCKDB n'est pas executable" >&2
    return 1
  fi
  local c
  for c in duckdb "$HOME/bin/duckdb" "$HOME/.local/bin/duckdb" \
           /usr/local/bin/duckdb /usr/bin/duckdb /opt/duckdb/duckdb; do
    command -v "$c" 2>/dev/null && return 0
  done
  echo "duckdb introuvable. PATH=$PATH" >&2
  echo "Definissez DUCKDB=/chemin/vers/duckdb, ou ajoutez-le au PATH." >&2
  return 1
}

# notifier <titre> <corps> : notification bureau, et la meme chose sur stderr.
notifier() {
  echo "$1 — $2" >&2
  # ponytail: notification bureau GNOME. Sur un serveur sans session graphique,
  # remplacer par un curl vers ntfy ou un mail.
  busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications \
    org.freedesktop.Notifications Notify susssasa{sv}i \
    "datayoutube" 0 dialog-warning "$1" "$2" 0 1 urgency y 2 0 >/dev/null
}

# verrou_export : prend le verrou de export.sh pour un script qui ecrit dans
# yt.duckdb. Sans effet si export.sh, qui l'a deja, est l'appelant.
verrou_export() {
  [[ -n "${DYT_VERROU:-}" ]] && return 0
  exec 201>"${DYT_WEB:-$ROOT/web}/.export.lock"
  flock -w 300 201 || { echo "base occupee depuis 5 min (web/.export.lock)" >&2; return 1; }
}
