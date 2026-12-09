#!/usr/bin/env bash
# Lance par systemd (OnFailure= de yt-collect.service) apres un echec.
# N'alerte que si le dashboard a reellement du retard : une passe ratee isolee
# (reseau absent une heure, reveil de veille) ne merite pas une notification.
# Le critere est `fin` de meta.json, le meme que le voyant du dashboard : il
# vieillit aussi bien quand la collecte casse que quand l'export casse.
set -uo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
META="${DYT_WEB:-$ROOT/web}/data/meta.json"
SEUIL_H=3

fin=$(jq -r '.[0].fin // empty' "$META" 2>/dev/null)
fin_s=0
[[ -n "$fin" ]] && fin_s=$(date -d "$fin UTC" +%s 2>/dev/null || echo 0)
age_h=$(( ($(date +%s) - fin_s) / 3600 ))
(( age_h < SEUIL_H )) && exit 0

# Derniere ligne utile du script, sans le bruit de systemd.
cause=$(journalctl --user -u yt-collect -n 30 -o cat 2>/dev/null \
  | grep -vE '^(yt-collect\.service|Starting|Started|Finished|Failed to start)' | tail -n 1)
if (( fin_s == 0 )); then titre="yt-collect : meta.json illisible"
else titre="yt-collect : dashboard en retard de ${age_h} h"; fi
corps="${cause:-voir journalctl --user -u yt-collect}"

echo "$titre — $corps" >&2
# ponytail: notification bureau GNOME. Sur un serveur sans session graphique,
# remplacer par un curl vers ntfy ou un mail.
busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications \
  org.freedesktop.Notifications Notify susssasa{sv}i \
  "yt-collect" 0 dialog-warning "$titre" "$corps" 0 1 urgency y 2 0 >/dev/null
