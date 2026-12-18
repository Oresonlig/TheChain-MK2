/// Ett pågående pass i UI:t. Kör domänens operationer (workout_ops.dart) och
/// sparar VARJE ändring lokalt direkt — passet överlever att appen stängs mitt
/// i, och synkas till andra enheter (beslut 2026-10-02).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/repository.dart';
import '../domain/domain.dart';

class WorkoutController extends ChangeNotifier {
  WorkoutController({
    required this.repo,
    required this.workout,
    required this.newId,
    required this.onFinished,
    this.onChanged,
    this.onSetLogged,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now {
    expandedRowId = _firstOpen();
  }

  final Repository repo;
  final IdGen newId;
  final DateTime Function() _now;

  /// Anropas efter avslut (t.ex. synk + tillbaka till kedjan).
  final Future<void> Function() onFinished;

  /// Anropas efter varje sparad ändring (appen schemalägger en synk).
  final void Function()? onChanged;

  /// Ett set loggades (vilotimern startar) — även uppvärmning (LT 2026-10-08).
  final void Function()? onSetLogged;

  /// Passet avslutades eller kastades på en annan enhet — inga fler ändringar,
  /// annars skulle en sparning väcka det till liv igen.
  bool closedElsewhere = false;
  bool _disposed = false;

  /// Aktuellt läge. Ändras bara via metoderna nedan (som sparar direkt).
  Workout workout;

  /// Den expanderade övningen (en åt gången, som MK1:s V1 Collapse).
  String? expandedRowId;
  String? error;

  Exercise exerciseOf(WorkoutExercise r) =>
      repo.exercise(r.exerciseId) ??
      Exercise(id: r.exerciseId, name: r.exerciseId.value, group: MuscleGroup.other, measure: r.measure);

  Exercise _catalogue(ExerciseId id) =>
      repo.exercise(id) ?? Exercise(id: id, name: id.value, group: MuscleGroup.other, measure: Measure.weight);

  String? _firstOpen() {
    for (final r in workout.exercises) {
      if (r.status == ExerciseStatus.open) return r.id;
    }
    return null;
  }

  /// Sant = ändringen gick. Läs INTE [error] efteråt: skärmen kvitterar det
  /// redan i notifyListeners ([takeError]), så det är null igen.
  bool _apply(Workout Function() op) {
    if (closedElsewhere) {
      error = _closedMessage;
      notifyListeners();
      return false;
    }
    var ok = false;
    try {
      workout = op();
      ok = true;
      error = null;
      repo.saveActiveWorkout(workout, _now());
      onChanged?.call();
    } on WorkoutError catch (e) {
      error = e.message;
    }
    notifyListeners();
    return ok;
  }

  static const _closedMessage = 'This session was finished or discarded on another device';

  /// Läser om passet efter en synk som ändrade lokal data (annan enhet).
  void reloadFromRepo() {
    if (_disposed || closedElsewhere || workout.isFinished) return;
    final fresh = repo.activeWorkouts().where((w) => w.id == workout.id).firstOrNull;
    if (fresh == null) {
      closedElsewhere = true;
      error = _closedMessage;
    } else {
      workout = fresh;
      if (!workout.exercises.any((r) => r.id == expandedRowId)) expandedRowId = _firstOpen();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void expand(String rowId) {
    expandedRowId = expandedRowId == rowId ? null : rowId;
    notifyListeners();
  }

  // ── set ──
  void setValues(String rowId, SetId setId, SetValues v) => _apply(() => setValuesOp(workout, rowId, setId, v));

  void setTarget(String rowId, SetId setId, SetValues? target) => _apply(() => setTargetOp(workout, rowId, setId, target));

  /// FAIL-knappen: på ett loggat set → upplåst och väntar på LOG FAIL (målet
  /// ligger kvar); på ett upplåst fail → vanligt set igen.
  void toggleFailed(String rowId, SetId setId) {
    final s = workout.exercises.firstWhere((x) => x.id == rowId).sets.firstWhere((x) => x.id == setId);
    _apply(() => setFailed(workout, rowId, setId, s.isLogged || s.target == null));
  }

  /// Loggar eller låser upp ett set. Kroppsvikt fångas för kroppsviktsmätsätt.
  void toggleLog(String rowId, SetId setId) {
    final r = workout.exercises.firstWhere((x) => x.id == rowId);
    final s = r.sets.firstWhere((x) => x.id == setId);
    if (s.isLogged) {
      _apply(() => unlogSet(workout, rowId, setId));
      return;
    }
    final bw = r.measure.usesBodyweight ? (repo.bodyweight().lastOrNull?.kg) : null;
    final before = workout;
    _apply(() => logSet(workout, rowId, setId, bodyweightKg: bw));
    if (!identical(workout, before)) onSetLogged?.call();
  }

  void cycleSide(String rowId, SetId setId) => _apply(() => cycleSideOp(workout, rowId, setId));

  void addSet(String rowId, SetKind kind) => _apply(() => addSetOp(workout, rowId, kind, newId));
  void removeSet(String rowId, SetId setId) => _apply(() => removeSetOp(workout, rowId, setId));
  void removeLastSet(String rowId, SetKind kind) => _apply(() => removeLastUnlogged(workout, rowId, kind));

  /// UI:t visar felet (snackbar) och kvitterar det här.
  String? takeError() {
    final e = error;
    error = null;
    return e;
  }

  // ── övningar ──
  void markDone(String rowId) {
    _apply(() => setStatus(workout, rowId, ExerciseStatus.done));
    expandedRowId = _firstOpen();
    notifyListeners();
  }

  void skip(String rowId) {
    _apply(() => setStatus(workout, rowId, ExerciseStatus.skipped));
    expandedRowId = _firstOpen();
    notifyListeners();
  }

  void reopen(String rowId) {
    _apply(() => setStatus(workout, rowId, ExerciseStatus.open));
    expandedRowId = rowId;
    notifyListeners();
  }

  bool swapTemporarily(String rowId, ExerciseId to) =>
      _apply(() => swapTemporarilyOp(workout, rowId, _catalogue(to), repo.history(), newId));

  /// Permanent byte: ändrar programmet och byter även i det här passet.
  Future<void> swapPermanently(String rowId, ExerciseId to) async {
    final r = workout.exercises.firstWhere((x) => x.id == rowId);
    final slot = r.slotId;
    if (slot == null) {
      error = 'Extras are swapped by removing and adding';
      notifyListeners();
      return;
    }
    // Platsen kan ha tagits bort i Program medan passet pågår.
    final slots = repo.program().sessionById(workout.sessionId)?.slots ?? const <Slot>[];
    if (!slots.any((s) => s.id == slot)) {
      error = 'No longer in the program — swap for this session only';
      notifyListeners();
      return;
    }
    if (!swapTemporarily(rowId, to)) return; // loggade set: programmet rörs inte
    final p = swapPermanentlyOp(repo.program(), workout.sessionId, slot, to);
    await repo.saveProgram(p, _now());
    // I passet är det nu programmets övning, inte ett tillfälligt byte.
    _apply(() => workout.copyWith(exercises: [
          for (final x in workout.exercises)
            x.id != rowId
                ? x
                : WorkoutExercise(id: x.id, exerciseId: x.exerciseId, measure: x.measure, slotId: x.slotId, status: x.status, sets: x.sets),
        ]));
  }

  void addExtra(ExerciseId id) {
    _apply(() => addExtraOp(workout, _catalogue(id), repo.history(), newId));
    expandedRowId = workout.exercises.last.id;
    notifyListeners();
  }

  void removeExtra(String rowId) => _apply(() => removeExtraOp(workout, rowId));

  /// Tar bort övningen ur passet i programmet (permanent). Historik och PR
  /// följer övningens id och ligger kvar. I pågående pass: se [detachFromProgram].
  Future<void> removeFromProgram(String rowId) async {
    if (closedElsewhere) {
      error = _closedMessage;
      notifyListeners();
      return;
    }
    final r = workout.exercises.firstWhere((x) => x.id == rowId);
    final slot = r.slotId;
    if (slot == null) {
      error = 'Extras are not part of the program';
      notifyListeners();
      return;
    }
    final Program p;
    try {
      p = removeSlot(repo.program(), workout.sessionId, slot);
    } on WorkoutError catch (e) {
      error = e.message;
      notifyListeners();
      return;
    }
    await repo.saveProgram(p, _now());
    _apply(() => detachFromProgram(workout, rowId));
    if (expandedRowId == rowId && !workout.exercises.any((x) => x.id == rowId)) expandedRowId = _firstOpen();
    notifyListeners();
  }

  /// Extran blir permanent: en plats sist i passets program (MK1:s "+ Program",
  /// Niklas 2026-12-18). Loggade set ligger kvar på raden. Returnerar platsen
  /// (för UNDO), null om det inte gick ([error] säger varför).
  Future<SlotId?> addToProgram(String rowId) async {
    if (closedElsewhere) {
      error = _closedMessage;
      notifyListeners();
      return null;
    }
    final r = workout.exercises.firstWhere((x) => x.id == rowId);
    if (!r.isExtra) return null; // redan i programmet
    final slot = SlotId(newId());
    final Program p;
    try {
      p = addSlot(repo.program(), workout.sessionId, Slot(id: slot, exerciseId: r.exerciseId));
    } on WorkoutError {
      error = 'This session is no longer in your program';
      notifyListeners();
      return null;
    }
    await repo.saveProgram(p, _now());
    _apply(() => setRowSlot(workout, rowId, slot));
    return slot;
  }

  /// UNDO: platsen bort ur programmet, raden är extra igen. Är passet avslutat
  /// under tiden ändras bara programmet.
  Future<void> undoAddToProgram(String rowId, SlotId slot) async {
    if (repo.program().sessionById(workout.sessionId) != null) {
      await repo.saveProgram(removeSlot(repo.program(), workout.sessionId, slot), _now());
      onChanged?.call();
    }
    // Läs om: passet kan ha öppnats på nytt (egen controller) sedan dess.
    final fresh = repo.activeWorkouts().where((w) => w.id == workout.id).firstOrNull;
    if (fresh == null || !fresh.exercises.any((x) => x.id == rowId)) return;
    workout = fresh;
    _apply(() => setRowSlot(workout, rowId, null));
  }

  /// Övningens taggar ändrades inne i passet ([saved] är redan sparad). Sant =
  /// radens set lades om efter det nya schemat; falskt = dagens set är kvar.
  bool applyExerciseTags(String rowId, Exercise saved, {required bool schemeChanged}) {
    final reset = schemeChanged && setsUntouched(workout.exercises.firstWhere((x) => x.id == rowId));
    return _apply(() => applyTags(workout, saved, schemeChanged: schemeChanged, newId: newId)) && reset;
  }

  // ── anteckningar ──
  List<ExerciseNote> notesFor(ExerciseId id) => activeNotes(repo.notes(), id).toList();

  Future<void> addNote(ExerciseId id, String text, {bool pinned = false}) async {
    final t = text.trim();
    if (t.isEmpty) return;
    await repo.saveNote(ExerciseNote(id: newId(), exerciseId: id, text: t, createdAt: _now(), pinned: pinned), _now());
    onChanged?.call();
    notifyListeners();
  }

  /// Ändrad text/nål på samma anteckning (samma id). `createdAt` behålls, så
  /// en "till nästa pass" arkiveras som förut. Tom text = ingen ändring (✕ tar bort).
  Future<void> editNote(ExerciseNote n, String text, {required bool pinned}) async {
    final t = text.trim();
    if (t.isEmpty || (t == n.text && pinned == n.pinned)) return;
    await repo.saveNote(
        ExerciseNote(id: n.id, exerciseId: n.exerciseId, text: t, createdAt: n.createdAt, pinned: pinned), _now());
    onChanged?.call();
    notifyListeners();
  }

  Future<void> deleteNote(ExerciseNote n) async {
    await repo.deleteNote(n.id, _now());
    onChanged?.call();
    notifyListeners();
  }

  /// UNDO efter borttagen anteckning (nyare stämpel vinner över tombstonen).
  Future<void> restoreNote(ExerciseNote n) async {
    await repo.saveNote(n, _now());
    onChanged?.call();
    notifyListeners();
  }

  // ── avsluta ──
  /// Släckt när passet redan är avslutat — ett andra FINISH har inget att göra.
  bool get canFinish => !workout.isFinished && workout.canFinish;

  Future<bool> finish({String? note}) async {
    if (closedElsewhere) {
      error = _closedMessage;
      notifyListeners();
      return false;
    }
    try {
      // Pass startat före Workout.sessionName: namnet som det är nu, vid avslut.
      final base = workout.sessionName != null
          ? workout
          : workout.copyWith(sessionName: repo.program().sessionById(workout.sessionId)?.name);
      final named = note == null ? base : base.withNote(note);
      final res = finishWorkout(named, _now(), repo.notes());
      await repo.saveHistory(res.entry, _now());
      for (final n in res.notes) {
        await repo.saveNote(n, _now());
      }
      workout = res.entry.workout;
      notifyListeners();
      // Inte await: passet är redan sparat lokalt. En synk som hängde på dåligt
      // gym-nät höll kvar vyn, och nästa FINISH föll tyst på "already
      // finished" (Niklas 2026-10-06).
      unawaited(onFinished());
      return true;
    } on WorkoutError catch (e) {
      error = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<void> discard() async {
    if (!closedElsewhere) await repo.discardActiveWorkout(workout, _now());
    unawaited(onFinished()); // som finish: vänta aldrig på nätet
  }
}

// Namnen på domänens operationer krockar med metoderna ovan — alias här.
Workout setValuesOp(Workout w, String r, SetId s, SetValues v) => setValues(w, r, s, v);
Workout setTargetOp(Workout w, String r, SetId s, SetValues? t) => setTarget(w, r, s, t);
Workout cycleSideOp(Workout w, String r, SetId s) => cycleSide(w, r, s);
Workout addSetOp(Workout w, String r, SetKind k, IdGen g) => addSet(w, r, k, g);
Workout removeSetOp(Workout w, String r, SetId s) => removeSet(w, r, s);
Workout swapTemporarilyOp(Workout w, String r, Exercise to, Iterable<HistoryEntry> h, IdGen g) =>
    swapTemporarily(w, r, to, h, g);
Program swapPermanentlyOp(Program p, SessionId s, SlotId slot, ExerciseId to) => swapPermanently(p, s, slot, to);
Workout addExtraOp(Workout w, Exercise e, Iterable<HistoryEntry> h, IdGen g) => addExtra(w, e, h, g);
Workout removeExtraOp(Workout w, String r) => removeExtra(w, r);
