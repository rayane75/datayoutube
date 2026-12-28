# Quota et appels a l'API. A sourcer, pas a executer. Suppose ROOT defini.
#
# Journal : une ligne par passe dans data/quota/AAAA-MM-JJ.tsv
#   ts, script, unites, note
# Le fichier est celui du jour de quota YouTube, qui commence a minuit heure du
# Pacifique et non a minuit UTC : c'est ce jour-la que plafonne l'API.
#
# DYT_SOURCE (vide ici) nomme un second collecteur : il ecrit alors dans
# AAAA-MM-JJ-<source>.tsv, et quota_today additionne tous les fichiers du jour.

QUOTA_MAX=7000   # plafond interne (CLAUDE.md) ; l'API en accorde 10 000.
UNITS=0          # unites consommees par le script courant, tenu par yt_get.

quota_jour() { TZ=America/Los_Angeles date +%F; }

# quota_log <script> <unites> [note]
quota_log() {
  local dir="${DYT_DATA:-$ROOT/data}/quota"
  mkdir -p "$dir"
  printf '%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$1" "$2" "${3:-}" \
    >> "$dir/$(quota_jour)${DYT_SOURCE:+-$DYT_SOURCE}.tsv"
}

# quota_today [script] [jour] : total du jour de quota, tous scripts par defaut.
quota_today() {
  local f=("${DYT_DATA:-$ROOT/data}/quota/${2:-$(quota_jour)}"*.tsv)
  [[ -e "${f[0]}" ]] || { echo 0; return; }
  awk -F'\t' -v s="${1:-}" 's == "" || $2 == s {u += $3} END {print u + 0}' "${f[@]}"
}

# quota_reste : unites encore permises aujourd'hui (QUOTA_GUARD=0 : illimite).
quota_reste() {
  [[ "${QUOTA_GUARD:-1}" == 0 ]] && { echo 1000000; return; }
  echo $(( QUOTA_MAX - $(quota_today) ))
}

# quota_guard <script> <cout prevu> : refuse, et le journalise, si la passe
# ferait depasser QUOTA_MAX.
quota_guard() {
  local reste; reste=$(quota_reste)
  (( $2 <= reste )) && return 0
  echo "quota : $1 refuse, $2 u prevues pour $reste u restantes sur $QUOTA_MAX" >&2
  quota_log "$1" 0 "refus cout=$2 reste=$reste"
  return 1
}

# yt_get <url> [options curl] : un appel GET. Remplit YT_BODY et YT_HTTP, et
# ajoute a UNITS ce que l'appel a pu couter. Code 0 seulement si HTTP 200.
# A appeler directement, jamais dans $(...) : UNITS serait perdu.
# Avec --retry, ajouter -f : sinon les corps d'erreur s'accumulent dans YT_BODY.
# La cle passe en en-tete via une config lue sur stdin : jamais en argument,
# donc jamais visible dans ps.
yt_get() {
  local out rc retries
  out=$(printf 'header = "X-Goog-Api-Key: %s"\n' "$YT_API_KEY" \
    | curl -s -K - -w '\n%{http_code} %{num_retries}' -G "$@")
  rc=$?
  read -r YT_HTTP retries <<<"${out##*$'\n'}"
  YT_BODY=${out%$'\n'*}
  # 6 = nom non resolu, 7 = connexion refusee : la requete n'est jamais partie.
  # Sinon chaque tentative est comptee, meme en echec : une unite de trop vaut
  # mieux qu'une unite oubliee.
  [[ $rc == 6 || $rc == 7 ]] || UNITS=$(( UNITS + 1 + ${retries:-0} ))
  [[ $rc == 0 && "$YT_HTTP" == 200 ]]
}
