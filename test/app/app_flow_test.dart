import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_chain/app/app_controller.dart';
import 'package:the_chain/app/updater.dart';
import 'package:the_chain/data/sync_engine.dart';
import 'package:the_chain/domain/domain.dart';
import 'package:the_chain/main.dart';
import 'package:the_chain/theme/active_mark.dart';
import 'package:the_chain/theme/chain_theme.dart';
import 'package:the_chain/theme/cosmic_horror.dart';
import 'package:the_chain/theme/eye_tab.dart';
import 'package:the_chain/theme/nano_sakura.dart';
import 'package:the_chain/theme/nanosuit.dart';
import 'package:the_chain/ui/chain/round_complete.dart';
import 'package:the_chain/ui/home_shell.dart';

import 'fake_backend.dart';

double? personalRecordsOf(AppController app) =>
    personalRecords(app.repo!.history())[const ExerciseId('ex_bench_press_bb')]?.value;

final t1 = DateTime(2026, 9, 20, 18).millisecondsSinceEpoch;

Map<String, Object?> mk1() => {
      'sessionOrder': ['A', 'B'],
      'log': [
        {
          'passId': 'A',
          'timestamp': t1,
          'exercises': [
            {
              'id': 'A1',
              'name': 'Bench Press (BB)',
              'exId': 'ex_bench_press_bb',
              'measure': 'weight',
              'sets': [
                {'warmup': false, 'weight': 110, 'reps': 4},
              ],
            },
          ],
        },
      ],
      'weightLog': [
        {'date': '2026-09-20', 'weight': 100.3},
      ],
      'cycles': [
        {
          'id': 1,
          'done': {
            'A': {'timestamp': t1},
          },
        },
      ],
    };

