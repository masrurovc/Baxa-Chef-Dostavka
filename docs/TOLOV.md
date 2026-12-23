# Karta to'lovini ulash

Ilova va serverda karta to'lovi tayyor: to'lov ochish, holatni tekshirish, pulni qaytarish, hisobotlar. Yetishmayotgani bittagina narsa: Ipak Yo'li bankining API manzili va so'rov formati. Bank ulanmaguncha mijoz ilovasida «Karta orqali: tez orada» deb turadi va faqat naqd ishlaydi.

## Bankdan so'raladigan narsalar

1. Internet-ekvayring (e-commerce) shartnomasi va **API hujjati** (PDF yoki havola).
2. **Test muhiti**: manzil, kalitlar va test kartalari.
3. Hujjatda shu to'rtta amal borligini tekshiring:
   - to'lov yaratish va mijoz uchun to'lov sahifasi havolasini olish;
   - to'lov holati va summasini so'rash;
   - pulni qaytarish, **qisman qaytarish** ham;
   - to'lov tugaganda bizga xabar yuborish (callback, webhook).
4. Bank bizdan so'raydigan manzillar:
   - callback: `https://api.baxachef.uz/pay/callback/ipakyuli`
   - qaytish sahifasi: `https://api.baxachef.uz/pay/done`
5. Bank IP manzilni ro'yxatga olsa, serverning IP manzilini bering.

Kalit va parollarni chatga yozmang: ular faqat serverdagi `deploy/.env` faylida turadi.

## Dasturchi uchun

Bank bitta fayl bilan ulanadi: `server/src/payments.ts` dagi `Provider` interfeysini bajaring (`create`, `status`, `refund`, `callback`) va `PROVIDERS` ro'yxatiga qo'shing. Namuna: `server/src/pay-sandbox.ts`. Keyin `.env` ga `PAYMENT_PROVIDER=ipakyuli` va kalitlar yoziladi.

Server kafolatlaydigan qoidalar, ularni buzmang:

- Bank xabari faqat turtki. Pul tushganini va summasini server doim `status` bilan bankning o'zidan so'raydi.
- `create` va `refund` ga beriladigan `key` takrorlanishi mumkin: bank ikkinchi to'lov ochmasligi va ikkinchi marta qaytarmasligi shart. Bank buni qo'llamasa, adapter avval holatni tekshirsin.
- Tashqi so'rovlarga vaqt chegarasi qo'ying (60 soniyadan kam): qaytarish 2 daqiqadan keyin qayta uriniladi.
- Summa butun so'mda. Bank tiyinda ishlasa, adapter 100 ga ko'paytiradi.

Sinov: `PAYMENT_PROVIDER=sandbox ALLOW_TEST_PAYMENTS=yes`. Bu rejimda har kim bepul «to'lay» oladi, **ishlayotgan serverda yoqmang**.
