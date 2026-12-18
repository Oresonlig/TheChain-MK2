import 'package:flutter_test/flutter_test.dart';
import 'package:the_chain/domain/domain.dart';

const bench = ExerciseId('bench_press_bb'), deadlift = ExerciseId('deadlift'), row = ExerciseId('row');
const chins = ExerciseId('chins'), hang = ExerciseId('dead_hang'), flyes = ExerciseId('flyes');

final lib = <ExerciseId, Exercise>{
  bench: const Exercise(id: bench, name: 'Bench Press (BB)', group: MuscleGroup.chest, measure: Measure.weight),
  deadlift: const Exercise(id: deadlift, name: 'Deadlift', group: MuscleGroup.back, measure: Measure.weight, scheme: SetScheme.ramp),
  row: const Exercise(id: row, name: 'Unilateral Row', group: MuscleGroup.back, measure: Measure.weight, unilateral: true),
  chins: const Exercise(id: chins, name: 'Chins', group: MuscleGroup.back, measure: Measure.bodyweight),
  hang: const Exercise(id: hang, name: 'Dead Hang', group: MuscleGroup.back, measure: Measure.bodyweightTimed),
  flyes: const Exercise(id: flyes, name: 'Flyes (Cable)', group: MuscleGroup.chest, measure: Measure.weight),
};
Exercise cat(ExerciseId id) => lib[id]!;

var _n = 0;
String gen() => 'id${_n++}';

const sessionB = Session(id: SessionId('B'), name: 'Back', slots: [
  Slot(id: SlotId('B1'), exerciseId: hang),
  Slot(id: SlotId('B2'), exerciseId: deadlift),
  Slot(id: SlotId('B3'), exerciseId: row),
]);
final now = DateTime(2026, 10, 2, 18);

int warm(WorkoutExercise r) => r.sets.where((s) => s.kind == SetKind.warmup).length;
int work(WorkoutExercise r) => r.sets.where((s) => s.kind == SetKind.work).length;