void main() {
  test('fel lösenord ger felmeddelande; rätt ger inloggat läge och synk', () async {
    final b = FakeBackend();
    final app = AppController(b);
    await app.start();
    expect(app.phase, Phase.signedOut);
    await app.signIn('niklas@example.com', 'wrong');
    expect(app.error, contains('Invalid login'));
    await app.signIn('niklas@example.com', 'secret');
    await pumpEventQueue();
    expect(app.phase, Phase.ready);
    expect(app.status, 'Synced');
  });

  test('bygget sparas en gång efter första synken (adminsidan visar det)', () async {
    final b = FakeBackend();
    final app = AppController(b, appBuild: 'DEV · build 70');
    await app.start();
    await app.signIn('x', 'secret');
    await pumpEventQueue();
    expect(app.repo!.settings().appBuild, 'DEV · build 70');
    final v = app.repo!.engine[Tables.settings].version;
    await app.signOut();
    await app.signIn('x', 'secret');
    await pumpEventQueue();
    expect(app.repo!.engine[Tables.settings].version, lessThanOrEqualTo(v + 2), reason: 'samma bygge skrivs inte om');
  });

  test('nytt konto: valideras, kod i mejlet → inloggad', () async {
    final b = FakeBackend();
    final app = AppController(b);
    await app.start();
    expect(await app.signUp('nope', 'longpass1', 'longpass1', ''), isFalse);
    expect(app.error, contains('email'));
    expect(await app.signUp('a@b.se', 'short', 'short', ''), isFalse);
    expect(app.error, contains('at least 8'));
    expect(await app.signUp('a@b.se', 'longpass1', 'longpass2', ''), isFalse);
    expect(app.error, contains("don't match"));
    expect(await app.signUp('a@b.se', 'longpass1', 'longpass1', 'Ann'), isTrue);
    await app.verifySignupCode('a@b.se', '111111');
    expect(app.error, contains('expired or is invalid'));
    await app.verifySignupCode('a@b.se', '654321');
    await pumpEventQueue();
    expect(app.phase, Phase.ready);
  });

  test('fullt minne under synk: synken fastnar inte, nästa synk fungerar', () async {
    final b = FakeBackend();
    final app = AppController(b);
    await app.start();
    await app.signIn('x', 'secret');
    await pumpEventQueue();
    b.diskFull = true;
    await app.syncNow();
    expect(app.busy, isFalse);
    expect(app.status, contains('Could not save'));
    b.diskFull = false;
    await app.syncNow();
    expect(app.status, 'Synced');
  });

  test('Google: inloggad; avbrutet = inget besked; fel = besked', () async {
    final b = FakeBackend()..google = 'cancel';
    final app = AppController(b);
    await app.start();
    await app.signInWithGoogle();
    expect(app.error, isNull);
    expect(app.phase, Phase.signedOut);
    b.google = 'ApiException: 10';
    await app.signInWithGoogle();
    expect(app.error, contains('ApiException: 10'));
    b.google = 'ok';
    await app.signInWithGoogle();
    await pumpEventQueue();
    expect(app.error, isNull);
    expect(app.phase, Phase.ready);
  });

  group('glömt lösenord', () {
    test('kod + nytt lösenord → inloggad, gamla lösenordet ogiltigt', () async {
      final b = FakeBackend();
      final app = AppController(b);
      await app.start();
      expect(await app.sendResetCode('  '), isFalse);
      expect(app.error, contains('email first'));
      expect(await app.sendResetCode('niklas@example.com'), isTrue);
      expect(app.error, isNull);
      await app.resetPassword('niklas@example.com', '123 456', 'newpass99', 'newpass99');
      await pumpEventQueue();
      expect(app.error, isNull);
      expect(app.phase, Phase.ready);
      expect(b.password, 'newpass99');
      expect(b.storeOpens, 1);
    });

    test('valideras före servern: kort, olika, saknad kod', () async {
      final b = FakeBackend();
      final app = AppController(b);
      await app.start();
      await app.sendResetCode('x@y.z');
      await app.resetPassword('x@y.z', '', 'newpass99', 'newpass99');
      expect(app.error, contains('code'));
      await app.resetPassword('x@y.z', '123456', 'short', 'short');
      expect(app.error, contains('at least 8'));
      await app.resetPassword('x@y.z', '123456', 'newpass99', 'newpass98');
      expect(app.error, contains("don't match"));
      expect(b.sentCode, '123456', reason: 'koden ska inte förbrukas av lokala fel');
      expect(app.phase, Phase.signedOut);
    });

    test('fel kod → kvar utloggad med besked', () async {
      final b = FakeBackend();
      final app = AppController(b);
      await app.start();
      await app.sendResetCode('x@y.z');
      await app.resetPassword('x@y.z', '999999', 'newpass99', 'newpass99');
      await pumpEventQueue();
      expect(app.error, contains('expired or is invalid'));
      expect(app.phase, Phase.signedOut);
    });

    test('appen öppnas inte medan lösenordet sätts; misslyckas det loggas man ut', () async {
      final b = FakeBackend()..failPasswordUpdate = true;
      final app = AppController(b);
      await app.start();
      await app.sendResetCode('x@y.z');
      await app.resetPassword('x@y.z', '123456', 'samepass1', 'samepass1');
      await pumpEventQueue();
      expect(app.error, contains('Password not changed'));
      expect(app.phase, Phase.signedOut);
      expect(b.userId, isNull);
      expect(b.storeOpens, 0);
    });
  });

  test('import från hemsidan → data i appen och på servern', () async {
    final b = FakeBackend(mk1: mk1());
    final app = AppController(b);
    await app.start();
    await app.signIn('x', 'secret');
    await pumpEventQueue();
    await app.importFromWebsite();
    expect(app.repo!.history().length, 1);
    expect(app.repo!.bodyweight().single.kg, 100.3);
    expect(b.server.table(Tables.workouts).length, 1);
    expect(app.status, 'Synced');
  });

  test('inget att importera ger tydligt besked', () async {
    final b = FakeBackend();
    final app = AppController(b);
    await app.start();
    await app.signIn('x', 'secret');
    await pumpEventQueue();
    await app.importFromWebsite();
    expect(app.error, 'No website data found for this account');
  });

  testWidgets('UI: inloggningsskärm → datavy', (tester) async {
    final b = FakeBackend(mk1: mk1());
    final app = AppController(b);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: TheChainApp(app: app, emailOf: () => b.userEmail ?? ''),
    ));
    await tester.runAsync(app.start);
    await tester.pump();
    expect(find.text('SIGN IN'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'niklas@example.com');
    await tester.enterText(find.byType(TextField).last, 'secret');
    await tester.runAsync(() async {
      await app.signIn('niklas@example.com', 'secret');
      await pumpEventQueue();
    });
    await tester.pump();
    expect(find.text('Welcome'), findsOneWidget); // före import: välkomstskärmen
    await tester.runAsync(app.importFromWebsite);
    await tester.pump();
    expect(find.textContaining('Round'), findsOneWidget);
    expect(find.text('START SESSION'), findsOneWidget);
  });

  test('appstart med sparad inloggning: start() + initialSession öppnar data EN gång', () async {
    final b = FakeBackend(mk1: mk1())..restoreSession();
    final app = AppController(b);
    final started = app.start();
    b.emitAuthEvent(); // kommer medan start() fortfarande öppnar
    b.emitAuthEvent(); // och en tokenRefresh för säkerhets skull
    await started;
    await pumpEventQueue();
    expect(b.storeOpens, 1);
    expect(app.phase, Phase.ready);
  });

  test('utloggning nollställer kontots läge (fel och synkstatus följer inte med till inloggningen)', () async {
    final b = FakeBackend(mk1: mk1());
    final app = AppController(b);
    await app.start();
    await app.signIn('x', 'secret');
    await pumpEventQueue();
    await app.importFromWebsite();
    expect(app.status, 'Synced');
    app.error = 'Import failed: something';
    await app.signOut();
    await pumpEventQueue();
    expect(app.phase, Phase.signedOut);
    expect(app.error, isNull);
    expect(app.status, isNull);
    expect(app.repo, isNull);
  });

  testWidgets('UI: utloggning med en vy ovanpå (passvyn) → inloggningen syns, inte en evig snurra', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final b = FakeBackend(mk1: mk1());
    final app = AppController(b);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: TheChainApp(app: app, emailOf: () => ''),
    ));
    await tester.runAsync(() async {
      await app.start();
      await app.signIn('x', 'secret');
      await pumpEventQueue();
      await app.importFromWebsite();
    });
    await tester.pump();
    await tester.tap(find.text('START SESSION'));
    await tester.pumpAndSettle();
    expect(find.text('FINISH SESSION'), findsOneWidget);

    // Nytt bygge medan passet är öppet: diskret notis i passvyn, ingen knapp.
    app.update = const UpdateInfo(build: 99, apkUrl: 'x');
    await tester.runAsync(app.syncNow); // synken meddelar lyssnarna
    await tester.pump();
    expect(find.text('Build 99 ready · update after the session'), findsOneWidget);
    expect(find.text('UPDATE'), findsNothing);

    await tester.runAsync(app.signOut);
    await tester.pumpAndSettle();
    expect(find.text('SIGN IN'), findsOneWidget);
    expect(find.text('FINISH SESSION'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('STABLE (devTools av): inga DEV-knappar eller DEV-texter (Niklas 2026-10-07)', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final app = AppController(FakeBackend(mk1: mk1()));
    await tester.runAsync(() async {
      await app.start();
      await app.signIn('x', 'secret');
      await pumpEventQueue();
      await app.importFromWebsite();
    });
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: MaterialApp(
        theme: nanosuitThemeData(),
        home: HomeShell(app: app, email: '', versionLabel: 'MK2 STABLE · build 104', devTools: false),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('DEV'), findsNothing, reason: 'kedjan');
    await tester.tap(find.text('SETTINGS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.textContaining('DEV'), findsNothing, reason: 'Appearance');
    expect(find.text('COSMIC HORROR'), findsOneWidget, reason: 'släppt till stable 2026-10-08');
  });

  testWidgets('UI: FINISH via CONTINUE-raden från Settings → kedjan, inte Settings (Niklas 2026-10-07)', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final b = FakeBackend(mk1: {...mk1(), 'sessionOrder': ['A', 'B'], 'restSlots': <int>[]});
    final app = AppController(b);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: TheChainApp(app: app, emailOf: () => ''),
    ));
    await tester.runAsync(() async {
      await app.start();
      await app.signIn('x', 'secret');
      await pumpEventQueue();
      await app.importFromWebsite();
      await app.updateSettings(app.repo!.settings().copyWith(workoutTourSeen: true));
    });
    await tester.pump();
    await tester.tap(find.text('START SESSION'));
    await tester.pumpAndSettle();
    // Ut ur passvyn med bakåtpilen (passet pågår), till Settings.
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SETTINGS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CONTINUE'));
    await tester.pumpAndSettle();
    // Bakåtpilen med passet kvar: tillbaka till Settings, som förut.
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Appearance').hitTestable(), findsOneWidget);
    await tester.tap(find.text('CONTINUE'));
    await tester.pumpAndSettle();
    // Allt hoppas över, FINISH + anteckning.
    while (find.text('SKIP').hitTestable().evaluate().isNotEmpty) {
      await tester.tap(find.text('SKIP').hitTestable().last);
      await tester.pump();
    }
    await tester.tap(find.text('FINISH SESSION'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Short one');
    await tester.tap(find.text('Finish'));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pumpAndSettle();
    expect(find.text('Appearance').hitTestable(), findsNothing, reason: 'inte kvar i Settings');
    expect(find.textContaining('sessions done').hitTestable(), findsOneWidget, reason: 'kedjan');
  });

  testWidgets('UI: två pågående pass spärrar inte varandra — CONTINUE öppnar passet (2026-10-15)', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final app = AppController(FakeBackend(mk1: {...mk1(), 'sessionOrder': ['A', 'B'], 'restSlots': <int>[]}));
    await tester.runAsync(() async {
      await app.start();
      await app.signIn('x', 'secret');
      await pumpEventQueue();
      await app.importFromWebsite();
      await app.updateSettings(app.repo!.settings().copyWith(workoutTourSeen: true));
      app.openWorkout(const SessionId('A'));
      // Läget från undo före spärren: B pågår också.
      await app.repo!.saveActiveWorkout(
          Workout(id: const WorkoutId('b-active'), sessionId: const SessionId('B'), startedAt: DateTime(2026, 10, 14)), DateTime(2026, 10, 14));
    });
    expect(app.repo!.activeWorkouts().length, 2);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: MaterialApp(
        theme: nanosuitThemeData(),
        home: HomeShell(app: app, email: '', versionLabel: 'MK2 DEV · build 1', devTools: false),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CONTINUE SESSION'));
    await tester.pumpAndSettle();
    expect(find.textContaining('is in progress'), findsNothing);
    expect(find.text('FINISH SESSION'), findsOneWidget);
  });

  testWidgets('UI: kedjevyn visar det PÅGÅENDE passet — byten, extra, status (Niklas 2026-10-23)', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final app = AppController(FakeBackend(mk1: {...mk1(), 'sessionOrder': ['A'], 'restSlots': <int>[]}));
    const logged = SetEntry(
        id: SetId('s1'), kind: SetKind.work, values: SetValues(weight: 120, reps: 3), isLogged: true);
    await tester.runAsync(() async {
      await app.start();
      await app.signIn('x', 'secret');
      await pumpEventQueue();
      await app.importFromWebsite();
      await app.repo!.saveActiveWorkout(
          Workout(id: const WorkoutId('a-active'), sessionId: const SessionId('A'), startedAt: DateTime(2026, 10, 22), exercises: [
            const WorkoutExercise(
                id: 'w1', exerciseId: ExerciseId('ex_bench_press_bb'), measure: Measure.weight,
                slotId: SlotId('A1'), status: ExerciseStatus.done, sets: [logged]),
            const WorkoutExercise(
                id: 'w2', exerciseId: ExerciseId('ex_swapped_in'), measure: Measure.weight,
                slotId: SlotId('A2'), temporarySwapFrom: ExerciseId('ex_original')),
            const WorkoutExercise(
                id: 'w3', exerciseId: ExerciseId('ex_extra'), measure: Measure.weight, status: ExerciseStatus.skipped),
          ]),
          DateTime(2026, 10, 22));
    });
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: MaterialApp(
        theme: nanosuitThemeData(),
        home: HomeShell(app: app, email: '', versionLabel: 'MK2 DEV · build 1', devTools: false),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('CONTINUE SESSION'), findsOneWidget);
    expect(find.text('DONE'), findsOneWidget);
    expect(find.textContaining('Today: 120'), findsOneWidget);
    expect(find.text('ex_swapped_in'), findsOneWidget, reason: 'bytet syns, inte programmets övning');
    expect(find.text('Swapped for today'), findsOneWidget);
    expect(find.text('Extra · today only'), findsOneWidget);
    expect(find.text('SKIPPED'), findsOneWidget);
    // CONTINUE bär temats markör: Nanosuit ljusspåret, Cosmic den mullrande kanten.
    final cont = find.ancestor(of: find.text('CONTINUE SESSION'), matching: find.byType(ActiveMarkFrame));
    expect(tester.widget<ActiveMarkFrame>(cont).active, isTrue);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: MaterialApp(
        theme: buildThemeData(cosmicHorror),
        home: HomeShell(app: app, email: '', versionLabel: 'MK2 DEV · build 1', devTools: false),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.ancestor(of: find.text('CONTINUE SESSION'), matching: find.byType(RumbleFrame)), findsOneWidget);
    // Sakura: det roterande ljusbandet, inte den stilla START-kanten ovanpå.
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: MaterialApp(
        theme: buildThemeData(nanoSakura),
        home: HomeShell(app: app, email: '', versionLabel: 'MK2 DEV · build 1', devTools: false),
      ),
    ));
    await tester.pumpAndSettle();
    final sakura = find.ancestor(of: find.text('CONTINUE SESSION'), matching: find.byType(ActiveMarkFrame));
    expect(tester.widget<ActiveMarkFrame>(sakura).active, isTrue);
    final rim = find.ancestor(of: find.text('CONTINUE SESSION'), matching: find.byType(PrimaryRim));
    expect(tester.widget<PrimaryRim>(rim).enabled, isFalse);
  });

  testWidgets('UI: DEV · TEST NEXT ROUND visar knappen och animationen, kedjan rörs inte (Niklas 2026-11-04)', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final app = AppController(FakeBackend(mk1: mk1()));
    await tester.runAsync(() async {
      await app.start();
      await app.signIn('x', 'secret');
      await pumpEventQueue();
      await app.importFromWebsite();
    });
    final round = app.repo!.chain().round;
    final history = app.repo!.history().length;
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: MaterialApp(
        theme: nanosuitThemeData(),
        home: HomeShell(app: app, email: '', versionLabel: 'MK2 DEV · build 1', devTools: true),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('NEXT ROUND'), findsNothing);
    expect(find.text('DEV · TEST ROUND COMPLETE'), findsNothing);

    // Av och på igen: inget händer.
    await tester.tap(find.text('DEV · TEST NEXT ROUND'));
    await tester.pumpAndSettle();
    expect(find.text('NEXT ROUND'), findsOneWidget);
    await tester.tap(find.text('DEV · TEST NEXT ROUND'));
    await tester.pumpAndSettle();
    expect(find.text('NEXT ROUND'), findsNothing);
    expect(find.byType(RoundComplete), findsNothing);

    await tester.tap(find.text('DEV · TEST NEXT ROUND'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEXT ROUND'));
    await tester.pump();
    expect(find.byType(RoundComplete), findsOneWidget);
    await tester.tap(find.text('NEXT ROUND').last); // fönstrets
    await tester.pumpAndSettle();
    expect(find.byType(RoundComplete), findsNothing);
    expect(find.text('NEXT ROUND'), findsNothing);

    final chain = app.repo!.chain();
    expect(chain.round, round);
    expect(chain.awaitingNext, isNull);
    expect(app.repo!.history().length, history);
  });

  testWidgets('UI: helt pass — starta, logga, klar, avsluta, tillbaka till kedjan', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final b = FakeBackend(mk1: {
      'sessionOrder': ['A'],
      'restSlots': <int>[],
      'weightLog': [
        {'date': '2026-09-20', 'weight': 100.0},
      ],
    });
    final app = AppController(b);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: TheChainApp(app: app, emailOf: () => ''),
    ));
    await tester.runAsync(() async {
      await app.start();
      await app.signIn('x', 'secret');
      await pumpEventQueue();
      await app.importFromWebsite();
    });
    await tester.pump();
    await tester.tap(find.text('START SESSION'));
    await tester.pumpAndSettle();
    expect(find.text('Bench Press (BB)'), findsOneWidget);
    expect(find.text('FINISH SESSION'), findsOneWidget);

    // Rundturen första gången: pekar på LOG; SKIP stänger den för gott.
    expect(find.text('LOG each set'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'SKIP')); // rundturens, inte övningens SKIP
    await tester.runAsync(() => pumpEventQueue());
    await tester.pumpAndSettle();
    expect(find.text('LOG each set'), findsNothing);
    expect(app.repo!.settings().workoutTourSeen, isTrue);

    // Första övningen är expanderad: skriv vikt + reps i sista arbetssetet och logga.
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(fields.evaluate().length - 3), '100');
    await tester.enterText(fields.at(fields.evaluate().length - 2), '5');
    await tester.tap(find.text('LOG').last);
    await tester.pump();
    expect(find.byIcon(Icons.check), findsWidgets);

    // DONE är släckt så länge uppvärmningarna är ologgade: ta bort dem med "−".
    await tester.tap(find.text('DONE').last);
    await tester.pump();
    expect(app.repo!.activeWorkouts().single.exercises.first.status, ExerciseStatus.open);
    WorkoutExercise first() => app.repo!.activeWorkouts().single.exercises.first;
    for (var i = 0; i < 10 && !first().canMarkDone; i++) {
      final hasWarm = first().sets.any((s) => s.kind == SetKind.warmup && !s.isLogged);
      await tester.tap(hasWarm ? find.byIcon(Icons.remove).first : find.byIcon(Icons.remove).last);
      await tester.pump();
    }
    expect(first().sets.map((s) => s.isLogged), [true]); // bara det loggade setet kvar
    await tester.tap(find.text('DONE').last);
    await tester.pump();
    // Resten hoppas över.
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('SKIP').last);
      await tester.pump();
    }
    await tester.tap(find.text('FINISH SESSION'));
    await tester.pumpAndSettle();
    // "How did it feel?" (på som standard).
    await tester.enterText(find.byType(TextField).last, 'Slept 4 h');
    await tester.tap(find.text('Finish'));
    await tester.runAsync(() => pumpEventQueue());
    // Passvyn stängs. Programmet har bara pass A: rundan är klar men står kvar
    // tills NEXT ROUND trycks (Niklas 2026-11-04).
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('ROUND 1 COMPLETE'), findsNothing);
    expect(find.text('UNDO'), findsOneWidget, reason: 'avklarat pass går att ångra');
    await tester.ensureVisible(find.text('NEXT ROUND'));
    await tester.tap(find.text('NEXT ROUND'));
    await tester.runAsync(() => pumpEventQueue());
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('ROUND 1 COMPLETE'), findsOneWidget);
    expect(find.text('SESSION'), findsOneWidget);
    // Första gången övningen loggas är ett utgångsläge, inget PR (Niklas 2026-12-18).
    expect(find.text('NEW PRS'), findsOneWidget);
    // Tryck på en siffra: raderna fälls ut. Samma igen: ihop. 0 gör inget.
    await tester.tap(find.text('NEW PRS'));
    await tester.pump();
    expect(find.byIcon(Icons.expand_less), findsNothing);
    await tester.tap(find.text('SETS'));
    await tester.pump();
    expect(find.text('1 set'), findsOneWidget);
    await tester.tap(find.text('DAY'));
    await tester.pump();
    expect(find.text('1 set'), findsNothing, reason: 'en öppen i taget');
    expect(find.text('Started'), findsOneWidget);
    await tester.tap(find.text('DAY'));
    await tester.pump();
    expect(find.text('Started'), findsNothing);
    // Står kvar tills man väljer (Niklas 2026-12-18); tryck bredvid gör inget.
    await tester.tapAt(const Offset(200, 200));
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('ROUND 1 COMPLETE'), findsOneWidget);
    expect(app.repo!.chain().awaitingNext, isNotNull, reason: 'rundan byts inte av att titta');

    // COPY: rundan som text, fönstret kvar.
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.text('COPY').last); // fönstrets, inte passets under
    await tester.pump();
    expect(copied, contains('Round 1 complete'));
    expect(copied, contains('✓ A · '));
    expect(find.text('ROUND 1 COMPLETE'), findsOneWidget);

    // BACK och telefonens bakåtknapp: rundan är öppen, passet går att ångra.
    await tester.tap(find.text('BACK'));
    await tester.pump();
    expect(find.text('ROUND 1 COMPLETE'), findsNothing);
    expect(find.text('UNDO'), findsOneWidget);
    await tester.tap(find.text('NEXT ROUND'));
    await tester.pump();
    expect(find.text('ROUND 1 COMPLETE'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('ROUND 1 COMPLETE'), findsNothing);
    expect(app.repo!.chain().round, 1);

    // NEXT ROUND i fönstret byter runda.
    await tester.tap(find.text('NEXT ROUND'));
    await tester.pump();
    await tester.tap(find.text('NEXT ROUND').last);
    await tester.runAsync(() => pumpEventQueue());
    await tester.pumpAndSettle();
    expect(find.text('ROUND 1 COMPLETE'), findsNothing);
    expect(find.text('NEXT ROUND'), findsNothing);
    expect(app.repo!.chain().round, 2);
    expect(find.text('TRAIN AGAIN'), findsNothing);
    final h = app.repo!.history();
    expect(h.length, 1);
    expect((h.single as WorkoutEntry).workout.note, 'Slept 4 h');
    final bench = personalRecordsOf(app);
    expect(bench, 100);
  });
}
