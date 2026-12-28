#!/usr/bin/env bash
# Donnees de reference, a cadence lente : chaines, categories officielles,
# regions disponibles. Rien ici ne bouge d'heure en heure.
#
# QUOTA : channels.list = 1 unite pour 50 chaines. Une passe ne releve que les
# chaines jamais demandees (~136 par jour) et, parmi celles vues au chart depuis
# 30 jours, les ROTATION dont le releve est le plus vieux et a plus de 30 jours.
# Soit ~10 unites par jour. Categories et regions : 43 unites, une fois par mois.
set -uo pipefail
: "${YT_API_KEY:?YT_API_KEY manquante}"

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
cd "$ROOT"
DATA="${DYT_DATA:-$ROOT/data}"
REF="$DATA/ref"
mkdir -p "$REF"
. "$ROOT/bin/_common.sh"
. "$ROOT/bin/lib/quota.sh"
DUCKDB=$(find_duckdb) || exit 1

exec 202>"$DATA/.meta.lock"
flock -n 202 || { echo "collect-meta deja en cours"; exit 0; }

API="https://www.googleapis.com/youtube/v3"
TS=$(date -u +%FT%TZ)
FAIL=0; SUITE=0; ABANDON=0
ROTATION=500

# Ajout seul : une seconde passe le meme jour ecrit un second fichier.
SUFFIXE="${TS:0:10}"
[[ -e "$REF/channels-$SUFFIXE.ndjson" || -e "$REF/absentes-$SUFFIXE.ndjson" ]] \
  && SUFFIXE="$(date -u -d "$TS" +%FT%H%M%S)"

# ── 1. Chaines vues dans les charts ────────────────────────────────────────
# subscriberCount et country ne figurent pas dans videos.list : c'est le seul
# endroit ou l'on apprend d'ou emet une chaine.
# Une chaine demandee mais absente de la reponse (supprimee, fermee) est notee
# dans absentes-*.ndjson : sans cela elle serait redemandee chaque jour. Fichier
# a part, pour ne pas masquer dans la vue ch le pays connu auparavant.
TMP_CH="$REF/.channels-$SUFFIXE.partial"; : > "$TMP_CH"
TMP_ABS="$REF/.absentes-$SUFFIXE.partial"; : > "$TMP_ABS"

