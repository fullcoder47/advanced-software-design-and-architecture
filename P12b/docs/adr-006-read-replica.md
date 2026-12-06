# ADR-006: read replica and read-your-writes
## Status
Accepted for the classroom design; live measurement pending.
## Context
Reads compete with writes. A replica replays WAL asynchronously. Course example: about 2 ms quiet, about 100 ms after a burst. These are NOT measurements of this project.
## Decision
- POST/DELETE and their internal reads go to primary in one transaction.
- GET /reservations/{id} and search cache misses default to replica.
- A successful 201/204 sets hotel-wrote-at. For five seconds that client reads primary. Searches still ask Redis first; cache hits have no database-source header.
- Connection failures fall back to primary. Hotel-Read-From identifies the actual database.
- Keep asynchronous replication with read-only standby.
## Consequences
Five seconds is a heuristic, not an unconditional read-your-writes guarantee. Another device has no cookie. Lag longer than five seconds can expose an old result including 404. A stale search may be cached for 30 seconds; booking still uses primary and its exclusion constraint. Frozen queries are not fully protected by connection timeout. An unreplicated committed booking may be lost if primary is destroyed. Monitor replication lag, slot WAL and primary load.
## Rejected
All reads on primary: no offload. Synchronous remote_apply: higher latency and writes can wait while replica is down. LSN routing: precise but more coordination; revisit if lag exceeds the window or primary read load is excessive.
