/// F3 — kedjevyn (hem). Slidern överst; under den det valda passet med
/// övningar och "förra gången", och knappen för att starta/fortsätta.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../app/whats_new.dart';
import '../../domain/domain.dart';
import '../../theme/active_mark.dart';
import '../../theme/chain_theme.dart';
import '../../theme/background_scope.dart';
import '../../theme/surfaces.dart';
import '../copy_text.dart';
import '../delete_ux.dart';
import '../nanosuit_scaffold.dart';
import '../onboarding/welcome_panel.dart';
import '../program/program_screen.dart';
import '../units.dart';
import '../whats_new_dialog.dart';
import '../workout/workout_screen.dart';
import 'chain_strip.dart';
import 'round_complete.dart';
import 'round_details.dart';

class ChainScreen extends StatefulWidget {
  const ChainScreen({
    super.key,
    required this.app,
    this.email = '',
    this.buildLabel = '',
    this.now,
    this.visible = true,
    this.devTools = false,
  });

  final AppController app;
  final String email;
  final String buildLabel;
  final DateTime Function()? now;

  /// Kedjefliken är den som syns (HomeShell: IndexedStack bygger alla flikar).
  final bool visible;

  /// DEV-/lokalt bygge: testknappar som aldrig skriver data.
  final bool devTools;

  @override
  State<ChainScreen> createState() => _ChainScreenState();
}

class _ChainScreenState extends State<ChainScreen> {
  SessionId? _selected;

  /// Den klara rundan vars fönster är öppet (null = inget). [_preview] =
  /// DEV-knappen: NEXT ROUND spelar animationen men skriver ingenting.
  RoundSummary? _round;
  bool _preview = false;
  Map<RoundStat, List<RoundRow>> _roundDetails = const {};

  /// DEV-bygget: visa NEXT ROUND utan att rundan är klar. Bara på skärmen.
  bool _previewNextRound = false;

  DateTime get _now => (widget.now ?? DateTime.now)();

  void _openRound(RoundSummary s, {required bool preview}) {
    final repo = widget.app.repo;
    if (repo == null) return;
    final program = repo.program();
    final details = roundDetails(
      summary: s,
      records: repo.roundRecords(s),
      sessionNameOf: (e) => repo.sessionNameOf(e, program),
      nameOf: (id) => repo.exercise(id)?.name ?? id.value,
      unit: repo.settings().weightUnit,
    );
    setState(() {
      _round = s;
      _preview = preview;
      _roundDetails = details;
    });
  }

  /// NEXT ROUND i fönstret — först här byts rundan.
  bool _nextRound() {
    final ready = _preview || widget.app.repo?.chain().awaitingNext != null;
    setState(() {
      _selected = null;
      _previewNextRound = false;
    });
    if (ready && !_preview) unawaited(widget.app.startNextRound());
    return ready;
  }

