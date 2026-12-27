import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/auto_plan.dart';
import 'package:task_blocks/day_plan.dart';
import 'package:task_blocks/gantt.dart' show addDays;
import 'package:task_blocks/main.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/calendar_page.dart';
import 'package:task_blocks/screens/task_page.dart';
import 'package:task_blocks/screens/week_plan_page.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/week_plan.dart';
import 'package:task_blocks/work_meetings.dart';

/// Item 130: the week planner.
void main() {
  group('what goes where', () {
    // A Wednesday, 10:00.
    final now = DateTime(2026, 6, 10, 10);
    final monday = DateTime(2026, 6, 8);
    DateTime at(int day, int hour, [int minute = 0]) => DateTime(2026, 6, 8 + day, hour, minute);
    AppStore fresh() => AppStore()..data.dayPlan.gap = 0;

    test('weeks and their names', () {
      expect(mondayOf(now), monday);
      expect(mondayOf(DateTime(2026, 6, 14, 23)), monday);
      expect(weekTitle(monday, now: now), '8 to 14 June');
      expect(weekTitle(DateTime(2026, 6, 29), now: now), '29 June to 5 July');
      expect(weekTitle(DateTime(2026, 12, 28), now: now), '28 December to 3 January');
      expect(weekTitle(DateTime(2027, 3, 1), now: now), '1 to 7 March 2027');
    });

    test('still to plan: missed ones first, then by due date, without what has a time', () {
      final s = fresh();
      s.addTask('No date');
      s.addTask('Later', due: DateTime(2026, 8, 20));
      s.addTask('This week', due: at(4, 17));
      s.addTask('Overdue', due: at(0, 9));
      s.planTime(s.addTask('Has a time'), at(5, 9), 30);
      final missed = s.addTask('Went by');
      s.planTime(missed, at(0, 9), 45);
      s.addTask('Snoozed').snoozedUntil = at(20, 9);

      final tray = weekTray(s.data, monday, now: now);
      expect([for (final i in tray) i.title], ['Went by', 'Overdue', 'This week', 'Later', 'No date']);
      expect([for (final i in tray) i.why], ['Missed Mon 8', 'Overdue', 'Fri 12', '20 Aug', 'No date']);
      expect(tray.first.missed, missed.slots.single);
      expect(tray.first.minutes, 45);

      // Settings can keep the other open tasks out.
      s.data.dayPlan.trayAll = false;
      expect([for (final i in weekTray(s.data, monday, now: now)) i.title], ['Went by', 'Overdue', 'This week']);
    });

    test('a task whose steps all have a time is not left to plan', () {
      final s = fresh();
      final t = s.addTask('Report');
      t.steps.addAll([TaskStep.create('Draft'), TaskStep.create('Check')]);
      s.planTime(t, at(3, 9), 30, step: t.steps[0]);
      expect(weekTray(s.data, monday, now: now).single.title, 'Report');
      expect([for (final i in weekTraySteps(s.data, t, now: now)) i.title], ['Check']);
      s.planTime(t, at(3, 10), 30, step: t.steps[1]);
      expect(weekTray(s.data, monday, now: now), isEmpty);
    });

    test('a long task takes the free time where it is dropped, and the rest stays to plan', () {
      final s = fresh();
      final t = s.addTask('Forecast')..estimate = 300;
      s.planTime(s.addTask('Call'), at(3, 12), 60);
      final day = layoutDay(s.data, at(3, 0));
      final drop = weekDrop(s.data, day, at(3, 9), 300);
      expect((drop.minutes, drop.of, drop.into), (180, 300, null));
      s.planTime(t, drop.start, drop.minutes, part: true);

      final left = weekTray(s.data, monday, now: now).single;
      expect((left.title, left.minutes, left.more), ('Forecast', 120, true));
      // The end of it fits whole.
      final last = weekDrop(s.data, layoutDay(s.data, at(4, 0)), at(4, 9), left.minutes);
      expect((last.minutes, last.of), (120, null));
      s.planTime(t, last.start, last.minutes);
      expect(weekTray(s.data, monday, now: now), isEmpty);
    });

    test('something short is dropped whole and says what it runs into', () {
      final s = fresh();
      s.planTime(s.addTask('Call'), at(3, 10), 60);
      final day = layoutDay(s.data, at(3, 0));
      final drop = weekDrop(s.data, day, at(3, 9), 90);
      expect((drop.minutes, drop.of, drop.into), (90, null, 'Call'));
      expect(weekDrop(s.data, day, at(3, 9), 60).into, isNull);
      // Moving the call itself is not in its own way.
      final call = day.blocks.single;
      expect(weekDrop(s.data, day, at(3, 10, 15), 60, moving: call.slot).into, isNull);
      // Never split with that off in Settings.
      s.data.planSplit = false;
      expect(weekDrop(s.data, day, at(3, 8), 300).minutes, 300);
    });

    test('clearing takes what is still to come, not what is ticked, over or a meeting', () {
      final s = fresh();
      TimeSlot plan(String title, DateTime start) => s.planTime(s.addTask(title), start, 30);
      plan('Over', at(1, 9));
      plan('Ticked', at(3, 9)).doneAt = now;
      plan('Meeting', at(3, 10)).meetingId = 'work:1';
      plan('Next week', at(8, 9));
      final gone = [plan('Later today', at(2, 15)), plan('Friday', at(4, 9))];
      expect([for (final (_, sl) in clearableIn(s.data, monday, now: now)) sl], gone);
    });

    test('Plan my week starts today and leaves days off alone unless asked', () {
      expect(daysToPlan(monday, daysOff: false, now: now), [at(2, 0), at(3, 0), at(4, 0)]);
      expect(daysToPlan(monday, daysOff: true, now: now).last, at(6, 0));
      expect(daysToPlan(DateTime(2026, 6, 1), daysOff: true, now: now), isEmpty);
    });

    test('says which days are full', () {
      final days = [for (var i = 0; i < 7; i++) at(i, 0)];
      expect(fullDays(days, [.5, .5, .95, 0, 0, 0, 0]), 'Wednesday is nearly full.');
      expect(fullDays(days, [1.2, .5, .95, .92, 0, 0, 0]), 'Monday is too full, Wednesday and Thursday are nearly full.');
      expect(fullDays(days, [.5, .5, .5, 0, 0, 0, 0]), isNull);
    });

    test('a task with a time on another day is not planned again by its steps', () {
      final s = fresh();
      final t = s.addTask('Slides')..steps.add(TaskStep.create('Collect'));
      s.planTime(t, at(4, 9), 60);
      expect(planDay(s.data, at(3, 0), now: now), isEmpty);
    });

    test('times planned by Plan my week win over the older copy on another device', () {
      final s = fresh();
      final t = s.addTask('Report');
      t.updatedAt = DateTime.utc(2026, 6, 1);
      final other = AppData.fromJson(s.data.toJson());
      s.planPicks(planDay(s.data, at(3, 0), now: now));
      expect(mergeData(other, s.data).active.single.slots, hasLength(1));
      s.takePlanned([(t, t.slots.single)]);
      expect(t.slots, isEmpty);
    });

    test('moving to another day pushes what comes after it there', () {
      final s = fresh();
      s.planTime(s.addTask('Moved'), at(2, 15), 60);
      final sl = s.planTime(s.addTask('There'), at(3, 9, 30), 30);
      final b = layoutDay(s.data, at(2, 0)).blocks.single;
      final moves = pushAfter(s.data, b, at(3, 9), 60);
      expect(moves.single.slot, sl);
      expect(moves.single.to, at(3, 10));
    });
  });

  group('the screen', () {
    final windows = TargetPlatformVariant.only(TargetPlatform.windows);
    // Next week, so nothing in it is over whenever this runs.
    final monday = addDays(mondayOf(DateTime.now()), 7);
    DateTime at(int day, int hour, [int minute = 0]) => addDays(monday, day).add(Duration(hours: hour, minutes: minute));

    Future<void> start(WidgetTester tester, AppStore s) async {
      s.data.dayPlan.gap = 0;
      s.data.ganttPush = GanttPush.always;
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(TaskApp(store: s));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit8);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Week after'));
      await tester.pumpAndSettle();
    }

    Finder inWeek(String text) => find.descendant(of: find.byType(WeekPlanPage), matching: find.text(text));
    double hourAt(WidgetTester tester, int hour) => tester.getCenter(find.text('${'$hour'.padLeft(2, '0')}:00')).dy;
    double dayAt(WidgetTester tester, int day) =>
        tester.getCenter(find.text(['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][day])).dx;

    Future<void> drag(WidgetTester tester, Finder what, Offset to) async {
      final g = await tester.startGesture(tester.getCenter(what), kind: PointerDeviceKind.mouse);
      await g.moveBy(const Offset(4, 0));
      await tester.pump();
      await g.moveTo(to);
      await tester.pump();
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
    }

    testWidgets('drag a task onto a day, move it to another one, and take it off again', (tester) async {
      final s = AppStore();
      final t = s.addTask('Order seeds')..estimate = 60;
      await start(tester, s);
      expect(inWeek('1 task'), findsOneWidget);
      final card = tester.getRect(inWeek('Order seeds'));
      // The top of the card is where it starts.
      final held = card.center.dy - (card.top - 7);
      await drag(tester, inWeek('Order seeds'), Offset(dayAt(tester, 2), hourAt(tester, 10) + held));
      expect(t.slots.single.start, at(2, 10));
      expect(t.slots.single.minutes, 60);
      expect(inWeek('Every open task has a time.'), findsOneWidget);

      final block = tester.getCenter(inWeek('Order seeds'));
      await drag(tester, inWeek('Order seeds'),
          Offset(dayAt(tester, 4), block.dy + hourAt(tester, 12) - hourAt(tester, 10)));
      expect(t.slots.single.start, at(4, 12));
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(t.slots.single.start, at(2, 10));

      await drag(tester, inWeek('Order seeds'), tester.getCenter(inWeek('Every open task has a time.')));
      expect(t.slots, isEmpty);
      expect(inWeek('1 task'), findsOneWidget);
      // Ctrl Z puts it back.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(t.slots.single.start, at(2, 10));
    }, variant: windows);

    testWidgets('drag the bottom edge to make it longer, pushing what comes after', (tester) async {
      final s = AppStore();
      final a = s.addTask('Order seeds'), b = s.addTask('Call the bank');
      s.planTime(a, at(1, 9), 60);
      s.planTime(b, at(1, 10), 30);
      await start(tester, s);
      final hour = hourAt(tester, 11) - hourAt(tester, 10);
      await tester.dragFrom(Offset(dayAt(tester, 1), hourAt(tester, 10) - 5), Offset(0, hour), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(a.slots.single.minutes, 120);
      expect(b.slots.single.start, at(1, 11));
    }, variant: windows);

    testWidgets('a past day takes nothing', (tester) async {
      final s = AppStore();
      final t = s.addTask('Order seeds');
      await start(tester, s);
      await tester.tap(find.byTooltip('Week before'));
      await tester.tap(find.byTooltip('Week before'));
      await tester.pumpAndSettle();
      await drag(tester, inWeek('Order seeds'), Offset(dayAt(tester, 6), hourAt(tester, 10)));
      expect(t.slots, isEmpty);
      expect(tester.widget<FilledButton>(find.ancestor(of: find.text('Plan my week'), matching: find.byWidgetPredicate((w) => w is FilledButton))).onPressed, isNull);
    }, variant: windows);

    testWidgets('Plan my week suggests times, which go again unless kept', (tester) async {
      final s = AppStore();
      final long = s.addTask('Forecast')..estimate = 20 * 60;
      s.addTask('Order seeds');
      await start(tester, s);
      await tester.tap(find.text('Plan my week'));
      await tester.pumpAndSettle();
      expect(find.textContaining('planned over'), findsOneWidget);
      // Split over the days, none of them at the weekend.
      expect({for (final x in long.slots) x.start.weekday}.length, greaterThan(1));
      expect(long.slots.every((x) => x.start.weekday <= DateTime.friday), isTrue);
      expect(long.slots.fold(0, (a, x) => a + x.minutes), 20 * 60);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(long.slots, isEmpty);

      await tester.tap(find.text('Plan my week'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(long.slots, isNotEmpty);
      // Clear the plan takes them away, with Undo.
      await tester.tap(find.text('Clear the plan'));
      await tester.pumpAndSettle();
      expect(long.slots, isEmpty);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(long.slots, isNotEmpty);

      // Not kept when the view is left.
      await tester.tap(find.text('Clear the plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plan my week'));
      await tester.pumpAndSettle();
      expect(long.slots, isNotEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(long.slots, isEmpty);
    }, variant: windows);

    testWidgets('categories, search and steps in the list', (tester) async {
      final s = AppStore();
      final garden = s.addCategory('Garden');
      s.addTask('Order seeds', categoryId: garden.id);
      s.addTask('Report').steps.addAll([TaskStep.create('Draft it'), TaskStep.create('Check it')]);
      for (var i = 0; i < 12; i++) {
        s.addTask('Task $i');
      }
      await start(tester, s);
      await tester.tap(find.descendant(of: find.byType(WeekPlanPage), matching: find.widgetWithText(ChoiceChip, 'Garden')));
      await tester.pumpAndSettle();
      expect(inWeek('1 task'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
      await tester.enterText(find.widgetWithText(TextField, 'Find a task'), 'draft');
      await tester.pumpAndSettle();
      // Found by a step, which then shows.
      expect(inWeek('Report'), findsOneWidget);
      expect(inWeek('Draft it'), findsOneWidget);
      expect(inWeek('Task 1'), findsNothing);
    }, variant: windows);

    testWidgets('meetings show, a day opens on the Day plan, and a right-click has the rest', (tester) async {
      final s = AppStore();
      final t = s.addTask('Order seeds');
      s.planTime(t, at(1, 9), 60);
      s.data.workMeetings = [WorkMeeting(title: 'Stand-up', start: at(2, 9), end: at(2, 10))];
      await start(tester, s);
      expect(inWeek('Stand-up'), findsOneWidget);
      expect(inWeek('2 h filled.'), findsOneWidget);
      await tester.tap(inWeek('Order seeds'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(inWeek('2 h filled.'));
      await tester.pumpAndSettle();
      expect(find.text('Take this time off the plan'), findsNothing);
      await tester.tap(inWeek('Order seeds'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take this time off the plan'));
      await tester.pumpAndSettle();
      expect(t.slots, isEmpty);

      await tester.tap(inWeek('Order seeds'));
      await tester.pumpAndSettle();
      expect(find.byType(TaskPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tue'));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarPage), findsOneWidget);
      expect(tester.widget<CalendarPage>(find.byType(CalendarPage)).initialDay, at(1, 0));
    }, variant: windows);
  });
}
