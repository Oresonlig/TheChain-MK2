/// PR-motorn och "förra gången" — EN motor över historiken (Gör om #7).
/// MK1 hade samma loop på tre ställen (getAllPRs, buildPRMap,
/// getExerciseProgression) plus importerade PR som specialfall.
library;

import 'history.dart';
import 'ids.dart';
import 'measure.dart';
import 'set_entry.dart';
import 'workout.dart';

class PersonalRecord {
  const PersonalRecord({
    required this.exerciseId,
    required this.measure,
    required this.set,
    required this.date,
    required this.value,
    required this.tiebreak,
    required this.source,
  });

  final ExerciseId exerciseId;
  final Measure measure;
  final SetEntry set;
  final DateTime date;
  final double value;
  final double tiebreak;

  /// Importerade resultat konkurrerar på lika villkor (beslut 4).
  final EntrySource source;
}

class ProgressionPoint {
  const ProgressionPoint({
    required this.date,
    required this.value,
    required this.isPr,
    required this.isFirst,
    required this.set,
    required this.measure,
    required this.entry,
    required this.rowId,
  });

  final DateTime date;
  final double value;

  /// Nytt PR vid den här punkten: slår allt tidigare (värde, sedan tiebreak) och
  /// övningen är loggad i minst [minWorkoutsBeforePr] pass före.
  final bool isPr;

  /// Första gången övningen loggas: "First log", inget PR (Niklas 2026-12-18).
  final bool isFirst;

  /// Passets bästa set (för etiketten "130 kg × 1") och mätsättet det loggades i.
  final SetEntry set;
  final Measure measure;

  /// Passet och övningsraden settet ligger i — för "Delete this set".
  final WorkoutEntry entry;
  final String rowId;
}

class LastPerformance {
  const LastPerformance({required this.date, required this.exercise});

  final DateTime date;
  final WorkoutExercise exercise;

  List<SetEntry> get workSets =>
      exercise.sets.where((s) => s.kind == SetKind.work && s.isLogged).toList();
  List<SetEntry> get warmupSets =>
      exercise.sets.where((s) => s.kind == SetKind.warmup && s.isLogged).toList();
}

/// Övningar i avslutade pass som räknas: ej överhoppade, nyast först.
Iterable<(DateTime, EntrySource, WorkoutExercise, WorkoutEntry)> _performed(
  Iterable<HistoryEntry> history,
  ExerciseId? only,
) sync* {
  final entries = history.whereType<WorkoutEntry>().toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  for (final e in entries) {
    for (final ex in e.workout.exercises) {
      if (ex.status == ExerciseStatus.skipped) continue;
      if (only != null && ex.exerciseId != only) continue;
      yield (e.date, e.source, ex, e);
    }
  }
}

/// Bästa arbetsset enligt mätsättets PR-regel: högst värde, sedan tiebreak.
/// Uppvärmning räknas aldrig.
(SetEntry, double, double)? bestSet(Measure m, Iterable<SetEntry> sets, {double? Function(SetEntry)? valueOf}) {
  (SetEntry, double, double)? best;
  for (final s in sets) {
    if (s.kind != SetKind.work) continue;
    final v = (valueOf ?? m.prValue)(s);
    if (v == null) continue;
    final tb = m.prTiebreak(s);
    if (best == null || v > best.$2 || (v == best.$2 && tb > best.$3)) best = (s, v, tb);
  }
  return best;
}

/// PR per övning. Inget döljs: rekordet är det som faktiskt lyftes (Niklas
/// 2026-10-05 — MK1:s "ignore PR" dolde hela övningen för gott, även framtida PR).
/// Vid helt lika värde och tiebreak vinner det äldsta — det sattes först.
/// [measureOf] = övningens NUVARANDE mätsätt: bara pass loggade med det räknas,
/// så ett bytt mätsätt startar om rekordet utan att något raderas. Byter man
/// tillbaka kommer de gamla rekorden tillbaka (Niklas 2026-10-04).
Map<ExerciseId, PersonalRecord> personalRecords(
  Iterable<HistoryEntry> history, {
  Measure? Function(ExerciseId id)? measureOf,
}) {
  final out = <ExerciseId, PersonalRecord>{};
  for (final (date, source, ex, _) in _performed(history, null)) {
    if (!_current(ex, measureOf?.call(ex.exerciseId))) continue;
    final b = bestSet(ex.measure, ex.sets);
    if (b == null) continue;
    final (set, v, tb) = b;
    final cur = out[ex.exerciseId];
    final better = cur == null ||
        v > cur.value ||
        (v == cur.value && tb > cur.tiebreak) ||
        (v == cur.value && tb == cur.tiebreak && date.isBefore(cur.date));
    if (better) {
      out[ex.exerciseId] = PersonalRecord(
        exerciseId: ex.exerciseId,
        measure: ex.measure,
        set: set,
        date: date,
        value: v,
        tiebreak: tb,
        source: source,
      );
    }
  }
  return out;
}

