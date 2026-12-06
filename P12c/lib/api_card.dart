import 'package:postgres/postgres.dart';
import 'db_connections.dart';

class CardCompany {
  CardCompany(this.connect);
  final Connect connect;
  Future<String> charge(String id,String email,int cents) => onConnection(connect,(db) => db.runTx((tx) async {
    final args={'id':id,'email':email,'amount':euro(cents),'key':'c-$id'};
    // Serialize all operations for this account, then re-read the request id.
    await tx.execute(Sql.named('SELECT guest_email FROM accounts WHERE guest_email=@email FOR UPDATE'),parameters:{'email':email});
    final prior=await tx.execute(Sql.named('SELECT kind FROM charges WHERE request_id=@key'),parameters:{'key':'c-$id'});
    if(prior.isNotEmpty) return prior.first.first=='charge'?'charged':'declined';
    final paid=await tx.execute(Sql.named('UPDATE accounts SET balance=balance-@amount:numeric WHERE guest_email=@email AND NOT closed AND balance>=@amount:numeric'),parameters:{'email':email,'amount':euro(cents)});
    final kind=paid.affectedRows==1?'charge':'declined';
    await tx.execute(Sql.named('INSERT INTO charges VALUES (@key,@id,@email,@kind,@amount:numeric)'),parameters:{...args,'kind':kind,'amount':kind=='charge'?euro(cents):'0'});
    return kind=='charge'?'charged':'declined';
  }));
  Future<String> refund(String id,String email,int cents) => onConnection(connect,(db) => db.runTx((tx) async {
    await tx.execute(Sql.named('SELECT guest_email FROM accounts WHERE guest_email=@email FOR UPDATE'),parameters:{'email':email});
    final prior=await tx.execute(Sql.named('SELECT kind FROM charges WHERE request_id=@key'),parameters:{'key':'r-$id'});
    if(prior.isNotEmpty) return 'refunded';
    final charge=await tx.execute(Sql.named('SELECT kind,amount::text FROM charges WHERE request_id=@key'),parameters:{'key':'c-$id'});
    if(charge.isEmpty){
      // Void an unseen charge: a delayed request cannot debit later.
      await tx.execute(Sql.named("INSERT INTO charges VALUES (@key,@id,@email,'void',0) ON CONFLICT DO NOTHING"),parameters:{'key':'c-$id','id':id,'email':email});
    } else if(charge.first[0]=='charge') {
      final credited=await tx.execute(Sql.named('UPDATE accounts SET balance=balance+@amount:numeric WHERE guest_email=@email AND NOT closed'),parameters:{'amount':euro(cents),'email':email});
      if(credited.affectedRows!=1) return 'refused';
    }
    await tx.execute(Sql.named("INSERT INTO charges VALUES (@key,@id,@email,'refund',@amount:numeric)"),parameters:{'key':'r-$id','id':id,'email':email,'amount':charge.isNotEmpty && charge.first[0]=='charge'?euro(cents):'0'});
    return 'refunded';
  }));
}
