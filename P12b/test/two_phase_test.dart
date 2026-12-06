import 'package:test/test.dart';
import 'package:hotel_booking/api_commit.dart';
import 'package:hotel_booking/payments/src/deposit.dart';
class Log implements DecisionLog {
  Log(this.events); final List<String> events;
  @override void write(String id,String decision)=>events.add('$id $decision');
}
class Db implements Participant {
  Db(this.name,this.events,{this.yes=true,this.finish=true});
  @override final String name; final List<String> events; final bool yes,finish;
  @override bool prepare(String gid){events.add('prepare $gid');return yes;}
  @override bool commitPrepared(String gid){events.add('commit $gid');return finish;}
  @override void rollbackPrepared(String gid)=>events.add('rollback $gid');
}
void main(){
 test('2 nights cost 240 euros',()=>expect(depositFor(2),24000));
 test('log precedes both commits',()async{final e=<String>[];expect(await TwoPhaseCommit(Log(e)).commit('R101',[Db('booking',e),Db('payment',e)]),Outcome.committed);expect(e,['prepare booking-R101','prepare payment-R101','R101 commit','commit booking-R101','commit payment-R101']);});
 test('no vote aborts both',()async{final e=<String>[];expect(await TwoPhaseCommit(Log(e)).commit('R101',[Db('booking',e),Db('payment',e,yes:false)]),Outcome.aborted);expect(e,['prepare booking-R101','prepare payment-R101','R101 abort','rollback booking-R101','rollback payment-R101']);});
 test('missing phase two answer never rolls back durable commit',()async{final e=<String>[];expect(await TwoPhaseCommit(Log(e)).commit('R101',[Db('booking',e,finish:false),Db('payment',e)]),Outcome.inDoubt);expect(e.where((x)=>x.startsWith('rollback')),isEmpty);});
}