/// Ett rekord satt under en runda, och det som gällde innan rundan.
typedef NewRecord = ({PersonalRecord record, PersonalRecord previous});

/// Så många tidigare pass ska övningen vara loggad i innan ett nytt rekord
/// kallas PR: före rundan i överblicken, före passet i Progress. Många övningar är gjorda i åratal utanför appen, så de första
/// gångerna är bara ett utgångsläge (Niklas 2026-12-18: "PR efter ett par omgångar").
const minWorkoutsBeforePr = 2;

/// Nuvarande rekord ([records]) satta mellan [start] och [end], äldst först.
List<NewRecord> newRecords(
  Map<ExerciseId, PersonalRecord> records,
  Iterable<HistoryEntry> history, {
  required DateTime start,
  required DateTime end,
  Measure? Function(ExerciseId id)? measureOf,
}) {
  final set = records.values.where((p) => !p.date.isBefore(start) && !p.date.isAfter(end)).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  if (set.isEmpty) return const [];
  final earlier = history.where((e) => e.date.isBefore(start)).toList();
  final before = personalRecords(earlier, measureOf: measureOf);
  final workouts = <ExerciseId, Set<WorkoutEntry>>{};
  for (final (_, _, ex, entry) in _performed(earlier, null)) {
    if (!_current(ex, measureOf?.call(ex.exerciseId)) || bestSet(ex.measure, ex.sets) == null) continue;
    workouts.putIfAbsent(ex.exerciseId, () => {}).add(entry);
  }
  return [
    for (final r in set)
      if (before[r.exerciseId] case final previous?)
        if (workouts[r.exerciseId]!.length >= minWorkoutsBeforePr) (record: r, previous: previous),
  ];
}

/// Värdet som plottas. Kroppsviktsmätsätt visar bara tillagd vikt, så att en
/// viktnedgång inte ser ut som styrketapp (MK1 3.78.6).
double? progressionValue(Measure m, SetEntry s) {
  if (m.pr == PrMetric.extra) {
    return m.prValue(s) == null ? null : s.values.extra;
  }
  return m.prValue(s);
}

/// Loggad med [measure] (null = okänt mätsätt, allt räknas).
bool _current(WorkoutExercise ex, Measure? measure) => measure == null || ex.measure == measure;

/// En punkt per pass där övningen loggats (passets bästa set), äldst först.
/// [measure] = bara pass loggade med det mätsättet (se [personalRecords]).
List<ProgressionPoint> progression(Iterable<HistoryEntry> history, ExerciseId id, {Measure? measure}) {
  final rows = _performed(history, id).toList().reversed;
  final out = <ProgressionPoint>[];
  (double, double)? high;
  final workouts = <WorkoutEntry>{};
  for (final (date, _, ex, entry) in rows) {
    if (!_current(ex, measure)) continue;
    final b = bestSet(ex.measure, ex.sets, valueOf: (s) => progressionValue(ex.measure, s));
    if (b == null) continue;
    final (set, v, tb) = b;
    final isBest = high == null || v > high.$1 || (v == high.$1 && tb > high.$2);
    if (isBest) high = (v, tb);
    workouts.add(entry);
    out.add(ProgressionPoint(
      date: date,
      value: v,
      isPr: isBest && workouts.length > minWorkoutsBeforePr, // det här passet inräknat
      isFirst: out.isEmpty,
      set: set,
      measure: ex.measure,
      entry: entry,
      rowId: ex.id,
    ));
  }
  return out;
}

/// Senaste passet där övningen har minst ett loggat arbetsset.
LastPerformance? lastPerformance(Iterable<HistoryEntry> history, ExerciseId id) {
  for (final (date, _, ex, _) in _performed(history, id)) {
    final hasWork = ex.sets.any((s) => s.kind == SetKind.work && s.isLogged);
    if (hasWork) return LastPerformance(date: date, exercise: ex);
  }
  return null;
}
