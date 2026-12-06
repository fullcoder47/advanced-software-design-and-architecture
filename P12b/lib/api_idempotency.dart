// P11 bridge: same key and payload return one successful booking.
import 'dart:async';
import 'package:postgres/postgres.dart' hide DateRange;
import 'reservations/reservations.dart';
import 'rooms/rooms.dart';

class KeyConflict implements Exception {}
typedef BookWork = Future<BookingResult> Function(
    String? key, String hash, Guest guest, Room room, DateRange stay);

// For unit tests only. Each pending key shares one Future.
class MemoryKeys {
  final _entries = <String, ({String hash, Future<BookingResult> result, DateTime expires})>{};
  Future<BookingResult> run(String key, String hash, Future<BookingResult> Function() work) async {
    final now = DateTime.now();
    _entries.removeWhere((_, entry) => !now.isBefore(entry.expires));
    final previous = _entries[key];
    if (previous != null) {
      if (previous.hash != hash) throw KeyConflict();
      return previous.result;
    }
    final pending = Completer<BookingResult>();
    _entries[key] = (hash: hash, result: pending.future, expires: now.add(const Duration(hours: 24)));
    unawaited(Future<void>(() async {
      try {
        final result = await work();
        if (result.outcome != 'Accepted') _entries.remove(key);
        pending.complete(result);
      } catch (error, stack) {
        _entries.remove(key);
        pending.completeError(error, stack);
      }
    }));
    return pending.future;
  }
}

// The caller supplies the SAME transaction as the reservation insert.
class PostgresKeys {
  PostgresKeys(this.tx);
  final Session tx;

  Future<BookingResult> run(String key, String hash, Future<BookingResult> Function() work) async {
    await tx.execute(Sql.named('DELETE FROM idempotency_keys WHERE key = @key AND expires_at <= now()'),
        parameters: {'key': key});
    final claimed = await tx.execute(Sql.named(
      'INSERT INTO idempotency_keys (key, payload_hash) VALUES (@key, @hash) '
      'ON CONFLICT (key) DO NOTHING RETURNING key'), parameters: {'key': key, 'hash': hash});
    if (claimed.isEmpty) {
      // A conflicting insert waits for the first transaction. This new SELECT sees its commit.
      final rows = await tx.execute(Sql.named(
        'SELECT payload_hash, reservation_id, notification_failed FROM idempotency_keys WHERE key = @key'),
        parameters: {'key': key});
      if (rows.isEmpty) throw StateError('Key disappeared during retry');
      final row = rows.first;
      if (row[0] != hash) throw KeyConflict();
      return BookingResult('Accepted', row[1] as String, row[2] as bool);
    }
    final result = await work();
    if (result.outcome == 'Accepted') {
      await tx.execute(Sql.named(
        'UPDATE idempotency_keys SET reservation_id = @id, notification_failed = @failed WHERE key = @key'),
        parameters: {'key': key, 'id': result.reservationId!, 'failed': result.notificationFailed});
    } else {
      await tx.execute(Sql.named('DELETE FROM idempotency_keys WHERE key = @key'), parameters: {'key': key});
    }
    return result;
  }
}
