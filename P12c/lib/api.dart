// lib/api.dart
/// The HTTP API: three endpoints that turn HTTP requests into BookingService calls and back,
/// and GET /stats with what the searches cost.
/// It lives outside the four modules and uses only their public contracts. bin/main.dart decides
/// which store the endpoints use, through the unit of work.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'api_reads.dart';
import 'api_idempotency.dart';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'api_cache.dart';
import 'notifications/notifications.dart';
import 'reservations/reservations.dart';
import 'rooms/rooms.dart';

/// Runs one request's work with a BookingService, then saves whatever changed.
typedef UnitOfWork = Future<T> Function<T>(FutureOr<T> Function(BookingService service) work);

const fields = ['guestName', 'guestEmail', 'room', 'checkIn', 'checkOut'];
const bodyDetail = 'The body must be JSON with guestName, guestEmail, room, checkIn and checkOut.';
const dateDetail = 'checkIn and checkOut must be dates such as 2026-11-12.';

// The four counters of GET /stats. A plain ++ is exact: Dart runs every request on one isolate.
class Stats {
  int searches = 0;
  int databaseQueries = 0;
  int cacheHits = 0;
  int cacheMisses = 0;

  Map<String, int> toJson() => {
        'searches': searches,
        'databaseQueries': databaseQueries,
        'cacheHits': cacheHits,
        'cacheMisses': cacheMisses,
      };
}

// Passes every call on to the real store and counts it: each call is one question to the database.
class CountingReservationStore implements ReservationStore {
  CountingReservationStore(this._store, this._stats);

  final ReservationStore _store;
  final Stats _stats;

  @override
  FutureOr<int> get count {
    _stats.databaseQueries++;
    return _store.count;
  }

  @override
  FutureOr<String> nextReservationId() => _store.nextReservationId();

  @override
  FutureOr<bool> hasOverlap(Room room, DateRange stay) {
    _stats.databaseQueries++;
    return _store.hasOverlap(room, stay);
  }

  @override
  FutureOr<void> save(Reservation reservation) {
    _stats.databaseQueries++;
    return _store.save(reservation);
  }

  @override
  FutureOr<Reservation?> find(String id) {
    _stats.databaseQueries++;
    return _store.find(id);
  }

  @override
  FutureOr<int> countConfirmed(Room room, DateRange stay) {
    _stats.databaseQueries++;
    return _store.countConfirmed(room, stay);
  }
}

Response json(int status, Object? body) =>
    Response(status, body: jsonEncode(body), headers: {'content-type': 'application/json'});

// Problem details (RFC 9457): every error has the same three keys.
Response problem(int status, String title, String detail) => Response(status,
    body: jsonEncode({'title': title, 'status': status, 'detail': detail}),
    headers: {'content-type': 'application/problem+json'});

// A date written exactly like 2026-11-12, otherwise null.
DateTime? parseDate(Object? text) {
  if (text is! String || !RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(text)) return null;
  final day = DateTime.tryParse('${text}T00:00:00Z');
  return day != null && day.toIso8601String().startsWith(text) ? day : null;
}

// Turns a booking answer into an HTTP status code and a JSON body (L04).
Response toHttp(BookingResult result) {
  if (result.outcome == 'Accepted') {
    return json(201, {
      'id': result.reservationId,
      'status': 'Confirmed',
      'notificationFailed': result.notificationFailed
    });
  }
  if (result.outcome == 'Unavailable') {
    return problem(409, 'Unavailable', 'The room is booked for at least one night of this stay.');
  }
  if (result.outcome == 'BookingInProgress') return json(202, {'id':result.reservationId,'status':'Pending'});
  if (result.outcome == 'RoomWithdrawn') return problem(409,'RoomWithdrawn','Room was withdrawn; check refund status.');
  if (result.outcome == 'DepositUnconfirmed') return problem(503,'DepositUnconfirmed','Charge status is unknown; compensation is recorded.');
  if (result.outcome == 'DepositDeclined') return problem(402, 'DepositDeclined', 'Not enough money or no account.');
  if (result.outcome == 'NotBooked' || result.outcome == 'PaymentsUnavailable') return problem(503, result.outcome, 'The booking could not finish.');
  if (result.outcome == 'InDoubt') return problem(503, 'InDoubt', 'The decision may be durable. Check the coordinator log before retrying.');
  return problem(400, 'InvalidDates', 'checkOut must be after checkIn.');
}

