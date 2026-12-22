#!/usr/bin/env bash
# Yo'l xaritasini tayyorlaydi: restoran atrofidagi 60 km. Joylashuv restoran ilovasidagi sozlamadan olinadi.
# Har bir bosqich 700 MB xotira va bitta protsessor bilan cheklangan, shuning uchun boshqa saytlarga xalaqit bermaydi.
#
#   map.sh           tayyorlash (joylashuv 20 km dan ko'p o'zgargan bo'lsa, qayta tayyorlaydi)
#   map.sh --force   yangi xarita bilan qaytadan tayyorlash
set -euo pipefail
cd "$(dirname "$0")"

say() { printf '\n\033[1;31m▶ %s\033[0m\n' "$1"; }
fail() { printf '\nXarita tayyorlanmadi: %s\nServer ishlayveradi, masofa taxminiy hisoblanadi.\n' "$1" >&2; exit 1; }
value() { grep -E "^$1=" .env 2>/dev/null | tail -1 | cut -d= -f2- || true; }
put() { if grep -qE "^$1=" .env; then sed -i "s|^$1=.*|$1=$2|" .env; else printf '%s=%s\n' "$1" "$2" >> .env; fi; }
LIMIT=700
OSRM=ghcr.io/project-osrm/osrm-backend:v5.27.1

api="http://127.0.0.1:$(value API_PORT)"
coords="$(curl -fs -m 10 --noproxy '*' "$api/config" | grep -oE '"(lat|lng)":-?[0-9.]+' | cut -d: -f2 | tr '\n' ' ' || true)"
[ -n "$coords" ] || fail "server javob bermayapti. Avval install.sh ni ishga tushiring."
read -r lat lng <<< "$coords"
[ -n "${lng:-}" ] || fail "restoran joylashuvi topilmadi."

if [ -f map/uzbekistan.osrm.mldgr ] && [ -f map/markaz ] && [ "${1:-}" != "--force" ]; then
  read -r olat olng < map/markaz
  moved="$(awk -v a="$lat" -v b="$lng" -v c="$olat" -v d="$olng" 'BEGIN {x=(a-c)*111.2; y=(b-d)*111.2*cos(a*3.14159/180); print int(sqrt(x*x+y*y))}')"
  if [ "$moved" -lt 20 ]; then
    case ",$(value COMPOSE_PROFILES)," in *,map,*) ;; *) p="$(value COMPOSE_PROFILES)"; put COMPOSE_PROFILES "${p:+$p,}map" ;; esac
    docker compose up -d osrm >/dev/null 2>&1; echo "Yo'l xaritasi tayyor turibdi."; exit 0
  fi
fi

free="$(awk '/MemAvailable/ {print int($2 / 1024)}' /proc/meminfo)"
[ "$free" -ge $((LIMIT + 400)) ] || fail "bo'sh xotira $free MB, kamida $((LIMIT + 400)) MB kerak."
[ "$(df -Pm . | awk 'NR==2 {print $4}')" -ge 2500 ] || fail "diskda kamida 2,5 GB bo'sh joy kerak."

say "Yo'l xaritasi: $lat, $lng atrofida 60 km"
work=map-yangi
mkdir -p "$work"
run() { docker run --rm --memory "${LIMIT}m" --memory-swap "${LIMIT}m" --cpus 1 --oom-score-adj 1000 -v "$(pwd)/$work:/map" "$@"; }

got=""
for url in https://download.geofabrik.de/asia/uzbekistan-latest.osm.pbf https://geo2day.com/asia/uzbekistan.pbf; do
  curl -fL --retry 2 --connect-timeout 15 -m 900 -o "$work/toliq.osm.pbf" "$url" && { got=1; break; }
done
[ -n "$got" ] || fail "xaritani yuklab bo'lmadi."

box="$(awk -v a="$lat" -v b="$lng" 'BEGIN {y=60/111.2; x=60/(111.2*cos(a*3.14159/180)); printf "%.4f,%.4f,%.4f,%.4f", b-x, a-y, b+x, a+y}')"
docker build -q -t baxachef-xarita map-tool >/dev/null || fail "kesish vositasi yig'ilmadi."
run baxachef-xarita osmconvert /map/toliq.osm.pbf --hash-memory=120 -b="$box" --drop-author --drop-version --out-pbf -o=/map/uzbekistan.osm.pbf || fail "hududni kesib bo'lmadi."
for step in "osrm-extract -t 1 -p /opt/car.lua /map/uzbekistan.osm.pbf" "osrm-partition -t 1 /map/uzbekistan.osrm" "osrm-customize -t 1 /map/uzbekistan.osrm"; do
  echo "  ${step%% *}..."
  # shellcheck disable=SC2086
  run "$OSRM" $step > "$work/jurnal.txt" 2>&1 || { tail -5 "$work/jurnal.txt"; fail "${step%% *} bosqichi to'xtadi."; }
done
rm -f "$work/toliq.osm.pbf" "$work/uzbekistan.osm.pbf"
echo "$lat $lng" > "$work/markaz"

# Yangi xarita to'liq tayyor bo'lgandagina eskisi almashtiriladi
docker compose --profile map stop osrm >/dev/null 2>&1 || true
[ -d map ] && mv map "map-eski-$(date +%s)"
mv "$work" map
p="$(value COMPOSE_PROFILES)"
case ",$p," in *,map,*) ;; *) put COMPOSE_PROFILES "${p:+$p,}map" ;; esac
docker compose up -d osrm
for _ in $(seq 1 20); do
  sleep 2
  if curl -fs -m 5 --noproxy '*' "$api/health" | grep -q '"map":true'; then
    find . -maxdepth 1 -type d -name 'map-eski-*' -exec rm -r {} +
    say "Yo'l xaritasi ishga tushdi"; exit 0
  fi
done
fail "xarita xizmati javob bermadi: docker compose logs osrm"
