# P12 — Read replica and read-your-writes (Dart)

Reconstructed from the supplied P12 course guide. P11 in this repository was a simulator; this snapshot extends P10's real API with persistent idempotency and P12. Earlier practice folders are unchanged.

## Windows
Stop other practice containers first (same ports), then open Docker Desktop. From P12:
```
dart pub get
dart analyze
dart test
docker compose up -d --wait
dart run bin/main.dart
```
Expected unit checks: 30 (22 previous + 4 idempotency + 4 routing). Runtime verification not performed in the preparation environment. In a second PowerShell run `powershell -ExecutionPolicy Bypass -File tool/verify_replica.ps1` for the real replica demonstration. For lag, run `powershell -ExecutionPolicy Bypass -File tool/measure_replica.ps1`. See docs/DEMO_UZ.md for the full demonstration.

## Files
- bin/main.dart: primary, replica, Redis, queue, primary transactions.
- lib/api.dart: HTTP endpoints and cookie/header.
- lib/api_reads.dart: five-second routing.
- lib/api_idempotency.dart: unique keys and payload fingerprint.
- lib/reservations/src/postgres_store.dart: data access and exclusion rule.
- db/init.sql, db/pg_hba.conf, docker-compose.yml: tables, slot, permissions and services.
- docs/adr-006-read-replica.md: decision and trade-offs.

Local lab only: demo passwords, no authentication, no production-grade recovery or persistent email outbox. Never expose these ports to the internet.
