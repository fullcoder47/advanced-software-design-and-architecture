import 'package:postgres/postgres.dart';

const depositPerNightCents = 12000;
int depositFor(int nights) => nights * depositPerNightCents;

// The caller owns the transaction; this function never commits.
Future<bool> takeDeposit(Session tx, String id, String email, int cents) async {
  final amount = '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
  final changed = await tx.execute(Sql.named('UPDATE accounts SET balance = balance - @amount:numeric '
    'WHERE guest_email = @email AND balance >= @amount:numeric'), parameters: {'amount': amount, 'email': email});
  if (changed.affectedRows == 0) return false;
  await tx.execute(Sql.named('INSERT INTO payments VALUES (@id,@email,@amount:numeric)'),
    parameters: {'id': id,'email': email,'amount': amount});
  return true;
}
