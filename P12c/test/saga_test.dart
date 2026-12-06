import 'package:test/test.dart';
import 'package:hotel_booking/api_saga.dart';
import 'package:hotel_booking/reservations/reservations.dart';
import 'package:hotel_booking/rooms/rooms.dart';
void main() {
  test('done is confirmed', () => expect(bookingAnswer('done','R101','Booked').outcome,'Accepted'));
  test('held is not confirmed', () => expect(bookingAnswer('room_reserved','R101',null).outcome,'BookingInProgress'));
  test('charged is not confirmed', () => expect(bookingAnswer('charged','R101',null).outcome,'BookingInProgress'));
  test('declined compensation remains declined', () => expect(bookingAnswer('compensated','R101','DepositDeclined').outcome,'DepositDeclined'));
  test('unknown charge stays uncertain', () => expect(bookingAnswer('stuck','R101',null).outcome,'DepositUnconfirmed'));
  final room=Room('R7','Standard'); final stay=DateRange(DateTime.utc(2026,11,12),DateTime.utc(2026,11,14));
  test('Pending holds the room', () { final r=Reservation('R101',Guest('Maya','maya@example.com'),room,stay)..status=ReservationStatus.pending;expect(r.blocks(room,stay),isTrue); });
  test('Pending cannot be cancelled via guest cancel', () { final r=Reservation('R101',Guest('Maya','maya@example.com'),room,stay)..status=ReservationStatus.pending;expect(r.cancel(),isFalse);expect(r.status,ReservationStatus.pending); });
}
