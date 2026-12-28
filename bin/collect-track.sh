#!/usr/bin/env bash
# Suivi 7 jours : statistiques de toute video vue au chart il y a moins de
# 7 jours, qu'elle y soit encore ou non -> data/track/<AAAAMMJJTHH>.ndjson
#
# 96 % des videos quittent tous les charts avant 7 jours (docs/ETAT.md, point
# 4) : sans ce suivi, leur trajectoire s'arrete a leur sortie et tout backtest
# ne verrait que les survivantes.
#
# Cadence selon l'age depuis la premiere observation au chart (toutes regions) :
# chaque heure avant 24 h, toutes les 3 h avant 72 h, toutes les 12 h avant
# 7 jours. « Du » se juge sur le dernier releve de suivi de la video, lu dans
# les fichiers de data/track/ : il reste juste meme si export.sh n'a pas encore
# ingere la passe precedente.
#
# QUOTA : videos.list = 1 unite par appel de 50 ids, sans --retry : un lot en
# echec est simplement du a la passe suivante, et chaque unite est comptee.
# Plafond par passe : TRACK_MAX_UNITS, defaut 120 = 3 000 u/j vises / 24 passes.
# Plafond par jour de quota : TRACK_MAX_UNITS_DAY, defaut 5 400 = 7 000 u/j
# (CLAUDE.md) - 1 008 (chart) - 497 (chaines, docs/ETAT.md) - marge ; il borne
# les relances manuelles et un TRACK_MAX_UNITS trop haut. Au-dela, les videos
# les plus jeunes passent d'abord ; les autres sont reportees.
set -uo pipefail
: "${YT_API_KEY:?YT_API_KEY manquante}"

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
cd "$ROOT"
. "$ROOT/bin/_common.sh"
DUCKDB=$(find_duckdb) || exit 1
DATA="${DYT_DATA:-$ROOT/data}"
TRACK="$DATA/track"
API="https://www.googleapis.com/youtube/v3/videos"
MAX_UNITS="${TRACK_MAX_UNITS:-120}"
[[ "$MAX_UNITS" =~ ^[0-9]+$ ]] && (( MAX_UNITS >= 1 && MAX_UNITS <= 300 )) \
  || { echo "TRACK_MAX_UNITS=$MAX_UNITS hors de [1, 300]" >&2; exit 1; }
mkdir -p "$TRACK"

exec 203>"$DATA/.track.lock"
flock -n 203 || { echo "suivi deja en cours"; exit 0; }

DAY_CAP="${TRACK_MAX_UNITS_DAY:-5400}"
[[ "$DAY_CAP" =~ ^[0-9]+$ ]] || { echo "TRACK_MAX_UNITS_DAY=$DAY_CAP invalide" >&2; exit 1; }
deja=$(awk -F'\t' '$2 == "collect-track" {s += $3} END {print s + 0}' "$(quota_file)" 2>/dev/null) \
  || deja=0
(( MAX_UNITS > DAY_CAP - deja )) && MAX_UNITS=$(( DAY_CAP - deja ))
if (( MAX_UNITS <= 0 )); then
  echo "plafond journalier atteint : $deja u deja consommees (TRACK_MAX_UNITS_DAY=$DAY_CAP)" >&2
  exit 0
fi

avail=$(df -Pk "$TRACK" | awk 'NR==2{print $4}')
(( avail < 512000 )) && { echo "disque < 500 Mo, abandon" >&2; exit 1; }

TS=$(date -u +%FT%TZ)
NOW="${TS/T/ }"; NOW="${NOW%Z}"

