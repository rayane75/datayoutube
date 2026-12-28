#!/usr/bin/env bash
# Controle quotidien (yt-health.timer) : notifie si la collecte a eu des trous
# sur les dernieres 24 h, si yt-meta est en panne ou si le quota a depasse le
# plafond. Complete
# alert.sh, qui ne voit que le retard du dashboard au moment d'un echec.
set -uo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
cd "$ROOT"
. "$ROOT/bin/_common.sh"
. "$ROOT/bin/lib/quota.sh"
DATA="${DYT_DATA:-$ROOT/data}"
SEUIL_TROUS=2

# Fenetre : les 24 dernieres heures revolues. La passe de suivi de :20 est
# ingeree par l'export de l'heure suivante, donc deja la.
res=$(DUCKDB=$(find_duckdb) && flock -w 300 "${DYT_WEB:-$ROOT/web}/.export.lock" \
  "$DUCKDB" "$DATA/yt.duckdb" -readonly -init /dev/null -noheader -list -separator ' ' -c "
  WITH n AS (SELECT date_trunc('hour', make_timestamp(epoch_us(now()))) h1),
  c AS (SELECT region, sum(trou) t FROM passes, n
        WHERE heure >= h1 - INTERVAL 24 HOUR AND heure < h1 GROUP BY region)
  SELECT (SELECT max(t) FROM c)::INT,
         (SELECT count(*) FROM c WHERE t >= $SEUIL_TROUS),
         24 - (SELECT count(DISTINCT date_trunc('hour', ts)) FROM track, n
               WHERE ts >= h1 - INTERVAL 24 HOUR AND ts < h1);") \
  || { notifier "datayoutube : controle impossible" "lecture de yt.duckdb KO, voir journalctl --user -u yt-health"; exit 1; }
read -r chart regions suivi <<<"$res"
[[ "$res" =~ ^[0-9]+\ [0-9]+\ [0-9]+$ ]] \
  || { notifier "datayoutube : controle impossible" "reponse inattendue : $res"; exit 1; }

# Les deux derniers jours de quota : celui d'hier est complet, pas aujourd'hui.
quota=0
for j in "$(quota_jour)" "$(TZ=America/Los_Angeles date -d yesterday +%F)"; do
  u=$(quota_today "" "$j")
  (( u > quota )) && quota=$u
done

# Pays des chaines : yt-meta tourne chaque jour et trouve toujours des nouvelles.
meta=$(find "$DATA/ref" -name 'channels-*.ndjson' -mtime -3 2>/dev/null | wc -l)

msg=()
(( chart >= SEUIL_TROUS )) && msg+=("$chart passes de chart manquantes sur 24 h ($regions region(s))")
(( suivi >= SEUIL_TROUS )) && msg+=("$suivi passes de suivi manquantes sur 24 h")
(( meta == 0 )) && msg+=("aucun releve de chaines depuis 3 jours (yt-meta)")
(( quota > QUOTA_MAX )) && msg+=("quota a $quota u, plafond $QUOTA_MAX")

echo "chart=$chart suivi=$suivi quota=$quota releves_chaines_3j=$meta"
(( ${#msg[@]} == 0 )) && exit 0
notifier "datayoutube : collecte incomplete" "$(printf '%s. ' "${msg[@]}")"
