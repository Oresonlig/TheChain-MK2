/// Detaljerna bakom varje siffra i rundans fönster (Niklas 2026-12-18:
/// "överblicken finns där, men om man vill kan man grotta ner sig lite").
/// Bara text — fönstret ritar.
library;

import '../../domain/domain.dart';
import '../format.dart';

/// Siffrorna i fönstrets ordning (två rader om tre).
enum RoundStat { sessions, sets, prs, days, restDays, skipped }

typedef RoundRow = ({String title, String value, String? note});

/// Rader per siffra. Tom lista = inget att visa, siffran går inte att trycka på.
Map<RoundStat, List<RoundRow>> roundDetails({
  required RoundSummary summary,
  required List<NewRecord> records,
  required String Function(HistoryEntry) sessionNameOf,
  required String Function(ExerciseId) nameOf,
  required WeightUnit unit,
}) {
  final workouts = summary.entries.whereType<WorkoutEntry>().toList();
  // Ett överhoppat pass som ändå tränades räknas inte som överhoppat.
  final skips = {
    for (final e in summary.entries.whereType<SkippedEntry>())
      if (summary.skippedIds.contains(e.sessionId)) e.sessionId: e,
  };
  return {
    RoundStat.sessions: [
      for (final e in workouts) (title: sessionNameOf(e), value: fmtWeekday(e.date), note: null),
    ],
    RoundStat.sets: [
      for (final e in workouts)
        if (workSetCount(e.workout) case final n when n > 0)
          (title: sessionNameOf(e), value: n == 1 ? '1 set' : '$n sets', note: null),
    ],
    RoundStat.prs: [
      for (final r in records)
        if (fmtRecordChange(r.record, r.previous, unit) case (final now, final before))
          (title: nameOf(r.record.exerciseId), value: now, note: 'Before: $before'),
    ],
    RoundStat.days: [
      (title: 'Started', value: fmtWeekday(summary.start), note: null),
      (title: 'Finished', value: fmtWeekday(summary.end), note: null),
    ],
    RoundStat.restDays: [
      for (final e in summary.entries.whereType<RestEntry>()) (title: 'Rest day', value: fmtWeekday(e.date), note: e.note),
    ],
    RoundStat.skipped: [
      for (final e in skips.values) (title: sessionNameOf(e), value: fmtWeekday(e.date), note: e.reason),
    ],
  };
}
