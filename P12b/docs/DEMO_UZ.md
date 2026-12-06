# P12b — ustozga ko‘rsatish

P12 ni to‘xtat (P12 papkasida `docker compose down`), keyin P12b ichida `docker compose up -d --wait`. `dart pub get`; `dart analyze --no-fatal-warnings`; `dart test`; `dart run bin/main.dart`. Ikkinchi terminal: `powershell -ExecutionPolicy Bypass -File tool/live_demo.ps1`. Bu skript yangi labda Maya ikki kechaga 240 EUR to‘lashini, Ali rad etilishini, retry bitta bron bo‘lishini real tekshiradi.

## 1. 2PC qo‘lda (ilova to‘xtatilgan, faqat lab)
Ikki terminal: `docker compose exec db psql -U hotel -d hotel` va `docker compose exec payments psql -U hotel -d payments`.

A: Hotel terminali:
```sql
BEGIN;
INSERT INTO reservations VALUES ('R901','Omar','omar@example.com','R8','2026-12-24','2026-12-25','Confirmed');
```
Payments terminali:
```sql
BEGIN;
UPDATE accounts SET balance=balance-120 WHERE guest_email='omar@example.com' AND balance>=120;
INSERT INTO payments VALUES ('R901','omar@example.com',120);
```
Hotel: `COMMIT;`. Payments: `\q` (COMMIT EMAS). Qayta kirib R901 bo‘yicha ikkala jadvalni tekshir: bron bor, to‘lov yo‘q. Hotel: `DELETE FROM reservations WHERE id='R901';` (lab yozuvini tozalash).

B: Yuqoridagi BEGIN/INSERT va UPDATE/INSERT ni R902 bilan takrorla. Hotel: `PREPARE TRANSACTION 'booking-R902';`. Payments: `PREPARE TRANSACTION 'payment-R902';`. Ikkalasidan `\q` bilan chiq va qayta kir. `SELECT gid FROM pg_prepared_xacts;` — ikkala promise saqlangan. Hotel: `INSERT INTO decisions(reservation_id,decision) VALUES ('R902','commit');` (autocommit). Hotel: `COMMIT PREPARED 'booking-R902';`. Payments: `COMMIT PREPARED 'payment-R902';`. Ikkala yozuvni tekshir. Natijalarni docs/two-databases.md ga yoz.

## 2. Coordinator crash
Yangi, bo‘sh sana va yetarli hisob ishlat. ` $env:HOTEL_CRASH_BETWEEN_PHASES='1' ` bilan appni boshlat. POST yubor; app commit qarorini yozgach o‘chadi. Har ikkala bazada `SELECT gid FROM pg_prepared_xacts;`, hotel bazada `SELECT * FROM decisions ORDER BY decided_at DESC;`. Faqat tegishli ID uchun qaror commit bo‘lsa COMMIT PREPARED, abort yoki tasdiqlangan no decision bo‘lsa (coordinator to‘xtagan) ROLLBACK PREPARED. Nomlarini SQL ichida aynan psql natijasidan ol. Flagni `Remove-Item Env:HOTEL_CRASH_BETWEEN_PHASES -ErrorAction SilentlyContinue` bilan olib tashla. Boshqa bron shu xona/sana uchun lock tugaguncha kutishini kuzatish mumkin.

## 3. Narx o‘lchash
`dart run tool/commit_cost.dart` — 200+200 amallar median va p95. docs/two-phase-cost.md ga o‘zingning haqiqiy raqamingni yoz.

## Savollar 36–40
36: Ikkita oddiy COMMIT orasida crash bo‘lsa bron yoki pulning faqat bittasi saqlanadi. 2PC o‘zimiz boshqaradigan ikkita DB uchun; tashqi kartaga Saga; SMS uchun Outbox.
37: Nora 500-120=380. Ali 100<120: 402. PREPARE lock saqlaydi, Omar kutadi; boshqa sana konflikt qilmaydi. Auditor ikki COMMIT PREPARED oralig‘ida qisman ko‘rinishni kuzatishi mumkin.
38: T=2*RTT+3*0.5 ms. 0.1 ms ->1.7 ms; 1 ms->3.5 ms; 80 ms->161.5 ms. 20-bron 19*T kutadi (32.3,66.5,3068.5 ms). 3PC qo‘shimcha RTT va disk xarajatini keltiradi.
39: R131 commit ikki bazada; R132 no decision va coordinator to‘xtagan -> rollback ikki bazada; R133 abort booking rollback; R134 commit payment finish. Prepared transaction o‘zicha qaror qilmaydi. 3PC partitionni hal qilmaydi.
40: ADR-007 atomiklikni kuchaytiradi, lekin prepared lock, manual recovery, max 10 promise, network latency xarajatlari bor. Tashqi to‘lovga Saga; real o‘lchov talab qilinadi.
