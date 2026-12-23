import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/auto_plan.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/day_plan_page.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/work_meetings.dart';

/// Item 120: Plan my day splits what is longer than any free stretch, and plans several steps of
/// a task.
void main() {
  // A Monday a week or more ahead, so no time on it has passed.
  final mon = () {
    final n = DateTime.now();
    final d = DateTime(n.year, n.month, n.day + 7);
    return DateTime(d.year, d.month, d.day + (DateTime.monday - d.weekday + 7) % 7);
  }();
  DateTime at(int h, [int m = 0]) => DateTime(mon.year, mon.month, mon.day, h, m);
  final morning = at(7);

  /// 9 to 17 with meetings 10-11 and 15-16 and lunch 12-1: free 9-10, 11-12, 13-15, 16-17.
  AppStore busy() {
    final s = AppStore();
    s.data.dayPlan
      ..workStart = 9 * 60
      ..workEnd = 17 * 60
      ..gap = 0;
    s.data.planLeaveFree = 0;
    s.data.workMeetings
      ..add(WorkMeeting(title: 'One', start: at(10), end: at(11)))
      ..add(WorkMeeting(title: 'Two', start: at(15), end: at(16)));
    return s;
  }

  List<(DateTime, int, bool)> of(List<PlannedPick> plan, Task t) =>
      [for (final p in plan) if (p.pick.task == t) (p.start, p.minutes, p.more)];

  test('a long task goes over several stretches; a short one stays whole', () {
    final s = busy();
    final long = s.addTask('Report')
      ..estimate = 210
      ..starred = true;
    final short = s.addTask('Call')..estimate = 45;
    final plan = planDay(s.data, mon, now: morning);
    expect(of(plan, long), [(at(9), 60, true), (at(11), 60, true), (at(13), 90, false)]);
    expect(of(plan, short), [(at(16), 45, false)]);
  });

  test('no last bit shorter than the shortest block', () {
    final s = busy();
    final t = s.addTask('Report')..estimate = 135;
    expect(of(planDay(s.data, mon, now: morning), t), [(at(9), 60, true), (at(11), 45, true), (at(13), 30, false)]);
  });

  test('what doesn\'t fit is left for the next day, which plans only the rest', () {
    final s = busy();
    final t = s.addTask('Big')..estimate = 7 * 60;
    final rest = <(Pick, int)>[];
    final plan = planDay(s.data, mon, now: morning, unfinished: rest);
    expect(plan.fold(0, (a, p) => a + p.minutes), 5 * 60);
    expect(plan.every((p) => p.more), isTrue);
    expect(rest.single.$2, 2 * 60);
    s.planPicks(plan);
    expect(planDay(s.data, mon, now: morning), isEmpty, reason: 'not twice on one day');
    final tue = DateTime(mon.year, mon.month, mon.day + 1);
    final next = planDay(s.data, tue, now: morning);
    expect([for (final p in next) (p.minutes, p.more)], [(120, false)]);
    s.planPicks(next);
    expect(planDay(s.data, DateTime(mon.year, mon.month, mon.day + 2), now: morning), isEmpty);

    // Ticking a part keeps it open, even the last one of the day; the final one ticks it off.
    final slots = [...t.slots]..sort((a, b) => a.start.compareTo(b.start));
    for (final sl in slots.take(slots.length - 1)) {
      expect(s.tickSlot(t, sl, now: sl.end), SlotTick.worked);
    }
    expect(t.closedAt, isNull);
    expect(s.tickSlot(t, slots.last, now: slots.last.end), SlotTick.done);
    expect(t.closedAt, isNotNull);
  });

  test('a part with nothing planned after it leaves the task open', () {
    final s = busy();
    final t = s.addTask('Big')..estimate = 7 * 60;
    s.planPicks(planDay(s.data, mon, now: morning));
    for (final sl in [...t.slots]) {
      expect(s.tickSlot(t, sl, now: sl.end), SlotTick.worked);
    }
    expect(t.closedAt, isNull);
    final tue = DateTime(mon.year, mon.month, mon.day + 1);
    expect(planDay(s.data, tue, now: at(18)).single.minutes, 120, reason: 'the work done counts');
    expect(TimeSlot.tryParse(t.slots.first.toJson())!.part, isTrue);
  });

  test('one too big for the day leaves room for other tasks, unless it is due', () {
    final s = busy();
    final t = s.addTask('Big')
      ..estimate = 9 * 60
      ..starred = true;
    final u = s.addTask('Other')..estimate = 60;
    var plan = planDay(s.data, mon, now: morning);
    expect(plan.any((p) => p.pick.task == u), isTrue);
    expect(of(plan, t).fold(0, (a, x) => a + x.$2), 4 * 60, reason: 'and takes what is left over');
    t.deadline = at(17);
    plan = planDay(s.data, mon, now: morning);
    expect(plan.any((p) => p.pick.task == u), isFalse);
  });

  test('focus time already spent counts', () {
    final s = busy();
    final t = s.addTask('Report')..estimate = 120;
    t.focus['2026-01-05'] = 60;
    expect(of(planDay(s.data, mon, now: morning), t), [(at(9), 60, false)]);
    // Used up but still open: a short block.
    t.focus['2026-01-06'] = 90;
    expect(of(planDay(s.data, mon, now: morning), t), [(at(9), 30, false)]);
  });

  test('switched off, a long one is left out and said', () {
    final s = busy();
    s.data.planSplit = false;
    final t = s.addTask('Report')..estimate = 210;
    final tooLong = <Pick>[];
    expect(planDay(s.data, mon, now: morning, tooLong: tooLong), isEmpty);
    expect(tooLong.single.task, t);
  });

  group('steps', () {
    test('follow each other on the day, in order', () {
      final s = busy();
      final t = s.addTask('Tender');
      final a = s.addStep(t, 'Read');
      final b = s.addStep(t, 'Price');
      final c = s.addStep(t, 'Check');
      c.afterIds.add(b.id);
      for (final (st, m) in [(a, 60), (b, 90), (c, 30)]) {
        st
          ..takesDays = 1
          ..takesMinutes = m;
      }
      final plan = planDay(s.data, mon, now: morning);
      expect([for (final p in plan) (p.pick.step, p.start)], [(a, at(9)), (b, at(13)), (c, at(14, 30))],
          reason: '11 to 12 is too short for Price, and Check waits for it');
      // Only the first with the option off.
      s.data.planManySteps = false;
      expect(planDay(s.data, mon, now: morning).single.pick.step, a);
    });

    test('a step in the way holds the ones after it', () {
      final s = busy();
      final t = s.addTask('Tender');
      final a = s.addStep(t, 'Read');
      final b = s.addStep(t, 'Price');
      b.afterIds.add(a.id);
      a
        ..takesDays = 1
        ..takesMinutes = 7 * 60;
      s.data.dayPlan.workEnd = 17 * 60;
      final plan = planDay(s.data, mon, now: morning);
      expect(plan.every((p) => p.pick.step == a), isTrue, reason: 'Read isn\'t finished that day');
      s.planPicks(plan);
      s.tickSlot(t, t.slots.first, now: at(10));
      expect(a.done, isFalse);
    });

    test('one planned already lets the next follow it', () {
      final s = busy();
      final t = s.addTask('Tender');
      final a = s.addStep(t, 'Read');
      final b = s.addStep(t, 'Price');
      s.planTime(t, at(13), 60, step: a);
      final plan = planDay(s.data, mon, now: morning);
      expect(plan.single.pick.step, b);
      expect(plan.single.start, at(14));
    });

    test('other tasks aren\'t crowded out', () {
      final s = busy();
      final t = s.addTask('Many')..dueAt = at(17);
      for (var i = 0; i < 12; i++) {
        s.addStep(t, 'Step $i')
          ..takesDays = 1
          ..takesMinutes = 60;
      }
      final u = s.addTask('Urgent')
        ..estimate = 60
        ..dueAt = DateTime(mon.year, mon.month, mon.day + 1, 17);
      expect(planDay(s.data, mon, now: morning).any((p) => p.pick.task == u), isTrue);
    });
  });

  testWidgets('the Day plan says what was split and labels the parts', (tester) async {
    final s = busy();
    final t = s.addTask('Report')..estimate = 7 * 60;
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: DayPlanPage(store: s, initialDay: mon)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Plan my day'));
    await tester.pumpAndSettle();
    expect(find.text('"Report" is split over 4 blocks; 2 h is left for another day.'), findsOneWidget);
    expect(find.textContaining('part 2'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(t.slots, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
