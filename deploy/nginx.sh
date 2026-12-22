#!/usr/bin/env bash
# Baxa Chef'ni serverda allaqachon ishlab turgan nginx yoniga qo'shadi.
#
# Boshqa saytlarga ta'sir qilmaslik uchun:
#   - mavjud nginx fayllariga tegilmaydi, faqat bitta yangi zz-baxachef.conf qo'shiladi;
#   - nginx qayta ishga tushirilmaydi, faqat uzilishsiz reload qilinadi;
#   - boshqa saytlarning javobi oldin va keyin solishtiriladi, farq chiqsa hammasi ortga qaytariladi.
#
#   nginx.sh            qo'shish yoki yangilash
#   nginx.sh --check    faqat tekshirish, hech narsa o'zgartirilmaydi
#   nginx.sh --remove   qo'shilgan sozlamani olib tashlash
set -euo pipefail
cd "$(dirname "$0")"

mode="${1:-}"
value() { grep -E "^$1=" .env 2>/dev/null | tail -1 | cut -d= -f2- || true; }
DOMAIN="$(value DOMAIN)"; DOMAIN="${DOMAIN:-baxachef.uz}"
API_PORT="$(value API_PORT)"; API_PORT="${API_PORT:-18080}"
SITE="$(pwd)/site"
ACME=/var/www/baxachef-acme
CERT=/etc/letsencrypt/live/baxachef
NAME=zz-baxachef.conf

say() { printf '\n\033[1;31m▶ %s\033[0m\n' "$1"; }
stop() { printf '\nTo'"'"'xtatildi: %s\nBoshqa saytlaringizga tegilmadi.\n' "$1" >&2; exit 1; }

# ---------- Ishlab turgan nginx'ni topamiz ----------
master="$(pgrep -o -x nginx || true)"
[ -n "$master" ] || stop "ishlab turgan nginx topilmadi."
[ "$(stat -Lc %d:%i "/proc/$master/root/")" = "$(stat -Lc %d:%i /)" ] || stop "nginx konteyner ichida ishlayapti, uni qo'lda sozlash kerak."
bin="$(readlink "/proc/$master/exe")"; bin="${bin% (deleted)}"
args=()
title="$(tr '\0' ' ' < "/proc/$master/cmdline")"
if [[ "$title" =~ \ -c\ +([^\ ]+) ]]; then args+=(-c "${BASH_REMATCH[1]}"); fi
if [[ "$title" =~ \ -p\ +([^\ ]+) ]]; then args+=(-p "${BASH_REMATCH[1]}"); fi
ng() { "$bin" "${args[@]}" "$@"; }
reload() { kill -HUP "$master"; sleep 3; }

ng -t 2>/dev/null || { ng -t || true; stop "nginx sozlamasida oldindan xato bor (yuqorida). Avval uni tuzatish kerak."; }
dump="$(ng -T 2>/dev/null)"
files="$(sed -n 's/^# configuration file \(.*\):$/\1/p' <<< "$dump")"

