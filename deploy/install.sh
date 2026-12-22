#!/usr/bin/env bash
# Baxa Chef serverini o'rnatadi yoki yangilaydi. Ubuntu/Debian, root yoki sudo bilan.
set -euo pipefail
cd "$(dirname "$0")"

say() { printf '\n\033[1;31m▶ %s\033[0m\n' "$1"; }

if ! command -v docker >/dev/null; then
  say "Docker o'rnatilmoqda"
  curl -fsSL https://get.docker.com | sh
fi

if [ ! -f .env ]; then
  cp .env.example .env
  chmod 600 .env
  sed -i "s/^DB_PASSWORD=.*/DB_PASSWORD=$(openssl rand -hex 24)/" .env
  say ".env yaratildi. Uni to'ldiring va install.sh ni qayta ishga tushiring:"
  echo "    nano $(pwd)/.env"
  exit 0
fi
value() { grep -E "^$1=" .env | cut -d= -f2-; }
password=$(value OWNER_PASSWORD)
if [ "${#password}" -lt 8 ]; then
  echo "Xato: .env faylida OWNER_PASSWORD kamida 8 belgi bo'lishi kerak."
  exit 1
fi
[ -n "$(value TELEGRAM_BOT_TOKEN)" ] || echo "Ogohlantirish: TELEGRAM_BOT_TOKEN bo'sh, mijozlar ilovaga kira olmaydi."
[ -n "$(value TELEGRAM_GATEWAY_TOKEN)" ] || echo "Ogohlantirish: TELEGRAM_GATEWAY_TOKEN bo'sh, mijozlar telefonini tasdiqlay olmaydi."
mkdir -p map backups secrets site/apk

# Yo'l xaritasi bir marta tayyorlanadi. Yangilash uchun map papkasini o'chirib, skriptni qayta ishga tushiring.
profile=()
if [ ! -f map/uzbekistan.osrm.mldgr ]; then
  memory=$(awk '/MemTotal|SwapTotal/ {s += $2} END {print int(s / 1024)}' /proc/meminfo)
  if [ "$memory" -lt 2500 ]; then
    echo "Ogohlantirish: xotira ${memory} MB. Yo'l xaritasiga xotira va swap birga 2,5 GB kerak, bu qadam o'tkazib yuborildi."
    echo "Masofa taxminiy hisoblanadi (to'g'ri chiziq x 1,3)."
  else
    say "O'zbekiston yo'l xaritasi tayyorlanmoqda (5-15 daqiqa)"
    osrm() { docker run --rm -v "$(pwd)/map:/map" ghcr.io/project-osrm/osrm-backend:v5.27.1 "$@"; }
    if curl -fL --retry 3 -o map/uzbekistan.osm.pbf https://download.geofabrik.de/asia/uzbekistan-latest.osm.pbf \
      && osrm osrm-extract -p /opt/car.lua /map/uzbekistan.osm.pbf \
      && osrm osrm-partition /map/uzbekistan.osrm \
      && osrm osrm-customize /map/uzbekistan.osrm; then
      rm -f map/uzbekistan.osm.pbf
    else
      echo "Ogohlantirish: yo'l xaritasi tayyor bo'lmadi, masofa taxminiy hisoblanadi. Keyin qayta urinib ko'ring."
    fi
  fi
fi
[ -f map/uzbekistan.osrm.mldgr ] && profile=(--profile map)

say "Server ishga tushirilmoqda"
docker compose "${profile[@]}" up -d --build --remove-orphans

for _ in $(seq 1 40); do
  if status=$(docker compose exec -T api node -e "fetch('http://127.0.0.1:8080/health').then(r=>r.text()).then(t=>{console.log(t)},()=>process.exit(1))" 2>/dev/null); then
    say "Tayyor"
    echo "Holat: $status"
    echo "Tekshirish: https://api.$(value DOMAIN)/health"
    exit 0
  fi
  sleep 3
done
echo "Server javob bermadi. Loglar:"
docker compose logs --tail 50 api
exit 1