Handler createApi(List<Room> rooms, UnitOfWork unitOfWork, Stats stats, AvailabilityCache cache, {NotificationCounts Function()? notificationCounts, ReadWork? reads, ReadYourWrites? ownWrites, BookWork? book}) {
  final router = Router();
  final own = ownWrites ?? ReadYourWrites(DateTime.now, const Duration(seconds: 5));
  final memoryKeys = MemoryKeys();
  Future<ReadAnswer<T>> read<T>(ReadFrom wanted, FutureOr<T> Function(BookingService) work) async {
    if (reads != null) return reads<T>(wanted, work);
    return ReadAnswer(await unitOfWork(work), wanted);
  }
  Future<BookingResult> bookDefault(String? key, String hash, Guest guest, Room room, DateRange stay) {
    Future<BookingResult> work() => unitOfWork((service) => service.reserve(guest, room, stay));
    return key == null ? work() : memoryKeys.run(key, hash, work);
  }

  router.get('/openapi.yaml', (Request request) {
    return Response.ok(File('docs/openapi.yaml').readAsStringSync(),
        headers: {'content-type': 'application/yaml'});
  });

  router.get('/stats', (Request request) {
    final counts = notificationCounts?.call();
    return json(200, {...stats.toJson(), if (counts != null) ...{
      'notificationsAccepted': counts.accepted,
      'notificationsRejected': counts.rejected,
      'notificationsCompleted': counts.completed,
      'notificationsQueued': counts.queued,
    }});
  });

  router.get('/rooms/availability', (Request request) async {
    final query = request.url.queryParameters;
    final checkIn = parseDate(query['checkIn']);
    final checkOut = parseDate(query['checkOut']);
    if (checkIn == null || checkOut == null) return problem(400, 'InvalidDates', dateDetail);
    final stay = DateRange(checkIn, checkOut);
    if (!stay.isValid()) return problem(400, 'InvalidDates', 'checkOut must be after checkIn.');
    final limitText = query['limit'] ?? '20';
    final limit = int.tryParse(limitText) ?? 0;
    if (!RegExp(r'^[0-9]{1,3}$').hasMatch(limitText) || limit < 1 || limit > 100) {
      return problem(400, 'InvalidRequest', 'limit must be a whole number from 1 to 100.');
    }

    stats.searches++;
    // Cache-aside (L04): Redis first; only on a miss ask PostgreSQL, then keep a copy.
    final key = await cache.key(query['checkIn']!, query['checkOut']!);
    final cached = await cache.get(key);
    final List<Room> free;
    ReadFrom? source;
    if (cached != null) {
      stats.cacheHits++;
      final numbers = cached.split(',');
      free = rooms.where((room) => numbers.contains(room.number)).toList();
    } else {
      stats.cacheMisses++;
      final result = await read(own.choose(request), (service) => service.findFreeRooms(stay));
      free = result.value;
      source = result.from;
      await cache.set(key, (free.map((room) => room.number).toList()..sort()).join(','));
    }
    // Cursor pagination (L04): the rooms after the last one the client has seen, in text order.
    final after = query['after'] ?? '';
    final rest = free.where((room) => room.number.compareTo(after) > 0).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    final page = rest.take(limit).toList();
    return json(200, {
      'checkIn': query['checkIn'],
      'checkOut': query['checkOut'],
      'rooms': [
        for (final room in page) {'number': room.number, 'type': room.type}
      ],
      'next': rest.length > page.length ? page.last.number : null,
    }).change(headers: {if (source != null) readFromHeader: source.name});
  });

  router.post('/reservations', (Request request) async {
    if (request.mimeType != 'application/json') return problem(400, 'InvalidRequest', bodyDetail);
    Object? json;
    try {
      json = jsonDecode(await request.readAsString());
    } on FormatException {
      return problem(400, 'InvalidRequest', bodyDetail);
    }
    final body = json is Map ? json : const {};
    if (!fields.every((field) => body[field] is String && body[field] != '')) {
      return problem(400, 'InvalidRequest', bodyDetail);
    }
    final checkIn = parseDate(body['checkIn']);
    final checkOut = parseDate(body['checkOut']);
    if (checkIn == null || checkOut == null) return problem(400, 'InvalidDates', dateDetail);
    final room = rooms.where((room) => room.number == body['room']).firstOrNull;
    if (room == null) return problem(400, 'UnknownRoom', 'There is no room ${body['room']}.');

    final guest = Guest(body['guestName'] as String, body['guestEmail'] as String);
    final key = request.headers['idempotency-key'];
    if (key != null && (key.trim().isEmpty || key.length > 200)) {
      return problem(400, 'InvalidRequest', 'Idempotency-Key must contain 1 to 200 characters.');
    }
    final hash = sha256.convert(utf8.encode(jsonEncode([for (final field in fields) body[field]]))).toString();
    final BookingResult result;
    try {
      result = await (book ?? bookDefault)(key, hash, guest, room, DateRange(checkIn, checkOut));
    } on KeyConflict {
      return problem(409, 'KeyConflict', 'This idempotency key belongs to a different request.');
    }
    if (result.outcome == 'Accepted') {
      try { await cache.invalidate(); } catch (e) { print('Cache invalidation failed: $e'); }
    }
    final response = toHttp(result);
    return response.statusCode == 201 ? own.remember(response) : response;
  });

  router.delete('/reservations/<id>', (Request request, String id) async {
    final cancelled = await unitOfWork((service) => service.cancel(id));
    if (!cancelled) return problem(404, 'NotFound', 'There is no confirmed reservation $id.');
    try { await cache.invalidate(); } catch (e) { print('Cache invalidation failed: $e'); }
    return own.remember(Response(204));
  });

  router.get('/reservations/<id>', (Request request, String id) async {
    final result = await read(own.choose(request), (service) async {
      final found = await service.findReservation(id);
      if (found == null) return problem(404, 'NotFound', 'There is no reservation $id.');
      return json(200, {
        'id': found.id, 'room': found.room.number,
        'checkIn': found.stay.checkIn.toIso8601String().substring(0, 10),
        'checkOut': found.stay.checkOut.toIso8601String().substring(0, 10),
        'status': switch(found.status) { ReservationStatus.pending => 'Pending', ReservationStatus.confirmed => 'Confirmed', ReservationStatus.cancelled => 'Cancelled' },
        'specialRequest': found.specialRequest, 'version': found.version,
      });
    });
    return result.value.change(headers: {readFromHeader: result.from.name});
  });

  return router.call;
}
