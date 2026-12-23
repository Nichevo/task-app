import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/auto_plan.dart';
import 'package:task_blocks/critical_path.dart';
import 'package:task_blocks/csv_export.dart';
import 'package:task_blocks/csv_import.dart';
import 'package:task_blocks/daily_helpers.dart';
import 'package:task_blocks/gantt.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/pace.dart';
import 'package:task_blocks/reminders.dart';
import 'package:task_blocks/screens/calendar_page.dart';
import 'package:task_blocks/screens/gantt_page.dart';
import 'package:task_blocks/screens/task_page.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/week_widgets.dart';
import 'package:task_blocks/widgets/task_block.dart';

/// Item 119: a deadline of its own, next to the planned finish.
void main() {
  final today = dayOf(DateTime.now());
  DateTime at(int days, [int hour = 17]) {
    final d = addDays(today, days);
    return DateTime(d.year, d.month, d.day, hour);
  }

  /// B comes after A, both every day of the week, B with a deadline 10 days ahead.
  (AppStore, Task, Task) pair({int? takes = 3}) {
    final s = AppStore();
    final a = s.addTask('A')
      ..gantt = true
      ..countWeekends = true
      ..startAt = today
      ..takesDays = 2;
    final b = s.addTask('B')
      ..gantt = true
      ..countWeekends = true
      ..startAt = addDays(today, 2)
      ..takesDays = takes
      ..dueAt = at(4)
      ..timing = Timing.asap.id
      ..afterTaskId = a.id;
    s.setDeadline(b, at(10));
    return (s, a, b);
  }

  test('is saved and read back, and one from before has none', () {
    final t = Task.create('T')
      ..dueAt = at(3)
      ..deadline = at(5);
    expect(Task.fromJson(t.toJson()).deadline, at(5));
    expect(Task.fromJson(Task.create('U').toJson()).deadline, isNull);
    expect(t.dueBy, at(3));
    expect(t.finalDue, at(5));
    t.dueAt = at(7);
    expect(t.dueBy, at(5));
    expect(t.planPastDeadline, isTrue);
  });

  test('a task without a due date is planned to finish on it', () {
    final s = AppStore();
    final t = s.addTask('T');
    s.setDeadline(t, at(6));
    expect(t.dueAt, at(6));
    s.setDeadline(t, null);
    expect(t.dueAt, at(6));
    expect(t.deadline, isNull);
  });

  group('the Gantt chart', () {
    test('moves the planned finish both ways and leaves the deadline', () {
      for (final takes in [3, null]) {
        final (s, a, b) = pair(takes: takes);
        s.moveOnGantt(a, 4);
        expect((b.startAt, b.dueAt), (addDays(today, 6), at(8)), reason: 'takes $takes');
        expect(barFor(b, s.data)!.late, isFalse);
        s.moveOnGantt(a, 4);
        expect((b.startAt, b.dueAt), (addDays(today, 10), at(12)));
        expect(barFor(b, s.data)!.lateDays, 2);
        expect(deadlineTrouble(b, s.data, DateTime.now()), 'Planned to finish 2 days after the deadline');
        s.moveOnGantt(a, -8);
        expect((b.startAt, b.dueAt), (addDays(today, 2), at(4)));
        expect(b.deadline, at(10));
        expect(deadlineTrouble(b, s.data, DateTime.now()), isNull);
        expect(s.keepTaskTimings(), isEmpty);
      }
    });

    test('a longer bar takes the planned finish along', () {
      final (s, _, b) = pair();
      s.resizeOnGantt(b, addDays(today, 11));
      expect(b.takesDays, 10);
      expect(b.dueAt, at(11));
      expect(b.planPastDeadline, isTrue);
    });

    test('a milestone moves too', () {
      final (s, a, b) = pair();
      b
        ..milestone = true
        ..startAt = null
        ..takesDays = null;
      s.moveOnGantt(a, 3);
      expect(b.dueAt, at(5));
      expect(b.deadline, at(10));
    });

    test('as late as possible, and must finish by, end on the deadline', () {
      final (s, _, b) = pair();
      s.setTiming(b, null, Timing.alap);
      expect((b.startAt, b.dueAt), (addDays(today, 8), at(10)));
      b.dueAt = at(4);
      s.setTiming(b, null, Timing.finishBy);
      expect(b.dueAt, at(10));
      expect(barFor(b, s.data)!.start, addDays(today, 8));
    });

    test('a planned finish set by hand moves the bar and keeps it there', () {
      final (s, a, b) = pair();
      s.setDue(b, at(9));
      expect((b.startAt, b.dueAt), (addDays(today, 7), at(9)));
      s.moveOnGantt(a, 1);
      expect(b.dueAt, at(9));
    });

    test('spare time is counted to the deadline', () {
      final (s, _, b) = pair();
      final r = tasksPath([b], s.data)!;
      expect(r.anchor, dayOf(at(10)));
      expect(r.nodes[b.id]!.slack, greaterThan(0));
    });

    test('without a deadline the due date still never moves', () {
      final (s, a, b) = pair();
      s.setDeadline(b, null);
      s.setDue(b, at(5));
      s.moveOnGantt(a, 6);
      expect(b.dueAt, at(5));
    });

    test('due dates turn into deadlines, and back', () {
      final (s, _, b) = pair();
      b.deadline = null;
      final (n, undo) = s.deadlinesFromDue(s.data.ganttTasks);
      expect(n, 1);
      expect(b.deadline, at(4));
      undo();
      expect((b.deadline, b.dueAt), (null, at(4)));
    });
  });

  group('repeats', () {
    test('count from the deadline, not from a plan that moved', () {
      final s = AppStore();
      final t = s.addTask('Report')
        ..repeat = const Repeat(unit: RepeatUnit.week, every: 1)
        ..dueAt = at(-2)
        ..deadline = at(0, 23);
      final next = s.complete(t)!;
      expect(next.deadline, at(7, 23));
      expect(next.dueAt, at(5));
    });

    test('a late plan starts out on time the next round, and skip can be undone', () {
      final s = AppStore();
      final t = s.addTask('Report')
        ..repeat = const Repeat(unit: RepeatUnit.week, every: 1)
        ..dueAt = at(3)
        ..deadline = at(1);
      final undo = s.skip(t);
      expect((t.deadline, t.dueAt), (at(8), at(8)));
      undo();
      expect((t.deadline, t.dueAt), (at(1), at(3)));
    });
  });

  test('on time is measured against the deadline', () {
    final t = Task.create('T')
      ..dueAt = at(-3)
      ..deadline = at(2);
    expect(DoneRecord.of(t, DateTime.now()).onTime, isTrue);
  });

  test('a plan past its deadline is behind and picked sooner', () {
    final s = AppStore();
    final t = s.addTask('T')
      ..dueAt = at(9)
      ..deadline = at(1);
    final now = DateTime.now();
    expect(taskPace(t, now).label, 'Plan misses deadline');
    expect(scoreTask(s.data, t, now).$2.first, 'Deadline tomorrow');
    final chips = cardChips(t, now, data: s.data);
    expect(chips.where((c) => c.text.startsWith('Deadline') && c.warn), hasLength(1));
  });

  test('reminders, the morning brief and the week widgets tell it', () {
    final s = AppStore();
    final t = s.addTask('Send report')
      ..dueAt = at(2)
      ..deadline = at(5);
    final titles = [for (final r in Reminders.plan(s.data, DateTime.now())) if (r.title.startsWith('Deadline')) (r.title, r.when)];
    expect(titles, unorderedEquals([('Deadline now', at(5)), ('Deadline tomorrow', at(4))]));
    expect(briefText(s.data, at(5, 7)).$2, contains('Deadline today: Send report.'));
    final items = (weekWidgetData(s.data, DateTime.now())['items'] as List).cast<Map<String, dynamic>>();
    expect([for (final i in items) if (i['id'] == t.id) i['title']], ['Send report', 'Deadline: Send report']);
    // On the same time as the due date it is said once.
    t.deadline = at(2);
    expect(Reminders.plan(s.data, DateTime.now()).where((r) => r.title.startsWith('Deadline')), isEmpty);
  });

  test('goes through the tasks file', () {
    final s = AppStore();
    s.addTask('T')
      ..dueAt = at(2)
      ..deadline = at(5);
    final other = AppData();
    importCsvText(other, buildCsv(s.data));
    expect(other.active.single.deadline, at(5));
  });

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
  }

  testWidgets('the task page sets, warns about and clears it', (tester) async {
    final (s, _, b) = pair();
    b.deadline = null;
    await open(tester, TaskPage(store: s, task: b));
    await tester.tap(find.text('Deadline'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(b.deadline, at(4));
    expect(find.text('Planned finish'), findsOneWidget);
    s.moveOnGantt(b, 3);
    await open(tester, TaskPage(key: UniqueKey(), store: s, task: b));
    expect(find.textContaining('Planned to finish 3 days after the deadline'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear deadline'));
    await tester.pumpAndSettle();
    expect(b.deadline, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Gantt chart shows it and sets them all at once', (tester) async {
    final (s, _, b) = pair();
    b.deadline = null;
    await open(tester, GanttPage(store: s));
    await tester.tap(find.text('Set deadlines'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Set deadlines'));
    await tester.pumpAndSettle();
    expect(b.deadline, at(4));
    expect(find.text('Set deadlines'), findsNothing);
    s.moveOnGantt(b, 2);
    await tester.pumpAndSettle();
    expect(find.text('Ends 2 days after its deadline'), findsOneWidget);
    expect(find.byIcon(Icons.flag), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the calendar lists it on its own day', (tester) async {
    final s = AppStore();
    s.addTask('Send report')
      ..dueAt = at(-1)
      ..deadline = at(0, 23);
    s.setCalendarMode('month');
    await open(tester, CalendarPage(store: s, initialDay: today));
    expect(find.textContaining('Deadline 23:00'), findsOneWidget);
  });
}
