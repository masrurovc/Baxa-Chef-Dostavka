# Baxa Chef Chayxana

Bitta restoran uchun onlayn menyu va yetkazib berish tizimi: uchta ilova va server.

| Papka | Nima | Kim uchun |
|---|---|---|
| `apps/customer` | Baxa Chef | Mijoz: menyu, savat, karta yoki naqd to'lov, kuryerni kuzatish, bonus, sharh, stol band qilish |
| `apps/courier` | Baxa Kuryer | Kuryer: takliflar, navigator, taksometr, balans |
| `apps/restaurant` | Baxa Restoran | Egasi, operator va oshpaz: buyurtma, menyu, hisobot, moliya, jonli xarita |
| `packages/baxa_core` | Umumiy qism | Brend, uch til, API, jonli ulanish, bildirishnomalar |
| `server` | API va Telegram bot | Node.js 22, TypeScript, PostgreSQL |
| `deploy` | Serverga o'rnatish | Docker Compose, HTTPS, zaxira nusxa |

**Serverga o'rnatish: [docs/ORNATISH.md](docs/ORNATISH.md)** · Karta to'lovi: [docs/TOLOV.md](docs/TOLOV.md) · Qabul qilingan qarorlar: [docs/QARORLAR.md](docs/QARORLAR.md)

## Buyurtma qanday yuradi

1. Mijoz buyurtma beradi. Restoran ilovasida signal chalinadi.
2. Operator qabul qiladi. Shu zahoti barcha bo'sh kuryerlarga taklif boradi, birinchi bosgan oladi.
3. Kuryer restoranga keladi, oshpaz «tayyor» deb belgilaydi.
4. Naqd buyurtmada kuryer taom pulini to'laydi, operator tasdiqlaydi va buyurtmani beradi. Karta bilan to'langan bo'lsa, pul berilmaydi.
5. Kuryer yo'lga chiqadi, taksometr yonadi. Mijoz kuryerni xaritada ko'radi.
6. Kuryer yetib keladi va buyurtmani topshiradi, naqd bo'lsa jami summani oladi. Taksometr bo'yicha haqi balansiga yoziladi.
7. Mijoz olmasa, kuryer nizo ochadi va pul masalasini egasi hal qiladi.

## Ishlab chiqish

Kerak: Flutter 3.50, Node.js 22, PostgreSQL 16 yoki yangiroq.

```bash
cd server && npm ci
OWNER_PASSWORD=parol12345 DATABASE_URL=postgres://foydalanuvchi:parol@localhost/baxa npm run dev
```

```bash
flutter pub get
cd apps/customer && flutter run --dart-define=API_URL=https://test-manzil
```

Testlar:

```bash
cd server && TEST_DATABASE_URL=postgres://foydalanuvchi:parol@localhost/postgres npm test
```

```bash
cd packages/baxa_core && flutter test
```

APK yig'ish (uchalasi, imzo kaliti `KEY_PROPERTIES` orqali beriladi):

```bash
KEY_PROPERTIES=/yo'l/key.properties ./tool/apk.sh
```

## Litsenziya

Loyiha MIT litsenziyali [yandex-eats-clone](https://github.com/Gambley1/yandex-eats-clone) nusxasidan boshlangan (`LICENSE`), keyin to'liq qayta yozilgan.
Xarita ma'lumotlari: © OpenStreetMap hissadorlari.