  Future<void> _copyRound(RoundSummary s, Program program) async {
    final letters = ChainStrip.letters(program);
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(
      text: buildRoundCopyText(
        summary: s,
        sessions: [
          for (final x in program.sessions)
            (letter: letters[x.id] ?? '?', name: x.isRest ? 'Rest day' : x.name, skipped: s.skippedIds.contains(x.id)),
        ],
        prs: _roundDetails[RoundStat.prs] ?? const [],
      ),
    ));
    messenger.showSnackBar(const SnackBar(content: Text('Copied')));
  }

  Future<void> _openWorkout(SessionId id) async {
    // Ett pass i taget (Niklas 2026-10-04: i MK1 glömde han ibland att avsluta).
    // Spärren gäller bara NYA pass: ett pass som redan pågår öppnas alltid —
    // annars låser två pågående (t.ex. från två enheter) varandra.
    final active = widget.app.repo?.activeWorkouts() ?? const [];
    final other = active.any((w) => w.sessionId == id) ? null : active.where((w) => w.sessionId != id).firstOrNull;
    if (other != null) {
      final target = widget.app.repo!.program().sessionById(id)?.name ?? 'a new session';
      await _inProgress(other, (name) => 'Finish or discard $name before you start $target.');
      return;
    }
    final wc = widget.app.openWorkout(id);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WorkoutScreen(controller: wc, app: widget.app)));
    if (mounted) setState(() => _selected = null); // tillbaka: visa nästa föreslagna
  }

  /// "X is in progress" — Cancel eller gå till det pågående passet.
  Future<void> _inProgress(Workout other, String Function(String name) content) async {
    final name = widget.app.repo!.program().sessionById(other.sessionId)?.name ?? other.sessionId.value;
    final goThere = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${name.toUpperCase()} is in progress'),
        content: Text(content(name)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Go to $name')),
        ],
      ),
    );
    if (goThere == true && mounted) await _openWorkout(other.sessionId);
  }

  /// UNDO på ett avslutat pass: ett pass i taget gäller även här (2026-10-15).
  Future<void> _undoWorkout(WorkoutEntry entry) async {
    final other =
        widget.app.repo?.activeWorkouts().where((w) => w.sessionId != entry.workout.sessionId).firstOrNull;
    if (other != null) {
      await _inProgress(other, (name) => 'Finish or discard $name before you undo this session.');
      return;
    }
    if (await _confirmUndo(context)) await widget.app.undoWorkout(entry);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.app,
      builder: (context, _) {
        return ChainScaffold(
        ambient: widget.app.repo?.settings().ambientEffects ?? true,
        child: Stack(children: [
          _content(context),
          if ((_round, widget.app.repo) case (final s?, final repo?))
            Positioned.fill(
              child: Builder(builder: (context) {
                final program = repo.program();
                final letters = ChainStrip.letters(program);
                return RoundComplete(
                  key: ValueKey(s.round),
                  summary: s,
                  letters: [for (final x in program.sessions) (x.id, letters[x.id] ?? '?')],
                  restIds: {for (final x in program.sessions) if (x.isRest) x.id},
                  details: _roundDetails,
                  handlesBack: widget.visible,
                  onBack: () => setState(() => _round = null),
                  onCopy: () => _copyRound(s, program),
                  onNext: _nextRound,
                  onDone: () => setState(() => _round = null),
                );
              }),
            ),
        ]),
      );
      },
    );
  }

  /// Byggs inuti ChainScaffold (temat och glaset hämtas därifrån). Den yttre
  /// ListenableBuilder bygger om — en andra lyssnare här byggde om allt två gånger.
  Widget _content(BuildContext context) {
    return Builder(
        builder: (context) {
          final repo = widget.app.repo;
          if (repo == null) return const Center(child: CircularProgressIndicator());
          final c = context.chain;
          final text = Theme.of(context).textTheme;
          final program = repo.program();
          final chain = repo.chain();
          final history = repo.history();
          final inProgress = {for (final w in repo.activeWorkouts()) w.sessionId};

          // Ny användare (tomt program): välkomstskärmen — den enda gången
          // byggaren nås från kedjevyn (Niklas 2026-10-04/05: så lite plotter som möjligt).
          if (program.sessions.isEmpty) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
              children: [WelcomePanel(app: widget.app)],
            );
          }

          final selected = _selected ?? inProgress.firstOrNull ?? chain.next ?? program.sessions.first.id;
          final session = program.sessionById(selected) ?? program.sessions.first;
          final trainingCount = program.sessions.length;

          return ListView(
            addRepaintBoundaries: glassListRepaintBoundaries,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('THE', style: text.titleLarge!.copyWith(letterSpacing: 5, fontSize: 22)),
                    Text('CHAIN',
                        style: text.titleLarge!.copyWith(
                          letterSpacing: 5,
                          fontSize: 22,
                          color: c.accent,
                          shadows: [Shadow(color: c.accent.withValues(alpha: .6), blurRadius: 12)],
                        )),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(widget.buildLabel, style: text.labelSmall),
                  const SizedBox(height: 4),
                  Row(children: [
                    Text(widget.app.status == 'Synced' ? 'SYNCED' : 'SYNC', style: text.labelSmall),
                    const SizedBox(width: 6),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.app.status == 'Synced' ? c.success : c.textFaint,
                      ),
                    ),
                  ]),
                ]),
              ]),
              if (widget.app.update != null) ...[
                const SizedBox(height: 8),
                _UpdateBanner(app: widget.app),
              ],
              const SizedBox(height: 8),
              Text(
                '${chain.done.length}/$trainingCount sessions done'
                '${chain.skipped.isEmpty ? '' : ' · ${chain.skipped.length} skipped'} · Round ${chain.round}',
                style: text.bodySmall,
              ),
              const SizedBox(height: 10),
              ChainStrip(
                program: program,
                chain: chain,
                selected: session.id,
                inProgress: inProgress,
                animate: repo.settings().ambientEffects,
                onSelect: (id) => setState(() => _selected = id),
              ),
              // Rundan är klar: öppna överblicken, eller ändra ett pass först
              // (Niklas 2026-11-04, 2026-12-18). Rundan byts inne i fönstret.
              if (chain.awaitingNext != null || _previewNextRound) ...[
                const SizedBox(height: 16),
                GestureDetector(
                  onTap: () => _openRound(
                    chain.awaitingNext ??
                        chain.lastRound ??
                        RoundSummary(
                          round: chain.round,
                          start: _now.subtract(const Duration(days: 8)),
                          end: _now,
                          trained: program.sessions.length,
                          skipped: 0,
                        ),
                    preview: chain.awaitingNext == null,
                  ),
                  child: PrimaryRim(
                    enabled: true,
                    child: Raised(
                      material: c.raisedActive,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: Text('NEXT ROUND', style: text.labelLarge!.copyWith(color: c.onAccent))),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text('Round ${chain.round} is done. Need to change something? Open the session and tap UNDO.',
                    style: text.labelSmall, textAlign: TextAlign.center),
              ],
              const SizedBox(height: 20),
              if (session.isRest)
                _RestPanel(
                  key: ValueKey('rest-${session.id.value}'),
                  done: chain.isDone(session.id),
                  onDone: (note) => widget.app.markRestDone(session.id, note: note),
                  onUndo: () async {
                    final last = (history.whereType<RestEntry>().where((e) => e.sessionId == session.id).toList()
                          ..sort((a, b) => b.date.compareTo(a.date)))
                        .firstOrNull;
                    if (last == null || !await _confirmUndo(context, rest: true) || !context.mounted) return;
                    final messenger = ScaffoldMessenger.of(context);
                    await widget.app.undoRest(last);
                    showUndo(messenger, 'Forced rest day not done', () => widget.app.restoreHistoryEntry(last));
                  },
                )
              else
                _SessionPanel(
                  session: session,
                  letter: ChainStrip.letters(program)[session.id]!,
                  isNext: chain.next == session.id,
                  done: chain.isDone(session.id),
                  skipped: chain.isSkipped(session.id)
                      ? (history.whereType<SkippedEntry>().where((e) => e.sessionId == session.id).toList()
                            ..sort((a, b) => b.date.compareTo(a.date)))
                          .firstOrNull
                      : null,
                  inProgress: inProgress.contains(session.id),
                  active: repo.activeWorkoutFor(session.id),
                  history: history,
                  now: _now,
                  exerciseOf: (id) => repo.exercise(id),
                  settings: repo.settings(),
                  onStart: () => _openWorkout(session.id),
                  onAddExercises: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => SessionEditScreen(app: widget.app, sessionId: session.id))),
                  onCopy: (entry) async {
                    await Clipboard.setData(ClipboardData(
                      text: buildCopyText(
                        workout: entry.workout,
                        sessionName: repo.sessionNameOf(entry, program),
                        nameOf: (id) => repo.exercise(id)?.name ?? id.value,
                        settings: repo.settings(),
                      ),
                    ));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
                    }
                  },
                  onUndo: _undoWorkout,
                  onSkip: () async {
                    final reason = await _askSkipReason(context, session.name);
                    if (reason != null) await widget.app.skipSession(session.id, reason);
                  },
                  onUndoSkip: (entry) async {
                    if (!await _confirmUndo(context, skip: true) || !context.mounted) return;
                    final messenger = ScaffoldMessenger.of(context);
                    await widget.app.undoSkip(entry);
                    showUndo(messenger, 'Skip undone', () => widget.app.restoreHistoryEntry(entry));
                  },
                ),
              if (widget.devTools) ...[
                const SizedBox(height: 32),
                // DEV-bygget: visa NEXT ROUND och spela ROUND COMPLETE utan att
                // något skrivs eller synkas (Niklas 2026-11-04).
                GhostButton(
                  label: 'DEV · TEST NEXT ROUND',
                  color: c.textFaint,
                  onTap: () => setState(() => _previewNextRound = !_previewNextRound),
                ),
                // Rutan som STABLE visar efter en uppdatering — sparar ingenting här.
                const SizedBox(height: 8),
                GhostButton(
                  label: "DEV · WHAT'S NEW",
                  color: c.textFaint,
                  onTap: () => showWhatsNew(context, whatsNewNotes.last),
                ),
              ],
            ],
          );
        },
    );
  }

  Future<bool> _confirmUndo(BuildContext context, {bool rest = false, bool skip = false}) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(rest
              ? 'Undo forced rest day?'
              : skip
                  ? 'Undo skip?'
                  : 'Undo this session?'),
          content: Text(rest
              ? 'The forced rest day is marked as not done again.'
              : skip
                  ? 'The session is back in the chain, waiting to be trained.'
                  : 'The session opens again with everything you logged, so you can fix it. '
                      'It counts as done again when you finish it.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Undo')),
          ],
        ),
      ) ==
      true;

  /// Anledningen är obligatorisk (Niklas 2026-10-04) — SKIP är släckt tills
  /// något vettigt står i fältet. Inga snabbval: det ska kosta en tanke.
  Future<String?> _askSkipReason(BuildContext context, String sessionName) async {
    // Ingen dispose: dialogens stängningsanimation läser fältet efter pop.
    final field = TextEditingController();
    return showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) {
            final ok = field.text.trim().length >= kMinSkipReason;
            return AlertDialog(
              title: Text('Skip ${sessionName.toUpperCase()}?'),
              content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('It counts as handled in this round, but not as trained.'),
                const SizedBox(height: 12),
                TextField(
                  controller: field,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setLocal(() {}),
                  decoration: const InputDecoration(hintText: 'Why are you skipping this session?'),
                ),
              ]),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                TextButton(onPressed: ok ? () => Navigator.pop(ctx, field.text.trim()) : null, child: const Text('Skip')),
              ],
            );
          },
        ),
      );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({required this.app});
  final AppController app;

  @override
  Widget build(BuildContext context) {
    final c = context.chain;
    final text = Theme.of(context).textTheme;
    final busy = app.updateStatus != null && app.updateStatus!.startsWith('Downloading');
    return Glass(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(children: [
        Icon(Icons.system_update, color: c.accent),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Update available · build ${app.update!.build}', style: text.titleMedium),
            if (app.updateStatus != null) Text(app.updateStatus!, style: text.bodySmall),
          ]),
        ),
        GestureDetector(
          onTap: busy ? null : app.installUpdate,
          child: Raised(
            material: c.raisedActive,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(busy ? '…' : 'UPDATE', style: text.labelLarge!.copyWith(fontSize: 12, color: c.onAccent)),
          ),
        ),
      ]),
    );
  }
}

