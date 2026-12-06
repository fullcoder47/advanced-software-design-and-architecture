// P12: routing is per client, not stored in a server instance.
import 'dart:async';
import 'package:shelf/shelf.dart';
import 'reservations/reservations.dart';

enum ReadFrom { replica, primary }
const cookieName = 'hotel-wrote-at';
const readFromHeader = 'hotel-read-from';

class ReadAnswer<T> {
  ReadAnswer(this.value, this.from);
  final T value;
  final ReadFrom from;
}
typedef ReadWork = Future<ReadAnswer<T>> Function<T>(
    ReadFrom wanted, FutureOr<T> Function(BookingService) work);

class ReadYourWrites {
  ReadYourWrites(this.now, this.window) {
    if (window.inSeconds < 1) throw ArgumentError('Window must be at least one second');
  }
  final DateTime Function() now;
  final Duration window;

  Response remember(Response response) => response.change(headers: {
    'set-cookie': '$cookieName=${now().millisecondsSinceEpoch}; '
        'Max-Age=${window.inSeconds}; Path=/; HttpOnly; SameSite=Lax'
  });

  ReadFrom choose(Request request) {
    for (final pair in (request.headers['cookie'] ?? '').split(';')) {
      final eq = pair.indexOf('=');
      if (eq < 1 || pair.substring(0, eq).trim() != cookieName) continue;
      final text = pair.substring(eq + 1).trim();
      if (!RegExp(r'^[0-9]{1,16}$').hasMatch(text)) break;
      final stamp = int.tryParse(text);
      if (stamp == null || stamp > 8640000000000000) break;
      final age = now().difference(DateTime.fromMillisecondsSinceEpoch(stamp, isUtc: true));
      if (age >= Duration.zero && age < window) return ReadFrom.primary;
    }
    return ReadFrom.replica;
  }
}
