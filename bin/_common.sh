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