class _SessionPanel extends StatelessWidget {
  const _SessionPanel({
    required this.session,
    required this.letter,
    required this.isNext,
    required this.done,
    required this.skipped,
    required this.inProgress,
    required this.active,
    required this.history,
    required this.now,
    required this.exerciseOf,
    required this.settings,
    required this.onStart,
    required this.onAddExercises,
    required this.onCopy,
    required this.onUndo,
    required this.onSkip,
    required this.onUndoSkip,
  });

  final Session session;
  final String letter;
  final bool isNext, done, inProgress;

  /// Det pågående passet (null = inget pågår). Listan visar då PASSETS
  /// övningar — byten, extra och status — inte programmets (2026-10-23).
  final Workout? active;

  /// Överhoppat i den här rundan (null = inte överhoppat).
  final SkippedEntry? skipped;
  final VoidCallback onSkip;
  final ValueChanged<SkippedEntry> onUndoSkip;
  final List<HistoryEntry> history;
  final DateTime now;
  final Exercise? Function(ExerciseId) exerciseOf;
  final UserSettings settings;
  final VoidCallback onStart, onAddExercises;
  final ValueChanged<WorkoutEntry> onCopy;
  final ValueChanged<WorkoutEntry> onUndo;

  @override
  Widget build(BuildContext context) {
    final c = context.chain;
    final text = Theme.of(context).textTheme;
    final lastOfSession = (history.whereType<WorkoutEntry>().where((e) => e.workout.sessionId == session.id).toList()
          ..sort((a, b) => b.date.compareTo(a.date)))
        .firstOrNull;
    final skip = inProgress ? null : skipped;
    final canStart = inProgress || session.slots.isNotEmpty;
    final statusText = inProgress
        ? 'IN PROGRESS'
        : skip != null
            ? 'SKIPPED · ${daysAgo(skip.date, now).toUpperCase()}'
            : done
                ? 'DONE · ${daysAgo(lastOfSession?.date ?? now, now).toUpperCase()}'
                : isNext
                    ? 'NEXT UP'
                    : 'LATER IN THE CHAIN';
    final statusColor = inProgress ? c.success : (done || skip != null ? c.textFaint : c.accent);
    final letterText = Text(letter, style: text.titleLarge!.copyWith(color: skip != null ? c.textFaint : c.accent));

    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (skip != null) SkippedLetter(mark: c.skippedMark, color: c.textMuted, child: letterText) else letterText,
          const SizedBox(width: 12),
          Expanded(child: Text(session.name.toUpperCase(), style: text.titleMedium!.copyWith(letterSpacing: 2))),
        ]),
        const SizedBox(height: 4),
        Text(statusText, style: text.labelSmall!.copyWith(color: statusColor)),
        const SizedBox(height: 12),
        // Överhoppat: anledningen + UNDO. Ingen COPY — inget att dela.
        if (skip != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: c.ruleAbove,
            child: Text(skip.reason, style: text.bodyMedium!.copyWith(color: c.textBody)),
          ),
          const SizedBox(height: 16),
          GhostButton(
            label: 'UNDO',
            leadingIcon: Icons.undo,
            onTap: () => onUndoSkip(skip),
            color: c.textMuted,
            borderColor: c.borderStrong,
            height: 52,
          ),
        ]
        // Avslutat pass är LÅST (Niklas 2026-10-02): visa vad som gjordes +
        // COPY och UNDO. Ingen "train again".
        else if (done && !inProgress && lastOfSession != null) ...[
          for (final ex in lastOfSession.workout.exercises) _DoneExercise(
            name: exerciseOf(ex.exerciseId)?.name ?? ex.exerciseId.value,
            row: ex,
            settings: settings,
          ),
          if (lastOfSession.workout.note case final n?)
            Container(
              padding: const EdgeInsets.only(top: 10),
              decoration: c.ruleAbove,
              child: Text(n, style: text.bodyMedium!.copyWith(color: c.textBody)),
            ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: GhostButton(
                label: 'UNDO',
                leadingIcon: Icons.undo,
                onTap: () => onUndo(lastOfSession),
                color: c.textMuted,
                borderColor: c.borderStrong,
                height: 52,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: GestureDetector(
                onTap: () => onCopy(lastOfSession),
                child: Raised(
                  material: c.raisedActive,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.copy, size: 18, color: c.onAccent),
                    const SizedBox(width: 8),
                    Text('COPY', style: text.labelLarge!.copyWith(color: c.onAccent)),
                  ]),
                ),
              ),
            ),
          ]),
        ] else ...[
          if (active case final w? when w.exercises.isNotEmpty)
            for (final row in w.exercises) _ActiveExercise(
              name: exerciseOf(row.exerciseId)?.name ?? row.exerciseId.value,
              row: row,
              last: lastPerformance(history, row.exerciseId),
              now: now,
              settings: settings,
            )
          else
          for (final slot in session.slots) _ExercisePreview(
            exercise: exerciseOf(slot.exerciseId),
            id: slot.exerciseId,
            last: lastPerformance(history, slot.exerciseId),
            now: now,
            settings: settings,
          ),
          if (!canStart) Text('No exercises yet', style: text.bodySmall),
          const SizedBox(height: 16),
          // Ett tomt pass går inte att starta: knappen leder till det som
          // saknas i stället för att vara släckt (Niklas 2026-12-18).
          GestureDetector(
            onTap: canStart ? onStart : onAddExercises,
            // Stilla kant bara på START — på CONTINUE roterar den (nedan).
            child: PrimaryRim(
              enabled: !inProgress,
              // Pågående pass: samma markör som fliken i kedjan, så ögat dras
              // till CONTINUE (Niklas 2026-10-23).
              child: PrimaryActiveMark(
                active: inProgress,
                animate: settings.ambientEffects,
                child: Raised(
                  material: c.raisedActive,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                        inProgress
                            ? 'CONTINUE SESSION'
                            : canStart
                                ? 'START SESSION'
                                : '+ ADD EXERCISES',
                        style: text.labelLarge!.copyWith(color: c.onAccent)),
                  ),
                ),
              ),
            ),
          ),
          // Diskret, som "Discard session" inne i passet. Bara före start —
          // ett påbörjat pass kasseras först (aldrig två utvägar samtidigt).
          if (!inProgress && !done) ...[
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: onSkip,
                child: Text('Skip session', style: text.bodySmall),
              ),
            ),
          ],
        ],
      ]),
    );
  }
}

