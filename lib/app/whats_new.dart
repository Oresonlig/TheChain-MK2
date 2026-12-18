/// "What's new" (Niklas 2026-10-07): en ruta EN gång efter att appen
/// uppdaterats till en ny stable-version — det stora, inte varje detalj.
/// Stängs bara med OK eller SKIP (tid att läsa); ett tryck räcker för att den
/// inte kommer igen förrän nästa version med en ny text. Ingen "Don't show
/// again" (Niklas 2026-10-07: överflödig när rutan ändå visas en gång per
/// version). Bara i STABLE; DEV ser allt ändå (förhandsvisning via DEV-knappen
/// på kedjevyn).
///
/// Minnet ligger på telefonen, inte i kontots synkade data: rutan visas en
/// gång per enhet och kommer aldrig tillbaka via en synk.
library;

import 'package:shared_preferences/shared_preferences.dart';

/// Texten för en release. [build] = första bygget den gäller; den visas för
/// den som kör ett bygge ≥ [build] och inte har sett den. Engelska (app-språket),
/// godkänd av Niklas före släppet.
class WhatsNewNote {
  const WhatsNewNote({required this.build, required this.points});
  final int build;
  final List<String> points;
}

/// Nyast sist. Lägg till en ny post inför varje stable-släpp som har något stort.
const whatsNewNotes = [
  WhatsNewNote(build: 107, points: [
    'Round complete: close a round and get a summary of it — sessions, sets, new PRs and days.',
    'One device at a time: signing in on a new device asks before the other one is signed out.',
    'Delete a mis-logged set, or all history for an exercise, from Progress — with undo.',
    'Vibration on/off under Settings › Training & App Functions.',
    'DONE moves the finished exercise to the top, with the next one right below.',
  ]),
  WhatsNewNote(build: 109, points: [
    'New theme: Cosmic Horror — pick it under Settings › Appearance.',
    'Rest timer: the alarm plays in your headphones when they are connected, and the timer starts after every set, warm-ups included.',
    'Tap the rest-over screen to jump straight into the app. DISMISS keeps you where you are, and a locked phone stays locked until you unlock it.',
    'Create your own exercise from any exercise picker — "New exercise" at the top, or "Create" from the search.',
    'Report a problem in Settings opens an email with your build and phone details filled in.',
  ]),
  WhatsNewNote(build: 113, points: [
    'New theme: Nano Sakura — a light theme with cherry blossoms. Pick it under Settings › Appearance.',
    "The chain view shows the session you're in: swapped exercises, extras, and what's done.",
    "CONTINUE SESSION carries the theme's in-progress mark, so it's easy to spot.",
    'Tap a note in a session to edit it.',
    'Fixed: SAVE in the exercise sheet could hide behind the navigation bar, and two sessions in progress could lock each other out.',
  ]),
  WhatsNewNote(build: 132, points: [
    'NEXT ROUND: a finished round stays open until you tap NEXT ROUND, so you can still undo a session. The round summary shows on the tap.',
    'ALARM AUTO-STOP under Settings: the rest alarm stops by itself after 3 seconds. Off by default.',
    "FINISH SESSION carries the theme's in-progress mark when it can be tapped.",
  ]),
  WhatsNewNote(build: 141, points: [
    'Round overview: NEXT ROUND now opens a summary that stays until you choose. Go back and change something, copy the round as text, or start the next one.',
    'Added an exercise during a session? Keep it in your program with "Add permanently" in its three-dot menu.',
    'Set Ramp, Singles or L/R without leaving the session: "Tags" in the same menu.',
    'The pencil next to the session name opens your program.',
    'New exercise: Preacher Curl (Cable).',
    'Fixed: a permanent swap that was refused could still change your program, and logging out of the app no longer signs you out of the website.',
  ]),
];

/// Det som sparas på telefonen.
abstract class WhatsNewStore {
  /// Senaste bygget vars ruta visats (eller tyst markerats), null = aldrig.
  Future<int?> lastSeen();
  Future<void> markSeen(int build);
}

class PrefsWhatsNewStore implements WhatsNewStore {
  static const _seenKey = 'whats_new_seen';

  @override
  Future<int?> lastSeen() async => (await SharedPreferences.getInstance()).getInt(_seenKey);

  @override
  Future<void> markSeen(int build) async => (await SharedPreferences.getInstance()).setInt(_seenKey, build);
}

/// Tester.
class MemoryWhatsNewStore implements WhatsNewStore {
  MemoryWhatsNewStore({this.seen});
  int? seen;

  @override
  Future<int?> lastSeen() async => seen;
  @override
  Future<void> markSeen(int build) async => seen = build;
}

/// Vad som ska hända vid start.
sealed class WhatsNewDecision {
  const WhatsNewDecision();
}

class WhatsNewNothing extends WhatsNewDecision {
  const WhatsNewNothing();
}

/// Markera tyst (helt ny användare: inget att jämföra med — välkomstvyn tar över).
class WhatsNewSilent extends WhatsNewDecision {
  const WhatsNewSilent(this.build);
  final int build;
}

class WhatsNewShow extends WhatsNewDecision {
  const WhatsNewShow(this.note);
  final WhatsNewNote note;
}

/// Ren logik (testas utan telefon). [hasHistory] skiljer en uppdaterande
/// användare (har tränat) från en helt ny, som båda saknar [lastSeen].
WhatsNewDecision decideWhatsNew({
  required int build,
  required int? lastSeen,
  required bool hasHistory,
  List<WhatsNewNote> notes = whatsNewNotes,
}) {
  if (build <= 0) return const WhatsNewNothing();
  WhatsNewNote? newest;
  for (final n in notes) {
    if (n.build <= build && (lastSeen == null || n.build > lastSeen)) newest = n;
  }
  if (newest == null) return const WhatsNewNothing();
  if (lastSeen == null && !hasHistory) return WhatsNewSilent(build);
  return WhatsNewShow(newest);
}
