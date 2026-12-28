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

# Journal de quota : quota_log <script> <unites> [note]
# Une ligne par passe dans data/quota/AAAA-MM-JJ.tsv : ts, script, unites, note.
# Le fichier est celui du jour de quota YouTube, qui commence a minuit heure du
# Pacifique et non a minuit UTC : c'est ce jour-la que plafonne l'API.
quota_file() {
  echo "${DYT_DATA:-$ROOT/data}/quota/$(TZ=America/Los_Angeles date +%F).tsv"
}
quota_log() {
  local f; f=$(quota_file)
  mkdir -p "$(dirname "$f")"
  printf '%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$1" "$2" "${3:-}" >> "$f"
}
