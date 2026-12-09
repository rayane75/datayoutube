#!/usr/bin/env bash
# Une passe : le chart mostPopular de chaque region -> data/raw/<slot>.ndjson
#
# QUOTA : videos.list coute 1 unite PAR APPEL, quel que soit le nombre de
# `part` demandes. Demander snippet seul ou six parts coute pareil. On demande
# donc tout ce qui est exploitable — le collecteur precedent jetait l'essentiel
# de ce que l'appel renvoyait deja.
set -uo pipefail
: "${YT_API_KEY:?YT_API_KEY manquante}"

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
RAW="${DYT_DATA:-$ROOT/data}/raw"
mkdir -p "$RAW"

mapfile -t REGIONS < <(grep -Ev '^\s*(#|$)' "$ROOT/etc/regions.txt")
(( ${#REGIONS[@]} == 0 )) && { echo "regions.txt vide" >&2; exit 1; }
REGIONS_JSON=$(printf '%s\n' "${REGIONS[@]}" | jq -Rsc 'split("\n")|map(select(length>0))')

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
  body=$(curl -sf --max-time 30 --retry 2 --retry-delay 3 -G \
    "https://www.googleapis.com/youtube/v3/videos" \
    --data-urlencode "part=snippet,statistics,contentDetails,status,topicDetails,liveStreamingDetails" \
    --data-urlencode "chart=mostPopular" \
    --data-urlencode "regionCode=$R" \
    --data-urlencode "maxResults=50" \
    --data-urlencode "key=$YT_API_KEY") \
    || { echo "FAIL $R" >&2; FAIL=$((FAIL+1)); continue; }

  n=$(jq '.items|length' <<<"$body")
  (( n < 45 )) && echo "WARN $R n=$n" >&2

  jq -c --arg r "$R" --arg ts "$TS" --argjson regions "$REGIONS_JSON" '
    # ISO 8601 -> secondes. "P0D" (direct en cours) ne matche pas : null.
    def dur:
      (capture("^PT(?:(?<h>[0-9]+)H)?(?:(?<m>[0-9]+)M)?(?:(?<s>[0-9]+)S)?$")
       | ((.h // "0"|tonumber)*3600 + (.m // "0"|tonumber)*60 + (.s // "0"|tonumber)))
      // null;
    # https://en.wikipedia.org/wiki/Action_game -> "Action_game"
    def slugs: [ .[]? | sub("^.*/"; "") ] | unique;

    .items | to_entries[] | .value as $v | {
      ts: $ts, region: $r, rank: (.key+1),
      id: $v.id,
      title: $v.snippet.title,
      channel_id: $v.snippet.channelId,
      channel: $v.snippet.channelTitle,
      cat: $v.snippet.categoryId,
      published: $v.snippet.publishedAt,
      views:    ($v.statistics.viewCount    // "0"|tonumber),
      likes:    ($v.statistics.likeCount    // "0"|tonumber),
      comments: ($v.statistics.commentCount // "0"|tonumber),

      # --- format ---------------------------------------------------------
      duration_s: ($v.contentDetails.duration | dur),
      definition: $v.contentDetails.definition,
      caption:    ($v.contentDetails.caption == "true"),
      licensed:   ($v.contentDetails.licensedContent // false),

      # --- langue et sujet ------------------------------------------------
      lang: ($v.snippet.defaultAudioLanguage // $v.snippet.defaultLanguage),
      topics: ($v.topicDetails.topicCategories | slugs),
      tags: ($v.snippet.tags // [] | .[0:12]),

      # --- statut ---------------------------------------------------------
      license:  $v.status.license,
      for_kids: ($v.status.madeForKids // false),

      # --- direct / premiere ----------------------------------------------
      was_live:   ($v | has("liveStreamingDetails")),
      live_start: $v.liveStreamingDetails.actualStartTime,
      live_end:   $v.liveStreamingDetails.actualEndTime,

      # --- restriction geographique ---------------------------------------
      # La liste "allowed" fait souvent 1,5 Ko : on ne garde que ce qui sert,
      # a savoir les pays DE NOTRE LISTE ou la video est injouable. Cela seul
      # permet de distinguer « absente du chart » de « bloquee ici ».
      rr_mode: (if   $v.contentDetails.regionRestriction.blocked then "blocked"
                elif $v.contentDetails.regionRestriction.allowed then "allowed"
                else null end),
      rr_blocked_here: (
        ($v.contentDetails.regionRestriction) as $rr
        | if   $rr.blocked then [ $regions[] | select(. as $x | $rr.blocked | index($x)) ]
          elif $rr.allowed then [ $regions[] | select(. as $x | $rr.allowed | index($x) | not) ]
          else [] end)
    }' <<<"$body" >> "$TMP"
  sleep 0.2
done

MIN=$(( ${#REGIONS[@]} * 25 ))
lines=$(wc -l < "$TMP")
if (( lines < MIN )); then
  echo "passe trop maigre ($lines < $MIN), non publiee" >&2
  rm -f "$TMP"; exit 1
fi
# fsync avant mv : sans lui, une coupure de courant laisse un fichier
# rempli d'octets nuls (incident 2026-12-03T20).
sync "$TMP"
mv -f "$TMP" "$OUT"

# Compression a 2 jours et non 30 : a 44 regions le brut fait ~35 Mo/jour,
# le gzip ~7 Mo. Les deux derniers jours restent en clair pour l'iteration ;
# DuckDB lit le .gz de maniere transparente via le glob *.ndjson*.
find "$RAW" -name '*.ndjson' -mtime +2 -exec gzip -9 --synchronous {} +
# --synchronous : sinon une coupure laisse un .gz de 0 octet ET l'original
# deja supprime (incident 2026-11-30T19/T20).
echo "OK $SLOT ${lines}l ${FAIL}KO"
(( FAIL > 0 )) && exit 1 || exit 0
