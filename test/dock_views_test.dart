import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/dock_views.dart';
import 'package:task_blocks/focus_timer.dart';
import 'package:task_blocks/main.dart' show TaskApp;
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/settings_page.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/window_dock.dart';
import 'package:task_blocks/work_meetings.dart';

/// Item 125: the views for Window Dock (made-up tasks only; the repository is public).
void main() {
  // A Wednesday; working hours are 8:00 to 17:00 unless a test says otherwise.
  final now = DateTime(2026, 3, 4, 10, 25);
  DateTime at(int h, [int m = 0]) => DateTime(2026, 3, 4, h, m);

  tearDown(() => focusNow = null);

  /// "label | value | level" for each row, to compare a whole card at once.
  List<String> card(List<DockRow> rows) =>
      [for (final r in rows) [r.label, r.value ?? '', r.level?.name ?? ''].join(' | ')];

  Task plan(AppStore s, String title, DateTime start, int minutes, {DateTime? due, bool shared = false}) =>
      s.addTask(title, due: due)..slots.add(TimeSlot.create(start, minutes, shared: shared));

  group('Now and next', () {
    test('what is on, the timer, the next two things and the free time', () {
      final s = AppStore();
      final t = plan(s, 'Write the newsletter', at(9, 30), 90);
      plan(s, 'Ring the plumber', at(13), 30);
      s.data.workMeetings.add(WorkMeeting(title: 'Team catch-up', start: at(11), end: at(12)));
      focusNow = FocusTimer(
          taskId: t.id, round: 2, length: const Duration(minutes: 25), end: now.add(const Duration(minutes: 11, seconds: 30)));
      final rows = nowAndNext(s.data, now);
      expect(card(rows).take(4), [
        'Now: Write the newsletter | until 11:00 | ',
        'Focus timer, round 2 | 12 min left | ',
        'Next: Team catch-up | in 35 min | warn',
        'Then: Ring the plumber | 13:00 | ',
      ]);
      expect(rows.first.share, closeTo(55 / 90, 0.001));
      expect(rows.last.label, 'Free time left today');
    });

    test('free time is what the Day plan calls free, from now on', () {
      final s = AppStore();
      s.data.dayPlan.gap = 0;
      plan(s, 'Morning', at(8), 60);
      plan(s, 'Afternoon', at(13), 120);
      // 10:25 to 13:00 and 15:00 to 17:00.
      expect(card(nowAndNext(s.data, now)).last, 'Free time left today | 4 h 35 min | ');
      expect(card(nowAndNext(s.data, at(18))), ['Nothing more planned today |  | ']);
    });

    test('a step takes over from its task while it is on', () {
      final s = AppStore();
      final t = plan(s, 'Newsletter', at(10), 120);
      final a = s.addStep(t, 'Find photos'), b = s.addStep(t, 'Write it');
      t.slots
        ..add(TimeSlot.create(at(10), 60, stepId: a.id))
        ..add(TimeSlot.create(at(11), 30, stepId: b.id));
      expect(card(nowAndNext(s.data, now)).take(2),
          ['Now: Find photos | until 11:00 | ', 'Next: Write it | in 35 min | warn']);
      a.done = true;
      expect(card(nowAndNext(s.data, now)).first, 'Now: Newsletter | until 12:00 | ');
    });

    test('ticked times are left out, and waiting time only shows on its own', () {
      final s = AppStore();
      plan(s, 'Paint drying', at(10), 180, shared: true);
      expect(card(nowAndNext(s.data, now)).first, 'Now: Paint drying | until 13:00 | ');
      final t = plan(s, 'Sweep up', at(10, 15), 30);
      expect(card(nowAndNext(s.data, now)).first, 'Now: Sweep up | until 10:45 | ');
      t.slots.single.doneAt = at(10, 20);
      expect(card(nowAndNext(s.data, now)).first, 'Now: Paint drying | until 13:00 | ');
    });

    test('says so when nothing is planned, and looks at tomorrow', () {
      final s = AppStore();
      expect(card(nowAndNext(s.data, now)).first, 'Nothing planned today |  | ');
      plan(s, 'Dentist', DateTime(2026, 3, 5, 9), 60);
      expect(card(nowAndNext(s.data, now)), contains('Tomorrow: Dentist | 09:00 | '));
      plan(s, 'Lunch', at(12, 30), 30);
      expect(card(nowAndNext(s.data, now)).take(2),
          ['Nothing planned now | until 12:30 | ', 'Next: Lunch | in 2 h 5 min | ']);
    });

    test('the timer on another task names it; paused, a break and a round to start', () {
      final s = AppStore();
      final t = s.addTask('Quotes');
      final f = focusNow = FocusTimer(taskId: t.id, length: const Duration(minutes: 25), end: now.add(const Duration(minutes: 5)));
      expect(card(nowAndNext(s.data, now))[1], 'Focus: Quotes | 5 min left | ');
      f.phase = FocusPhase.shortBreak;
      expect(card(nowAndNext(s.data, now))[1], 'Short break | 5 min left | ');
      f
        ..end = null
        ..left = const Duration(minutes: 5);
      expect(card(nowAndNext(s.data, now))[1], 'Short break | paused | ');
      f
        ..phase = FocusPhase.focus
        ..round = 2
        ..heldBreak = true;
      expect(card(nowAndNext(s.data, now))[1], 'Focus timer, round 2 | ready to start | ');
    });
  });

  group('Left today', () {
    test('done, work left, time left, overdue and what has no time yet', () {
      final s = AppStore();
      for (var i = 0; i < 3; i++) {
        s.complete(s.addTask('Done $i'), at: at(9));
      }
      plan(s, 'On now', at(10), 60); // 35 minutes of it left
      plan(s, 'Missed', at(8), 45, due: DateTime(2026, 3, 2, 9)); // all of it, and overdue
      plan(s, 'Later', at(14), 60, due: at(17));
      s.addTask('No time yet', due: at(16)); // the Day plan's 30 minutes
      s.addTask('Next week', due: DateTime(2026, 3, 11));
      s.addTask('Snoozed', due: at(12)).snoozedUntil = at(15);
      s.addTask('Habit', due: at(12)).habit = true;
      s.data.workMeetings.add(WorkMeeting(title: 'Catch-up', start: at(11), end: at(12)));
      final rows = leftToday(s.data, now);
      expect(card(rows), [
        'Done | 3 of 7 | ',
        'Work left | 2 h 50 min | ',
        'Time left until 17:00 | 5 h 35 min | ok',
        'Overdue | 1 | bad',
        'Due today, no time planned | 1 | warn',
      ]);
      expect(rows.first.share, closeTo(3 / 7, 0.001));
    });

    test('red when it no longer fits, and the evening counts until the day ends', () {
      final s = AppStore();
      plan(s, 'Long', at(8), 60);
      expect(card(leftToday(s.data, at(16, 30)))[2], 'Time left until 17:00 | 30 min | bad');
      expect(card(leftToday(s.data, at(19)))[2], 'Time left until 22:00 | 3 h | ok');
      expect(card(leftToday(s.data, at(23))), ['Done | 0 of 1 | ', 'Work left | 1 h | ']);
    });

    test('a step inside its task\'s time counts once; waiting time isn\'t work', () {
      final s = AppStore();
      final t = plan(s, 'Newsletter', at(13), 120);
      t.slots.add(TimeSlot.create(at(13), 60, stepId: s.addStep(t, 'Photos').id));
      plan(s, 'Paint drying', at(13), 180, shared: true);
      expect(card(leftToday(s.data, now))[1], 'Work left | 2 h | ');
    });

    test('a deadline today counts, and nothing left says so', () {
      final s = AppStore();
      expect(card(leftToday(s.data, now)), ['Nothing is due or planned today |  | ']);
      final t = s.addTask('Form', due: DateTime(2026, 3, 9))..deadline = at(15);
      expect(card(leftToday(s.data, now)).first, 'Done | 0 of 1 | ');
      s.complete(t, at: at(10));
      expect(card(leftToday(s.data, now)), ['Done | 1 of 1 | ok', 'Nothing left today |  | ']);
    });
  });

  group('Projects on track', () {
    /// A task made on 1 March with [done] of [of] steps ticked.
    Task project(AppStore s, String title, int done, int of, {DateTime? due}) {
      final t = Task(id: title, title: title, createdAt: DateTime(2026, 3, 1), dueAt: due);
      s.data.active.add(t);
      for (var i = 0; i < of; i++) {
        s.addStep(t, 'Step $i').done = i < done;
      }
      return t;
    }

    test('late first, then behind, then the rest by due date', () {
      final s = AppStore();
      project(s, 'Holiday plans', 5, 9);
      project(s, 'Club newsletter', 4, 6, due: DateTime(2026, 3, 9));
      project(s, 'Spare room', 1, 7, due: DateTime(2026, 3, 8));
      project(s, 'Garden shed', 1, 5, due: DateTime(2026, 3, 2));
      s.addTask('No steps', due: DateTime(2026, 3, 1));
      final rows = projectsOnTrack(s.data, now);
      expect(card(rows), [
        'Garden shed | 1/5, late | bad',
        'Spare room | 1/7, 2 behind | warn',
        'Club newsletter | 4/6 | ',
        'Holiday plans | 5/9 | ',
      ]);
      expect(rows.first.share, 0.2);
    });

    test('progress set by hand, a plan past its deadline, and many of them', () {
      final s = AppStore();
      project(s, 'By hand', 0, 3).progress = 40;
      project(s, 'Too late', 2, 4, due: DateTime(2026, 4, 9)).deadline = DateTime(2026, 4, 1);
      expect(card(projectsOnTrack(s.data, now)), ['Too late | 2/4, plan too late | warn', 'By hand | 40% | ']);
      for (var i = 0; i < 9; i++) {
        project(s, 'More $i', 1, 2);
      }
      final rows = projectsOnTrack(s.data, now);
      expect(rows, hasLength(9));
      expect(rows.last.label, '3 more, on track');
    });

    test('says so when there are none', () {
      expect(card(projectsOnTrack(AppStore().data, now)), ['No open tasks with steps |  | ']);
    });
  });

  test('text is cut to fit without splitting an emoji', () {
    expect(dockClip('  two\nlines ', 40), 'two lines');
    expect(dockClip('abcdef', 5), 'abcd…');
    final cut = dockClip('👩‍👩‍👧' * 9, 40);
    expect(cut.length, lessThanOrEqualTo(40));
    expect(utf8.decode(utf8.encode(cut)), cut);
    expect(cut, matches(RegExp('^(👩‍👩‍👧)+…\$')));
  });

  test('a view that goes wrong keeps its place', () {
    final v = DockView('x', 'Broken', '', (_, _) => throw StateError('no'));
    expect(v.toJson(AppData(), now)['rows'], [
      {'label': 'Nothing to show'}
    ]);
  });

  group('the file on disk', () {
    late Directory tmp, dock;
    late File file;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('dock');
      dock = Directory('${tmp.path}/WindowDock')..createSync();
      file = File('${dock.path}/feeds/taskblocks.json');
    });
    tearDown(() => tmp.deleteSync(recursive: true));
    Map<String, dynamic> read() => jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

    test('read back, it keeps to the dock\'s limits', () async {
      final s = AppStore();
      final today = DateTime.now();
      for (var i = 0; i < 120; i++) {
        final t = s.addTask('🎉 A made-up task with a name far too long for one line, number $i',
            due: today.subtract(Duration(days: i % 5)));
        t.slots.add(TimeSlot.create(today.subtract(Duration(minutes: i)), 600));
        for (var n = 0; n < 130; n++) {
          s.addStep(t, 'Step $n').done = n < 101;
        }
      }
      focusNow = FocusTimer(taskId: s.data.active.last.id, length: const Duration(minutes: 25), left: const Duration(minutes: 9));
      await WindowDock(s, folder: dock, processId: 7, exe: 'x').write(force: true);
      expect(file.lengthSync(), lessThan(100 * 1024));
      final j = read();
      expect(j['tasks'], hasLength(7), reason: 'the list is still there');
      final views = (j['views'] as List).cast<Map<String, dynamic>>();
      expect([for (final v in views) v['id']], ['now', 'today', 'projects']);
      expect(views.length, lessThanOrEqualTo(8));
      for (final v in views) {
        expect((v['name'] as String).length, lessThanOrEqualTo(24));
        final rows = (v['rows'] as List).cast<Map<String, dynamic>>();
        expect(rows.length, inInclusiveRange(1, 14));
        for (final r in rows) {
          expect(r.keys, everyElement(isIn(['label', 'value', 'level', 'share'])));
          expect((r['label'] as String).length, inInclusiveRange(1, 40));
          expect((r['value'] as String? ?? '').length, lessThanOrEqualTo(20));
          expect(r['level'], isIn([null, 'ok', 'warn', 'bad', 'up', 'down']));
          expect(r['share'] as num? ?? 0, inInclusiveRange(0, 1));
        }
      }
    });

    test('views switched off are left out; the list can go on its own', () async {
      final s = AppStore()..addTask('Late', due: DateTime(2026, 3, 1));
      final w = WindowDock(s, folder: dock, processId: 7, exe: 'x');
      s.setDockView('today', false);
      await w.write();
      expect([for (final v in read()['views'] as List) v['id']], ['now', 'projects']);
      s.setDock(on: false);
      await w.write();
      expect(read().keys, ['app', 'pid', 'open', 'views']);
      expect(w.on, isTrue);
      s
        ..setDockView('now', false)
        ..setDockView('projects', false);
      await w.write();
      expect(file.existsSync(), isFalse);
      expect(w.on, isFalse);
      s.setDock(on: true);
      await w.write();
      expect(read().containsKey('views'), isFalse);
      expect(read()['tasks'], hasLength(1));
    });

    test('closing takes the views out and keeps the list', () async {
      final s = AppStore()..addTask('Late', due: DateTime(2026, 3, 1));
      final w = WindowDock(s, folder: dock, processId: 7, exe: 'x')..start();
      await w.write();
      expect(read()['views'], hasLength(3));
      await w.close();
      expect(read().containsKey('views'), isFalse);
      expect(read()['tasks'], hasLength(1));
      await w.write(force: true);
      expect(read().containsKey('views'), isFalse, reason: 'nothing is written after closing');
    });

    test('closed before the tasks were loaded, the file is left alone', () async {
      file.parent.createSync();
      file.writeAsStringSync('{"tasks": ["from before"]}');
      await WindowDock(AppStore(), folder: dock, processId: 7, exe: 'x').close();
      expect(read()['tasks'], ['from before']);
    });
  });

  testWidgets('the app finishes the file before it closes, and closes whatever happens', (tester) async {
    var asked = 0;
    await tester.pumpWidget(TaskApp(
        store: AppStore(),
        onExit: () async {
          asked++;
          throw StateError('disk full');
        }));
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    expect(asked, 1);
  });

  testWidgets('Settings has a switch for each view, all on', (tester) async {
    WindowDock.debugSupported = true;
    addTearDown(() => WindowDock.debugSupported = null);
    final s = AppStore();
    await tester.pumpWidget(MaterialApp(home: SettingsPage(store: s)));
    for (final v in dockViews) {
      final tile = find.widgetWithText(SwitchListTile, v.name);
      await tester.scrollUntilVisible(tile, 400, scrollable: find.byType(Scrollable).first);
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pump();
      expect(s.dockViewsOff, contains(v.id));
    }
  });
}
