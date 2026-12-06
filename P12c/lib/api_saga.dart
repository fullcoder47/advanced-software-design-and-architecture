import 'dart:io';
import 'package:postgres/postgres.dart' hide DateRange;
import 'api_idempotency.dart';
import 'db_connections.dart';
import 'api_card.dart';
import 'reservations/reservations.dart';
import 'reservations/src/postgres_store.dart';
import 'rooms/rooms.dart';

class BookingSaga {
  BookingSaga(this.hotel,this.card,this.rooms,this.roomsChanged);
  final Connect hotel;
  final CardCompany card;
  final List<Room> rooms;
  final Future<void> Function() roomsChanged;
  Future<T> transaction<T>(Future<T> Function(Session) work) => onConnection(hotel,(db)=>db.runTx((tx)=>work(tx)));
  Future<BookingResult> book(String? key,String hash,Guest guest,Room room,DateRange stay) async {
    if(!stay.isValid()) return BookingResult('InvalidDates');
    final held=await transaction((tx) async {
      if(key!=null){
        // Do not expire an in-flight key; a late retry must not create a second hold.
        await tx.execute(Sql.named("DELETE FROM idempotency_keys k WHERE key=@key AND expires_at<=now() AND NOT EXISTS (SELECT 1 FROM saga_runs s WHERE s.reservation_id=k.reservation_id AND s.state IN ('room_reserved','charged','compensating','stuck'))"),parameters:{'key':key});
        final claim=await tx.execute(Sql.named('INSERT INTO idempotency_keys(key,payload_hash) VALUES (@key,@hash) ON CONFLICT DO NOTHING RETURNING key'),parameters:{'key':key,'hash':hash});
        if(claim.isEmpty){
          final row=(await tx.execute(Sql.named('SELECT payload_hash,reservation_id FROM idempotency_keys WHERE key=@key'),parameters:{'key':key})).first;
          if(row[0]!=hash) throw KeyConflict();
          return BookingResult('Existing',row[1] as String);
        }
      }
      final store=PostgresReservationStore(tx,rooms);
      final service=await tx.execute(Sql.named('SELECT in_service FROM rooms WHERE number=@room FOR SHARE'),parameters:{'room':room.number});
      if(service.isEmpty || service.first.first!=true || await store.hasOverlap(room,stay)){
        if(key!=null) await tx.execute(Sql.named('DELETE FROM idempotency_keys WHERE key=@key'),parameters:{'key':key});
        return BookingResult('Unavailable');
      }
      final id=await store.nextReservationId();
      final reservation=Reservation(id,guest,room,stay)..status=ReservationStatus.pending;
      try {await store.save(reservation);} on OverlapRejected {
        if(key!=null) await tx.execute(Sql.named('DELETE FROM idempotency_keys WHERE key=@key'),parameters:{'key':key});
        return BookingResult('Unavailable');
      }
      final amount=stay.checkOut.difference(stay.checkIn).inDays*12000;
      await tx.execute(Sql.named("INSERT INTO saga_runs(reservation_id,state,guest_email,amount,charge_request) VALUES (@id,'room_reserved',@email,@amount:numeric,@charge)"),parameters:{'id':id,'email':guest.email,'amount':euro(amount),'charge':'c-$id'});
      if(key!=null) await tx.execute(Sql.named('UPDATE idempotency_keys SET reservation_id=@id WHERE key=@key'),parameters:{'id':id,'key':key});
      return BookingResult('Held',id);
    });
    if(held.outcome=='Existing') return answer(held.reservationId!);
    if(held.outcome!='Held') return held;
    await changed();
    await drive(held.reservationId!);
    return answer(held.reservationId!);
  }
  Future<void> changed() async {try{await roomsChanged();}catch(e){print('Cache invalidation failed: $e');}}
  Future<Result> load(String id) => onConnection(hotel,(db)=>db.execute(Sql.named('SELECT state,guest_email,(amount*100)::bigint,outcome FROM saga_runs WHERE reservation_id=@id'),parameters:{'id':id}));
  Future<BookingResult> answer(String id) async {
    final r=(await load(id)).first;
    return bookingAnswer(r[0] as String, id, r[3] as String?);
  }
  Future<void> release(Session tx,String id,String expected,String outcome,{required bool refund}) async {
    final updated=await tx.execute(Sql.named('UPDATE saga_runs SET state=@state,outcome=@outcome,refund_request=@refund,updated_at=now() WHERE reservation_id=@id AND state=@expected RETURNING reservation_id'),parameters:{'state':refund?'compensating':'compensated','outcome':outcome,'refund':refund?'r-$id':null,'id':id,'expected':expected});
    if(updated.isEmpty) return;
    await tx.execute(Sql.named("UPDATE reservations SET status='Cancelled' WHERE id=@id AND status='Pending'"),parameters:{'id':id});
    await tx.execute(Sql.named('DELETE FROM idempotency_keys WHERE reservation_id=@id'),parameters:{'id':id});
  }
  Future<void> drive(String id) async {
    // Each step is durable; retries use the original card request ID.
    var row=(await load(id)).first;
    final email=row[1] as String; final cents=row[2] as int;
    if(row[0]=='room_reserved'){
      String status;
      try{status=await card.charge(id,email,cents);}catch(e){
        print('Charge unknown: $e');
        await transaction((tx)=>release(tx,id,'room_reserved','DepositUnconfirmed',refund:true));
        await changed(); status='unknown';
      }
      if(status=='charged'){
        if(Platform.environment['HOTEL_CRASH_AFTER_CHARGE']=='1'){print('Crash after charge $id; run still room_reserved');exit(93);}
        await transaction((tx) async {await tx.execute(Sql.named("UPDATE saga_runs SET state='charged',updated_at=now() WHERE reservation_id=@id AND state='room_reserved'"),parameters:{'id':id});});
      }else if(status=='declined'){
        await transaction((tx)=>release(tx,id,'room_reserved','DepositDeclined',refund:false));await changed();
      }
    }
    row=(await load(id)).first;
    if(row[0]=='charged'){
      await transaction((tx) async {
        final run=await tx.execute(Sql.named('SELECT state FROM saga_runs WHERE reservation_id=@id FOR UPDATE'),parameters:{'id':id});
        if(run.first.first!='charged')return;
        final room=await tx.execute(Sql.named('SELECT r.in_service FROM rooms r JOIN reservations b ON b.room=r.number WHERE b.id=@id FOR SHARE OF r'),parameters:{'id':id});
        if(room.isEmpty||room.first.first!=true){await release(tx,id,'charged','RoomWithdrawn',refund:true);return;}
        await tx.execute(Sql.named("UPDATE reservations SET status='Confirmed' WHERE id=@id AND status='Pending'"),parameters:{'id':id});
        // Outbox is part of this very same confirmation transaction.
        await tx.execute(Sql.named("INSERT INTO outbox(event,reservation_id,payload) SELECT 'BookingConfirmed',id,jsonb_build_object('reservationId',id,'guestEmail',guest_email,'room',room,'checkIn',check_in,'checkOut',check_out) FROM reservations WHERE id=@id"),parameters:{'id':id});
        await tx.execute(Sql.named("UPDATE saga_runs SET state='done',outcome='Booked',updated_at=now() WHERE reservation_id=@id AND state='charged'"),parameters:{'id':id});
      });await changed();
    }
    row=(await load(id)).first;
    if(row[0]=='compensating'){
      String result;
      try{result=await card.refund(id,email,cents);}catch(e){print('Refund pending for $id: $e');return;}
      if(Platform.environment['HOTEL_CRASH_AFTER_REFUND']=='1'){print('Crash after refund $id');exit(94);}
      await transaction((tx) async {await tx.execute(Sql.named("UPDATE saga_runs SET state=@state,note=@note,updated_at=now() WHERE reservation_id=@id AND state='compensating'"),parameters:{'state':result=='refunded'?'compensated':'stuck','note':result=='refunded'?null:'Card closed; manual refund required','id':id});});
    }
  }
  Future<void> resumeUnfinished() async {
    final rows=await onConnection(hotel,(db)=>db.execute("SELECT reservation_id FROM saga_runs WHERE state IN ('room_reserved','charged','compensating') ORDER BY updated_at"));
    for(final row in rows){try{await drive(row.first as String);}catch(e){print('Recovery pending: ${row.first}: $e');}}
  }
}

// Only the done state is a confirmed booking. Pending is not a successful sale.
BookingResult bookingAnswer(String state, String id, String? outcome) => switch(state) {
  'done' => BookingResult('Accepted', id),
  'room_reserved' || 'charged' => BookingResult('BookingInProgress', id),
  _ => BookingResult(outcome ?? 'DepositUnconfirmed', id),
};
