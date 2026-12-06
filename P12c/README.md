# P12c — Saga, transactional outbox, version vectors (Dart)

Separate continuation snapshot. Stop the preceding practice stack before starting this one; ports overlap. The payments service now simulates an external card company, and Redis broker is separate from the cache.

## Start
`dart pub get`, `dart analyze --no-fatal-warnings`, `dart test`; `docker compose up -d --wait`; `dart run bin/main.dart`. In another terminal run `powershell -ExecutionPolicy Bypass -File tool/live_demo.ps1` on a fresh P12c lab. The script uses the seeded guest accounts.

## Code map
- `lib/api_saga.dart`: hold -> charge -> confirm, state in saga_runs; cancel + release key before refund; startup recovery and in-tray.
- `lib/api_card.dart`: charge/refund commit on the card database, stable c-R... and r-R... request IDs.
- `lib/notifications/src/outbox.dart`: locked oldest unsent note, publish then mark. `broker.dart`: Redis Streams, pending delivery first, ACK. `email_service.dart`: deduplication by note_id and ACK after commit.
- `lib/reservations/src/versions.dart`: compare and merge counters; `lib/api_versions.dart`: atomic edit, stale refusal, clash record, GET /in-tray.
- `db/init.sql`: Pending and Confirmed hold nights; outbox/emails/saga_runs/clashes. `db/payments.sql`: closed cards and charges ledger.
- `PUT /reservations/{id}/special-request` JSON: `{ "specialRequest": "Quiet room", "basedOn": {} }`. `GET /reservations/{id}` includes version and text; `GET /in-tray` lists unfinished/stuck runs.

48 unit test definitions (30 regression + 18 new algorithm/domain tests); not a claim of executed tests. Older regression tests use the P12 in-memory API, while the live demo checks the new database path. See docs/DEMO_UZ.md and experiment templates. Email and card provider are simulated. Outbox prevents losing the obligation, but a crash after external email send and before SQL commit can duplicate an actual email. Manual recovery of refused refunds is required. Startup recovery is not continuous. No authentication in this local lab.
