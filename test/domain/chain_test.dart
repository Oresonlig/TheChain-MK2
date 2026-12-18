import 'package:flutter_test/flutter_test.dart';
import 'package:the_chain/domain/domain.dart';

const a = SessionId('A'), b = SessionId('B'), c = SessionId('C'), v = SessionId('V');
const program = Program(sessions: [
  Session(id: a, name: 'Chest'),
  Session(id: b, name: 'Back'),
  Session(id: v, name: 'Rest', kind: SessionKind.rest),
  Session(id: c, name: 'Legs'),
]);

var _n = 0;
DateTime day(int d) => DateTime(2026, 9, d);

HistoryEntry trained(SessionId s, int d, {EntrySource source = EntrySource.app}) => WorkoutEntry(
      source: source,
      workout: Workout(id: WorkoutId('w${_n++}'), sessionId: s, startedAt: day(d), finishedAt: day(d)),
    );
HistoryEntry rested(SessionId s, int d) => RestEntry(date: day(d), sessionId: s);
HistoryEntry skippedOn(SessionId s, int d) => SkippedEntry(date: day(d), sessionId: s, reason: 'tattoo');

void main() {
  group('klar runda väntar på NEXT ROUND (Niklas 2026-11-04)', () {
    final all = [trained(a, 1), trained(b, 2), rested(v, 3), skippedOn(c, 4)];

    test('rundan står kvar med passen avklarade tills knappen trycks', () {
      final st = chainState(program, all, holdCompleted: true);
      expect(st.round, 1);
      expect(st.awaitingNext!.round, 1);
      expect(st.done, {a, b, v});
      expect(st.skipped, {c});
      expect(st.next, isNull);
      expect(st.marks[a], day(1).millisecondsSinceEpoch);
    });

    test('trycket släpper rundan, även på exakt samma stämpel', () {
      final st = chainState(program, all, holdCompleted: true, nextRoundAt: day(4));
      expect(st.round, 2);
      expect(st.awaitingNext, isNull);
      expect(st.done, isEmpty);
      expect(st.next, a);
      expect(st.lastRound!.round, 1);
    });

    test('en runda som blir klar efter förra trycket väntar igen', () {
      final st = chainState(program, [...all, trained(a, 5), trained(b, 6), rested(v, 7), trained(c, 8)],
          holdCompleted: true, nextRoundAt: day(4));
      expect((st.round, st.awaitingNext!.round), (2, 2));
    });

    test('pågående runda och omstart väntar inte', () {
      expect(chainState(program, [trained(a, 1)], holdCompleted: true).awaitingNext, isNull);
      expect(chainState(program, [...all, trained(a, 5)], holdCompleted: true).awaitingNext, isNull);
      expect(chainState(program, all, holdCompleted: true, manualRestarts: [day(5)]).awaitingNext, isNull);
    });

    test('utan holdCompleted räknas rundorna som förut (MK1-importen)', () {
      expect(chainState(program, all).round, 2);
    });
  });

  test('senast avslutade rundan: start, slut, gjorda och överhoppade (ROUND N COMPLETE)', () {
    final st = chainState(program, [trained(a, 1), skippedOn(b, 3), rested(v, 4), trained(c, 9), trained(a, 10)]);
    expect(st.round, 2);
    final r = st.lastRound!;
    expect(r.round, 1);
    expect(r.start, day(1));
    expect(r.end, day(9));
    expect(r.trained, 3);
    expect(r.skipped, 1);
    expect((r.restDays, r.sessions), (1, 2));
    expect(r.skippedIds, {b});
    expect(r.entries.map((e) => e.date), [day(1), day(3), day(4), day(9)], reason: 'bara den rundans poster');
    // En omstart mitt i en runda är ingen "klar runda".
    final restarted = chainState(program, [trained(a, 1)], manualRestarts: [day(2)]);
    expect(restarted.lastRound, isNull);
  });

  test('rundans dagar är kalenderdagar: kväll till morgon räknar båda (2026-12-18)', () {
    RoundSummary r(DateTime s, DateTime e) => RoundSummary(round: 1, start: s, end: e, trained: 1, skipped: 0);
    expect(r(DateTime(2026, 12, 8, 19), DateTime(2026, 12, 17, 7)).days, 10);
    expect(r(DateTime(2026, 12, 8, 7), DateTime(2026, 12, 8, 19)).days, 1);
    expect(r(DateTime(2026, 3, 28, 12), DateTime(2026, 3, 30, 12)).days, 3, reason: 'sommartid');
  });

  test('ärr/klösmärkets frö = posten som hanterade passet, följer med ROUND COMPLETE', () {
    final st = chainState(program, [trained(a, 1), skippedOn(b, 2), trained(b, 3)]);
    expect(st.marks, {a: day(1).millisecondsSinceEpoch, b: day(3).millisecondsSinceEpoch});
    // Samma historik → samma frö (omstart ändrar inget utseende).
    expect(chainState(program, [trained(a, 1)]).marks, chainState(program, [trained(a, 1)]).marks);
    // Gjort två gånger i rundan: första posten står kvar.
    expect(chainState(program, [trained(a, 1), trained(a, 2)]).marks[a], day(1).millisecondsSinceEpoch);
    final closed = chainState(program, [trained(a, 1), skippedOn(b, 2), rested(v, 3), trained(c, 4)]);
    expect(closed.marks, isEmpty, reason: 'ny runda, nya märken');
    expect(closed.lastRound!.marks[b], day(2).millisecondsSinceEpoch);
  });

  group('överhoppat pass (2026-10-04)', () {
    test('räknas som hanterat men inte gjort; nästa hoppar förbi', () {
      final st = chainState(program, [trained(a, 1), skippedOn(b, 2)]);
      expect(st.done, {a});
      expect(st.skipped, {b});
      expect(st.isSkipped(b), isTrue);
      expect(st.isDone(b), isFalse);
      expect(st.next, v);
    });

    test('cykeln stängs när alla är gjorda eller överhoppade', () {
      final st = chainState(program, [trained(a, 1), skippedOn(b, 2), rested(v, 3), skippedOn(c, 4)]);
      expect(st.round, 2);
      expect(st.done, isEmpty);
      expect(st.skipped, isEmpty);
      expect(st.next, a);
    });

    test('tränas passet ändå vinner gjort; skip efter gjort ändrar inget', () {
      expect(chainState(program, [skippedOn(b, 1), trained(b, 2)]).done, {b});
      expect(chainState(program, [skippedOn(b, 1), trained(b, 2)]).skipped, isEmpty);
      final st = chainState(program, [trained(b, 1), skippedOn(b, 2)]);
      expect(st.done, {b});
      expect(st.skipped, isEmpty);
    });

    test('anledning krävs; vilodagen kan inte hoppas över', () {
      const legs = Session(id: c, name: 'Legs');
      expect(() => skippedEntry(legs, day(1), '  x '), throwsA(isA<WorkoutError>()));
      expect(skippedEntry(legs, day(1), '  New tattoo ').reason, 'New tattoo');
      expect(() => skippedEntry(program.sessions[2], day(1), 'tired'), throwsA(isA<WorkoutError>()));
    });

    test('överhoppat ger ingen PR och ingen "förra gången"', () {
      expect(personalRecords([skippedOn(b, 1)]), isEmpty);
    });
  });

  test('tom historik: runda 1, nästa = första passet', () {
    final st = chainState(program, const []);
    expect(st.round, 1);
    expect(st.done, isEmpty);
    expect(st.next, a);
  });

  test('i ordning: nästa = första ej avklarade', () {
    final st = chainState(program, [trained(a, 1), trained(b, 2)]);
    expect(st.done, {a, b});
    expect(st.next, v);
  });

  test('bröstpasset före ryggen: ryggen föreslås fortfarande', () {
    // Träningskamraten ville köra C (ben) fast A var på tur.
    final st = chainState(program, [trained(c, 1)]);
    expect(st.done, {c});
    expect(st.next, a);
  });

  test('cykeln stängs när alla pass inkl. vilodag är gjorda, oavsett ordning', () {
    final st = chainState(program, [trained(c, 1), rested(v, 2), trained(b, 3), trained(a, 4)]);
    expect(st.round, 2);
    expect(st.done, isEmpty);
    expect(st.next, a);
  });

  test('samma pass två gånger i en cykel räknas en gång', () {
    final st = chainState(program, [trained(a, 1), trained(a, 2), trained(b, 3)]);
    expect(st.done, {a, b});
    expect(st.round, 1);
  });

  test('ordning i listan spelar ingen roll — sorteras på datum', () {
    final st = chainState(program, [trained(a, 4), trained(c, 1), trained(b, 3), rested(v, 2), trained(a, 5)]);
    expect(st.round, 2);
    expect(st.done, {a});
  });

  test('manuell omstart stänger pågående cykel', () {
    final st = chainState(program, [trained(a, 1), trained(b, 2), trained(c, 5)],
        manualRestarts: [day(3)]);
    expect(st.round, 2);
    expect(st.done, {c});
  });

  test('roundOffset fortsätter MK1:s räknare', () {
    final st = chainState(program, [trained(a, 1)], roundOffset: 17);
    expect(st.round, 18);
  });

  test('importerad historik och borttagna pass räknas inte', () {
    final st = chainState(program, [
      trained(a, 1, source: EntrySource.imported),
      trained(const SessionId('X'), 2),
      trained(b, 3),
    ]);
    expect(st.done, {b});
    expect(st.next, a);
  });

  test('tomt program: ingen nästa, ingen oändlig cykel', () {
    final st = chainState(const Program(sessions: []), [trained(a, 1)]);
    expect(st.next, isNull);
    expect(st.round, 1);
  });
}
