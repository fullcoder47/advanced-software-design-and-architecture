import 'dart:async';
import 'package:postgres/postgres.dart';
import '../notifications.dart';
import 'broker.dart';

class EmailService {
 EmailService(this.pool,this.broker,this.sender);final SessionExecutor pool;final RedisStreamBroker broker;final NotificationSender sender;
 void start()=>unawaited(run());
 Future<void> run() async {while(true){try{
  await broker.ensureGroup();
  final batch=await broker.read();
  for(final delivery in batch){
   await pool.runTx((tx) async {
    final note=delivery.note;
    final rows=await tx.execute(Sql.named('INSERT INTO emails(note_id,reservation_id) VALUES (@id,@reservation) ON CONFLICT DO NOTHING RETURNING note_id'),parameters:{'id':note.id,'reservation':note.reservationId});
    if(rows.isNotEmpty){await sender.sendConfirmation(note.confirmation());print('Email for ${note.reservationId} sent (note ${note.id})');}
   });
   await broker.acknowledge(delivery);
  }
  await Future<void>.delayed(const Duration(milliseconds:200));
 }catch(e){print('Email service retry: $e');await broker.reconnect();await Future<void>.delayed(const Duration(seconds:1));}}}
}
