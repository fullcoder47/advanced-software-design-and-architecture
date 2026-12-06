# ADR-005: idempotent booking
## Context
P11 in this repository is an in-memory teaching simulator. P12 integrates its rule into the actual API.
## Decision
Optional Idempotency-Key; SHA-256 of the five canonical booking fields; claim the unique key and save the reservation in the same primary transaction. Successful keys are retained for 24 hours. Repeat returns original booking; different payload returns 409; rejected booking releases the claim.
## Consequences
Concurrent retries wait for the first transaction; sequence gaps are normal. Notifications are enqueued after commit, but in memory and can be lost. Keys are not authentication: production needs caller scoping, expiration cleanup and a client retry policy.
