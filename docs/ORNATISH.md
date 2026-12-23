# Serverga o'rnatish

Kerak bo'ladi:

- Ubuntu 22.04+ yoki Debian 12+ server, root yoki sudo huquqi bilan. Tavsiya: 2 yadro, 4 GB xotira, 30 GB disk.
- `baxachef.uz` domeni sozlamalariga kirish.
- Telegram hisobi.

## 1. Domen

Domen sotib olingan joyda uchta **A yozuv** qo'shing, uchalasi ham server IP manziliga:

| Nomi | Turi | Qiymati |
|---|---|---|
| `@` | A | server IP |
| `www` | A | server IP |
| `api` | A | server IP |

Domen Cloudflare'da bo'lsa: shu nomlardagi eski A, AAAA va CNAME yozuvlarni o'chiring, yangilarida **Proxy status: DNS only** (kulrang bulut) bo'lsin.

### Serverda boshqa saytlar bo'lsa

`install.sh` 80 va 443-portlarni tekshiradi:

- **Bo'sh bo'lsa:** Caddy ishga tushadi va HTTPS'ni o'zi boshqaradi.
- **nginx band qilgan bo'lsa:** Baxa Chef uning yoniga qo'shiladi (`deploy/nginx.sh`). Mavjud nginx fayllariga tegilmaydi, bitta `zz-baxachef.conf` qo'shiladi, nginx uzilishsiz reload qilinadi. Boshqa saytlar javobi oldin va keyin solishtiriladi, farq chiqsa o'zgarish o'zi qaytariladi.
- **Boshqa dastur band qilgan bo'lsa:** skript to'xtaydi, hech narsani o'zgartirmaydi.

