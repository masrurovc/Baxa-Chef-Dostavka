# Qabul qilingan qarorlar

Restoran egasi bilan kelishilgan qoidalar. O'zgartirishdan oldin shu yerni ko'ring.

- **To'lov:** faqat naqd. Kuryer taom pulini restoranga o'zi to'laydi, keyin mijozdan taom puli va yetkazish haqini oladi. Yetkazish haqi to'liq kuryerniki.
- **Mijoz rad etsa:** nizo ochiladi, har bir holatni egasi alohida hal qiladi.
- **Kuryerlar:** faqat restoran hisob ochgan kuryerlar. Taklif restoran qabul qilgandan keyin hammaga birdan boradi, birinchi bosgan oladi. Bir vaqtda bitta buyurtma.
- **Taksometr:** kuryer ilovasi ichida. Qoidani restoran qo'yadi, hisobni server qiladi, kuryer o'zgartira olmaydi. Yo'l haqi taxminiy narxdan belgilangan foizdan ortiq oshmaydi. Kutish haqi bepul daqiqalardan keyin alohida qo'shiladi va faqat kuryer manzilga 500 m dan yaqin bo'lsa hisoblanadi.
- **Uzoq manzil:** buyurtma belgi bilan keladi, restoran qabul qiladi yoki rad etadi.
- **Olib ketish va stol band qilish:** restoran qo'ng'iroq qilib tasdiqlaydi. Stol so'rov orqali, taom oldindan buyurtma qilinmaydi.
- **Kirish:** Telegram bot orqali. Birinchi buyurtmadan oldin telefon raqami Telegram «Verification Codes» kodi bilan tasdiqlanadi.
- **Yozishma:** ilova va bot sinxron. Buyurtma holati faqat ilova bildirishnomasi bilan keladi.
- **Restoran rollari:** egasi, operator, oshpaz.
- **Menyu:** porsiya variantlari va pullik qo'shimchalar, uch til (o'zbek, rus, ingliz). Yopiq paytda buyurtma berilmaydi.
- **Texnik:** Linux VPS, `baxachef.uz`, OpenStreetMap. Android ilovalar APK bo'lib tarqatiladi, iOS kodi tayyor turadi.

## Ishlab chiqishda qo'shilgan qoidalar

Bular kelishuvda aytilmagan, sozlamalardan o'zgartiriladi yoki o'chiriladi:

- Restoran 15 daqiqa javob bermasa, buyurtma o'zi yopiladi (`0` yozilsa o'chadi).
- 5 daqiqada kuryer topilmasa, operator ogohlantiriladi va qo'lda biriktirishi mumkin.
- 10 daqiqa aloqasi yo'q kuryer liniyadan chiqariladi.
- Bitta mijozda bir vaqtda ko'pi bilan 3 ta faol buyurtma va 5 ta band.
- Botdagi «Bu men emasman» tugmasi begona qurilmani hisobdan chiqaradi.
