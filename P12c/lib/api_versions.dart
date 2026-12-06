import 'dart:convert' show jsonDecode;
import 'package:shelf/shelf.dart';
import 'package:postgres/postgres.dart';
import 'api.dart';
import 'api_reads.dart';
import 'db_connections.dart';
import 'reservations/src/versions.dart';

class VersionEdits {
 VersionEdits(this.hotel,this.ownWrites); final Connect hotel; final ReadYourWrites ownWrites;
 Future<Response> edit(Request request,String id) async {
  Object? body;try{body=jsonDecode(await request.readAsString());}catch(_){return problem(400,'InvalidRequest','Expected JSON.');}
  if(body is! Map || !body.containsKey('specialRequest') || body['basedOn'] is! Map)return problem(400,'InvalidRequest','Expected specialRequest and basedOn.');
  final text=body['specialRequest'];final counters=body['basedOn'] as Map;
  if(text!=null&&(text is! String||text.isEmpty||text.runes.length>200))return problem(400,'InvalidRequest','Request must be null or 1-200 characters.');
  if(!counters.entries.every((e)=>e.key is String && e.value is int && e.value>=0 && e.value<=1000000000))return problem(400,'InvalidRequest','Invalid version counters.');
  final basedOn=Map<String,int>.from(counters);
  final response=await onConnection(hotel,(db)=>db.runTx((tx) async {
   final rows=await tx.execute(Sql.named('SELECT status,special_request,version FROM reservations WHERE id=@id FOR UPDATE'),parameters:{'id':id});
   if(rows.isEmpty||rows.first[0]!='Confirmed')return problem(404,'NotFound','No confirmed reservation.');
   final row=rows.first;final stored=Map<String,int>.from((row[2] is String ? jsonDecode(row[2] as String) : row[2]) as Map);
   if((basedOn['A']??0)>(stored['A']??0))return problem(400,'InvalidRequest','Counter A is ahead.');
   switch(compare(basedOn,stored)){
    case Comparison.same:case Comparison.newer:
     final version=advance(basedOn,stored);
     await tx.execute(Sql.named('UPDATE reservations SET special_request=@text,version=@version:jsonb WHERE id=@id'),parameters:{'text':text,'version':version,'id':id});
     return json(200,{'id':id,'specialRequest':text,'version':version});
    case Comparison.older:
     if(row[1]==text)return json(200,{'id':id,'specialRequest':row[1],'version':stored});
     return problem(409,'VersionStale','Read the latest version first.');
    case Comparison.clash:
     await tx.execute(Sql.named('INSERT INTO clashes(reservation_id,kept_request,kept_version,other_request,other_version) VALUES (@id,@kept,@version:jsonb,@text,@based:jsonb) ON CONFLICT DO NOTHING'),parameters:{'id':id,'kept':row[1],'version':stored,'text':text,'based':basedOn});
     return problem(409,'EditClash','Both versions are kept for the front desk.');
   }
  }));
  return response.statusCode==200?ownWrites.remember(response):response;
 }
 Future<Response> inTray(Request request) async {
  final rows=await onConnection(hotel,(db)=>db.execute("SELECT reservation_id,state,outcome,note FROM saga_runs WHERE state NOT IN ('done','compensated') ORDER BY updated_at"));
  return json(200,[for(final r in rows) {'id':r[0],'state':r[1],'outcome':r[2],'note':r[3]}]);
 }
}
