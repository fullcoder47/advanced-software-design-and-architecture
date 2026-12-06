import 'dart:async';
import 'dart:convert';
import 'package:postgres/postgres.dart';
import '../notifications.dart';

class BrokerUnavailable implements Exception {BrokerUnavailable(this.error);final Object error; @override String toString()=>'$error';}
class Note {
 const Note(this.id,this.event,this.reservationId,this.payload);
 final int id;final String event,reservationId,payload;
 Confirmation confirmation(){final data=jsonDecode(payload) as Map;return Confirmation(reservationId,data['guestEmail'] as String,data['room'] as String,DateTime.parse(data['checkIn'] as String),DateTime.parse(data['checkOut'] as String));}
}
abstract interface class Publisher {Future<void> publish(Note note);Future<void> reconnect();}
abstract interface class Outbox {Future<Note?> lockNextUnsent();Future<void> markSent(int id);}
Future<bool> relayOne(Outbox outbox,Publisher broker,void Function(int) beforeMark) async {
 final note=await outbox.lockNextUnsent();if(note==null)return false;
 await broker.publish(note);beforeMark(note.id);await outbox.markSent(note.id);return true;
}
class PostgresOutbox implements Outbox {
 PostgresOutbox(this.db);final Session db;
 @override Future<Note?> lockNextUnsent() async {final rows=await db.execute('SELECT id,event,reservation_id,payload::text FROM outbox WHERE NOT sent ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED');if(rows.isEmpty)return null;final r=rows.first;return Note(r[0] as int,r[1] as String,r[2] as String,r[3] as String);}
 @override Future<void> markSent(int id) async {await db.execute(Sql.named('UPDATE outbox SET sent=true WHERE id=@id'),parameters:{'id':id});}
}
class OutboxRelay {
 OutboxRelay(this.pool,this.broker,this.beforeMark);final SessionExecutor pool;final Publisher broker;final void Function(int) beforeMark;
 void start()=>unawaited(run());
 Future<void> run() async {while(true){try{final sent=await pool.runTx((tx)=>relayOne(PostgresOutbox(tx),broker,beforeMark));if(!sent)await Future<void>.delayed(const Duration(milliseconds:200));}catch(e){print('Relay retry: $e');await broker.reconnect();await Future<void>.delayed(const Duration(seconds:1));}}}
}
