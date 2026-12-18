// PR-motorn och "förra gången". Reglerna är MK1:s (getAllPRs, getLastSession,
// getExerciseProgression) — samlade i en motor.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_chain/domain/domain.dart';

const bench = ExerciseId('bench_press_bb');
const chins = ExerciseId('chins');
const sessionA = SessionId('A');
var _n = 0;

SetEntry work(SetValues v, {bool excluded = false, bool logged = true, double? bw, SetValues? target}) => SetEntry(
    id: SetId('s${_n++}'),
    kind: SetKind.work,
    values: v,
    target: target,
    isLogged: logged,
    excludeFromRecords: excluded,
    bodyweightKg: bw);
SetEntry warmup(SetValues v) => SetEntry(id: SetId('s${_n++}'), kind: SetKind.warmup, values: v, isLogged: true);

WorkoutEntry entry(
  DateTime date,
  List<WorkoutExercise> exercises, {
  EntrySource source = EntrySource.app,
}) =>
    WorkoutEntry(
      source: source,
      workout: Workout(
        id: WorkoutId('w${_n++}'),
        sessionId: sessionA,
        startedAt: date,
        finishedAt: date.add(const Duration(hours: 1)),
        exercises: exercises,
      ),
    );

WorkoutExercise ex(ExerciseId id, List<SetEntry> sets,
        {Measure m = Measure.weight, ExerciseStatus status = ExerciseStatus.done}) =>
    WorkoutExercise(id: 'r${_n++}', exerciseId: id, measure: m, sets: sets, status: status);

final d1 = DateTime(2026, 9, 1), d2 = DateTime(2026, 9, 8), d3 = DateTime(2026, 9, 15);