class _DoneExercise extends StatelessWidget {
  const _DoneExercise({required this.name, required this.row, required this.settings});
  final String name;
  final WorkoutExercise row;
  final UserSettings settings;

  @override
  Widget build(BuildContext context) {
    final c = context.chain;
    final text = Theme.of(context).textTheme;
    final sets = row.sets.where((s) => s.isLogged).toList();
    var w = 0, s = 0;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: c.ruleAbove,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, style: text.titleMedium!.copyWith(color: row.status == ExerciseStatus.skipped ? c.textFaint : c.textStrong)),
        if (row.status == ExerciseStatus.skipped)
          Text('Skipped', style: text.bodySmall)
        else
          for (final set in [...sets.where((x) => x.kind == SetKind.warmup), ...sets.where((x) => x.kind == SetKind.work)])
            Text(
              '${set.kind == SetKind.warmup ? 'W${++w}' : 'S${++s}'}  ${fmtSet(set, row.measure, settings)}',
              style: text.bodySmall!.copyWith(color: set.kind == SetKind.work ? c.textBody : c.textMuted),
            ),
      ]),
    );
  }
}

class _ExercisePreview extends StatelessWidget {
  const _ExercisePreview({required this.exercise, required this.id, required this.last, required this.now, required this.settings});

  final Exercise? exercise;
  final ExerciseId id;
  final LastPerformance? last;
  final DateTime now;
  final UserSettings settings;

