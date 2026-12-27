import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/screens/calendar_page.dart';
import 'package:task_blocks/store.dart';

void main() {
  // Item 127: several months on a wide screen, with task names in the days.
  final day = DateTime(2030, 1, 15, 9);

  Future<void> open(WidgetTester tester, AppStore s, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: CalendarPage(store: s, initialDay: day, mode: 'month')));
    await tester.pumpAndSettle();
  }

  testWidgets('a big window fits two months and shows task names', (tester) async {
    final s = AppStore();
    s.addTask('Supplier report').dueAt = DateTime(2030, 2, 6, 17);
    await open(tester, s, const Size(1500, 950));
    expect(find.text('January – February 2030'), findsOneWidget);
    expect(find.text('February 2030'), findsOneWidget);
    expect(find.text('Supplier report'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the month count can be set, and is kept', (tester) async {
    final s = AppStore();
    await open(tester, s, const Size(1500, 1400));
    await tester.tap(find.text('3 months'));
    await tester.pumpAndSettle();
    expect(s.calendarMonths, 3);
    expect(find.text('January – March 2030'), findsOneWidget);
    await tester.tap(find.text('1 month'));
    await tester.pumpAndSettle();
    expect(find.text('January 2030'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a day in the second month keeps the months where they are', (tester) async {
    final s = AppStore();
    await open(tester, s, const Size(1500, 950));
    await tester.tap(find.text('20').last);
    await tester.pumpAndSettle();
    expect(find.text('January – February 2030'), findsOneWidget);
    expect(find.text('Wednesday 20 February'), findsOneWidget);
  });

  testWidgets('too many to fit scroll instead of squashing', (tester) async {
    final s = AppStore()..setCalendarMonths(3);
    await open(tester, s, const Size(1200, 700));
    expect(find.byType(SingleChildScrollView), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone keeps one small month with dots', (tester) async {
    final s = AppStore();
    s.addTask('Bins').dueAt = day;
    await open(tester, s, const Size(400, 800));
    expect(find.text('January 2030'), findsOneWidget);
    // Only in the day's list, not in the grid.
    expect(find.text('Bins'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
