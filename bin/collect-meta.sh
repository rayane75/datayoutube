#!/usr/bin/env bash
# Donnees de reference, a cadence lente : chaines, categories officielles,
# regions disponibles. Rien ici ne bouge d'heure en heure.
#
# QUOTA : channels.list = 1 unite pour 50 chaines. videoCategories.list et
# i18nRegions.list = 1 unite chacun. Une passe complete coute (chaines / 50) +
# regions + 1, soit ~595 unites fin 2026, et ~5 de plus chaque jour.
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
JOUR=$(date -u +%F)
TS=$(date -u +%FT%TZ)
FAIL=0

# ── 1. Chaines vues dans les charts ────────────────────────────────────────
# subscriberCount et country ne figurent pas dans videos.list : c'est le seul
# endroit ou l'on apprend d'ou emet une chaine.
TMP_CH="$REF/.channels.partial"; : > "$TMP_CH"
# Lecture seule, sous le verrou de export.sh.
out=$(flock -w 300 "${DYT_WEB:-$ROOT/web}/.export.lock" \
  "$DUCKDB" "$DATA/yt.duckdb" -readonly -init /dev/null -noheader -list -c "
  SELECT DISTINCT channel_id FROM snap WHERE channel_id IS NOT NULL ORDER BY channel_id;") \
  || { echo "lecture de la liste des chaines KO" >&2; exit 1; }
IDS=(); [[ -n "$out" ]] && mapfile -t IDS <<<"$out"

COUT=$(( (${#IDS[@]} + 49) / 50 + $(grep -Evc '^\s*(#|$)' etc/regions.txt) + 1 ))
echo "chaines a rafraichir : ${#IDS[@]}, cout prevu $COUT u"
quota_guard collect-meta "$COUT" || exit 1
trap 'quota_log collect-meta "$UNITS" "chaines=${#IDS[@]} ko=$FAIL"' EXIT
for ((i = 0; i < ${#IDS[@]}; i += 50)); do
  lot=$(IFS=,; echo "${IDS[*]:i:50}")
  yt_get "$API/channels" -f --max-time 30 --retry 2 --retry-delay 3 \
    --data-urlencode "part=snippet,statistics,topicDetails" \
    --data-urlencode "id=$lot" --data-urlencode "maxResults=50" \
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
    }' <<<"$YT_BODY" >> "$TMP_CH"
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
  yt_get "$API/videoCategories" -f --max-time 20 --retry 1 \
    --data-urlencode "part=snippet" --data-urlencode "regionCode=$R" \
    --data-urlencode "hl=fr" || continue
  jq -c --arg r "$R" '.items[]? | {
      region: $r, cat: .id, nom: .snippet.title,
      assignable: .snippet.assignable
    }' <<<"$YT_BODY" >> "$TMP_CAT"
  sleep 0.1
done < "$ROOT/etc/regions.txt"
(( $(wc -l < "$TMP_CAT") > 0 )) && mv -f "$TMP_CAT" "$REF/categories.ndjson" || rm -f "$TMP_CAT"

# ── 3. Regions ou mostPopular existe ───────────────────────────────────────
yt_get "$API/i18nRegions" -f --max-time 20 \
  --data-urlencode "part=snippet" --data-urlencode "hl=fr" \
  && jq -c '.items[]? | {code: .snippet.gl, nom: .snippet.name}' <<<"$YT_BODY" \
     > "$REF/regions-disponibles.ndjson"

echo "meta OK : ${n_ch} chaines, $(wc -l < "$REF/categories.ndjson" 2>/dev/null || echo 0) categories, \
$(wc -l < "$REF/regions-disponibles.ndjson" 2>/dev/null || echo 0) regions, ${FAIL}KO"
(( FAIL > 0 )) && exit 1 || exit 0