# Dernier releve de suivi par video. Une video suivie a moins de 7 jours : les
# fichiers des 8 derniers jours suffisent (gzip conserve le mtime).
mapfile -t FILES < <(find "$TRACK" -maxdepth 1 -name '*.ndjson*' -newermt '8 days ago' | sort)
if (( ${#FILES[@]} )); then
  LIST=$(printf "'%s'," "${FILES[@]}")
  # ignore_errors : un fichier abime (coupure pendant un gzip) ne doit pas
  # bloquer le suivi. Une ligne perdue rend seulement un id du plus tot.
  SUIVI="SELECT video_id id, max(ts) dernier FROM read_json([${LIST%,}],
           format = 'newline_delimited', ignore_errors = true,
           columns = {ts: 'TIMESTAMP', video_id: 'VARCHAR'})
         WHERE video_id IS NOT NULL GROUP BY 1"
else
  SUIVI="SELECT NULL::VARCHAR id, NULL::TIMESTAMP dernier WHERE false"
fi

# Liste des ids dus, les plus jeunes d'abord. Lecture seule, sous le verrou de
# export.sh (une ouverture pendant l'ingestion la ferait echouer).
SQL="
WITH p AS (SELECT id, min(ts) premiere FROM snap GROUP BY id
           HAVING min(ts) > TIMESTAMP '$NOW' - INTERVAL 7 DAY),
s AS ($SUIVI),
a AS (SELECT p.id, p.premiere, s.dernier,
             (epoch(TIMESTAMP '$NOW') - epoch(p.premiere)) / 3600.0 age_h
      FROM p LEFT JOIN s USING (id))
SELECT id FROM a
WHERE dernier IS NULL
   -- 15 min de tolerance : la gigue du timer ne doit pas sauter un releve.
   OR (epoch(TIMESTAMP '$NOW') - epoch(dernier)) / 60.0
      >= CASE WHEN age_h < 24 THEN 60 WHEN age_h < 72 THEN 180 ELSE 720 END - 15
ORDER BY premiere DESC, id;"
LOCK="${DYT_WEB:-$ROOT/web}/.export.lock"
out=$(flock -w 300 "$LOCK" "$DUCKDB" "$ROOT/data/yt.duckdb" -readonly -init /dev/null \
        -noheader -list -c "$SQL") \
  || { echo "lecture de la liste des ids KO" >&2; exit 1; }
DUS=(); [[ -n "$out" ]] && mapfile -t DUS <<<"$out"

N=${#DUS[@]}
SERVIS=("${DUS[@]:0:MAX_UNITS * 50}")
REPORTES=$(( N - ${#SERVIS[@]} ))
(( REPORTES > 0 )) && echo "plafond atteint : $REPORTES ids reportes (TRACK_MAX_UNITS=$MAX_UNITS)" >&2

# Ajout seul : une relance dans la meme heure ecrit un second fichier, jamais
# par-dessus le premier.
OUT="$TRACK/$(date -u -d "$NOW" +%Y%m%dT%H).ndjson"
[[ -e "$OUT" ]] && OUT="$TRACK/$(date -u -d "$NOW" +%Y%m%dT%H%M%S).ndjson"
TMP="$TRACK/.$(basename "$OUT" .ndjson).partial"
: > "$TMP"
UNITS=0; FAIL=0; SUITE=0

for ((i = 0; i < ${#SERVIS[@]}; i += 50)); do
  lot=("${SERVIS[@]:i:50}")
  UNITS=$((UNITS + 1))
  # Cle en en-tete, via une config lue sur stdin : jamais dans les arguments,
  # donc jamais visible dans ps.
  resp=$(printf 'header = "X-Goog-Api-Key: %s"\n' "$YT_API_KEY" \
    | curl -s --max-time 30 -K - -G "$API" \
        --data-urlencode "part=statistics" \
        --data-urlencode "id=$(IFS=,; echo "${lot[*]}")" \
        -w '\n%{http_code}')
  code=${resp##*$'\n'}; body=${resp%$'\n'*}
  if [[ "$code" != 200 ]]; then
    reason=$(jq -r '.error.errors[0].reason // .error.status // empty' <<<"$body" 2>/dev/null)
    echo "FAIL lot $((i / 50 + 1)) HTTP $code ${reason:-}" >&2
    FAIL=$((FAIL + 1)); SUITE=$((SUITE + 1))
    # 403 = quota epuise ou cle refusee : insister ne ferait que bruler du quota.
    [[ "$code" == 403 ]] && { echo "403 : lots suivants abandonnes" >&2; break; }
    # Reseau ou API en panne : inutile d'enchainer 120 delais d'expiration.
    (( SUITE >= 3 )) && { echo "3 echecs consecutifs : lots suivants abandonnes" >&2; break; }
    continue
  fi

  # Une ligne par id demande : "ok" s'il est dans la reponse, "absent" sinon
  # (supprimee, privee, bloquee). Compteur masque = null, pas 0.
  # Les ids passent en tableau JSON, jamais en arguments : un id YouTube peut
  # commencer par « - », et jq le prendrait pour une option (« -h... » lui fait
  # meme imprimer son aide sur stdout, avec un code de sortie 0).
  ids=$(printf '%s\n' "${lot[@]}" | jq -Rsc 'split("\n") | map(select(length > 0))')
  chunk=$(jq -c --arg ts "$TS" --argjson ids "$ids" '
    def n: if . == null then null else tonumber end;
    (.items // [] | map({key: .id, value: (.statistics // {})}) | from_entries) as $s
    | $ids[] as $id
    | $s[$id] as $st
    | if $st == null
      then {ts: $ts, video_id: $id, views: null, likes: null, comments: null, status: "absent"}
      else {ts: $ts, video_id: $id, views: ($st.viewCount | n), likes: ($st.likeCount | n),
            comments: ($st.commentCount | n), status: "ok"}
      end' <<<"$body")
  # Rien n'entre dans data/track/ sans etre verifie : exactement une ligne JSON
  # par id demande, chacune pour un id du lot.
  if [[ $? -eq 0 ]] && jq -se --argjson ids "$ids" \
       'length == ($ids | length) and (map(.video_id) | sort) == ($ids | sort)' \
       <<<"$chunk" >/dev/null 2>&1; then
    printf '%s\n' "$chunk" >> "$TMP"; SUITE=0
  else
    echo "FAIL lot $((i / 50 + 1)) reponse illisible" >&2; FAIL=$((FAIL + 1))
  fi
  sleep 0.2
done

lines=$(wc -l < "$TMP")
if (( lines > 0 )); then
  # fsync avant mv : meme lecon que collect.sh (incident 2026-12-03T20).
  sync "$TMP"
  mv -n "$TMP" "$OUT" && [[ ! -e "$TMP" ]] \
    || { echo "publication de $OUT impossible, donnees laissees dans $TMP" >&2; FAIL=$((FAIL + 1)); }
  # mtime au present : si export.sh a pose son repere pendant cette passe, le
  # fichier reste « plus recent » et sera ingere au passage suivant.
  touch "$OUT" 2>/dev/null
else
  rm -f "$TMP"
fi

find "$TRACK" -maxdepth 1 -name '*.ndjson' -mtime +2 -exec gzip -9 --synchronous {} +

quota_log collect-track "$UNITS" "dus=$N servis=$lines reportes=$REPORTES ko=$FAIL"
echo "OK $( (( lines > 0 )) && basename "$OUT" .ndjson || echo aucun-fichier)" \
     "dus=$N servis=$lines reportes=$REPORTES unites=$UNITS ${FAIL}KO"
(( FAIL > 0 )) && exit 1 || exit 0
