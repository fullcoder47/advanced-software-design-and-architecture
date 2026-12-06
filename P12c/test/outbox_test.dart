import 'package:test/test.dart';
import 'package:hotel_booking/notifications/src/outbox.dart';
class MemoryOutbox implements Outbox {
 MemoryOutbox(this.events,{this.empty=false});final List<String> events;final bool empty;
 @override Future<Note?> lockNextUnsent() async=>empty?null:const Note(9001,'BookingConfirmed','R101','{}');
 @override Future<void> markSent(int id) async{events.add('mark $id');}
}
class Broker implements Publisher {
 Broker(this.events,{this.fail=false});final List<String> events;final bool fail;
 @override Future<void> publish(Note note) async{events.add('publish ${note.id}');if(fail)throw StateError('down');}
 @override Future<void> reconnect() async{}
}
void main(){
 test('publish then mark',()async{final e=<String>[];expect(await relayOne(MemoryOutbox(e),Broker(e),(_)=>e.add('between')),true);expect(e,['publish 9001','between','mark 9001']);});
 test('broker down leaves note unsent',()async{final e=<String>[];await expectLater(relayOne(MemoryOutbox(e),Broker(e,fail:true),(_){}),throwsStateError);expect(e,['publish 9001']);});
 test('crash before mark replays same note',()async{final e=<String>[];await expectLater(relayOne(MemoryOutbox(e),Broker(e),(_)=>throw StateError('crash')),throwsStateError);await relayOne(MemoryOutbox(e),Broker(e),(_){});expect(e,['publish 9001','publish 9001','mark 9001']);});
 test('no note no publish',()async{final e=<String>[];expect(await relayOne(MemoryOutbox(e,empty:true),Broker(e),(_){}),false);expect(e,isEmpty);});
}
