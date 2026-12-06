# Replica lag — P12
Actual measurements pending. Do not claim course laptop numbers as your own.
| Run | Quiet lag / bytes | After 200,000 rows lag / bytes | One second later lag / bytes |
|---|---|---|---|
| 1 | pending | pending | pending |
| 2 | pending | pending | pending |
| 3 | pending | pending | pending |

bytes_behind measures outstanding WAL; replay_lag describes the last confirmed replay and can still show the old quiet figure.
Async stopped replica: pending live verification.
Synchronous remote_apply stopped replica: pending live verification.
Run tool/measure_replica.sql three times and fill in actual output.
