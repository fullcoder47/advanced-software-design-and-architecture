import 'dart:async';

abstract interface class Participant {
  String get name;
  FutureOr<bool> prepare(String gid);
  FutureOr<bool> commitPrepared(String gid);
  FutureOr<void> rollbackPrepared(String gid);
}
abstract interface class DecisionLog {
  FutureOr<void> write(String id, String decision);
}
enum Outcome { committed, aborted, inDoubt }

// Durable decision before phase two. Once committed, never roll back.
class TwoPhaseCommit {
  TwoPhaseCommit(this.log, {this.betweenPhases});
  final DecisionLog log;
  final void Function(String)? betweenPhases;
  Future<Outcome> commit(String id, List<Participant> participants) async {
    final asked = <Participant>[];
    for (final p in participants) {
      asked.add(p);
      if (!await p.prepare('${p.name}-$id')) {
        // No commit message has been sent. Even an unknown prepare vote must be undone.
        try { await log.write(id, 'abort'); } catch (_) { /* presumed abort */ }
        for (final a in asked) { await a.rollbackPrepared('${a.name}-$id'); }
        return Outcome.aborted;
      }
    }
    try { await log.write(id, 'commit'); } catch (_) { return Outcome.inDoubt; }
    betweenPhases?.call(id);
    var finished = true;
    for (final p in participants) {
      if (!await p.commitPrepared('${p.name}-$id')) finished = false;
    }
    return finished ? Outcome.committed : Outcome.inDoubt;
  }
}
