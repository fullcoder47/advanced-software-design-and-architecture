# Two databases — experiment record
Use a fresh disposable P12b database. Do not run against real data. Follow docs/DEMO_UZ.md. Record actual psql output; entries below are expected, not measured.

## Step 2 A: two ordinary commits
Commit R901 in hotel; exit payments connection before COMMIT. Expected: R901 Confirmed, no payment, balance unchanged. Actual: pending.

## Step 2 B: prepare both
Prepare booking-R902 and payment-R902, quit both sessions, reconnect. Expected: both appear in pg_prepared_xacts. Write decision commit, then COMMIT PREPARED on both. Actual: pending.

## Step 5: crash and recover
Start with HOTEL_CRASH_BETWEEN_PHASES=1. After request dies, inspect decisions and pg_prepared_xacts; resolve only this lab transaction by durable decision, never arbitrarily. Actual: pending.