  @override
  Widget build(BuildContext context) {
    final c = context.chain;
    final text = Theme.of(context).textTheme;
    final m = last?.exercise.measure ?? exercise?.measure ?? Measure.weight;
    final summary = last == null ? 'No history yet' : last!.workSets.map((s) => fmtSet(s, m, settings)).join('  ·  ');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: c.ruleAbove,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(exercise?.name ?? id.value, style: text.titleMedium),
        const SizedBox(height: 2),
        Text(
          last == null ? summary : 'Last (${daysAgo(last!.date, now)}): $summary',
          style: text.bodySmall,
        ),
      ]),
    );
  }
}

/// En övning i det pågående passet: samma etiketter och status som passkortet
/// (workout_screen `_card`), plus dagens loggade set eller "förra gången".
/// Gjort/överhoppat dämpas — aldrig dolt.
class _ActiveExercise extends StatelessWidget {
  const _ActiveExercise({required this.name, required this.row, required this.last, required this.now, required this.settings});

  final String name;
  final WorkoutExercise row;
  final LastPerformance? last;
  final DateTime now;
  final UserSettings settings;

  @override
  Widget build(BuildContext context) {
    final c = context.chain;
    final text = Theme.of(context).textTheme;
    final logged = row.sets.where((s) => s.isLogged).toList();
    final statusText = switch (row.status) {
      ExerciseStatus.done => 'DONE',
      ExerciseStatus.skipped => 'SKIPPED',
      ExerciseStatus.open => logged.isEmpty ? '' : '${logged.length}/${row.sets.length} LOGGED',
    };
    final open = row.status == ExerciseStatus.open;
    final work = logged.where((s) => s.kind == SetKind.work).toList();
    final String detail;
    if (row.status == ExerciseStatus.skipped) {
      detail = 'Skipped today';
    } else if (work.isNotEmpty) {
      detail = 'Today: ${work.map((s) => fmtSet(s, row.measure, settings)).join('  ·  ')}';
    } else if (last case final l?) {
      detail = 'Last (${daysAgo(l.date, now)}): ${l.workSets.map((s) => fmtSet(s, l.exercise.measure, settings)).join('  ·  ')}';
    } else {
      detail = 'No history yet';
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: c.ruleAbove,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: text.titleMedium!.copyWith(color: open ? c.textStrong : c.textMuted)),
            if (row.temporarySwapFrom != null)
              Text('Swapped for today', style: text.labelSmall!.copyWith(color: c.accent)),
            if (row.isExtra) Text('Extra · today only', style: text.labelSmall!.copyWith(color: c.accent)),
            const SizedBox(height: 2),
            Text(detail, style: text.bodySmall),
          ]),
        ),
        if (statusText.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 8, top: 2),
            child: Text(statusText,
                style: text.labelSmall!.copyWith(color: row.status == ExerciseStatus.done ? c.success : c.textFaint)),
          ),
      ]),
    );
  }
}

