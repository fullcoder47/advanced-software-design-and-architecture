# Saga experiment record
Normal: 201, done, one charge and one outbox note. Ali insufficient: 402, Cancelled, no charge, key freed. Actual: pending.
Crash after charge: HOTEL_CRASH_AFTER_CHARGE=1, charge exists, run room_reserved, reservation Pending. Stop flag, withdraw room, restart. Expected: Cancelled, compensating, then compensated; closed card -> stuck. Actual: pending.
Crash after refund: HOTEL_CRASH_AFTER_REFUND=1; restart without flag; same r-R... returns prior result, no second refund. Actual: pending.
In-tray: GET /in-tray; record unfinished/stuck rows. Actual: pending.
