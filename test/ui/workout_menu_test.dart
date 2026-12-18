// Passets ⋮-meny och pennan (Niklas 2026-12-18, från gymmet): göra en extra
// permanent, sätta Ramp utan att lämna passet, och rakt in i Program.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_chain/app/app_controller.dart';
import 'package:the_chain/domain/domain.dart';
import 'package:the_chain/theme/nanosuit.dart';
import 'package:the_chain/ui/program/program_screen.dart';
import 'package:the_chain/ui/workout/workout_screen.dart';

import '../app/fake_backend.dart';

void main() {
  testWidgets('extra: Tags → Ramp lägger om seten, Add permanently → programmet; pennan → hela kedjan', (tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    const a = SessionId('A'), flyes = ExerciseId('ex_flyes_db');
    final app = AppController(FakeBackend(mk1: {'sessionOrder': ['A', 'B'], 'restSlots': <int>[]}));
    await tester.runAsync(() async {
      await app.start();
      await app.signIn('x', 'secret');
      await pumpEventQueue();
      await app.importFromWebsite();
      await app.updateSettings(app.repo!.settings().copyWith(workoutTourSeen: true));
    });
    final wc = app.openWorkout(a)..addExtra(flyes);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: MaterialApp(theme: nanosuitThemeData(), home: WorkoutScreen(controller: wc, app: app)),
    ));
    Future<void> settle() async {
      await tester.pump();
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await settle();

    Future<void> menu(String item) async {
      await tester.tap(find.byTooltip('More'));
      await settle();
      await tester.tap(find.text(item));
      await settle();
    }

    await menu('Tags — Ramp, Singles, L/R');
    expect(find.text('MEASURED AS'), findsNothing, reason: 'bara taggarna');
    await tester.tap(find.text('RAMP'));
    await tester.pump();
    await tester.tap(find.text('SAVE'));
    await settle();
    expect(app.repo!.exercise(flyes)!.scheme, SetScheme.ramp);
    expect(wc.workout.exercises.last.sets.map((s) => s.kind), List.filled(4, SetKind.work));

    final before = app.repo!.program().sessionById(a)!.slots.length;
    expect(find.text('Extra · today only'), findsOneWidget);
    await menu('Add permanently');
    expect(app.repo!.program().sessionById(a)!.slots.length, before + 1);
    expect(find.text('Extra · today only'), findsNothing);
    await tester.tap(find.text('UNDO'));
    await settle();
    expect(app.repo!.program().sessionById(a)!.slots.length, before);
    expect(find.text('Extra · today only'), findsOneWidget);

    await tester.tap(find.byTooltip('Edit program'));
    await settle();
    expect(find.byType(ProgramScreen), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });
}
