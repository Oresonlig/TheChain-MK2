// Detaljerna bakom siffrorna i rundans fönster (Niklas 2026-12-18).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_chain/domain/domain.dart';
import 'package:the_chain/theme/nanosuit.dart';
import 'package:the_chain/ui/chain/round_complete.dart';
import 'package:the_chain/ui/chain/round_details.dart';
import 'package:the_chain/ui/format.dart';

const a = SessionId('A'), b = SessionId('B'), c = SessionId('C'), v = SessionId('V');
const bench = ExerciseId('bench');
const program = Program(sessions: [
  Session(id: a, name: 'Chest'),
  Session(id: b, name: 'Back'),
  Session(id: v, name: 'Rest', kind: SessionKind.rest),
  Session(id: c, name: 'Legs'),
]);

WorkoutEntry lift(SessionId s, DateTime d, double kg, {int sets = 1}) => WorkoutEntry(
      workout: Workout(
        id: WorkoutId('w$d'),
        sessionId: s,
        startedAt: d,
        finishedAt: d,
        exercises: [
          WorkoutExercise(id: 'r$d', exerciseId: bench, measure: Measure.weight, status: ExerciseStatus.done, sets: [
            SetEntry(id: SetId('wu$d'), kind: SetKind.warmup, values: const SetValues(weight: 20, reps: 5), isLogged: true),
            for (var i = 0; i < sets; i++)
              SetEntry(id: SetId('s$d$i'), kind: SetKind.work, values: SetValues(weight: kg, reps: 5), isLogged: true),
          ]),
        ],
      ),
    );

void main() {
  final history = <HistoryEntry>[
    lift(a, DateTime(2026, 12, 1), 90),
    lift(a, DateTime(2026, 12, 2), 95),
    lift(a, DateTime(2026, 12, 8), 100, sets: 3),
    SkippedEntry(date: DateTime(2026, 12, 9), sessionId: b, reason: 'Sore back'),
    SkippedEntry(date: DateTime(2026, 12, 10), sessionId: c, reason: 'No time'),
    lift(c, DateTime(2026, 12, 11), 80),
    RestEntry(date: DateTime(2026, 12, 12), sessionId: v, note: 'Long walk'),
  ];
  final round = chainState(program, history, manualRestarts: [DateTime(2026, 12, 5)]).lastRound!;
  Map<RoundStat, List<RoundRow>> details() => roundDetails(
        summary: round,
        records: newRecords(personalRecords(history), history, start: round.start, end: round.end),
        sessionNameOf: (e) => switch (e) {
          WorkoutEntry(:final workout) => program.sessionById(workout.sessionId)!.name,
          SkippedEntry(:final sessionId) || RestEntry(:final sessionId) => program.sessionById(sessionId)!.name,
        },
        nameOf: (_) => 'Bench Press (BB)',
        unit: WeightUnit.kg,
      );

  test('rader per siffra; ett överhoppat pass som ändå tränades är inte överhoppat', () {
    expect(details(), {
      RoundStat.sessions: [
        (title: 'Chest', value: 'Tue, 8 Dec', note: null),
        (title: 'Legs', value: 'Fri, 11 Dec', note: null),
      ],
      RoundStat.sets: [
        (title: 'Chest', value: '3 sets', note: null),
        (title: 'Legs', value: '1 set', note: null),
      ],
      RoundStat.prs: [(title: 'Bench Press (BB)', value: '100 kg × 5', note: 'Before: 95 kg × 5')],
      RoundStat.days: [
        (title: 'Started', value: 'Tue, 8 Dec', note: null),
        (title: 'Finished', value: 'Sat, 12 Dec', note: null),
      ],
      RoundStat.restDays: [(title: 'Rest day', value: 'Sat, 12 Dec', note: 'Long walk')],
      RoundStat.skipped: [(title: 'Back', value: 'Wed, 9 Dec', note: 'Sore back')],
    });
  });

  test('nytt och gammalt PR ser aldrig likadana ut', () {
    PersonalRecord pr(Measure m, SetValues v, {double? bw}) {
      final set = SetEntry(id: const SetId('s'), kind: SetKind.work, values: v, isLogged: true, bodyweightKg: bw);
      return PersonalRecord(
          exerciseId: bench,
          measure: m,
          set: set,
          date: DateTime(2026),
          value: m.prValue(set)!,
          tiebreak: m.prTiebreak(set),
          source: EntrySource.app);
    }

    (String, String) change(PersonalRecord now, PersonalRecord before) => fmtRecordChange(now, before, WeightUnit.kg);
    expect(
        change(pr(Measure.bodyweightTimed, const SetValues(extra: 10, secs: 60)),
            pr(Measure.bodyweightTimed, const SetValues(extra: 5, secs: 60))),
        ('60 s · BW + 10 kg', '60 s · BW + 5 kg'));
    expect(
        change(pr(Measure.bodyweight, const SetValues(extra: 10, reps: 5), bw: 92),
            pr(Measure.bodyweight, const SetValues(extra: 10, reps: 5), bw: 90)),
        ('BW + 10 kg × 5 · 102 kg total', 'BW + 10 kg × 5 · 100 kg total'));
    expect(change(pr(Measure.run, const SetValues(dist: 10, secs: 3000)), pr(Measure.run, const SetValues(dist: 5, secs: 1500))),
        ('5:00 /km · 10 km', '5:00 /km · 5 km'));
    // Syns skillnaden redan står det kort.
    expect(
        change(pr(Measure.bodyweightTimed, const SetValues(extra: 5, secs: 75)),
            pr(Measure.bodyweightTimed, const SetValues(extra: 5, secs: 60))),
        ('75 s', '60 s'));
  });

  testWidgets('liten skärm, många rader: knapparna ligger kvar och siffrorna syns', (tester) async {
    tester.view.physicalSize = const Size(360, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var next = 0;
    await tester.pumpWidget(MaterialApp(
      theme: nanosuitThemeData(),
      home: Scaffold(
        body: RoundComplete(
          summary: round,
          letters: const [(a, 'A'), (b, 'B'), (v, 'V'), (c, 'C')],
          restIds: const {v},
          details: {
            ...details(),
            RoundStat.prs: [for (var i = 0; i < 30; i++) (title: 'Exercise $i', value: '100 kg × 5', note: 'Before: 95 kg × 5')],
          },
          onBack: () {},
          onCopy: () {},
          onNext: () {
            next++;
            return true;
          },
          onDone: () {},
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('NEW PRS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEW PRS'));
    await tester.pumpAndSettle();
    expect(find.text('NEW PRS').hitTestable(), findsOneWidget);
    expect(find.text('Exercise 0').hitTestable(), findsOneWidget);
    expect(find.text('NEXT ROUND').hitTestable(), findsOneWidget);
    expect(find.text('COPY').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Nästa runda: raderna fälls ihop och pilarna försvinner.
    await tester.tap(find.text('NEXT ROUND'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(next, 1);
    expect(find.text('Exercise 0'), findsNothing);
    expect(find.byIcon(Icons.expand_more), findsNothing);
    await tester.pumpAndSettle();
  });
}
