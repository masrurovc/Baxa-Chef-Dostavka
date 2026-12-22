#!/usr/bin/env bash
# Uchala imzolangan APK'ni dist/ papkasiga yig'adi.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${KEY_PROPERTIES:?KEY_PROPERTIES imzo sozlamasi faylini ko\'rsatishi kerak}"
export KEY_PROPERTIES
API_URL="${API_URL:-https://api.baxachef.uz}"
mkdir -p dist
flutter pub get
for pair in customer:baxa-chef courier:baxa-kuryer restaurant:baxa-restoran; do
  app="${pair%%:*}"
  (cd "apps/$app" && flutter build apk --release --target-platform android-arm,android-arm64 --dart-define=API_URL="$API_URL")
  cp "apps/$app/build/app/outputs/flutter-apk/app-release.apk" "dist/${pair##*:}.apk"
done
ls -lh dist
