# Two-phase commit measurement
Run `dart run tool/commit_cost.dart` on the local laptop against the disposable lab database. The program alternates methods, warms up 20 times, measures 200 of each, and reports median and p95. Record actual output.

| Method | median ms | p95 ms |
|---|---|---|
| sequential commits | pending | pending |
| two-phase commit | pending | pending |

Course example: 5.2 ms versus 12.8 ms median (not this laptop's measurement). More durable writes and round trips hold locks longer. The benchmark uses scratch tables, not live booking traffic.
