import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/dock_views.dart' show dockViews;
import 'package:task_blocks/dropbox.dart';
import 'package:task_blocks/main.dart' show TaskApp;
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/settings_page.dart';
import 'package:task_blocks/screens/task_page.dart';
import 'package:task_blocks/smart_lists.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/window_dock.dart';

/// Item 123: the Window Dock list (made-up tasks only; the repository is public).
void main() {
  final now = DateTime(2026, 3, 2, 12);

  List<String> titles(AppStore s, {DateTime? at, String? list, int max = 7}) =>
      [for (final t in dockTasks(s.data, at ?? now, listId: list, max: max)) t.title];

  test('late first (longest overdue first), then due today by time, then starred', () {
    final s = AppStore();
    s.addTask('Starred, no date', star: true);
    s.addTask('Late by a day', due: DateTime(2026, 3, 1, 9));
    s.addTask('Today at five', due: DateTime(2026, 3, 2, 17));
    s.addTask('Late by a week', due: DateTime(2026, 2, 23, 9));
    s.addTask('Starred, next week', due: DateTime(2026, 3, 9), star: true);
    s.addTask('Today at one', due: DateTime(2026, 3, 2, 13));
    s.addTask('Late this morning', due: DateTime(2026, 3, 2, 9));
    s.addTask('Tomorrow, not starred', due: DateTime(2026, 3, 3, 9));
    expect(titles(s), [
      'Late by a week',
      'Late by a day',
      'Late this morning',
      'Today at one',
      'Today at five',
      'Starred, next week',
      'Starred, no date',
    ]);
  });

  test('starred tasks without a date keep the app\'s own order', () {
    final s = AppStore();
    final a = s.addTask('Alpha', star: true);
    final b = s.addTask('Bravo', star: true);
    final c = s.addTask('Charlie', star: true);
    s.data.active
      ..clear()
      ..addAll([b, c, a]);
    expect(titles(s), ['Bravo', 'Charlie', 'Alpha']);
  });

  test('habits, snoozed, locked, waiting and Blocked column tasks are left out', () {
    final s = AppStore();
    s.addTask('Habit', due: DateTime(2026, 3, 1)).habit = true;
    s.addTask('Snoozed', due: DateTime(2026, 3, 1)).snoozedUntil = DateTime(2026, 3, 2, 15);
    final first = s.addTask('Comes first', due: DateTime(2026, 3, 1, 8));
    s.addTask('Locked', due: DateTime(2026, 3, 1)).afterTaskId = first.id;
    s.setWaitingOn(s.addTask('Waiting', due: DateTime(2026, 3, 1)), 'a reply');
    s.addTask('Blocked', due: DateTime(2026, 3, 1))
      ..kanban = true
      ..stageId = 'blocked';
    expect(titles(s), ['Comes first']);
  });

  test('a snoozed task comes back when its snooze ends', () {
    final s = AppStore();
    for (var i = 0; i < 5; i++) {
      s.addTask('Late $i', due: DateTime(2026, 3, 1, 8 + i));
    }
    s.addTask('Snoozed', star: true).snoozedUntil = DateTime(2026, 3, 2, 15);
    expect(titles(s), isNot(contains('Snoozed')));
    expect(titles(s, at: DateTime(2026, 3, 2, 15, 0, 1)), contains('Snoozed'));
  });

  test('fills up to 5 from What should I do now, and never goes past the most', () {
    final s = AppStore();
    s.addTask('Late', due: DateTime(2026, 3, 1));
    for (var i = 0; i < 6; i++) {
      s.addTask('Other $i');
    }
    s.addTask('Habit').habit = true;
    final got = titles(s);
    expect(got, hasLength(5));
    expect(got.first, 'Late');
    expect(got, isNot(contains('Habit')));

    for (var i = 0; i < 12; i++) {
      s.addTask('Late more $i', due: DateTime(2026, 2, 1 + i));
    }
    expect(titles(s), hasLength(7));
    expect(titles(s, max: 10), hasLength(10));
    expect(titles(s, max: 3), hasLength(3));
    expect(titles(s, max: 40), hasLength(10), reason: 'at most 10');
  });

  test('due is the earlier of due date and deadline, in local time without a zone', () {
    final s = AppStore();
    final t = s.addTask('Report', due: DateTime(2026, 3, 6, 17));
    expect(dockTaskJson(s.data, t)['due'], '2026-03-06T17:00');
    t.deadline = DateTime(2026, 3, 4, 9, 30);
    expect(dockTaskJson(s.data, t)['due'], '2026-03-04T09:30');
    final none = s.addTask('No date');
    expect(dockTaskJson(s.data, none).containsKey('due'), isFalse);
    expect(dockTaskJson(s.data, none).containsKey('star'), isFalse);
    expect(dockTaskJson(s.data, s.addTask('Starred', star: true))['star'], isTrue);
    expect(dockDue(DateTime.utc(2026, 3, 2, 4)), dockDue(DateTime.utc(2026, 3, 2, 4).toLocal()));
  });

  test('the note gives the next step, or the category and count', () {
    final s = AppStore();
    final cat = s.addCategory('Club');
    final t = s.addTask('Newsletter', categoryId: cat.id);
    expect(dockNote(s.data, t), 'Club');
    for (final n in ['Write it', 'Find the photos', 'Send it', 'Print', 'File']) {
      s.addStep(t, n);
    }
    t.steps[0].done = true;
    t.steps[1].done = true;
    expect(dockNote(s.data, t), 'Next: Send it (2/5)');
    t.steps[2].title = 'A very long step title that goes on and on well past the space';
    final long = dockNote(s.data, t)!;
    expect(long.length, lessThanOrEqualTo(dockNoteLength));
    expect(long, startsWith('Next: A very long'));
    expect(long, endsWith('… (2/5)'));
    for (final st in t.steps) {
      st.done = true;
    }
    expect(dockNote(s.data, t), 'Club, 5/5 done');
    expect(dockNote(s.data, s.addTask('Plain')), isNull);
  });

  test('the file has the fixed fields and counts the rest in more', () {
    final s = AppStore();
    s.addTask('Late', due: DateTime(2026, 3, 1));
    for (var i = 0; i < 9; i++) {
      s.addTask('Other $i');
    }
    s.addTask('Habit').habit = true;
    final f = dockFeed(s.data, now, pid: 42, exe: r'C:\Apps\task_blocks.exe');
    expect(f['app'], 'Task Blocks');
    expect(f['pid'], 42);
    expect(f['open'], r'C:\Apps\task_blocks.exe');
    expect(f['openTask'], 'taskblocks://open?id={id}');
    expect(f['doneTask'], 'taskblocks://done?id={id}');
    expect(f['tasks'], hasLength(5));
    expect(f['more'], 5, reason: '10 open tasks, 5 shown; the habit isn\'t counted');
  });

  test('a smart list can be shown instead', () {
    final s = AppStore();
    final work = s.addCategory('Work');
    s.addTask('Home thing', due: DateTime(2026, 3, 1));
    s.addTask('Work later', categoryId: work.id, due: DateTime(2026, 3, 10));
    s.addTask('Work soon', categoryId: work.id, due: DateTime(2026, 3, 3));
    s.addTask('Work undated', categoryId: work.id);
    final l = SmartList.create('Work')..categoryIds.add(work.id);
    s.saveSmartList(l);
    expect(titles(s, list: l.id), ['Work soon', 'Work later', 'Work undated']);
    s.setWaitingOn(s.addTask('Work waiting', categoryId: work.id), 'a reply');
    expect(titles(s, list: l.id), isNot(contains('Work waiting')));
    final w = SmartList.create('Waiting')..waiting = true;
    s.saveSmartList(w);
    expect(titles(s, list: w.id), ['Work waiting']);
    expect(titles(s, list: 'gone'), contains('Home thing'), reason: 'a deleted list falls back to key tasks');
  });

  test('ticking from the dock ticks as the app does, and ignores unknown ids', () {
    final s = AppStore();
    final t = s.addTask('Bins', due: DateTime(2026, 3, 2, 18))..repeat = const Repeat(unit: RepeatUnit.week);
    expect(s.tickFromOutside(t.id), isTrue);
    expect(t.closedAt, isNotNull);
    expect(s.data.archived, contains(t));
    final next = s.data.active.single;
    expect(next.title, 'Bins');
    expect(next.id, isNot(t.id));
    expect(s.tickFromOutside(t.id), isFalse, reason: 'already done');
    expect(s.tickFromOutside('no-such-task'), isFalse);
  });

  test('links: the first taskblocks: address on the command line', () {
    expect(WindowsLinks.linkFrom([]), isNull);
    expect(WindowsLinks.linkFrom(['--flag']), isNull);
    final u = WindowsLinks.linkFrom(['taskblocks://open?id=t-101'])!;
    expect(u.host, 'open');
    expect(u.queryParameters['id'], 't-101');
    expect(WindowsLinks.linkFrom(['x', 'taskblocks://done?id=t-7'])!.host, 'done');
  });

  test('the five-minute check downloads only when the Dropbox copy changed', () async {
    final db = _RevDropbox();
    final s = AppStore()..dropbox = db;
    db.now = db.lastRev = 'a';
    await s.pollDropbox();
    expect(db.downloads, 0);
    db.now = 'b';
    await s.pollDropbox();
    expect(db.downloads, 1);
    await s.pollDropbox();
    expect(db.downloads, 1);
  });

  testWidgets('a link opens its task, and a tick asks nothing', (tester) async {
    final s = AppStore();
    final a = s.addTask('Ring the plumber');
    final b = s.addTask('Water the plants');
    final links = StreamController<Uri>();
    addTearDown(links.close);
    await tester.pumpWidget(TaskApp(store: s, links: links.stream));
    await tester.pumpAndSettle();
    links.add(Uri.parse('taskblocks://open?id=${a.id}'));
    await tester.pumpAndSettle();
    expect(find.byType(TaskPage), findsOneWidget);
    links.add(Uri.parse('taskblocks://done?id=${b.id}'));
    await tester.pumpAndSettle();
    expect(b.closedAt, isNotNull);
    expect(find.byType(TaskPage), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
  });

  group('the file on disk', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('dock'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('nothing is written without the dock\'s folder', () async {
      final s = AppStore()..addTask('Late', due: DateTime(2026, 3, 1));
      final missing = Directory('${tmp.path}/WindowDock');
      await WindowDock(s, folder: missing, processId: 1, exe: 'x').write(force: true);
      expect(missing.existsSync(), isFalse);
    });

    test('written whole, created with its feeds folder, removed when switched off', () async {
      final s = AppStore()..addTask('Late', due: DateTime(2026, 3, 1));
      final dock = Directory('${tmp.path}/WindowDock')..createSync();
      final w = WindowDock(s, folder: dock, processId: 7, exe: 'x');
      await w.write(force: true);
      final f = File('${dock.path}/feeds/taskblocks.json');
      final j = jsonDecode(f.readAsStringSync()) as Map;
      expect(j['pid'], 7);
      expect((j['tasks'] as List).first['title'], 'Late');
      expect(File('${f.path}.tmp').existsSync(), isFalse);

      s.addTask('Due later today', due: DateTime.now().add(const Duration(minutes: 1)));
      await w.write();
      expect(f.readAsStringSync(), contains('Due later today'));

      s.setDock(on: false);
      s.dockViewsOff.addAll([for (final v in dockViews) v.id]);
      await w.write();
      expect(f.existsSync(), isFalse);
    });
  });

  testWidgets('Settings has a Window Dock part on Windows only', (tester) async {
    final s = AppStore();
    WindowDock.debugSupported = false;
    addTearDown(() => WindowDock.debugSupported = null);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(store: s)));
    await tester.scrollUntilVisible(find.text('Dropbox sync'), 400, scrollable: find.byType(Scrollable).first);
    expect(find.text('Window Dock'), findsNothing);

    WindowDock.debugSupported = true;
    await tester.pumpWidget(MaterialApp(home: SettingsPage(store: AppStore())));
    await tester.scrollUntilVisible(find.text('Show my tasks on Window Dock'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Window Dock'), findsOneWidget);
    expect(find.text('Key tasks'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
  });
}

class _RevDropbox extends DropboxClient {
  _RevDropbox() : super('key', refreshToken: 'token');
  String now = '';
  int downloads = 0;

  @override
  Future<String?> rev(String path) async => now;

  @override
  Future<(String, String)?> downloadWithRev(String path) async {
    downloads++;
    lastRev = now;
    throw const FormatException('stop the sync here');
  }
}
