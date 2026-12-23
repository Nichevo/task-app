import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/daily_helpers.dart';
import 'package:task_blocks/gantt.dart';
import 'package:task_blocks/holidays.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/calendar_page.dart';
import 'package:task_blocks/screens/day_plan_page.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/week_widgets.dart';
import 'package:task_blocks/weekly_review.dart';

/// Item 118: public holidays.
void main() {
  AppStore store({HolidayUse nz = HolidayUse.skip, HolidayUse cn = HolidayUse.off}) {
    final s = AppStore();
    s.data
      ..nzHolidayUse = nz
      ..cnHolidayUse = cn;
    return s;
  }

  tearDown(() => AppData().useHolidays());

  group('dates', () {
    test('New Zealand, with days that move off a weekend', () {
      // Checked against date.nager.at.
      final y27 = nzHolidays(2027, 'auckland');
      expect(y27.keys.toSet(), {
        101, 102, 104, 201, 206, 208, 326, 329, 425, 426, 607, 625, 1025, 1225, 1226, 1227, 1228, //
      });
      expect(y27[625], 'Matariki');
      expect(y27[1228], 'Boxing Day (day off)');
      expect(nzHolidays(2026)[1228], 'Boxing Day (day off)');
      expect(nzHolidays(2026).containsKey(126), isFalse, reason: 'no region picked');
      // New Year's Day and Christmas on a Sunday move past the holiday on the Monday.
      expect(nzHolidays(2023)[103], 'New Year\'s Day (day off)');
      expect(nzHolidays(2022)[1227], 'Christmas Day (day off)');
    });

    test('anniversary days', () {
      for (final (region, y26, y27, y28) in [
        ('auckland', 126, 201, 131),
        ('wellington', 119, 125, 124),
        ('nelson', 202, 201, 131),
        ('taranaki', 309, 308, 313),
        ('hawkesbay', 1023, 1022, 1020),
        ('marlborough', 1102, 1101, 1030),
        ('canterbury', 1113, 1112, 1117),
        ('southcanterbury', 928, 927, 925),
        ('otago', 323, 322, 320),
        ('southland', 407, 330, 418),
        ('westland', 1130, 1129, 1204),
        ('chatham', 1130, 1129, 1127),
      ]) {
        for (final (y, md) in [(2026, y26), (2027, y27), (2028, y28)]) {
          expect(nzHolidays(y, region)[md], contains('Anniversary'), reason: '$region $y');
        }
      }
    });

    test('China: as announced, then expected', () {
      final y27 = cnHolidays(2027);
      expect(y27[205], 'Spring Festival');
      expect(y27[213], 'Spring Festival');
      expect(y27.containsKey(214), isFalse, reason: 'a make-up working day');
      expect(y27.values.where((n) => n == 'National Day'), hasLength(7));
      expect(cnHolidays(2028)[125], 'Spring Festival (expected)');
      expect(cnHolidays(2028)[529], 'Dragon Boat Festival (expected)', reason: 'the Monday after');
      expect(cnHolidays(2028)[404], 'Qingming Festival (expected)');
    });
  });

  test('settings: New Zealand counts, China only when asked', () {
    HolidayPrefs.nzDefault = HolidayUse.skip;
    addTearDown(() => HolidayPrefs.nzDefault = HolidayUse.off);
    final s = AppStore();
    final christmas = DateTime(2026, 12, 25), spring = DateTime(2027, 2, 9);
    expect((Holidays.isOff(christmas), Holidays.nameOf(christmas)), (true, 'Christmas Day'));
    expect((Holidays.isOff(spring), Holidays.nameOf(spring)), (false, null));
    s.data.cnHolidayUse = HolidayUse.show;
    expect((Holidays.isOff(spring), Holidays.nameOf(spring)), (false, 'China: Spring Festival'));
    s.data.cnHolidayUse = HolidayUse.skip;
    expect(Holidays.isOff(spring), isTrue);
    expect(Holidays.nameOf(DateTime(2027, 1, 1)), 'New Year\'s Day · China: New Year');
    // The settings go with the data.
    s.data = AppData.fromJson(s.data.toJson());
    expect(Holidays.isOff(spring), isTrue);
    s.data = AppData();
    expect(Holidays.isOff(spring), isFalse);
  });

  test('the Gantt chart works around them, unless weekends count', () {
    final s = store();
    final t = s.addTask('Report')
      ..gantt = true
      ..startAt = DateTime(2026, 12, 24)
      ..takesDays = 3;
    // Thursday 24, then Christmas, the weekend and Boxing Day's Monday.
    expect(barFor(t, s.data)!.end, DateTime(2026, 12, 30));
    expect(workDays(DateTime(2026, 12, 24), DateTime(2026, 12, 30), weekends: false), 3);
    expect(workStart(DateTime(2026, 12, 29), 2, weekends: false), DateTime(2026, 12, 24));
    t.countWeekends = true;
    expect(barFor(t, s.data)!.end, DateTime(2026, 12, 26));
    t.countWeekends = null;
    s.data.nzHolidayUse = HolidayUse.show;
    expect(barFor(t, s.data)!.end, DateTime(2026, 12, 28));
  });

  group('repeats that skip weekends', () {
    test('move past a holiday and go back to their day', () {
      store();
      const weekly = Repeat(unit: RepeatUnit.week, skipWeekends: true);
      // Mondays; 28 December is a day off.
      final (a, r1) = weekly.next(due: DateTime(2026, 12, 21, 9), completedAt: DateTime(2026, 12, 21, 10));
      expect(a, DateTime(2026, 12, 29, 9));
      final kept = Repeat.fromJson(r1.toJson());
      final (b, r2) = kept.next(due: a, completedAt: DateTime(2026, 12, 29, 10));
      // Monday 4 January is off too (2 January was a Saturday).
      expect(b, DateTime(2027, 1, 5, 9));
      expect(r2.next(due: b, completedAt: b).$1, DateTime(2027, 1, 11, 9));
    });

    test('every fortnight on a Friday keeps its rhythm', () {
      store();
      const r = Repeat(unit: RepeatUnit.week, every: 2, weekdays: {DateTime.friday}, skipWeekends: true);
      final (a, r1) = r.next(due: DateTime(2026, 12, 11, 9), completedAt: DateTime(2026, 12, 11, 10));
      expect(a, DateTime(2026, 12, 29, 9));
      expect(r1.next(due: a, completedAt: a).$1, DateTime(2027, 1, 8, 9));
    });

    test('monthly, and the last working day', () {
      store();
      const monthly = Repeat(unit: RepeatUnit.month, skipWeekends: true);
      final (a, r1) = monthly.next(due: DateTime(2026, 11, 25, 9), completedAt: DateTime(2026, 11, 25, 9));
      expect(a, DateTime(2026, 12, 29, 9));
      expect(r1.next(due: a, completedAt: a).$1, DateTime(2027, 1, 25, 9));
      const last = Repeat(unit: RepeatUnit.month, lastWorkday: true);
      // January 2028 ends on Auckland's anniversary day, a Monday.
      expect(last.next(due: DateTime(2027, 12, 31, 9), completedAt: DateTime(2027, 12, 31, 9)).$1, DateTime(2028, 1, 28, 9));
    });

    test('a repeat that does not skip weekends stays on the day', () {
      store();
      const r = Repeat(unit: RepeatUnit.year);
      expect(r.next(due: DateTime(2025, 12, 25, 9), completedAt: DateTime(2025, 12, 25, 9)).$1, DateTime(2026, 12, 25, 9));
      expect(const Repeat(unit: RepeatUnit.week, skipWeekends: true).describe(), contains('holidays moved on'));
    });
  });

  test('the weekly review plans the first working day', () {
    final s = store();
    final fri = DateTime(2026, 12, 26, 10);
    expect(nextWorkday(DateTime(2026, 12, 24, 10)), DateTime(2026, 12, 29));
    expect(nextPlanDay(fri), DateTime(2026, 12, 29));
    expect(nextWeek(s.data, fri).map((d) => d.day.day), [29, 30, 31]);
  });

  test('the morning brief stays away on a holiday, unless it comes on weekends too', () {
    final s = store(cn: HolidayUse.show);
    final christmas = DateTime(2026, 12, 25);
    const week = DailyAt(at: 450, days: DailyAt.weekdays, follow: false);
    expect(dailyTime(s.data, week, christmas), isNull);
    expect(dailyTime(s.data, week, DateTime(2026, 12, 24)), isNotNull);
    expect(dailyTime(s.data, const DailyAt(at: 450, days: {1, 2, 3, 4, 5, 6, 7}, follow: false), christmas), isNotNull);
    expect(briefText(s.data, DateTime(2027, 2, 9, 7)).$2, startsWith('China: Spring Festival today.'));
  });

  test('the week widgets show them', () {
    final s = store();
    final items = (weekWidgetData(s.data, DateTime(2026, 12, 23, 9))['items'] as List).cast<Map<String, dynamic>>();
    expect(items.first, {'day': '2026-12-25', 'id': 'holiday', 'title': 'Christmas Day', 'kind': 'meet', 'min': 0});
  });

  testWidgets('the calendar and the Day plan show the name; planning a day off asks first', (tester) async {
    final s = store();
    // The next Christmas, so the day hasn't passed.
    final now = DateTime.now();
    final day = DateTime(now.month == 12 && now.day > 25 ? now.year + 1 : now.year, 12, 25);
    s.addTask('Write report').estimate = 60;
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: CalendarPage(store: s, initialDay: day, mode: 'month')));
    await tester.pumpAndSettle();
    expect(find.text('Christmas Day'), findsOneWidget);
    expect(tester.takeException(), isNull);

    if (DateUtils.isSameDay(day, now)) return;
    await tester.pumpWidget(MaterialApp(home: DayPlanPage(store: s, initialDay: day, events: const [])));
    await tester.pumpAndSettle();
    expect(find.text('Christmas Day'), findsOneWidget);
    await tester.tap(find.byTooltip('Plan my day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(s.data.active.single.slots, isEmpty);
    await tester.tap(find.byTooltip('Plan my day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(s.data.active.single.slots, hasLength(1));
  });
}
