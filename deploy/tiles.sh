#!/bin/sh
# The tiles container: keeps the basemap for Lviv on its volume and serves it,
# so no phone or browser asks tiles.versatiles.org for anything.
#
# Everything is fetched by the container itself, on the first start and again
# once it is REFRESH_DAYS old - the only traffic the public servers ever see
# from a deployment is this one machine, once a month:
#
#   lviv.versatiles     the extract, cut from the planet over range requests -
#                       only the bbox crosses the wire, about 20 MB
#   landcover-vectors.versatiles
#                       the landcover layer the styles draw under everything
#                       else, cut the same way; it is served under the source
#                       name landcover-vector (see the serve line below), so its
#                       URL is /tiles/landcover-vector/
#   frontend.br.tar.gz  sprites and glyphs, from the versatiles-frontend release
#   static/assets/styles/<id>/style.json
#                       the styles, from the public server, rewritten by
#                       style.sh: its tile, glyph and sprite URLs name this
#                       deployment, and the tiles and glyphs carry the
#                       basemap's generation so a client cannot keep an old one
#
# A failed fetch keeps what is already there and is retried within the hour
set -u

site=${COMMUTERLVIV_WEB_BASE:-${COMMUTERLVIV_ORIGINS%%,*}}
site=${site%/}
public=https://tiles.versatiles.org
# Lviv and its approaches: the stops' box with 0.07 degrees (5-8 km) around it,
# wider than the footpath graph's `walk.bbox(net)`, so the map goes on past the
# last streets the planner walks
bbox=23.791,49.702,24.233,50.045
# The ids the clients offer, in web/src/lib/theme.ts and mobile/lib/src/map_theme.dart
styles="colorful colorful-dark natural natural-dark muted muted-dark gray gray-dark"
every=$(( ${REFRESH_DAYS:-30} * 86400 ))

cd /tiles || exit 1
mkdir -p static

stale() {
  [ ! -s "$1" ] || [ $(( $(date +%s) - $(stat -c %Y "$1") )) -ge "$every" ]
}

# The basemap's generation, which moves whenever the tiles, the frontend or the
# styles are replaced. The styles name it on every tile and glyph URL, so a
# client that fetches a style asks for URLs it has never cached.
version() { cat static/version 2>/dev/null || echo 0; }
bump() { date +%s > static/version; }

# Sets `changed` when the server has to be restarted to see a new file
refresh() {
  changed=
  if stale lviv.versatiles; then
    rm -f lviv.tmp.versatiles
    versatiles convert --bbox "$bbox" \
      https://download.versatiles.org/osm.versatiles lviv.tmp.versatiles \
      && mv lviv.tmp.versatiles lviv.versatiles && changed=1 && bump
  fi
  if stale landcover-vectors.versatiles; then
    rm -f landcover.tmp.versatiles
    versatiles convert --bbox "$bbox" \
      https://download.versatiles.org/landcover-vector/landcover-vector.versatiles \
      landcover.tmp.versatiles \
      && mv landcover.tmp.versatiles landcover-vectors.versatiles && changed=1 && bump
  fi
  if stale frontend.br.tar.gz; then
    wget -qO frontend.tmp \
      https://github.com/versatiles-org/versatiles-frontend/releases/latest/download/frontend.br.tar.gz \
      && mv frontend.tmp frontend.br.tar.gz && changed=1 && bump
  fi
  # Styles are served from disk as they are, so they are swapped in whole and
  # need no restart. Also redone on a new site address, which they carry, and
  # whenever the generation moved, since they name it
  style_stale=
  stale static/assets/styles/colorful/style.json && style_stale=1
  [ "$(cat static/site 2>/dev/null)" != "$site" ] && style_stale=1
  [ "$(version)" != "$(cat static/styles_version 2>/dev/null)" ] && style_stale=1
  if [ -n "$style_stale" ]; then
    bump
    stamp=$(version)
    rm -rf static.new
    for id in $styles; do
      mkdir -p "static.new/assets/styles/$id"
      wget -qO- "$public/assets/styles/$id/style.json" \
        | sh /setup/style.sh "$site/tiles" "$stamp" \
        > "static.new/assets/styles/$id/style.json" \
        && [ -s "static.new/assets/styles/$id/style.json" ] || { rm -rf static.new; break; }
    done
    if [ -d static.new ]; then
      echo "$site" > static.new/site
      echo "$stamp" > static.new/styles_version
      echo "$stamp" > static.new/version
      rm -rf static.old
      [ -d static ] && mv static static.old
      mv static.new static && rm -rf static.old
    fi
  fi
}

[ -n "$site" ] || { echo "COMMUTERLVIV_WEB_BASE or COMMUTERLVIV_ORIGINS must be set" >&2; exit 1; }

# One tile from every source the styles name. A style refreshed from upstream
# can name a source this server does not serve; then every tile is a 404 and
# the map is blank, which a line here says before a rider reports it.
check() {
  # the server takes a moment to start: one quiet wait first, so a slow
  # start is not one line per source
  attempt=1
  while [ "$attempt" -le 5 ] \
    && ! wget -q -T 10 -O /dev/null \
      "http://127.0.0.1:8080/tiles/osm-vector/10/580/348" 2>/dev/null; do
    attempt=$((attempt + 1))
    sleep 2
  done
  seen=
  for id in $styles; do
    json="static/assets/styles/$id/style.json"
    [ -s "$json" ] || continue
    for src in $(tr -d '\n\r\t ' < "$json" \
        | grep -o '/tiles/tiles/[A-Za-z0-9_.-]*/' \
        | sed 's#^/tiles##;s#/$##' | sort -u); do
      # one bad source is in every style: probe it once
      case " $seen " in *" $src "*) continue;; esac
      seen="$seen $src"
      : > /tmp/check.tile
      code=$(wget -q -T 10 -S -O /tmp/check.tile "http://127.0.0.1:8080$src/10/580/348" \
        2>&1 | sed -n 's/.*HTTP\/1\.[01] \([0-9][0-9][0-9]\).*/\1/p' \
        | tail -n1)
      # 204 is an empty tile and valid; 200 must carry a body
      [ "$code" = 200 ] && [ ! -s /tmp/check.tile ] && code="empty"
      case "$code" in
        200|204) ;;
        *) echo "style $id names $src, which answers ${code:-nothing}" >&2 ;;
      esac
    done
  done
  rm -f /tmp/check.tile
}

pid=
trap '[ -n "$pid" ] && kill "$pid"; exit 0' TERM INT

refresh
until [ -s lviv.versatiles ] && [ -s frontend.br.tar.gz ]; do
  echo "no basemap yet; retrying in an hour" >&2
  sleep 3600 & wait $!
  refresh
done

while :; do
  # The source names are the ones the public styles name their tile URLs with,
  # `osm-vector` and `landcover-vector`; a newer style that renames one leaves
  # every tile 404, and `check` says so in the log
  set -- -s /tiles/static -s /tiles/frontend.br.tar.gz "[osm-vector]/tiles/lviv.versatiles"
  # Optional: the map is whole without it, so its absence must not stop the
  # server, and its arrival restarts it
  [ -s landcover-vectors.versatiles ] && set -- "$@" "[landcover-vector]landcover-vectors.versatiles"
  versatiles serve "$@" &
  pid=$!
  check
  changed=
  while [ -z "$changed" ] && kill -0 "$pid" 2>/dev/null; do
    sleep 3600 & wait $!
    refresh
    check
  done
  kill "$pid" 2>/dev/null; wait "$pid"
done
