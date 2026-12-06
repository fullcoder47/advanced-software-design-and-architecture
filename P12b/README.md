# P12b — Two-phase commit (Dart)

Continuation of P12. Run only one practice stack at a time: they share localhost ports. Each directory has separate Docker volumes.

## Start
`dart pub get`, `dart analyze --no-fatal-warnings`, `dart test`. Then `docker compose up -d --wait`, `dart run bin/main.dart`. In another terminal run `powershell -ExecutionPolicy Bypass -File tool/live_demo.ps1` on a fresh P12b lab (Maya 500 EUR, Ali 100 EUR).

## Design
- `lib/api_two_databases.dart`: opens two PostgreSQL transactions, claims idempotency key, takes 120 EUR/night, writes reservation, calls coordinator.
- `lib/api_commit.dart`: prepare both, persist decision, then commit both. Durable commit can never be turned into abort.
- `lib/payments/src/deposit.dart`: guarded balance update and payment row.
- `db/payments.sql`: separate database, accounts and payments. `db/init.sql`: decisions table. Compose enables 10 prepared transactions on hotel, replica, payments.
- `tool/commit_cost.dart`: course benchmark (200 measured runs of each method after warm-up).
- `docs/two-databases.md`: manual crash experiment and recovery, `docs/two-phase-cost.md`: measurement record, ADR-007.

34 unit tests are defined (30 P12 regression tests + 4 new algorithm tests). Run the Docker demo separately to verify actual transactions. Recovery is manual, as in the course. Email is simulated; cancel does not refund. A prepared transaction can block another request indefinitely; this is a lab, not production banking software. Do not copy example measurements as your own.
