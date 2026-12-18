import 'package:flutter_test/flutter_test.dart';
import 'package:the_chain/domain/domain.dart';

void main() {
  test('id:n är exakt MK1:s exId (nycklar ur Niklas riktiga state)', () {
    expect(exerciseIdFromName('Bench Press (BB)'), const ExerciseId('ex_bench_press_bb'));
    expect(exerciseIdFromName('Face Pulls (external rotation)'), const ExerciseId('ex_face_pulls_external_rotation'));
    expect(exerciseIdFromName('Pull-ups (pronated)'), const ExerciseId('ex_pull_ups_pronated'));
    expect(exerciseIdFromName('Power Clean + Shoulder Press'), const ExerciseId('ex_power_clean_shoulder_press'));
    expect(exerciseIdFromName('Chins (supinated)'), const ExerciseId('ex_chins_supinated'));
    expect(exerciseIdFromName("  Weird -- Name!! "), const ExerciseId('ex_weird_name'));
  });

  test('biblioteket: inga dubbletter, alla har namn', () {
    final ids = exerciseLibrary.map((e) => e.id).toList();
    expect(ids.toSet().length, ids.length);
    expect(exerciseLibrary.length, greaterThan(100));
    expect(exerciseLibrary.every((e) => e.name.isNotEmpty && !e.isCustom), isTrue);
  });

  test('mätsätt följer MK1 för stickprov', () {
    expect(libraryExercise(const ExerciseId('ex_dead_hang'))!.measure, Measure.bodyweightTimed);
    expect(libraryExercise(const ExerciseId('ex_assault_bike'))!.measure, Measure.cardioSprint);
    expect(libraryExercise(const ExerciseId('ex_running_with_sprints'))!.measure, Measure.runSprint);
    expect(libraryExercise(const ExerciseId('ex_ab_wheel'))!.measure, Measure.repsOnly);
    expect(libraryExercise(const ExerciseId('ex_chins_supinated'))!.measure, Measure.bodyweight);
    expect(libraryExercise(const ExerciseId('ex_bench_press_bb'))!.measure, Measure.weight);
  });

  test('2026-10-06: kettlebell = suffix (KB) i muskelgruppen, luckor ifyllda', () {
    expect(libraryExercise(const ExerciseId('ex_shrugs_smith'))!.group, MuscleGroup.traps);
    expect(libraryExercise(const ExerciseId('ex_swing_kb'))!.group, MuscleGroup.legs);
    expect(libraryExercise(const ExerciseId('ex_front_rack_carry_kb'))!.measure, Measure.carry);
    expect(libraryExercise(const ExerciseId('ex_one_arm_row_db'))!.unilateral, isTrue);
    expect(exerciseLibrary.where((e) => e.name.endsWith('(KB)')).length, 8);
  });

  test('2026-12-18: Preacher Curl (Cable), båda armarna som standard', () {
    final e = libraryExercise(const ExerciseId('ex_preacher_curl_cable'))!;
    expect((e.group, e.unilateral, e.measure), (MuscleGroup.arms, false, Measure.weight));
  });

  test('resolveExercise: egen övning först, justering applicerad', () {
    const myId = ExerciseId('custom_1');
    const mine = Exercise(id: myId, name: 'My Press', group: MuscleGroup.chest, measure: Measure.weight, isCustom: true);
    expect(resolveExercise(myId, custom: {myId: mine})!.name, 'My Press');
    final dl = resolveExercise(const ExerciseId('ex_deadlift'),
        overrides: {const ExerciseId('ex_deadlift'): const ExerciseOverride(scheme: SetScheme.ramp)})!;
    expect(dl.scheme, SetScheme.ramp);
    expect(resolveExercise(const ExerciseId('ex_finns_inte')), isNull);
  });

  test('2026-10-14: One-Arm Pulldown i biblioteket; arkiverad egen med samma id skuggar inte', () {
    const id = ExerciseId('ex_one_arm_pulldown');
    expect(libraryExercise(id)!.unilateral, isTrue);
    expect(libraryExercise(id)!.group, MuscleGroup.back);
    const gone = Exercise(id: id, name: 'One arm pulldown', group: MuscleGroup.back, measure: Measure.weight, isCustom: true, archived: true);
    expect(resolveExercise(id, custom: {id: gone})!.isCustom, isFalse);
    const live = Exercise(id: id, name: 'One arm pulldown', group: MuscleGroup.back, measure: Measure.weight, isCustom: true);
    expect(resolveExercise(id, custom: {id: live})!.isCustom, isTrue);
  });
}
