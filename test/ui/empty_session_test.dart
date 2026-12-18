// Ett pass utan övningar var en återvändsgränd: START släckt och en text om
// Settings. Nu leder knappen rakt in i passet (Niklas 2026-12-18).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_chain/app/app_controller.dart';
import 'package:the_chain/domain/domain.dart';
import 'package:the_chain/theme/nanosuit.dart';
import 'package:the_chain/ui/chain/chain_screen.dart';
import 'package:the_chain/ui/program/program_screen.dart';

import '../app/fake_backend.dart';

void main() {
  testWidgets('tomt pass: ADD EXERCISES → passet i Program; med en övning går det att starta', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    const a = SessionId('A');
    final app = AppController(FakeBackend(mk1: {'sessionOrder': ['A', 'B'], 'restSlots': <int>[]}));
    await tester.runAsync(() async {
      await app.start();
      await app.signIn('x', 'secret');
      await pumpEventQueue();
      await app.importFromWebsite();
      await app.editProgram((p) => p.sessionById(a)!.slots.fold(p, (q, s) => removeSlot(q, a, s.id)));
    });
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: MaterialApp(theme: nanosuitThemeData(), home: Scaffold(body: ChainScreen(app: app))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('START SESSION'), findsNothing);
    expect(find.text('No exercises yet'), findsOneWidget);

    await tester.tap(find.text('+ ADD EXERCISES'));
    await tester.pumpAndSettle();
    expect(tester.widget<SessionEditScreen>(find.byType(SessionEditScreen)).sessionId, a);

    await tester.runAsync(() => app.editProgram(
        (p) => addSlot(p, a, const Slot(id: SlotId('new'), exerciseId: ExerciseId('ex_deadlift')))));
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('START SESSION'), findsOneWidget);
    expect(find.text('+ ADD EXERCISES'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });
}
