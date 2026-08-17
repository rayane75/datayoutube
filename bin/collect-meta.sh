#!/usr/bin/env bash
# Donnees de reference, a cadence lente : chaines, categories officielles,
# regions disponibles. Rien ici ne bouge d'heure en heure.
#
# QUOTA : channels.list = 1 unite pour 50 chaines. videoCategories.list et
# i18nRegions.list = 1 unite chacun. Une passe complete coute ~40 unites.
set -uo pipefail
: "${YT_API_KEY:?YT_API_KEY manquante}"

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
cd "$ROOT"
DATA="${DYT_DATA:-$ROOT/data}"
REF="$DATA/ref"
mkdir -p "$REF"
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/_common.sh"
DUCKDB=$(find_duckdb) || exit 1

exec 202>"$DATA/.meta.lock"
flock -n 202 || { echo "collect-meta deja en cours"; exit 0; }

API="https://www.googleapis.com/youtube/v3"
JOUR=$(date -u +%F)
TS=$(date -u +%FT%TZ)
FAIL=0

# ── 1. Chaines vues dans les charts ────────────────────────────────────────
# subscriberCount et country ne figurent pas dans videos.list : c'est le seul
# endroit ou l'on apprend d'ou emet une chaine.
TMP_CH="$REF/.channels.partial"; : > "$TMP_CH"
mapfile -t IDS < <("$DUCKDB" "$DATA/yt.duckdb" -noheader -list -c "
  SELECT DISTINCT channel_id FROM read_json_auto('$DATA/raw/*.ndjson*', union_by_name = true)
  WHERE channel_id IS NOT NULL ORDER BY channel_id;" 2>/dev/null)

echo "chaines a rafraichir : ${#IDS[@]}"
for ((i = 0; i < ${#IDS[@]}; i += 50)); do
  lot=$(IFS=,; echo "${IDS[*]:i:50}")
  body=$(curl -sf --max-time 30 --retry 2 --retry-delay 3 -G "$API/channels" \
    --data-urlencode "part=snippet,statistics,topicDetails" \
    --data-urlencode "id=$lot" --data-urlencode "maxResults=50" \
    --data-urlencode "key=$YT_API_KEY") \
    || { echo "FAIL lot $i" >&2; FAIL=$((FAIL+1)); continue; }

  jq -c --arg ts "$TS" '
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
    }' <<<"$body" >> "$TMP_CH"
  sleep 0.15
done

n_ch=$(wc -l < "$TMP_CH")
if (( n_ch > 0 )); then
  mv -f "$TMP_CH" "$REF/channels-$JOUR.ndjson"
else
  rm -f "$TMP_CH"; echo "aucune chaine recuperee" >&2; FAIL=$((FAIL+1))
fi

# ── 2. Categories officielles, libellees par pays ──────────────────────────
# La table codee en dur du projet en comptait 15 ; l'API en expose 31, avec
# les libelles localises et le drapeau `assignable`.
TMP_CAT="$REF/.categories.partial"; : > "$TMP_CAT"
while read -r R; do
  [[ -z "$R" || "$R" == \#* ]] && continue
  body=$(curl -sf --max-time 20 --retry 1 -G "$API/videoCategories" \
    --data-urlencode "part=snippet" --data-urlencode "regionCode=$R" \
    --data-urlencode "hl=fr" --data-urlencode "key=$YT_API_KEY") || continue
  jq -c --arg r "$R" '.items[]? | {
      region: $r, cat: .id, nom: .snippet.title,
      assignable: .snippet.assignable
    }' <<<"$body" >> "$TMP_CAT"
  sleep 0.1
done < "$ROOT/etc/regions.txt"
(( $(wc -l < "$TMP_CAT") > 0 )) && mv -f "$TMP_CAT" "$REF/categories.ndjson" || rm -f "$TMP_CAT"

# ── 3. Regions ou mostPopular existe ───────────────────────────────────────
body=$(curl -sf --max-time 20 -G "$API/i18nRegions" \
  --data-urlencode "part=snippet" --data-urlencode "hl=fr" \
  --data-urlencode "key=$YT_API_KEY") \
  && jq -c '.items[]? | {code: .snippet.gl, nom: .snippet.name}' <<<"$body" \
     > "$REF/regions-disponibles.ndjson"

echo "meta OK : ${n_ch} chaines, $(wc -l < "$REF/categories.ndjson" 2>/dev/null || echo 0) categories, \
$(wc -l < "$REF/regions-disponibles.ndjson" 2>/dev/null || echo 0) regions, ${FAIL}KO"
(( FAIL > 0 )) && exit 1 || exit 0
