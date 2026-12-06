import 'dart:io';
import 'package:postgres/postgres.dart';

typedef Connect = Future<Connection> Function();
Future<Connection> connectDb(String database, int port) => Connection.open(
  Endpoint(host: 'localhost', port: port, database: database, username: 'hotel', password: 'hotel'),
  settings: const ConnectionSettings(sslMode: SslMode.disable, connectTimeout: Duration(seconds: 2), queryTimeout: Duration(seconds: 120)));
int envPort(String name, int fallback) => int.parse(Platform.environment[name] ?? '$fallback');
Future<T> onConnection<T>(Connect connect, Future<T> Function(Connection) work) async {
  final db = await connect();
  try { return await work(db); } finally { try { await db.close(); } catch (_) { /* closed connection */ } }
}
String euro(int cents) => '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
