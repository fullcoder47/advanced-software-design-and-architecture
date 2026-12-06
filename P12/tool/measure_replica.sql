\timing on
SELECT replay_lag, pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn) AS bytes_behind FROM pg_stat_replication;
CREATE TABLE lag_test (id int, note text);
INSERT INTO lag_test SELECT g, repeat('x',100) FROM generate_series(1,200000) g;
SELECT replay_lag, pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn) AS bytes_behind FROM pg_stat_replication;
SELECT pg_sleep(1);
SELECT replay_lag, pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn) AS bytes_behind FROM pg_stat_replication;
DROP TABLE lag_test;
