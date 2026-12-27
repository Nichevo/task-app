import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/dropbox.dart';
import 'package:task_blocks/focus_timer.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/modes.dart';
import 'package:task_blocks/pc_reminders.dart';
import 'package:task_blocks/reminders.dart';
import 'package:task_blocks/screens/settings_page.dart';
import 'package:task_blocks/store.dart';

/// Item 131: reminders on the Windows PC (made-up tasks only; the repository is public).
class FakeToasts implements PcToasts {
  final shown = <PcToast>[];
  var cleared = 0;
  bool works = true;

  @override
  Future<bool> start(void Function(Map<String, dynamic> what) onPressed) async => works;
  @override
  Future<void> show(PcToast toast) async => shown.add(toast);
  @override
  Future<void> clear() async => cleared++;

  /// What came up since the last time.
  List<String> take() {
    final out = [for (final t in shown) t.title];
    shown.clear();
    return out;
  }
}

/// As if the phone changed something: [onSync] runs when the app looks at Dropbox.
class PhoneDropbox extends DropboxClient {
  PhoneDropbox(this.onSync) : super('key', refreshToken: 'x');

  void Function() onSync;
  var looks = 0;

  @override
  Future<String?> rev(String path) async {
    looks++;
    onSync();
    return lastRev;
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.taskblocks/windows');
  final calls = <String>[];

  late AppStore s;
  late FakeToasts toasts;
  late Reminders app;
  late PcReminders pc;
  late DateTime now;

  setUp(() {
    now = DateTime(2026, 3, 2, 12);
    calls.clear();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c.arguments == null ? c.method : '${c.method} ${c.arguments}');
      return c.method == 'background' ? {'keepRunning': true, 'withWindows': false} : null;
    });
    s = AppStore();
    s.data.weeklyReview = false;
    s.data.overdueMode = OverdueMode.off;
    s.data.setHelperOff([Helper.morningBrief, Helper.wrapUp]);
    toasts = FakeToasts();
    app = Reminders();
    pc = PcReminders(s, app, toasts: toasts, clock: () => now);
  });
  tearDown(() async {
    await pc.close();
    focusNow = null;
    modeNow.mode = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> at(DateTime t) async {
    now = t;
    await pc.look();
  }

  DateTime t(int h, [int m = 0]) => DateTime(2026, 3, 2, h, m);

  test('a task comes up once, when it is due, with Done, In 1 hour and Open', () async {
    final work = s.addCategory('Work');
    s.addTask('Chase late confirmations', due: t(13))
      ..categoryId = work.id
      ..estimate = 30;
    await pc.start();
    await at(t(12, 59));
    expect(toasts.shown, isEmpty);
    await at(t(13));
    final toast = toasts.shown.single;
    expect(toast.title, 'Chase late confirmations');
    expect(toast.body, 'Due now. Work, 30 min.');
    expect(toast.buttons.map((b) => b.$1), ['Done', 'In 1 hour', 'Open']);
    await at(t(13, 1));
    await at(t(13, 30));
    expect(toasts.shown, hasLength(1));
  });

  test('a planned time says when, how long and how late the task is', () async {
    s.addTask('Chase late confirmations', due: DateTime(2026, 3, 1, 9)).slots.add(TimeSlot.create(t(13), 30));
    await pc.start();
    await at(t(13));
    expect(toasts.shown.single.body, 'Planned for 13:00. 30 min, one day late.');
  });

  test('Done ticks the planned time, In 1 hour moves it, with its steps', () async {
    final a = s.addTask('Report');
    final step = s.addStep(a, 'Draft');
    a.slots
      ..add(TimeSlot.create(t(13), 60))
      ..add(TimeSlot.create(t(13, 15), 15, stepId: step.id));
    final b = s.addTask('Call');
    b.slots.add(TimeSlot.create(t(13), 30));
    await pc.start();
    await at(t(13, 2));
    final byName = {for (final x in toasts.shown) x.title: x};
    pc.press(byName['Report']!.buttons[1].$2);
    expect(a.slots.map((x) => x.start), [t(14), t(14, 15)]);
    pc.press(byName['Call']!.buttons[0].$2);
    expect(b.closedAt, isNotNull);
    toasts.take();
    // It comes again at its new time.
    await at(t(14));
    expect(toasts.take(), ['Report']);
  });

  test('In 1 hour on a due task snoozes it, as on the phone, and it comes again', () async {
    final a = s.addTask('Order labels', due: t(13));
    await pc.start();
    await at(t(13));
    pc.press(toasts.shown.single.buttons[1].$2);
    expect(a.snoozedUntil, t(14));
    toasts.take();
    await at(t(13, 30));
    expect(toasts.take(), isEmpty);
    await at(t(14));
    expect(toasts.shown.single.body, 'You asked to be reminded again. Was due 13:00.');
    await at(t(15));
    expect(toasts.shown, hasLength(1));
  });

  test('In 1 hour on an early reminder, a step or a habit is kept on this PC, also over a restart', () async {
    s.addTask('Early', due: t(17)).remindBefore = 180;
    final p = s.addTask('Project');
    final step = s.addStep(p, 'Book the room')..dueAt = t(14);
    final h = s.addTask('Stretch')
      ..habit = true
      ..habitRemind = 14 * 60;
    await pc.start();
    await at(t(14));
    expect(toasts.shown, hasLength(3));
    expect(toasts.shown.map((x) => x.body),
        containsAll(['Due 17:00.', 'Part of Project. Due now.', 'Habit for today.']));
    for (final x in toasts.shown) {
      pc.press(x.buttons[1].$2);
    }
    expect(toasts.take().toSet(), {'Early', 'Book the room', 'Stretch'});
    // Kept with this PC's settings.
    final saved = jsonDecode(jsonEncode(s.pcChoices.toJson())) as Map;
    expect(saved['again'], hasLength(3));
    s.pcChoices.read(saved);
    s.toggleStep(p, step);
    await at(t(15));
    expect(toasts.take().toSet(), {'Early', 'Stretch'});
    expect(s.pcChoices.again.map((a) => a.taskId), isNot(contains(h.id)));
    await at(t(16));
    expect(toasts.take(), isEmpty);
  });

  test('Done on a step ticks the step, on a habit today', () async {
    final p = s.addTask('Project');
    final step = s.addStep(p, 'Book the room')..dueAt = t(14);
    final h = s.addTask('Stretch')
      ..habit = true
      ..habitRemind = 14 * 60;
    await pc.start();
    await at(t(14));
    for (final x in toasts.shown) {
      pc.press(x.buttons[0].$2);
    }
    expect(step.done, isTrue);
    expect(p.closedAt, isNull);
    expect(h.workedOn(t(14)), isTrue);
  });

  test('an old pop-up of a repeating task does not tick the next one', () async {
    final a = s.addTask('Weekly report', due: t(13))..repeat = const Repeat(unit: RepeatUnit.week);
    await pc.start();
    await at(t(13));
    final toast = toasts.shown.single;
    expect(toast.buttons.map((b) => b.$1), ['Done', 'Skip', 'In 1 hour', 'Open']);
    // Ticked on the phone meanwhile.
    s.tickFromOutside(a.id);
    final open = s.data.active.length, done = s.data.done.length;
    pc.press(toast.buttons[0].$2);
    pc.press(toast.buttons[1].$2);
    pc.press(toast.buttons[2].$2);
    expect((s.data.active.length, s.data.done.length), (open, done));
    expect(s.data.active.every((t) => t.snoozedUntil == null), isTrue);
  });

  test('what the phone ticked, moved or snoozed stays away', () async {
    final a = s.addTask('Ticked', due: t(13));
    final b = s.addTask('Moved', due: t(13));
    final c = s.addTask('Snoozed', due: t(13));
    s.addTask('Still open', due: t(13));
    final db = s.dropbox = PhoneDropbox(() {});
    await pc.start();
    db.onSync = () {
      if (a.closedAt == null) s.complete(a);
      b.dueAt = t(16);
      c.snoozedUntil = t(15);
    };
    await at(t(13));
    expect(toasts.take(), ['Still open']);
    expect(db.looks, 1);
    // Switched off, it doesn't look.
    pc.set(checkFirst: false);
    db.onSync = () {};
    await at(t(16));
    expect(toasts.take(), ['Snoozed', 'Moved']);
    expect(db.looks, 1);
  });

  test('quiet when the phone is reminding me: five minutes later, only if still open', () async {
    final a = s.addTask('Done on the phone', due: t(13));
    s.addTask('Left', due: t(13));
    final db = s.dropbox = PhoneDropbox(() {});
    pc.set(afterPhone: true);
    await pc.start();
    await at(t(13, 1));
    expect(toasts.shown, isEmpty);
    db.onSync = () {
      if (a.closedAt == null) s.complete(a);
    };
    await at(t(13, 5));
    expect(toasts.take(), ['Left']);
    await at(t(13, 10));
    expect(toasts.take(), isEmpty);
  });

  test('more than three at once are one pop-up, also after the PC slept', () async {
    for (var i = 1; i <= 7; i++) {
      s.addTask('Task $i', due: t(12, 30));
    }
    await pc.start();
    await at(t(12, 30));
    expect(toasts.shown.single.title, '7 reminders');
    expect(toasts.shown.single.body, 'Task 1, Task 2, Task 3, Task 4, Task 5 and 2 more');
    toasts.take();
    for (final x in s.data.active) {
      x.dueAt = t(14);
    }
    await at(t(17));
    expect(toasts.take(), ['7 reminders while this PC was asleep']);
  });

  test('nudges missed while asleep show once', () async {
    s.data
      ..overdueMode = OverdueMode.nudge
      ..nudgeHours = 1
      ..quietStart = 0
      ..quietEnd = 0;
    s.addTask('Late one', due: t(12, 30));
    await pc.start();
    await at(t(16));
    expect(toasts.take(), ['Late one']);
  });

  test('nothing for times that passed before the app started', () async {
    s.addTask('This morning', due: t(9));
    await pc.start();
    await at(t(12, 1));
    expect(toasts.shown, isEmpty);
  });

  test('a focus round holds the others back till the break', () async {
    final on = s.addTask('Focus on this', due: t(13, 5));
    s.addTask('Waits', due: t(13, 5));
    final gone = s.addTask('Ticked meanwhile', due: t(13, 6));
    await pc.start();
    focusNow = FocusTimer(taskId: on.id, length: const Duration(minutes: 25), end: t(13, 25), runFrom: t(13));
    s.changed();
    await at(t(13, 5));
    await at(t(13, 6));
    // Its first look after the change only sets the time; the due one follows.
    await at(t(13, 7));
    expect(toasts.take(), ['Focus on this']);
    expect(Reminders.heldForFocus, 2);
    s.complete(gone);
    // The timer has moved on to the break by itself, before this looks.
    focusNow!
      ..phase = FocusPhase.shortBreak
      ..end = t(13, 30);
    await at(t(13, 25));
    expect(toasts.take(), contains('Waits'));
    expect(Reminders.heldForFocus, 0);
  });

  test('the end of a round is told on time', () async {
    final on = s.addTask('Focus on this');
    focusNow = FocusTimer(taskId: on.id, length: const Duration(minutes: 25), end: t(12, 25), runFrom: t(12));
    await pc.start();
    focusNow!
      ..phase = FocusPhase.shortBreak
      ..end = t(12, 30);
    await at(t(12, 25));
    expect(toasts.shown.single.title, 'Time for a break');
    pc.press(toasts.shown.single.tap);
    expect(calls, contains('front'));
  });

  test('a focus mode that hides the task holds it back till it is over', () async {
    final home = s.addCategory('Home');
    s.addTask('Water the plants', due: t(13)).categoryId = home.id;
    s.addTask('Work thing', due: t(13));
    await pc.start();
    modeNow.mode = FocusMode(id: 'w', name: 'Work', overdue: false, due: DueWithin.off, planned: false)..cats[home.id] = CatShow.hide;
    await at(t(13));
    expect(toasts.take(), ['Work thing']);
    modeNow.mode = null;
    await at(t(17));
    expect(toasts.take(), ['Water the plants']);
  });

  group('morning brief and wrap-up', () {
    setUp(() {
      s.data.helpers[Helper.morningBrief] = true;
      s.data.helpers[Helper.wrapUp] = true;
      s.data.briefAt = const DailyAt(at: 8 * 60, days: {1, 2, 3, 4, 5, 6, 7}, follow: false);
      s.data.wrapAt = const DailyAt(at: 17 * 60, days: {1, 2, 3, 4, 5, 6, 7}, follow: false);
      now = t(7);
    });

    test('come at their times, with what the day holds as it is then', () async {
      s.addTask('Forecast').slots.add(TimeSlot.create(t(9, 45), 60));
      s.addTask('Order labels', due: t(15));
      s.addTask('Old one', due: DateTime(2026, 2, 27, 9));
      await pc.start();
      s.addTask('Added since', due: t(16));
      await at(t(8));
      final brief = toasts.shown.single;
      expect(brief.title, 'Good morning');
      expect(brief.body, '3 tasks today, 1 overdue. First: Forecast at 09:45.');
      expect(brief.buttons.map((b) => b.$1), ['See today', 'Plan my day']);
      toasts.take();
      pc.set(tasks: false);
      await at(t(17));
      expect(toasts.shown.single.buttons.single.$1, 'Wrap up');
      expect(toasts.shown.single.body, 'Old one, Order labels, Added since and 1 more.');
    });

    test('the PC came on later: the brief still comes, once', () async {
      now = t(9, 30);
      s.addTask('Order labels', due: t(15));
      await pc.start();
      expect(toasts.take(), ['Good morning']);
      final again = PcReminders(s, app, toasts: toasts, clock: () => now);
      await again.start();
      expect(toasts.take(), isEmpty);
      await again.close();
    });

    test('but not in the afternoon, nor when it is switched off here', () async {
      now = t(13);
      await pc.start();
      expect(toasts.shown, isEmpty);
      await pc.close();
      now = t(9);
      s.pcChoices.daily = false;
      final other = PcReminders(s, app, toasts: toasts, clock: () => now);
      await other.start();
      expect(toasts.shown, isEmpty);
      await other.close();
    });

    test('its buttons open the day and plan it', () async {
      final did = <String>[];
      app.onOpenBrief = () => did.add('day');
      app.onPlanDay = () => did.add('plan');
      now = t(9);
      await pc.start();
      for (final (_, what) in toasts.shown.single.buttons) {
        pc.press(what);
      }
      expect(did, ['day', 'plan']);
      expect(calls.where((c) => c == 'front'), hasLength(2));
    });
  });

  test('closing the window says once that the app is still running', () async {
    await pc.start();
    pc.window.onHidden!();
    pc.window.onHidden!();
    expect(toasts.take(), ['Task Blocks is still running']);
  });

  test('leftover pop-ups go when the app starts and when it closes', () async {
    await pc.start();
    expect(toasts.cleared, 1);
    await pc.close();
    expect(toasts.cleared, 2);
  });

  test('the choices are saved, and nothing is while they are as they come', () {
    expect(PcChoices().toJson(), isEmpty);
    final c = PcChoices()
      ..tasks = false
      ..afterPhone = true
      ..reopen = false
      ..again.add(PcAgain('a', null, t(13)));
    final back = PcChoices()..read(jsonDecode(jsonEncode(c.toJson())));
    expect(back.toJson(), c.toJson());
    // Something odd in the file is left out.
    expect((PcChoices()..read({'again': [1, {'task': 2}, {'task': 'x', 'at': 'soon'}]})).again, isEmpty);
  });

  testWidgets('Settings has the switches of this PC', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s.pc = pc;
    await pc.window.load();
    await tester.pumpWidget(MaterialApp(home: SettingsPage(store: s)));
    expect(find.text('Reminders on this PC'), findsOneWidget);
    await tester.tap(find.text('Show reminders on this PC'));
    await tester.tap(find.text('Start with Windows'));
    await tester.tap(find.text('Reopen where I left it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep running by the clock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close Task Blocks').last);
    await tester.pumpAndSettle();
    expect(s.pcChoices.tasks, isFalse);
    expect(s.pcChoices.reopen, isFalse);
    expect(pc.window.keepRunning, isFalse);
    expect(calls, containsAllInOrder(['withWindows true', 'reopen false', 'keepRunning false']));
    // The phone's part only matters with the task reminders on.
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Quiet when the phone is reminding me')).onChanged, isNull);
  });

  testWidgets('without this PC\'s reminders (a phone, a Mac) Settings leaves them out', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SettingsPage(store: s)));
    expect(find.text('Reminders on this PC'), findsNothing);
  });
}

extension on AppData {
  void setHelperOff(List<String> names) {
    for (final n in names) {
      helpers[n] = false;
    }
  }
}