class _RestPanel extends StatefulWidget {
  const _RestPanel({super.key, required this.done, required this.onDone, required this.onUndo});

  final bool done;
  final Future<void> Function(String? note) onDone;
  final VoidCallback onUndo;

  @override
  State<_RestPanel> createState() => _RestPanelState();
}

class _RestPanelState extends State<_RestPanel> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.chain;
    final text = Theme.of(context).textTheme;
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('V', style: text.titleLarge!.copyWith(color: c.restGold)),
          const SizedBox(width: 12),
          Text('FORCED REST DAY', style: text.titleMedium!.copyWith(letterSpacing: 2)),
        ]),
        const SizedBox(height: 4),
        Text(widget.done ? 'DONE' : 'Active rest — a light walk or stretching.',
            style: text.labelSmall!.copyWith(color: widget.done ? c.textFaint : c.restGold)),
        if (widget.done) ...[
          const SizedBox(height: 16),
          GhostButton(
            label: 'UNDO',
            leadingIcon: Icons.undo,
            onTap: widget.onUndo,
            color: c.textMuted,
            borderColor: c.borderStrong,
            height: 52,
          ),
        ],
        if (!widget.done) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            style: text.bodyMedium!.copyWith(color: c.textStrong),
            decoration: InputDecoration(
              hintText: 'Note (optional)',
              hintStyle: text.bodySmall,
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: c.borderStrong), borderRadius: c.fieldRadius),
              focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: c.restGold), borderRadius: c.fieldRadius),
            ),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => widget.onDone(_note.text),
            child: Raised(
              material: c.raisedActive,
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text('MARK FORCED REST DAY DONE', style: text.labelLarge!.copyWith(color: c.onAccent))),
            ),
          ),
        ],
      ]),
    );
  }
}
