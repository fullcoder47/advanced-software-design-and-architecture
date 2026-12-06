# ADR-007 — two-phase commit
Decision: booking and 120 EUR per night deposit are one distributed operation on two databases the hotel controls. Prepare both, persist immutable decision in decisions, then finish. A refusal before commit means abort; if the commit decision may have been persisted, keep the promises and inspect the log. Normal declines return 402; failed prepare returns 503; uncertain finishing returns 503 InDoubt, not a second charge. Cancellation does not refund deposits (course rule).
Consequences: more durable writes, more round trips and longer locks; prepared transactions survive crashes and may block other bookings. Max 10 prepared transactions on all three servers. No automatic recovery in P12b; operator inspects pg_prepared_xacts and decisions. A single database transaction is preferable when ownership allows. An external card company cannot participate in PREPARE; revisit for saga.
Evidence: run the real demo and commit-cost benchmark locally; actual values pending.

Superseded for external card charges by ADR-008.