Oldindan faqat tekshirish (hech narsa o'zgarmaydi):

```bash
/opt/baxachef/deploy/nginx.sh --check
```

nginx'dan olib tashlash:

```bash
/opt/baxachef/deploy/nginx.sh --remove
```

## 2. Telegram bot (mijozlar kirishi uchun)

1. Telegramda [@BotFather](https://t.me/BotFather) ga `/newbot` yozing.
2. Nomi: `Baxa Chef Chayxana`. Username: masalan `BaxaChefBot`.
3. Bergan tokenni saqlab qo'ying. Uni hech kimga yubormang.

## 3. Telegram Gateway (telefon kodi uchun)

Kodlar «Verification Codes» chatiga shu xizmat orqali boradi. U pullik: har bir yetkazilgan kod uchun haq olinadi, joriy narx saytda yozilgan.

1. [gateway.telegram.org](https://gateway.telegram.org) ga telefon raqamingiz bilan kiring.
2. Balansni to'ldiring.
3. API token oling. Sozlamalarda IP cheklovi bo'lsa, server IP manzilini qo'shing.

O'zingizning raqamingizga yuborilgan kodlar bepul, sinashni shundan boshlang.

## 4. O'rnatish

Serverga kiring:

```bash
ssh root@SERVER_IP
```

Kodni yuklab oling (yopiq repo uchun GitHub login va token so'raydi):

```bash
git clone https://github.com/masrurovc/Baxa-Chef-Dostavka.git /opt/baxachef
```

Birinchi ishga tushirish `.env` faylini yaratadi:

```bash
/opt/baxachef/deploy/install.sh
```

Uni to'ldiring: `OWNER_PASSWORD`, `TELEGRAM_BOT_TOKEN`, `TELEGRAM_GATEWAY_TOKEN`:

```bash
nano /opt/baxachef/deploy/.env
```

Qayta ishga tushiring:

```bash
/opt/baxachef/deploy/install.sh
```

Tekshirish: brauzerda `https://api.baxachef.uz/health` ni oching. `"bot":true`, `"gateway":true` va `"map":true` chiqishi kerak.

## 5. Ilovalarni tarqatish

APK fayllarni kompyuteringizdan serverga yuklang:

```bash
scp baxa-chef.apk baxa-kuryer.apk baxa-restoran.apk root@SERVER_IP:/opt/baxachef/deploy/site/apk/
```

Shundan keyin `https://baxachef.uz` sahifasida yuklab olish tugmalari ishlaydi.

## 6. Birinchi sozlash (restoran ilovasida)

`.env` dagi egasi login va paroli bilan kiring, keyin **Yana → Sozlamalar**:

1. Xaritada belgini chayxana eshigiga qo'ying. **Bu eng muhimi:** masofa va taksometr shu nuqtadan hisoblanadi.
2. Telefon, manzil va ish vaqtini kiriting.
3. Ikkita tarifni belgilang: **mijoz uchun yetkazish narxi** va **kuryer haqi**. Pastdagi solishtirish jadvali har masofada restoran qancha qo'shishini yoki olib qolishini darhol ko'rsatadi. Kuryerlarga vaqtli bonus ham shu yerda.

Joylashuvni saqlagach, yo'l xaritasini tayyorlang. U restoran atrofidagi 60 km ni oladi, shuning uchun joylashuv to'g'ri bo'lishi kerak:

```bash
/opt/baxachef/deploy/map.sh
```

Keyin:

- **Menyu:** namuna taomlarni o'chirib, o'zingiznikini kiriting. Namuna narxlar shartli.
- **Yana → Xodimlar:** operator, oshpaz va kuryerlarga hisob oching.
- **Stollar:** o'ng yuqoridagi tugma orqali stol va xonalarni kiriting.

## 7. Bildirishnomalar (Firebase)

Busiz ham hammasi ishlaydi, lekin ilova yopiq bo'lsa bildirishnoma kelmaydi. Shuning uchun haqiqiy ishga tushirishdan oldin sozlashni tavsiya qilamiz. Bepul, APK'ni qayta yig'ish shart emas.

1. [console.firebase.google.com](https://console.firebase.google.com) da loyiha oching.
2. Uchta Android ilova qo'shing: `uz.baxachef.customer`, `uz.baxachef.courier`, `uz.baxachef.restaurant`.
3. Uchalasi qo'shilgach `google-services.json` ni yuklab oling (bitta faylda uchalasi bo'ladi).
4. Project settings → Service accounts → **Generate new private key**. Faylni `firebase-account.json` deb nomlang.
5. Ikkalasini serverga yuklang va API'ni qayta ishga tushiring:

```bash
scp google-services.json firebase-account.json root@SERVER_IP:/opt/baxachef/deploy/secrets/
```

```bash
ssh root@SERVER_IP "chmod 644 /opt/baxachef/deploy/secrets/*.json && cd /opt/baxachef/deploy && docker compose restart api"
```

`https://api.baxachef.uz/health` da `"push":true` chiqadi. Ilovalarni bir marta yopib oching.

## Yangilash

```bash
cd /opt/baxachef && git pull && deploy/install.sh
```

## Zaxira nusxa

Baza har kuni `deploy/backups` ga saqlanadi, oxirgi 14 kunlik turadi. Vaqti-vaqti bilan nusxasini boshqa joyga ko'chiring: server buzilsa, o'zidagi nusxa ham yo'qoladi. Taom rasmlari alohida saqlanadi:

```bash
cd /opt/baxachef/deploy && docker compose cp api:/data/uploads ./backups/uploads
```

Bazani tiklash (hozirgi ma'lumot ustiga yozadi):

```bash
cd /opt/baxachef/deploy && docker compose stop api && docker compose exec -T db pg_restore -U baxa -d baxa --clean --if-exists < backups/FAYL.dump && docker compose start api
```

## Muammo bo'lsa

```bash
cd /opt/baxachef/deploy && docker compose ps && docker compose logs --tail 100 api
```

| Belgi | Sabab |
|---|---|
| `"bot":false` | Bot tokeni noto'g'ri yoki server `api.telegram.org` ga chiqa olmayapti |
| Kod kelmayapti | Gateway balansi tugagan yoki raqam Telegramda yo'q. Logda `[gateway]` qatorini ko'ring |
| HTTPS ochilmayapti | Domen hali server IP'siga ulanmagan. DNS'ni tekshirib, `install.sh` ni qayta ishga tushiring |
| `"map":false` | Yo'l xaritasi tayyorlanmagan, masofa kam hisoblanishi mumkin. `deploy/map.sh` ni ishga tushiring |

## iOS

Kod tayyor. Yig'ish GitHub'ning macOS serverida bo'ladi, buning uchun kerak:

1. [Apple Developer](https://developer.apple.com/programs/) akkaunti (yiliga 99 dollar).
2. Uchta App ID: `uz.baxachef.customer`, `uz.baxachef.courier`, `uz.baxachef.restaurant`. Har birida **Push Notifications** yoqilgan bo'lsin.
3. «Apple Distribution» sertifikati (`.p12`) va har bir ilova uchun App Store profili.
4. GitHub repoda Settings → Secrets and variables → Actions bo'limiga (fayllar base64 ko'rinishida): `IOS_CERTIFICATE_P12`, `IOS_CERTIFICATE_PASSWORD`, `IOS_PROFILE_CUSTOMER`, `IOS_PROFILE_COURIER`, `IOS_PROFILE_RESTAURANT`.
5. Actions → iOS → Run workflow. Sirlar bo'lmasa, workflow faqat kod yig'ilishini tekshiradi.

iPhone'da push uchun Firebase'ga iOS ilovalarni va APNs kalitini ham qo'shish kerak bo'ladi.
