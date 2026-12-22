#!/usr/bin/env bash
# Baxa Chef serverini o'rnatadi yoki yangilaydi. Ubuntu/Debian, root yoki sudo bilan.
# Serverda boshqa saytlar bo'lsa, ularga tegmaydi: nginx topilsa, uning yoniga qo'shiladi.
set -euo pipefail
cd "$(dirname "$0")"

say() { printf '\n\033[1;31m▶ %s\033[0m\n' "$1"; }
fail() { printf '\nTo'"'"'xtatildi: %s\n' "$1" >&2; exit 1; }
value() { grep -E "^$1=" .env 2>/dev/null | tail -1 | cut -d= -f2- || true; }
put() { if grep -qE "^$1=" .env; then sed -i "s|^$1=.*|$1=$2|" .env; else printf '%s=%s\n' "$1" "$2" >> .env; fi; }
available_mb() { awk '/MemAvailable/ {print int($2 / 1024)}' /proc/meminfo; }
[ "$(id -u)" = 0 ] || fail "root yoki sudo bilan ishga tushiring."

# ---------- .env ----------
if [ ! -f .env ]; then
  cp .env.example .env
  chmod 600 .env
  put DB_PASSWORD "$(openssl rand -hex 24)"
  say ".env yaratildi. Uni to'ldiring va install.sh ni qayta ishga tushiring:"
  echo "    nano $(pwd)/.env"
  exit 0
fi
password=$(value OWNER_PASSWORD)
[ "${#password}" -ge 8 ] || fail ".env faylida OWNER_PASSWORD kamida 8 belgi bo'lishi kerak."
[ -n "$(value TELEGRAM_BOT_TOKEN)" ] || echo "Ogohlantirish: TELEGRAM_BOT_TOKEN bo'sh, mijozlar ilovaga kira olmaydi."
[ -n "$(value TELEGRAM_GATEWAY_TOKEN)" ] || echo "Ogohlantirish: TELEGRAM_GATEWAY_TOKEN bo'sh, mijozlar telefonini tasdiqlay olmaydi."

# ---------- 80/443-portlar kimda ----------
ours=""; command -v docker >/dev/null && ours="$(docker ps -q --filter label=com.docker.compose.project=baxachef --filter label=com.docker.compose.service=caddy 2>/dev/null || true)"
holders="$(ss -ltnpH 2>/dev/null | awk '$4 ~ /:(80|443)$/' | grep -oE '"[^"]+"' | tr -d '"' | sort -u | tr '\n' ' ')"
if [ -n "$ours" ] || [ -z "$holders" ]; then web=caddy
elif [ "$holders" = "nginx " ]; then web=nginx
else fail "80 yoki 443-port band: $holders. Bu dasturga tegmaymiz, avval qanday ulashni hal qilish kerak."; fi
echo "Veb-server: $web"
[ "$web" = nginx ] && ./nginx.sh --check

# ---------- Resurslar: boshqa dasturlarga joy qolsin ----------
running="$(command -v docker >/dev/null && docker ps -q --filter label=com.docker.compose.project=baxachef 2>/dev/null || true)"
if [ -z "$running" ]; then
  [ "$(available_mb)" -ge 1200 ] || fail "bo'sh xotira $(available_mb) MB. Kamida 1200 MB kerak, aks holda boshqa dasturlarga ta'sir qilishi mumkin."
  [ "$(df -Pm . | awk 'NR==2 {print $4}')" -ge 6000 ] || fail "diskda kamida 6 GB bo'sh joy kerak."
fi

# ---------- Docker ----------
export NEEDRESTART_SUSPEND=1 # apt boshqa xizmatlarni qayta ishga tushirmasin
if ! command -v docker >/dev/null; then
  say "Docker o'rnatilmoqda"
  curl -fsSL https://get.docker.com | sh
fi
docker compose version >/dev/null 2>&1 || fail "Docker bor, lekin 'docker compose' yo'q. Mavjud Docker'ga tegmaslik uchun to'xtadim."

port="$(value API_PORT)"
if [ -z "$port" ]; then
  port=18080
  while ss -ltnH | awk '{print $4}' | grep -qE ":$port$"; do port=$((port + 1)); done
  put API_PORT "$port"
fi
mkdir -p map backups secrets site/apk

# ---------- Yo'l xaritasi (bir marta) ----------
# Yangilash uchun map papkasini o'chirib, skriptni qayta ishga tushiring.
if [ ! -f map/uzbekistan.osrm.mldgr ]; then
  limit=$(($(available_mb) - 800))
  if [ "$limit" -lt 2000 ]; then
    echo "Ogohlantirish: bo'sh xotira $(available_mb) MB, yo'l xaritasiga kamida 2800 MB kerak. Bu qadam o'tkazib yuborildi."
    echo "Masofa taxminiy hisoblanadi (to'g'ri chiziq x 1,3)."
  else
    say "O'zbekiston yo'l xaritasi tayyorlanmoqda (biroz vaqt ketadi)"
    cpus=$(($(nproc) / 2)); [ "$cpus" -ge 1 ] || cpus=1
    # Xotira va protsessor cheklangan: yetmasa faqat shu qadam to'xtaydi, serverdagi boshqa dasturlar emas
    osrm() { docker run --rm --memory "${limit}m" --memory-swap "${limit}m" --cpus "$cpus" --oom-score-adj 1000 -v "$(pwd)/map:/map" ghcr.io/project-osrm/osrm-backend:v5.27.1 "$@"; }
    if curl -fL --retry 3 -o map/uzbekistan.osm.pbf https://download.geofabrik.de/asia/uzbekistan-latest.osm.pbf \
      && osrm osrm-extract -t "$cpus" -p /opt/car.lua /map/uzbekistan.osm.pbf \
      && osrm osrm-partition -t "$cpus" /map/uzbekistan.osrm \
      && osrm osrm-customize -t "$cpus" /map/uzbekistan.osrm; then
      rm -f map/uzbekistan.osm.pbf
    else
      echo "Ogohlantirish: yo'l xaritasi tayyor bo'lmadi, masofa taxminiy hisoblanadi. Keyin qayta urinib ko'ring."
    fi
  fi
fi

# ---------- Ishga tushirish ----------
profiles=""
[ -f map/uzbekistan.osrm.mldgr ] && profiles=map
[ "$web" = caddy ] && profiles="${profiles:+$profiles,}caddy"
put COMPOSE_PROFILES "$profiles" # shunda "docker compose" buyruqlari qo'shimcha belgisiz ishlaydi

say "Server ishga tushirilmoqda"
docker compose up -d --build --remove-orphans
health="http://127.0.0.1:$port/health"
for i in $(seq 1 40); do
  status="$(curl -fs -m 5 --noproxy '*' "$health" || true)"
  [ -n "$status" ] && break
  [ "$i" -lt 40 ] || { docker compose logs --tail 50 api; fail "server javob bermadi, loglar yuqorida."; }
  sleep 3
done
echo "Holat: $status"

[ "$web" = nginx ] && ./nginx.sh
domain="$(value DOMAIN)"
say "Tayyor"
echo "Tekshirish: https://api.${domain:-baxachef.uz}/health"