void main() {
  group('standardset (MK1:s regler)', () {
    test('utan historik: HIT 2+1, ramp 0+4, unilateral 2+1, kroppsvikt 0+3, tid 0+1', () {
      expect(defaultCounts(cat(bench), const []), const SetCounts(2, 1));
      expect(defaultCounts(cat(deadlift), const []), const SetCounts(0, 4));
      expect(defaultCounts(cat(row), const []), const SetCounts(2, 1));
      expect(defaultCounts(cat(chins), const []), const SetCounts(0, 3));
      expect(defaultCounts(cat(hang), const []), const SetCounts(0, 1));
    });

    test('förra passets antal följer med, max 8', () {
      SetEntry s(SetKind k) => SetEntry(id: SetId(gen()), kind: k, values: const SetValues(weight: 60, reps: 5), isLogged: true);
      final hist = [
        WorkoutEntry(
          workout: Workout(id: const WorkoutId('old'), sessionId: const SessionId('A'), startedAt: DateTime(2026, 9, 1), finishedAt: DateTime(2026, 9, 1),
              exercises: [WorkoutExercise(id: 'x', exerciseId: bench, measure: Measure.weight, status: ExerciseStatus.done,
                  sets: [s(SetKind.warmup), ...List.generate(10, (_) => s(SetKind.work))])]),
        ),
      ];
      expect(defaultCounts(cat(bench), hist), const SetCounts(1, 8));
    });
  });

  group('startWorkout', () {
    test('en rad per plats med standardset; programmet orört', () {
      final w = startWorkout(sessionB, cat, const [], now, gen);
      expect(w.exercises.map((r) => r.exerciseId), [hang, deadlift, row]);
      expect(w.exercises.map((r) => r.slotId), const [SlotId('B1'), SlotId('B2'), SlotId('B3')]);
      expect(warm(w.exercises[1]), 0); // ramp
      expect(work(w.exercises[1]), 4);
      expect(w.isFinished, isFalse);
      expect(w.canFinish, isFalse);
    });

    test('vilodag kan inte startas som pass', () {
      const rest = Session(id: SessionId('V'), name: 'Rest', kind: SessionKind.rest);
      expect(() => startWorkout(rest, cat, const [], now, gen), throwsA(isA<WorkoutError>()));
    });
  });

  group('set', () {
    late Workout w;
    late WorkoutExercise r;
    setUp(() {
      w = startWorkout(sessionB, cat, const [], now, gen);
      r = w.exercises[2]; // row: 2 uppvärmning + 1 arbete
    });

    test('skriva, sätta mål och logga', () {
      final sid = r.sets.last.id;
      w = setValues(w, r.id, sid, const SetValues(weight: 40, reps: 9));
      w = setTarget(w, r.id, sid, const SetValues(reps: 10));
      w = logSet(w, r.id, sid);
      final s = w.exercises[2].sets.last;
      expect(s.isLogged, isTrue);
      expect(s.missed(Measure.weight), isTrue);
    });

    test('uppvärmning läggs efter sista uppvärmningen, arbete sist', () {
      w = addSet(w, r.id, SetKind.warmup, gen);
      w = addSet(w, r.id, SetKind.work, gen);
      expect(w.exercises[2].sets.map((s) => s.kind),
          [SetKind.warmup, SetKind.warmup, SetKind.warmup, SetKind.work, SetKind.work]);
    });

    test('loggat set tas inte bort tyst', () {
      final sid = r.sets.last.id;
      w = logSet(setValues(w, r.id, sid, const SetValues(weight: 40, reps: 10)), r.id, sid);
      expect(() => removeSet(w, r.id, sid), throwsA(isA<WorkoutError>()));
      w = removeSet(unlogSet(w, r.id, sid), r.id, sid);
      expect(w.exercises[2].sets.length, 2);
    });

    test('ingenting ändras i bakgrunden: ett borttaget set kommer inte tillbaka', () {
      w = removeSet(w, r.id, r.sets.first.id);
      w = setValues(w, r.id, r.sets.last.id, const SetValues(weight: 40, reps: 10));
      w = logSet(w, r.id, r.sets.last.id);
      expect(w.exercises[2].sets.length, 2);
    });
  });

  group('byten och extra', () {
    test('tillfälligt byte: nya set, original sparat, byte tillbaka nollställer', () {
      var w = startWorkout(sessionB, cat, const [], now, gen);
      final r = w.exercises[0];
      w = swapTemporarily(w, r.id, cat(chins), const [], gen);
      expect(w.exercises[0].exerciseId, chins);
      expect(w.exercises[0].temporarySwapFrom, hang);
      expect(w.exercises[0].measure, Measure.bodyweight);
      expect(work(w.exercises[0]), 3);
      w = swapTemporarily(w, r.id, cat(hang), const [], gen);
      expect(w.exercises[0].temporarySwapFrom, isNull);
    });

    test('byte blockeras när rader har loggade set (inget loggat försvinner)', () {
      var w = startWorkout(sessionB, cat, const [], now, gen);
      final r = w.exercises[0];
      w = logSet(setValues(w, r.id, r.sets.first.id, const SetValues(secs: 60)), r.id, r.sets.first.id);
      expect(() => swapTemporarily(w, r.id, cat(chins), const [], gen), throwsA(isA<WorkoutError>()));
    });

    test('extraövning läggs sist utan plats och kan tas bort', () {
      var w = startWorkout(sessionB, cat, const [], now, gen);
      w = addExtra(w, cat(flyes), const [], gen);
      expect(w.exercises.last.isExtra, isTrue);
      expect(() => removeExtra(w, w.exercises.first.id), throwsA(isA<WorkoutError>()));
      w = removeExtra(w, w.exercises.last.id);
      expect(w.exercises.length, 3);
    });
  });

  group('taggar och permanent extra i passet (Niklas 2026-12-18)', () {
    Exercise benchAs(SetScheme s, {bool uni = false}) => cat(bench).copyWith(scheme: s, unilateral: uni);
    late Workout w;
    setUp(() => w = addExtra(startWorkout(sessionB, cat, const [], now, gen), cat(bench), const [], gen));
    WorkoutExercise r() => w.exercises.last;

    test('Ramp på orörd rad: 0 + 4; tillbaka till standard: 2 + 1; andra rader orörda', () {
      final others = w.exercises.take(3).toList();
      w = applyTags(w, benchAs(SetScheme.ramp), schemeChanged: true, newId: gen);
      expect((warm(r()), work(r())), (0, 4));
      w = applyTags(w, benchAs(SetScheme.standard), schemeChanged: true, newId: gen);
      expect((warm(r()), work(r())), (2, 1));
      expect(w.exercises.take(3), others);
    });

    test('ifyllt eller loggat: seten ligger kvar', () {
      final sid = r().sets.last.id;
      w = setValues(w, r().id, sid, const SetValues(weight: 40));
      w = applyTags(w, benchAs(SetScheme.ramp), schemeChanged: true, newId: gen);
      expect((warm(r()), work(r())), (2, 1));
      w = logSet(w, r().id, sid);
      w = applyTags(w, benchAs(SetScheme.singles), schemeChanged: true, newId: gen);
      expect((warm(r()), work(r())), (2, 1));
      expect(r().sets.last.values.weight, 40);
    });

    test('L/R av: sidan bort från ologgade set, kvar på loggade', () {
      final a = r().sets.first.id, b = r().sets.last.id;
      w = logSet(cycleSide(cycleSide(w, r().id, a), r().id, b), r().id, b);
      w = applyTags(w, benchAs(SetScheme.standard, uni: true), schemeChanged: false, newId: gen);
      expect((r().sets.first.side, r().sets.last.side), (Side.left, Side.left));
      w = applyTags(w, benchAs(SetScheme.standard), schemeChanged: false, newId: gen);
      expect((r().sets.first.side, r().sets.last.side), (null, Side.left));
    });

    test('setRowSlot: samma rad, set och status; null = extra igen', () {
      final before = r();
      w = setRowSlot(w, before.id, const SlotId('B9'));
      expect((r().id, r().slotId, r().sets, r().isExtra), (before.id, const SlotId('B9'), before.sets, false));
      w = setRowSlot(w, before.id, null);
      expect(r().isExtra, isTrue);
    });
  });

  group('avsluta', () {
    test('kräver att alla rader är gjorda eller överhoppade; ologgade set följer inte med', () {
      var w = startWorkout(sessionB, cat, const [], now, gen);
      expect(() => finishWorkout(w, now, const []), throwsA(isA<WorkoutError>()));
      final r0 = w.exercises[0];
      w = logSet(setValues(w, r0.id, r0.sets.first.id, const SetValues(secs: 75)), r0.id, r0.sets.first.id);
      w = setStatus(w, r0.id, ExerciseStatus.done);
      w = setStatus(w, w.exercises[1].id, ExerciseStatus.skipped);
      w = setStatus(w, w.exercises[2].id, ExerciseStatus.skipped);
      final res = finishWorkout(w, now.add(const Duration(hours: 1)), const []);
      final done = res.entry.workout;
      expect(done.isFinished, isTrue);
      expect(done.exercises[0].sets.length, 1);
      expect(done.exercises[1].sets, isEmpty); // överhoppad: ologgade set släpps
      expect(() => setStatus(done, done.exercises[0].id, ExerciseStatus.open), throwsA(isA<WorkoutError>()));
    });
  });

  group('DONE, minus-knapparna, FAIL och L/R (Niklas 2026-10-03)', () {
    late Workout w;
    late WorkoutExercise r;
    setUp(() {
      w = startWorkout(sessionB, cat, const [], now, gen);
      r = w.exercises[2]; // row: 2 uppvärmning + 1 arbete, unilateral
    });
    WorkoutExercise row() => w.exercises[2];
    Workout logIt(Workout w, SetId id) => logSet(setValues(w, r.id, id, const SetValues(weight: 40, reps: 8)), r.id, id);

    test('DONE kräver att varje set är loggat och minst ett set', () {
      expect(() => setStatus(w, r.id, ExerciseStatus.done), throwsA(isA<WorkoutError>()));
      w = logIt(w, r.sets.last.id);
      expect(row().canMarkDone, isFalse); // uppvärmningarna ologgade
      expect(() => setStatus(w, r.id, ExerciseStatus.done), throwsA(isA<WorkoutError>()));
      w = removeLastUnlogged(w, r.id, SetKind.warmup);
      w = removeLastUnlogged(w, r.id, SetKind.warmup);
      expect(row().canMarkDone, isTrue);
      w = setStatus(w, r.id, ExerciseStatus.done);
      expect(row().status, ExerciseStatus.done);
      // Inga set alls: aldrig DONE — då är det SKIP.
      w = removeLastUnlogged(w, w.exercises[0].id, SetKind.work);
      expect(w.exercises[0].canMarkDone, isFalse);
    });

    test('minus tar bort SISTA OLOGGADE setet av sorten; loggade rörs aldrig', () {
      for (var i = 0; i < 11; i++) {
        w = addSet(w, r.id, SetKind.work, gen); // "råkade klicka i 13 set"
      }
      final firstWork = row().sets.firstWhere((s) => s.kind == SetKind.work).id;
      w = logIt(w, firstWork);
      while (row().sets.any((s) => s.kind == SetKind.work && !s.isLogged)) {
        w = removeLastUnlogged(w, r.id, SetKind.work);
      }
      expect(row().sets.where((s) => s.kind == SetKind.work).map((s) => s.id), [firstWork]);
      expect(() => removeLastUnlogged(w, r.id, SetKind.work), throwsA(isA<WorkoutError>()));
      expect(row().sets.where((s) => s.kind == SetKind.warmup).length, 2);
    });

    test('FAIL på loggat set låser upp (väntar på LOG FAIL); tomt mål = ✗; mål 4 av 3 = missat; av = inget mål', () {
      final sid = r.sets.last.id;
      w = logSet(setValues(w, r.id, sid, const SetValues(weight: 100, reps: 3)), r.id, sid);
      w = setFailed(w, r.id, sid, true);
      expect(row().sets.last.target, isNotNull);
      expect(row().sets.last.isLogged, isFalse, reason: 'upplåst tills LOG FAIL');
      expect(row().sets.last.values.reps, 3, reason: 'siffrorna ligger kvar');
      w = logSet(w, r.id, sid); // LOG FAIL
      expect(row().sets.last.isLogged, isTrue);
      expect(row().sets.last.missed(Measure.weight), isTrue);
      // ✓ igen (lås upp) behåller målet → knappen säger LOG FAIL igen.
      expect(unlogSet(w, r.id, sid).exercises.firstWhere((x) => x.id == r.id).sets.last.target, isNotNull);
      w = setTarget(w, r.id, sid, const SetValues(reps: 4));
      expect(row().sets.last.missed(Measure.weight), isTrue);
      w = setTarget(w, r.id, sid, const SetValues(reps: 3));
      expect(row().sets.last.missed(Measure.weight), isFalse); // målet nått
      w = setFailed(w, r.id, sid, false);
      expect(row().sets.last.target, isNull);
      expect(row().sets.last.missed(Measure.weight), isFalse);
    });

    test('L/R cyklar: ingen → L → R → ingen; låst när settet är loggat', () {
      final sid = r.sets.first.id;
      w = cycleSide(w, r.id, sid);
      expect(row().sets.first.side, Side.left);
      w = cycleSide(w, r.id, sid);
      expect(row().sets.first.side, Side.right);
      w = cycleSide(w, r.id, sid);
      expect(row().sets.first.side, isNull);
      w = logIt(w, sid);
      expect(() => cycleSide(w, r.id, sid), throwsA(isA<WorkoutError>()));
    });

    test('vilodag med och utan anteckning', () {
      const rest = Session(id: SessionId('V'), name: 'Rest', kind: SessionKind.rest);
      expect(completeRest(rest, now, note: '  lätt promenad ').note, 'lätt promenad');
      expect(completeRest(rest, now, note: '   ').note, isNull);
      expect(() => completeRest(sessionB, now), throwsA(isA<WorkoutError>()));
    });
  });

  group('programändringar', () {
    const program = Program(sessions: [sessionB]);
    const b = SessionId('B'), b1 = SlotId('B1');

    test('permanent byte ger platsen ny övning, utan minne av den gamla', () {
      var p = swapPermanently(program, b, b1, chins);
      p = swapPermanently(p, b, b1, flyes);
      final slot = p.sessions.first.slots.first;
      expect(slot.id, b1);
      expect(slot.exerciseId, flyes);
      expect(p.sessions.first.slots.length, sessionB.slots.length);
    });

    test('namn krävs, och kedjan behåller minst ett träningspass', () {
      expect(() => renameSession(program, b, '  '), throwsA(isA<WorkoutError>()));
      expect(renameSession(program, b, ' Back ').sessions.first.name, 'Back');
      expect(() => addSession(program, const Session(id: SessionId('X'), name: ' ')), throwsA(isA<WorkoutError>()));
      var p = addSession(program, const Session(id: SessionId('V'), name: 'Rest', kind: SessionKind.rest));
      expect(() => removeSession(p, b), throwsA(isA<WorkoutError>()));
      p = removeSession(p, const SessionId('V'));
      p = addSession(p, const Session(id: SessionId('C'), name: 'Core'));
      expect(removeSession(p, b).sessions.map((s) => s.id), const [SessionId('C')]);
    });

    test('lägga till, flytta och ta bort platser och pass', () {
      var p = addSlot(program, b, const Slot(id: SlotId('B4'), exerciseId: flyes));
      p = moveSlot(p, b, const SlotId('B4'), 0);
      expect(p.sessions.first.slots.first.id, const SlotId('B4'));
      p = removeSlot(p, b, const SlotId('B4'));
      expect(p.sessions.first.slots.length, 3);
      p = addSession(p, const Session(id: SessionId('V'), name: 'Rest', kind: SessionKind.rest), at: 0);
      p = moveSession(p, const SessionId('V'), 1);
      expect(p.sessions.map((s) => s.id), const [SessionId('B'), SessionId('V')]);
      expect(() => addSlot(p, const SessionId('V'), const Slot(id: SlotId('x'), exerciseId: bench)),
          throwsA(isA<WorkoutError>()));
      p = renameSession(p, b, '  Back heavy ');
      expect(p.sessionById(b)!.name, 'Back heavy');
    });
  });
}