mapfile -t RELEVES < <(find "$REF" -maxdepth 1 \( -name 'channels-*.ndjson' -o -name 'absentes-*.ndjson' \) | sort)
if (( ${#RELEVES[@]} )); then
  LISTE=$(printf "'%s'," "${RELEVES[@]}")
  VUES="SELECT channel_id, max(ts) releve FROM read_json([${LISTE%,}], format = 'newline_delimited',
          ignore_errors = true, columns = {ts: 'TIMESTAMP', channel_id: 'VARCHAR'})
        WHERE channel_id IS NOT NULL GROUP BY 1"
else
  VUES="SELECT NULL::VARCHAR channel_id, NULL::TIMESTAMP releve WHERE false"
fi
# Lecture seule, sous le verrou de export.sh.
out=$(flock -w 300 "${DYT_WEB:-$ROOT/web}/.export.lock" \
  "$DUCKDB" "$DATA/yt.duckdb" -readonly -init /dev/null -noheader -list -c "
  WITH c AS (SELECT channel_id, max(ts) vue FROM snap WHERE channel_id IS NOT NULL GROUP BY 1),
  v AS ($VUES),
  a AS (SELECT c.*, v.releve FROM c LEFT JOIN v USING (channel_id)),
  vieilles AS (SELECT channel_id FROM a
               WHERE vue > TIMESTAMP '${TS%Z}' - INTERVAL 30 DAY
                 AND releve < TIMESTAMP '${TS%Z}' - INTERVAL 30 DAY
               ORDER BY releve, channel_id LIMIT $ROTATION)
  SELECT channel_id FROM (
    SELECT channel_id, 0 ordre, vue FROM a WHERE releve IS NULL
    UNION ALL SELECT channel_id, 1, NULL FROM vieilles)
  ORDER BY ordre, vue DESC, channel_id;") \
  || { echo "lecture de la liste des chaines KO" >&2; exit 1; }
IDS=(); [[ -n "$out" ]] && mapfile -t IDS <<<"$out"

# Categories et regions : seulement si le releve a plus de 30 jours.
REFERENCES=1
[[ -n "$(find "$REF/categories.ndjson" -mtime -30 2>/dev/null)" \
   && -n "$(find "$REF/regions-disponibles.ndjson" -mtime -30 2>/dev/null)" ]] && REFERENCES=0

COUT=$(( (${#IDS[@]} + 49) / 50 + REFERENCES * ($(grep -Evc '^\s*(#|$)' etc/regions.txt) + 1) ))
echo "chaines a rafraichir : ${#IDS[@]}, cout prevu $COUT u"
quota_guard collect-meta "$COUT" || exit 1
trap 'quota_log collect-meta "$UNITS" "chaines=${#IDS[@]} references=$REFERENCES ko=$FAIL"' EXIT
for ((i = 0; i < ${#IDS[@]}; i += 50)); do
  lot=$(IFS=,; echo "${IDS[*]:i:50}")
  yt_get "$API/channels" -f --max-time 30 --retry 2 --retry-delay 3 \
    --data-urlencode "part=snippet,statistics,topicDetails" \
    --data-urlencode "id=$lot" --data-urlencode "maxResults=50" \
    || { echo "FAIL lot $((i / 50 + 1)) HTTP $YT_HTTP" >&2; FAIL=$((FAIL+1)); SUITE=$((SUITE+1))
         # Quota epuise, cle refusee ou panne : la suite attendra demain.
         [[ "$YT_HTTP" == 403 ]] || (( SUITE >= 3 )) && { ABANDON=1; break; }
         continue; }

  # Rien n'est ecrit avant que les deux listes soient completes : une ligne
  # tronquee dans channels-*.ndjson bloquerait l'export. pageInfo : present dans
  # toute vraie reponse, meme vide ; sans lui, rien ne prouve une absence.
  lignes=$(jq -c --arg ts "$TS" '
    def slugs: [ .[]? | sub("^.*/"; "") ] | unique;
    .items[]? | {
      ts: $ts,
      channel_id: .id,
      channel: .snippet.title,
      pays: .snippet.country,
      creee: .snippet.publishedAt,
      abonnes: (if .statistics.hiddenSubscriberCount then null
                else (.statistics.subscriberCount // "0"|tonumber) end),
      abonnes_caches: (.statistics.hiddenSubscriberCount // false),
      vues_chaine: (.statistics.viewCount  // "0"|tonumber),
      n_videos:    (.statistics.videoCount // "0"|tonumber),
      topics: (.topicDetails.topicCategories | slugs)
    }' <<<"$YT_BODY") \
    && absentes=$(jq -c --arg ts "$TS" --arg lot "$lot" '
      if .pageInfo then ($lot | split(",")) - [.items[]?.id] | .[] | {ts: $ts, channel_id: .}
      else error("pageInfo manquant") end' <<<"$YT_BODY") \
    || { echo "FAIL lot $((i / 50 + 1)) reponse illisible" >&2; FAIL=$((FAIL+1)); SUITE=$((SUITE+1))
         (( SUITE >= 3 )) && { ABANDON=1; break; }
         continue; }
  SUITE=0
  [[ -n "$lignes" ]] && printf '%s\n' "$lignes" >> "$TMP_CH"
  [[ -n "$absentes" ]] && printf '%s\n' "$absentes" >> "$TMP_ABS"
  sleep 0.15
done

# publier <partiel> <definitif> : rien si vide, jamais par-dessus un fichier.
publier() {
  [[ -s "$1" ]] || { rm -f "$1"; return 0; }
  sync "$1"; mv -n "$1" "$2"
  [[ ! -e "$1" ]] || { echo "publication de $2 impossible, donnees laissees dans $1" >&2; FAIL=$((FAIL+1)); }
}
n_ch=$(wc -l < "$TMP_CH"); n_abs=$(wc -l < "$TMP_ABS")
publier "$TMP_CH" "$REF/channels-$SUFFIXE.ndjson"
publier "$TMP_ABS" "$REF/absentes-$SUFFIXE.ndjson"
(( ${#IDS[@]} > 0 && n_ch + n_abs == 0 )) && { echo "aucune chaine recuperee" >&2; FAIL=$((FAIL+1)); }
echo "chaines OK : $n_ch relevees, $n_abs absentes, ${FAIL}KO"
(( ABANDON )) && { echo "passe abandonnee, la suite attendra demain" >&2; exit 1; }
(( REFERENCES )) || { (( FAIL > 0 )) && exit 1 || exit 0; }

# ── 2. Categories officielles, libellees par pays ──────────────────────────
# La table codee en dur du projet en comptait 15 ; l'API en expose 31, avec
# les libelles localises et le drapeau `assignable`.
# Remplace le releve precedent seulement si TOUTES les regions ont repondu : il
# ne sera pas refait avant 30 jours. Un echec le laisse perime, donc a refaire.
TMP_CAT="$REF/.categories.partial"; : > "$TMP_CAT"
KO_CAT=0
while read -r R; do
  [[ -z "$R" || "$R" == \#* ]] && continue
  yt_get "$API/videoCategories" -f --max-time 20 --retry 1 \
    --data-urlencode "part=snippet" --data-urlencode "regionCode=$R" \
    --data-urlencode "hl=fr" \
    || { echo "FAIL categories $R HTTP $YT_HTTP" >&2; KO_CAT=$((KO_CAT+1))
         [[ "$YT_HTTP" == 403 ]] || (( KO_CAT >= 3 )) && break
         continue; }
  jq -c --arg r "$R" '.items[]? | {
      region: $r, cat: .id, nom: .snippet.title,
      assignable: .snippet.assignable
    }' <<<"$YT_BODY" >> "$TMP_CAT" || KO_CAT=$((KO_CAT+1))
  sleep 0.1
done < "$ROOT/etc/regions.txt"
if (( KO_CAT == 0 )) && [[ -s "$TMP_CAT" ]]; then mv -f "$TMP_CAT" "$REF/categories.ndjson"
else rm -f "$TMP_CAT"; FAIL=$((FAIL + 1)); echo "categories incompletes, releve precedent garde" >&2; fi

# ── 3. Regions ou mostPopular existe ───────────────────────────────────────
TMP_REG="$REF/.regions.partial"
yt_get "$API/i18nRegions" -f --max-time 20 \
  --data-urlencode "part=snippet" --data-urlencode "hl=fr" \
  && jq -c '.items[]? | {code: .snippet.gl, nom: .snippet.name}' <<<"$YT_BODY" \
     > "$TMP_REG" && [[ -s "$TMP_REG" ]] && mv -f "$TMP_REG" "$REF/regions-disponibles.ndjson" \
  || { rm -f "$TMP_REG"; FAIL=$((FAIL + 1)); echo "liste des regions KO, releve precedent garde" >&2; }

echo "meta OK : ${n_ch} chaines, $(wc -l < "$REF/categories.ndjson" 2>/dev/null || echo 0) categories, \
$(wc -l < "$REF/regions-disponibles.ndjson" 2>/dev/null || echo 0) regions, ${FAIL}KO"
(( FAIL > 0 )) && exit 1 || exit 0
