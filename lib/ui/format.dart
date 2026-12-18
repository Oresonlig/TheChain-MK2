/// Visningsformat. Allt lagras metriskt; enheterna styr bara texten.
library;

import '../domain/domain.dart';

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String fmtWeight(double kg, WeightUnit u) =>
    u == WeightUnit.lbs ? '${_num(kg * 2.20462)} lbs' : '${_num(kg)} kg';

String fmtPace(double kmh) {
  if (kmh <= 0 || !kmh.isFinite) return '—';
  final secPerKm = 3600 / kmh;
  var m = secPerKm ~/ 60;
  var s = (secPerKm % 60).round();
  if (s == 60) {
    m++;
    s = 0;
  }
  return '$m:${s.toString().padLeft(2, '0')} /km';
}

/// PR-värdet i läsbar form.
String fmtRecord(PersonalRecord pr, WeightUnit u) {
  final v = pr.set.values;
  return switch (pr.measure.pr) {
    PrMetric.weight => '${fmtWeight(pr.value, u)}${v.reps != null ? ' × ${v.reps}' : ''}',
    PrMetric.extra => 'BW + ${fmtWeight(v.extra ?? 0, u)}${v.reps != null ? ' × ${v.reps}' : ''}',
    PrMetric.reps => '${pr.value.round()} reps',
    PrMetric.secs => pr.measure.minutesInput ? '${_num(pr.value / 60)} min' : '${pr.value.round()} s',
    PrMetric.dist => '${_num(pr.value)} km',
    PrMetric.sprints => '${pr.value.round()} sprints',
    PrMetric.pace => fmtPace(pr.value),
  };
}

/// Nytt och gammalt rekord. Ser de likadana ut skrivs det som avgjorde med:
/// "60 s · BW + 10 kg" mot "60 s · BW + 5 kg".
(String, String) fmtRecordChange(PersonalRecord now, PersonalRecord before, WeightUnit u) {
  final a = fmtRecord(now, u), b = fmtRecord(before, u);
  if (a != b) return (a, b);
  String detail(PersonalRecord p) => switch (p.measure.pr) {
        PrMetric.extra => ' · ${fmtWeight(p.value, u)} total',
        PrMetric.secs => ' · BW + ${fmtWeight(p.set.values.extra ?? 0, u)}',
        PrMetric.pace => ' · ${_num(p.set.values.dist ?? 0)} km',
        PrMetric.weight || PrMetric.reps || PrMetric.dist || PrMetric.sprints => '',
      };
  return ('$a${detail(now)}', '$b${detail(before)}');
}

/// "4 Oct"
String fmtDayMonth(DateTime d) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${m[d.month - 1]}';
}

/// "Sun, 4 Oct"
String fmtWeekday(DateTime d) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${days[d.weekday - 1]}, ${fmtDayMonth(d)}';
}

String fmtDate(DateTime d) => '${fmtDayMonth(d)} ${d.year}';

/// "4 Oct 2026 · 13:05"
String fmtDateTime(DateTime d) => '${fmtDate(d)} · ${fmtTime(d)}';

String fmtTime(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