void main() {
  group('rundans nya PR (Niklas 2026-12-18)', () {
    WorkoutEntry lift(int d, double kg, {Measure m = Measure.weight, ExerciseId id = bench}) =>
        entry(DateTime(2026, 9, d), [ex(id, [work(SetValues(weight: kg, reps: 5))], m: m)]);
    List<NewRecord> round(List<HistoryEntry> h, {Measure? Function(ExerciseId)? measureOf}) => newRecords(
          personalRecords(h, measureOf: measureOf),
          h,
          start: DateTime(2026, 9, 15),
          end: DateTime(2026, 9, 22),
          measureOf: measureOf,
        );

    test('räknas först när övningen är loggad i två pass före rundan', () {
      expect(round([lift(16, 100)]), isEmpty, reason: 'första gången');
      expect(round([lift(1, 90), lift(16, 100)]), isEmpty, reason: 'bara en gång före');
      final r = round([lift(1, 90), lift(8, 95), lift(16, 100)]).single;
      expect((r.record.value, r.previous.value), (100, 95));
    });

    test('flera gånger i samma runda är inte flera omgångar', () {
      expect(round([lift(15, 90), lift(17, 95), lift(19, 100)]), isEmpty);
      // Samma övning två gånger i ett pass = ett pass.
      final twice = entry(d1, [ex(bench, [work(const SetValues(weight: 80, reps: 5))]), ex(bench, [work(const SetValues(weight: 85, reps: 5))])]);
      expect(round([twice, lift(16, 100)]), isEmpty);
    });

    test('det gamla är rekordet före rundan, och bara rundans rekord är med', () {
      final r = round([lift(1, 90), lift(8, 95), lift(16, 97), lift(18, 100)]).single;
      expect((r.record.value, r.previous.value), (100, 95));
      expect(round([lift(1, 110), lift(8, 95), lift(16, 100)]), isEmpty, reason: 'inget slaget');
    });

    test('pass med ett annat mätsätt räknas inte som utgångsläge', () {
      final h = [lift(1, 90, m: Measure.carry), lift(8, 95), lift(16, 100)];
      expect(round(h, measureOf: (_) => Measure.weight), isEmpty);
    });

    test('äldst först', () {
      final h = [
        for (final id in [bench, chins]) ...[lift(1, 50, id: id), lift(8, 55, id: id)],
        lift(18, 60),
        lift(16, 60, id: chins),
      ];
      expect(round(h).map((r) => r.record.exerciseId), [chins, bench]);
    });
  });

  group('personalRecords', () {
    test('bytt mätsätt startar om rekordet; tillbaka ger det gamla igen (2026-10-04)', () {
      final h = [
        entry(d1, [ex(bench, [work(const SetValues(weight: 100, reps: 5))])]),
        entry(d2, [ex(bench, [work(const SetValues(secs: 60))], m: Measure.timed)]),
      ];
      expect(personalRecords(h, measureOf: (_) => Measure.weight)[bench]!.value, 100);
      final timed = personalRecords(h, measureOf: (_) => Measure.timed)[bench]!;
      expect((timed.value, timed.measure), (60, Measure.timed));
      expect(personalRecords(h, measureOf: (_) => Measure.repsOnly)[bench], isNull);
      // En rad per övning, aldrig två.
      expect(personalRecords(h, measureOf: (_) => Measure.weight).length, 1);
      expect(progression(h, bench, measure: Measure.timed).map((p) => p.value), [60]);
      expect(progression(h, bench).length, 2);
    });

    test('högsta vikten över alla pass vinner', () {
      final prs = personalRecords([
        entry(d1, [ex(bench, [work(const SetValues(weight: 100, reps: 5))])]),
        entry(d2, [ex(bench, [work(const SetValues(weight: 110, reps: 3))])]),
      ]);
      expect(prs[bench]!.value, 110);
      expect(prs[bench]!.date, d2);
    });

    test('missat set med utförda reps blir PR', () {
      final prs = personalRecords([
        entry(d1, [ex(bench, [work(const SetValues(weight: 100, reps: 5))])]),
        entry(d2, [ex(bench, [work(const SetValues(weight: 105, reps: 3), target: const SetValues(reps: 4))])]),
      ]);
      expect(prs[bench]!.value, 105);
      expect(prs[bench]!.set.missed(Measure.weight), isTrue);
    });

    test('FAIL utan mål: utförda reps kan bli PR; 0 reps (försöket gick inte) blir aldrig PR', () {
      final prs = personalRecords([
        entry(d1, [ex(bench, [work(const SetValues(weight: 100, reps: 1))])]),
        entry(d2, [ex(bench, [work(const SetValues(weight: 140, reps: 0), target: SetValues.empty)])]),
        entry(d2.add(const Duration(days: 1)), [ex(bench, [work(const SetValues(weight: 100, reps: 3), target: SetValues.empty)])]),
      ]);
      expect(prs[bench]!.value, 100);
      expect(prs[bench]!.set.values.reps, 3); // 3 × 100 slår 1 × 100 trots FAIL
    });

    test('uppvärmning, exkluderade och överhoppade räknas aldrig', () {
      final prs = personalRecords([
        entry(d1, [
          ex(bench, [warmup(const SetValues(weight: 200, reps: 1)), work(const SetValues(weight: 150, reps: 2), excluded: true), work(const SetValues(weight: 100, reps: 5))]),
        ]),
        entry(d2, [ex(bench, [work(const SetValues(weight: 300, reps: 1))], status: ExerciseStatus.skipped)]),
      ]);
      expect(prs[bench]!.value, 100);
    });

    test('ej loggade set räknas aldrig', () {
      final prs = personalRecords([
        entry(d1, [ex(bench, [work(const SetValues(weight: 120, reps: 5), logged: false), work(const SetValues(weight: 100, reps: 5))])]),
      ]);
      expect(prs[bench]!.value, 100);
    });

    test('lika vikt → fler reps vinner', () {
      final prs = personalRecords([
        entry(d1, [ex(bench, [work(const SetValues(weight: 100, reps: 5))])]),
        entry(d2, [ex(bench, [work(const SetValues(weight: 100, reps: 8))])]),
      ]);
      expect(prs[bench]!.set.values.reps, 8);
    });

    test('helt lika → det äldsta behålls', () {
      final prs = personalRecords([
        entry(d2, [ex(bench, [work(const SetValues(weight: 100, reps: 5))])]),
        entry(d1, [ex(bench, [work(const SetValues(weight: 100, reps: 5))])]),
      ]);
      expect(prs[bench]!.date, d1);
    });

    test('importerad historik konkurrerar på lika villkor', () {
      final prs = personalRecords([
        entry(d1, [ex(bench, [work(const SetValues(weight: 140, reps: 1))])], source: EntrySource.imported),
        entry(d2, [ex(bench, [work(const SetValues(weight: 120, reps: 3))])]),
      ]);
      expect(prs[bench]!.value, 140);
      expect(prs[bench]!.source, EntrySource.imported);
    });

    test('vilodagar påverkar inte', () {
      final prs = personalRecords([
        RestEntry(date: d3, sessionId: const SessionId('V'), note: 'promenad'),
        entry(d1, [ex(bench, [work(const SetValues(weight: 100, reps: 5))])]),
      ]);
      expect(prs.length, 1);
    });
  });

  group('progression', () {
    test('en punkt per pass, äldst först, med löpande PR-markering', () {
      final pts = progression([
        entry(d3, [ex(bench, [work(const SetValues(weight: 105, reps: 5))])]),
        entry(d1, [ex(bench, [work(const SetValues(weight: 100, reps: 5))])]),
        entry(d2, [ex(bench, [work(const SetValues(weight: 95, reps: 5))])]),
      ], bench);
      expect(pts.map((p) => p.value), [100, 95, 105]);
      expect(pts.map((p) => p.isPr), [false, false, true], reason: 'första gången är ett utgångsläge');
      expect(pts.map((p) => p.isFirst), [true, false, false]);
      expect(pts.last.set.values.weight, 105, reason: 'passets bästa set följer med (grafetiketten)');
    });

    test('PR-markering följer RECORDS: fler reps på samma vikt är också PR', () {
      final pts = progression([
        for (final (d, reps) in [(1, 1), (2, 2), (3, 3), (4, 3)])
          entry(DateTime(2026, 9, d), [ex(bench, [work(SetValues(weight: 130, reps: reps))])]),
      ], bench);
      expect(pts.map((p) => p.isPr), [false, false, true, false], reason: 'PR först från tredje passet');
    });

    test('samma övning två gånger i ett pass är ett pass', () {
      WorkoutEntry twice(DateTime d, double a, double b) => entry(d, [
            for (final kg in [a, b]) ex(bench, [work(SetValues(weight: kg, reps: 5))]),
          ]);
      final pts = progression([twice(d1, 80, 80), twice(d2, 90, 80), twice(d3, 100, 80)], bench);
      expect(pts.where((p) => p.isPr).map((p) => p.value), [100]);
      expect(pts.where((p) => p.isFirst).length, 1);
    });

    test('kroppsviktsövning plottar bara tillagd vikt — viktnedgång straffas inte', () {
      final pts = progression([
        entry(d1, [ex(chins, [work(const SetValues(extra: 10, reps: 5), bw: 100)], m: Measure.bodyweight)]),
        entry(d2, [ex(chins, [work(const SetValues(extra: 10, reps: 5), bw: 95)], m: Measure.bodyweight)]),
      ], chins);
      expect(pts.map((p) => p.value), [10, 10]);
    });
  });

  group('lastPerformance', () {
    test('senaste passet med minst ett loggat arbetsset', () {
      final last = lastPerformance([
        entry(d1, [ex(bench, [work(const SetValues(weight: 100, reps: 5))])]),
        entry(d3, [ex(bench, [warmup(const SetValues(weight: 60, reps: 8))])]),
        entry(d2, [ex(bench, [warmup(const SetValues(weight: 60, reps: 8)), work(const SetValues(weight: 102.5, reps: 5))])]),
      ], bench);
      expect(last!.date, d2);
      expect(last.workSets.single.values.weight, 102.5);
      expect(last.warmupSets.length, 1);
    });

    test('överhoppad övning hoppas över, ingen historik ger null', () {
      expect(lastPerformance([
        entry(d1, [ex(bench, [work(const SetValues(weight: 100, reps: 5))], status: ExerciseStatus.skipped)]),
      ], bench), isNull);
      expect(lastPerformance(const [], bench), isNull);
    });
  });

  group('radera felaktig data (Niklas 2026-10-06)', () {
    test('withoutSet: 1000 kg av misstag bort → näst bästa blir PR, passet står kvar', () {
      final oops = work(const SetValues(weight: 1000, reps: 1000));
      final real = work(const SetValues(weight: 100, reps: 5));
      final e2 = entry(d2, [ex(bench, [real, oops]), ex(chins, [work(const SetValues(extra: 0, reps: 8))], m: Measure.bodyweight)]);
      final h = [entry(d1, [ex(bench, [work(const SetValues(weight: 90, reps: 5))])]), e2];
      expect(personalRecords(h)[bench]!.value, 1000);

      final p = progression(h, bench).last;
      expect((p.entry, p.set.id), (e2, oops.id));
      final next = withoutSet(p.entry, p.rowId, p.set.id)!;
      expect(next.workout.id, e2.workout.id);
      expect(next.workout.exercises.length, 2);
      expect(personalRecords([h.first, next])[bench]!.value, 100);
      expect(withoutSet(e2, p.rowId, const SetId('finns_inte')), isNull);
    });

    test('withoutSet: sista settet bort → övningen försvinner ur passet, inte passet', () {
      final only = work(const SetValues(weight: 1000, reps: 1));
      final e = entry(d1, [ex(bench, [only]), ex(chins, [work(const SetValues(extra: 0, reps: 8))], m: Measure.bodyweight)]);
      final next = withoutSet(e, e.workout.exercises.first.id, only.id)!;
      expect(next.workout.exercises.map((x) => x.exerciseId), [chins]);
      expect(next.workout.isFinished, isTrue);
      expect(personalRecords([next])[bench], isNull);
    });

    test('withoutExercise: alla förekomster bort, övrigt orört; null om den inte fanns', () {
      final e = entry(d1, [
        ex(bench, [work(const SetValues(weight: 100, reps: 5))]),
        ex(chins, [work(const SetValues(extra: 0, reps: 8))], m: Measure.bodyweight),
        ex(bench, [work(const SetValues(weight: 80, reps: 10))]),
      ]);
      final next = withoutExercise(e, bench)!;
      expect(next.workout.exercises.map((x) => x.exerciseId), [chins]);
      expect(next.source, e.source);
      expect(withoutExercise(next, bench), isNull);
    });
  });
}
