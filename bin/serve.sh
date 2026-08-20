#!/usr/bin/env bash
# Sert web/ en local. Les modules ES ne se chargent pas depuis file://.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
PORT="${1:-8099}"
URL="http://127.0.0.1:$PORT"

# Le port est-il deja pris ? On le dit avant d'annoncer l'URL, sinon on affiche
# une adresse qui marche puis on plante avec une trace Python illisible.
if python3 -c "import socket,sys; sys.exit(0 if socket.socket().connect_ex(('127.0.0.1',$PORT))==0 else 1)"; then
  if curl -sf -o /dev/null "$URL/data/meta.json"; then
    echo "deja lance : $URL"
    exit 0
  fi
  echo "port $PORT occupe par autre chose. Essayez : bin/serve.sh 8100" >&2
  exit 1
fi

[[ -f "$ROOT/web/data/meta.json" ]] || "$ROOT/bin/export.sh"
echo "$URL"

# http.server n'envoie ni Cache-Control ni ETag : le navigateur applique alors
# un cache heuristique, de duree differente par fichier. On se retrouve avec un
# index.html neuf et un app.js d'avant — la page rend a moitie, sans erreur.
exec python3 - "$PORT" "$ROOT/web" <<'PY'
import functools, http.server, socketserver, sys

class SansCache(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

port, racine = int(sys.argv[1]), sys.argv[2]
socketserver.TCPServer.allow_reuse_address = True
with socketserver.TCPServer(("127.0.0.1", port),
                            functools.partial(SansCache, directory=racine)) as srv:
    srv.serve_forever()
PY
