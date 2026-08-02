#!/usr/bin/env bash
set -uo pipefail
: "${YT_API_KEY:?YT_API_KEY manquante}"

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
RAW="${DYT_DATA:-$ROOT/data}/raw"
mkdir -p "$RAW"

mapfile -t REGIONS < <(grep -Ev '^\s*(#|$)' "$ROOT/etc/regions.txt")
(( ${#REGIONS[@]} == 0 )) && { echo "regions.txt vide" >&2; exit 1; }

exec 200>"$RAW/../.lock"
flock -n 200 || { echo "passe deja en cours"; exit 0; }

avail=$(df -Pk "$RAW" | awk 'NR==2{print $4}')
(( avail < 512000 )) && { echo "disque < 500 Mo, abandon" >&2; exit 1; }

TS=$(date -u +%FT%TZ)
SLOT=$(date -u +%FT%H)
TMP="$RAW/.$SLOT.partial"; OUT="$RAW/$SLOT.ndjson"
: > "$TMP"
FAIL=0

for R in "${REGIONS[@]}"; do
  body=$(curl -sf --max-time 20 --retry 2 --retry-delay 3 -G \
    "https://www.googleapis.com/youtube/v3/videos" \
    --data-urlencode "part=snippet,statistics" \
    --data-urlencode "chart=mostPopular" \
    --data-urlencode "regionCode=$R" \
    --data-urlencode "maxResults=50" \
    --data-urlencode "key=$YT_API_KEY") \
    || { echo "FAIL $R" >&2; FAIL=$((FAIL+1)); continue; }

  n=$(jq '.items|length' <<<"$body")
  (( n < 45 )) && echo "WARN $R n=$n" >&2

  jq -c --arg r "$R" --arg ts "$TS" '
    .items | to_entries[] | {
      ts:$ts, region:$r, rank:(.key+1),
      id:.value.id,
      title:.value.snippet.title,
      channel_id:.value.snippet.channelId,
      channel:.value.snippet.channelTitle,
      cat:.value.snippet.categoryId,
      published:.value.snippet.publishedAt,
      views:(.value.statistics.viewCount      // "0"|tonumber),
      likes:(.value.statistics.likeCount      // "0"|tonumber),
      comments:(.value.statistics.commentCount // "0"|tonumber)
    }' <<<"$body" >> "$TMP"
  sleep 0.2
done

MIN=$(( ${#REGIONS[@]} * 25 ))
lines=$(wc -l < "$TMP")
if (( lines < MIN )); then
  echo "passe trop maigre ($lines < $MIN), non publiee" >&2
  rm -f "$TMP"; exit 1
fi
mv -f "$TMP" "$OUT"

find "$RAW" -name '*.ndjson' -mtime +30 -exec gzip -9 {} + 2>/dev/null
echo "OK $SLOT ${lines}l ${FAIL}KO"
(( FAIL > 0 )) && exit 1 || exit 0
