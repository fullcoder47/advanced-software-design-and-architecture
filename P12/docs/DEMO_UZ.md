# P12 — Windows PowerShell va ustozga demo

Bu alohida P12 lab, P01–P11 o'zgarmaydi. Oldingi practice serveri va Docker containerlari bir xil portlarni ishlatadi. Avval o'sha practice papkasida Ctrl+C, `docker compose down` (volumelarni o'chirmang). Docker Desktop Engine running bo'lsin.

## 1. Unit test va Docker

P12 papkasida:

```powershell
dart pub get
dart analyze --no-fatal-infos --no-fatal-warnings
dart test
docker compose up -d --wait
docker compose ps
docker compose exec db psql -U hotel -d hotel -c "SELECT state,sync_state FROM pg_stat_replication;"
docker compose exec replica psql -U hotel -d hotel -c "SELECT pg_is_in_recovery();"
docker compose exec replica psql -U hotel -d hotel -c "INSERT INTO rooms VALUES ('R9','Suite');"
```

Kutiladi: +30 test, streaming | async, t, va oxirgi INSERT uchun read-only transaction xatosi (bu to'g'ri natija). P12 uchun yangi compose volume bo'ladi. Eski bazani `down -v` bilan o'chirmang. Agar oldin P12 ni boshqa schema bilan ishga tushirgan bo'lsangiz, zaxiralang va faqat yangi, bo'sh lab projectidan foydalaning.

## 2. Replica lag: uchta haqiqiy o'lchov

```powershell
powershell -ExecutionPolicy Bypass -File tool/measure_replica.ps1
```

`docs/replica-lag-output.txt` ichidagi natijalarni `docs/replica-lag.md` jadvaliga ko'chiring. Course laptopdagi 2, 3, 92 ms va 32 102 352 bytes faqat misol. `bytes_behind` ayni paytdagi WAL masofasi; `replay_lag` oldingi tasdiqlangan o'lchov bo'lishi mumkin.

## 3. Server va 5 soniyalik cookie

Birinchi terminal:

```powershell
dart run bin/main.dart
```

Ikkinchi terminal, P12 papkasida:

```powershell
powershell -ExecutionPolicy Bypass -File tool/verify_replica.ps1
```

Skript replica replay'ni pause qiladi, yangi demo bron yaratadi va cookie bilan 200 primary, cookiesiz 404 replica, 6 soniyadan keyin 404 replica ekanini tekshiradi. Bir xil Idempotency-Key qayta yuborilganda bir xil ID qaytishini tekshiradi. Oxirida replay'ni resume qiladi va demo bronni cancel qiladi. Raqam har run'da turli bo'lishi mumkin. To'xtab qolsa qo'lda `docker compose exec replica psql -U hotel -d hotel -c "SELECT pg_wal_replay_resume();"`.

## 4. Async replica o'chsa

`docker compose stop replica` ni bajar. Mavjud reservation ID (masalan, yuqoridagi demo ID) bilan cookiesiz `curl.exe -i http://localhost:5080/reservations/R101` (R101 o'rniga haqiqiy ID). `Hotel-Read-From: primary` kutiladi. Boshqa, bo'sh sanaga POST berish hali ishlaydi. `docker compose start replica` va `SELECT state,sync_state FROM pg_stat_replication;` orqali qayta streaming bo'lishini tekshir. Natijani `docs/replica-lag.md` ga yoz.

## 5. Synchronous tajriba (faqat o'quv bazasida!)

Terminal 3 da `docker compose exec db psql -U hotel -d hotel`. Alohida SQL statementlar:

```sql
ALTER SYSTEM SET synchronous_standby_names = '*';
ALTER SYSTEM SET synchronous_commit = 'remote_apply';
SELECT pg_reload_conf();
SELECT state, sync_state FROM pg_stat_replication;
```

`sync` bo'lgach P12 API terminalini Ctrl+C bilan to'xtatib, qayta ishga tushir (yangi connectionlar settingni oladi). Ikkinchi terminalda `docker compose stop replica`. Bo'sh sana tanla. Namuna `docs/requests/ali-r7.json` ni tekshir: oldin band bo'lmagan bo'lsin. `curl.exe -i --max-time 10 -X POST http://localhost:5080/reservations -H "Content-Type: application/json" -H "Idempotency-Key: p12-sync-unique-1" --data-binary "@docs/requests/ali-r7.json"`.

Kutiladi: client timeout, primary hali commit tasdiqlashini kutadi. psql terminalida:

```sql
SELECT wait_event, state, query FROM pg_stat_activity WHERE wait_event = 'SyncRep';
SELECT count(*) FROM reservations WHERE guest_name = 'Ali';
```

`docker compose start replica` qil. SyncRep tugashi va yangi bronni primary'da topish mumkin. Qayta so'rov bo'lsa o'sha idempotency key'ni ishlat. Agar tajriba boshlanishida Ali bronlari mavjud bo'lsa, oldingi va keyingi count farqini solishtir. Keyin **albatta async holatni tikla**, psql da:

```sql
ALTER SYSTEM RESET synchronous_standby_names;
ALTER SYSTEM RESET synchronous_commit;
SELECT pg_reload_conf();
SELECT state, sync_state FROM pg_stat_replication;
```

API'ni qayta ishga tushir. Kutiladi: streaming | async. O'lchov va tajribani hujjatga yoz. `\q` psql'dan chiqish. Lab tugasa `Ctrl+C`, `docker compose down`.

## Ustozga og'zaki

Primary writes, replica reads. The replica replays WAL asynchronously, so it can return stale data. A short-lived cookie routes recent writers to the primary. All booking checks and writes remain on the primary. A cache miss can still produce stale search results; the primary exclusion constraint prevents double bookings. If the replica stops, reads fall back to primary. The five-second window is a heuristic, not a guarantee under long lag or across devices.

## Tekshiruv maqomi

30 test ta'rifi mavjud; Dart SDK va Docker bu tayyorlash muhitida yo'q, shuning uchun real execution natijasi hozircha tasdiqlanmagan. O'lchov jadvali ataylab to'ldirilmagan. GitHub push connector 403 ruxsat xatosi berdi; root'dagi PUSH_P12.ps1 mahalliy Git orqali tekshirib push qiladi.
