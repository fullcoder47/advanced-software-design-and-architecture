# Outbox experiment record
Step 1: P12b slow simulated email (HOTEL_EMAIL_SECONDS=10); book and kill app within 10 seconds. Record booking, balance, stats. Actual: pending.
Step 2: stop broker, book, inspect unsent outbox; restart broker, inspect sent and emails. Actual: pending.
Step 2b: HOTEL_CRASH_BEFORE_MARK=1; book, app exits after XADD; restart without flag; inspect notes and emails. Actual: pending.
Expected: obligation survives, duplicate deliveries can occur, committed email log deduplicates; external send before log commit remains a duplicate window.