# Faylimiz oxirgi o'qiladigan papkaga tushadi: nginx birinchi saytni "asosiy" deb oladi, biz asosiy bo'lib qolmasligimiz kerak
target=""
while read -r pattern; do
  [[ "$pattern" = /* ]] || continue
  dir="$(dirname "$pattern")"
  case "$dir" in *modules*|*snippets*|*stream*|*mail*) continue ;; esac
  case "$(basename "$pattern")" in '*'|'*.conf') [ -d "$dir" ] && target="$dir" ;; esac
done < <(sed 's/#.*//' <<< "$dump" | grep -oE '(^|[[:space:];{])include[[:space:]]+[^;]+' | sed 's/.*include[[:space:]]*//' | tr -d "\"'")
[ -n "$target" ] || stop "nginx sayt papkasi (conf.d yoki sites-enabled) topilmadi."
conf="$target/$NAME"

probe_names="$(sed '/^# configuration file .*'"$NAME"':$/,/^# configuration file /d' <<< "$dump" | sed 's/#.*//' | grep -oE '(^|[[:space:];{])server_name[[:space:]]+[^;]+' | sed 's/.*server_name//' | tr -s ' \t' '\n' | grep -E '^[A-Za-z0-9.-]+\.[A-Za-z]+$' | sort -u | head -25 || true)"
grep -qE "(^|\.)${DOMAIN//./\\.}$" <<< "$probe_names" && stop "$DOMAIN boshqa nginx faylida allaqachon ishlatilgan. Avval o'sha faylni ko'rib chiqish kerak."

# Har bir saytning (va nomsiz so'rovning) http/https javob kodi
probe() {
  local n
  for n in $probe_names nomsiz.invalid; do
    printf '%s %s %s\n' "$n" \
      "$(curl -s -o /dev/null -m 10 -w '%{http_code}:%{redirect_url}' --noproxy '*' --resolve "$n:80:127.0.0.1" "http://$n/" || true)" \
      "$(curl -sk -o /dev/null -m 10 -w '%{http_code}:%{redirect_url}' --noproxy '*' --resolve "$n:443:127.0.0.1" "https://$n/" || true)"
  done | sed 's/?[^ ]*//g' # manzildagi tasodifiy qismlar solishtirishga xalaqit bermasin
}

if [ "$mode" = "--remove" ]; then
  [ -f "$conf" ] || stop "$conf topilmadi, olib tashlaydigan narsa yo'q."
  mv "$conf" "/root/$NAME.olib-tashlangan"; ng -t 2>/dev/null && reload
  say "Olib tashlandi. Nusxasi: /root/$NAME.olib-tashlangan"; exit 0
fi

say "Mavjud saytlar"
before="$(probe)"; echo "$before"
echo "Yangi fayl: $conf"

# nginx fayllari o'zgartirilib, hali qo'llanmagan bo'lsa, bizning reload ularni ham yoqib yuboradi
worker="$(pgrep -P "$master" -x nginx | head -1 || true)"
if [ -n "$worker" ] && [ "$mode" != "--force" ]; then
  since="$(stat -c %Y "/proc/$worker")"
  while read -r f; do
    [ -f "$f" ] && [ "$f" != "$conf" ] && [ "$(stat -Lc %Y "$f")" -gt "$((since + 2))" ] && \
      stop "$f o'zgartirilgan, lekin hali qo'llanmagan. Bu o'zgarish kerakli bo'lsa, avval o'zingiz 'nginx -s reload' qiling."
  done <<< "$files"
fi
[ "$mode" = "--check" ] && { say "Tekshiruv o'tdi, hech narsa o'zgartirilmadi"; exit 0; }

old=""; [ -f "$conf" ] && old="$(cat "$conf")"
rollback() {
  if [ -n "$old" ]; then printf '%s\n' "$old" > "$conf"; else rm -f "$conf"; fi
  ng -t 2>/dev/null && reload
}
# Faylni qo'yadi, tekshiradi, reload qiladi va boshqa saytlarni solishtiradi
apply() {
  cat > "$conf"
  if ! ng -t 2>/tmp/baxachef-nginx.log; then cat /tmp/baxachef-nginx.log >&2; rollback; stop "nginx yangi faylni qabul qilmadi, o'zgarish qaytarildi."; fi
  reload
  local after; after="$(probe)"
  if [ "$after" != "$before" ]; then sleep 5; after="$(probe)"; fi
  if [ "$after" != "$before" ]; then
    diff <(echo "$before") <(echo "$after") >&2 || true
    rollback; stop "boshqa saytlardan birining javobi o'zgardi, hammasi ortga qaytarildi."
  fi
}

http_block() {
  cat <<EOF
# Baxa Chef: deploy/nginx.sh yaratgan. Qo'lda o'zgartirmang.
server {
    listen 80;
    server_name $1;
    location ^~ /.well-known/acme-challenge/ { root $ACME; default_type text/plain; }
    location / { return 301 https://\$host\$request_uri; }
}
EOF
}
tls_lines() {
  cat <<EOF
    listen 443 ssl;
    server_name $1;
    ssl_certificate $CERT/fullchain.pem;
    ssl_certificate_key $CERT/privkey.pem;
EOF
}
api_block() {
  cat <<EOF
server {
$(tls_lines "api.$DOMAIN")
    client_max_body_size 15m;
    location = /ws {
        proxy_pass http://127.0.0.1:$API_PORT;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 120s;
    }
    location / {
        proxy_pass http://127.0.0.1:$API_PORT;
        proxy_http_version 1.1;
        proxy_set_header Connection "";
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_set_header X-Forwarded-Proto https;
    }
}
EOF
}
site_block() {
  cat <<EOF
server {
$(tls_lines "$1")
    root $SITE;
    index index.html;
    location ~ \.apk\$ { types { } default_type application/vnd.android.package-archive; add_header Content-Disposition attachment; }
}
EOF
}

# ---------- 1-qadam: 80-port (sertifikat tekshiruvi uchun) ----------
all="api.$DOMAIN $DOMAIN www.$DOMAIN"
mkdir -p "$ACME/.well-known/acme-challenge"
if [ ! -f "$CERT/fullchain.pem" ] || [ ! -f "$conf" ]; then
  say "nginx'ga $DOMAIN qo'shilmoqda"
  http_block "$all" | apply
fi

# ---------- 2-qadam: domen shu serverga qaraydimi ----------
token="$(openssl rand -hex 12)"; echo "$token" > "$ACME/.well-known/acme-challenge/baxachef-sinov"
ready=""
for n in $all; do
  if [ "$(curl -s -m 15 --noproxy '*' "http://$n/.well-known/acme-challenge/baxachef-sinov" || true)" = "$token" ]; then ready="$ready $n"; else echo "Domen hali shu serverga ulanmagan: $n"; fi
done
rm -f "$ACME/.well-known/acme-challenge/baxachef-sinov"
[[ " $ready " = *" api.$DOMAIN "* ]] || stop "api.$DOMAIN hali shu serverga qaramayapti. Cloudflare'da A yozuvni (DNS only) tekshiring va bir necha daqiqadan keyin install.sh ni qayta ishga tushiring."

# ---------- 3-qadam: HTTPS sertifikati ----------
if ! command -v certbot >/dev/null; then
  say "Certbot o'rnatilmoqda"
  export NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive
  apt-get install -y -qq certbot || { apt-get update -qq; apt-get install -y -qq certbot; }
fi
domains=(); for n in $ready; do domains+=(-d "$n"); done
say "HTTPS sertifikati olinmoqda (Let's Encrypt)"
# certonly: certbot nginx fayllariga tegmaydi, faqat sertifikatni oladi
certbot certonly --webroot -w "$ACME" --cert-name baxachef --expand --keep-until-expiring --non-interactive --agree-tos \
  --register-unsafely-without-email --deploy-hook "$bin ${args[*]} -t && kill -HUP \$(pgrep -o -x nginx)" ${CERTBOT_ARGS:-} "${domains[@]}" \
  || stop "sertifikat olinmadi (sababi yuqorida)."

# ---------- 4-qadam: to'liq sozlama ----------
say "HTTPS yoqilmoqda"
site_names=""; for n in $ready; do [ "$n" = "api.$DOMAIN" ] || site_names="$site_names $n"; done
{ http_block "$all"; api_block; [ -z "$site_names" ] || site_block "${site_names# }"; } | apply

code="$(curl -sk -o /dev/null -m 10 -w '%{http_code}' --noproxy '*' --resolve "api.$DOMAIN:443:127.0.0.1" "https://api.$DOMAIN/health" || true)"
[ "$code" = 200 ] || echo "Ogohlantirish: https://api.$DOMAIN/health javobi $code"
say "nginx tayyor, boshqa saytlar avvalgidek ishlayapti"
