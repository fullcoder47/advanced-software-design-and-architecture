# P12c — ustozga ko‘rsatish

P12b ni o‘sha papkada `docker compose down` bilan to‘xtat. P12c da `docker compose up -d --wait`, `dart pub get`, `dart analyze --no-fatal-warnings`, `dart test`, `dart run bin/main.dart`. Ikkinchi terminalda `powershell -ExecutionPolicy Bypass -File tool/live_demo.ps1`. Yangi, bo‘sh labga mo‘ljallangan: 201, 402, bir xil key, 240 EUR charge, outbox/email, stale/clash sinovlari.

## Outbox
Broker alohida Redis 6380. `docker compose stop broker` qil, yangi sana uchun yetarli puli bor mehmonni POST qil (docs/requests/*.json). `docker compose exec db psql -U hotel -d hotel -c "SELECT id,reservation_id,sent FROM outbox;"`. Broker o‘chiq bo‘lsa note unsent qoladi. `docker compose start broker` — relay note yuboradi. `SELECT * FROM emails;` bilan dalilni ko‘r. Crash flag: appni `HOTEL_CRASH_BEFORE_MARK=1` bilan boshlat, yangi bron yubor, keyin flagni olib restart qil. Broker note takrorlanishi mumkin; emails note_id unique. Tashqi email yuborish va SQL commit oralig‘ida duplicate mumkin.

## Saga crash va refund
Appni ` $env:HOTEL_CRASH_AFTER_CHARGE='1' ` bilan boshlat. Nora yoki Omar bilan bo‘sh xona/sanaga POST. App charge dan keyin o‘chadi. `SELECT * FROM saga_runs;` — room_reserved; reservations Pending; payments.charges c-R... charge. Hotel psql: `UPDATE rooms SET in_service=false WHERE number='R8';` (bron R8 bo‘lsa). Flagni olib restart qil: `Remove-Item Env:HOTEL_CRASH_AFTER_CHARGE -ErrorAction SilentlyContinue`. Startup recovery c-R... ni qayta so‘raydi; ikki marta pul yechilmaydi. Confirm refused bo‘lsa Cancelled + refund. Closed card variant: restart oldidan payments psql da `UPDATE accounts SET closed=true WHERE guest_email='nora@example.com';` (Nora bron qilgan bo‘lsa). `/in-tray` stuck holatini ko‘rsatadi. Faqat labda bularni bajar. Testdan keyin xona/card holatini tikla. `HOTEL_CRASH_AFTER_REFUND=1` refunddan keyin state yozilishidan oldin crash qiladi; restartda r-R... o‘zgarmaydi.

## Version vector
Confirmed ID uchun `PUT /reservations/{id}/special-request`:
1. `{ "specialRequest":"Quiet room", "basedOn":{} }` -> 200, A:1.
2. `{ "specialRequest":"Late checkout", "basedOn":{} }` -> 409 VersionStale.
3. `{ "specialRequest":"Extra bed", "basedOn":{"B":1} }` -> 409 EditClash. `SELECT * FROM clashes;` — ikki matn saqlanadi.

## Savollar 41–45
41: RAM queue crashda yo‘qoladi; outbox saqlanadi; publish-before-mark duplicate olib kelishi mumkin; email log commitdan oldin crash bo‘lsa tashqi email takrorlanishi mumkin. Test: shu to‘rtta crash nuqtasi, unsent soni, eng eski note yoshi, duplicate/retry.
42: Tablet soati 300 ms orqada, LWW laptopni tanlaydi. Lamport sababiy tartibni beradi, ammo concurrency aniq ajratilmaydi. Vector: {A:2,B:1} older; {A:3,B:1} same; {A:3,B:2} newer; {A:2,B:2} clash. Laptop A:4,B:1 bo‘lsa tablet A:3,B:2 concurrent. Payment ledger ustidan yozilmaydi.
43: R142 refunddan keyin crash bo‘lsa o‘sha r-R142 qayta yuboriladi; yangi refund emas. Closed card -> stuck; timeout -> compensating. 3000*7*1%*1%=2.1 muammoli refund/hafta. Finance/support in-trayni kuzatadi.
44: Fraud check bron orchestration ichida, loyalty BookingConfirmed event orqali choreography. Pending xona ushlab turadi, sotilgan sifatida hisoblanmaydi. Timeout va recovery kerak.
45: Offline special request mumkin; offline confirmed booking double bookingga olib keladi. Xonani primary atomar qaror qiladi. Offline draft va keyin sinxronlash, conflict va audit to‘g‘ri yechim.
