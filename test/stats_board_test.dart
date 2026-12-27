import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/estimates.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/stats_board.dart';
import 'package:task_blocks/screens/stats_page.dart';
import 'package:task_blocks/screens/task_page.dart';
import 'package:task_blocks/stats.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/widgets/task_menu.dart';

/// Item 129: the Statistics page on a wide screen.
void main() {
  final now = DateTime(2027, 1, 12, 15);

  DoneRecord done(DateTime at, {String? cat, int took = 60, String? series, int? est, int? act}) => DoneRecord(
      at: at, tookMinutes: took, categoryId: cat, title: 'Done', source: TaskSource.typed, series: series, estMinutes: est, actMinutes: act);

  /// Two categories, w and h. Ticked off: four days in a row up to 5 January, and one today.
  AppData sample() {
    final d = AppData(categories: [TaskCategory(id: 'w', name: 'Work'), TaskCategory(id: 'h', name: 'Home')]);
    d.done.addAll({
      for (var i = 2; i <= 5; i++) 'd$i': done(DateTime(2027, 1, i, 10), cat: i.isEven ? 'w' : 'h', series: 's$i'),
      'today': done(DateTime(2027, 1, 12, 9), cat: 'w', est: 30, act: 60),
      'long ago': done(DateTime(2026, 12, 1, 9), cat: 'h', est: 30, act: 30),
    });
    d.active.addAll([
      Task(id: 'a', title: 'Report', createdAt: DateTime(2026, 12, 20), categoryId: 'w', dueAt: DateTime(2027, 1, 10)),
      Task(id: 'b', title: 'Shed', createdAt: DateTime(2026, 11, 20), categoryId: 'h', dueAt: DateTime(2027, 1, 11)),
      Task(id: 'c', title: 'Loose end', createdAt: DateTime(2027, 1, 11)),
      Task(id: 'x', title: 'Stretch', createdAt: DateTime(2027, 1, 1), categoryId: 'h', habit: true),
    ]);
    return d;
  }

  test('the best streak, and the days before the ones shown', () {
    final s = Stats(sample(), now);
    expect((s.streak, s.bestStreak), (1, 4));
    expect(Stats(AppData(), now).bestStreak, 0);
    // The last 7 days start on the 6th; the four are in the 7 before.
    expect(s.firstDay(7), DateTime(2027, 1, 6));
    expect((s.doneSince(s.firstDay(7)).length, s.doneBefore(7)), (1, 4));
    expect(s.mostOverdue?.title, 'Report');
    expect([for (final t in s.oldest(2)) t.title], ['Shed', 'Report']);
  });

  test('the open tasks are the same number everywhere, without habits', () {
    final s = Stats(sample(), now);
    expect(s.openCount, 3);
    expect(s.addedVsDone(s.firstDay(30)).last.open, 3);
    expect(s.openTrend().last, 3);
  });

  test('for one category, every number is only its own', () {
    final d = sample();
    final w = Stats(d, now, category: 'w'), none = Stats(d, now, category: '');
    expect(w.doneSince(null).length, 3);
    expect((w.openCount, w.overdueCount, w.mostOverdue?.title), (1, 1, 'Report'));
    expect(w.added.length, 4);
    expect(w.bySource(null).fold(0, (n, r) => n + r.done), 3);
    expect(w.repeats(null).length, 2);
    expect((none.openCount, none.doneSince(null).length, none.overdueCount), (1, 0, 0));
    // A task in a deleted category counts as having none.
    d.active.first.categoryId = 'gone';
    expect(Stats(d, now, category: '').openCount, 2);
    expect(estimateStats(d, now, of: w.inCategory).ratio, 2);
    expect(estimateStats(d, now).ratio, 1.5);
  });

  test('skips count for the category of their series', () {
    final d = sample();
    d.skips['k'] = SkipRecord(taskId: 't', series: 's2', at: DateTime(2027, 1, 8));
    int skipped(String? c) => Stats(d, now, category: c).repeats(null).fold(0, (n, r) => n + r.skipped);
    expect((skipped(null), skipped('w'), skipped('h')), (1, 1, 0));
  });

  group('the page', () {
    /// As [sample], but around today.
    AppStore store() {
      final s = AppStore(), today = DateTime.now();
      final work = s.addCategory('Work'), home = s.addCategory('Home');
      s.addTask('Report', categoryId: work.id, due: today.subtract(const Duration(days: 2)));
      s.addTask('Shed', categoryId: home.id);
      for (var i = 0; i < 8; i++) {
        s.data.done['d$i'] = done(today.subtract(Duration(days: i, minutes: 1)),
            cat: i < 6 ? work.id : home.id, series: 's$i', est: 30, act: 45);
      }
      return s;
    }

    Future<AppStore> open(WidgetTester tester, double width, [AppStore? of]) async {
      tester.view.physicalSize = Size(width, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = of ?? store();
      await tester.pumpWidget(MaterialApp(home: StatsPage(store: s)));
      await tester.pumpAndSettle();
      return s;
    }

    Finder card(StatCard c) => find.byKey(ValueKey('stat-${c.name}'));
    Finder line(String label) => find.widgetWithText(MenuLine, label);

    testWidgets('is one column on a phone and cards in columns on a wide screen', (tester) async {
      await open(tester, 500);
      expect(find.byType(StatsBoard), findsNothing);
      expect(find.text('Added vs done'), findsOneWidget);
      for (final width in [900.0, 1200.0, 2300.0]) {
        await open(tester, width);
        expect(tester.takeException(), isNull);
        expect(find.byType(StatsBoard), findsOneWidget);
        final first = tester.getRect(card(StatCard.addedDone)), next = tester.getRect(card(StatCard.open));
        // Two columns wide, with the next one beside it when there are more.
        expect(next.top == first.top, width > 1000, reason: '$width');
        expect(first.width, greaterThan(next.width * 1.9));
        final weeks = tester.getRect(card(StatCard.weeks));
        expect(weeks.top == first.top, width > 2000);
      }
    });

    testWidgets('cards in a row are as high as each other', (tester) async {
      await open(tester, 1200);
      expect(tester.getSize(card(StatCard.open)).height, tester.getSize(card(StatCard.addedDone)).height);
    });

    testWidgets('one category, picked from the menu or on its card', (tester) async {
      await open(tester, 1200);
      expect(find.text('8 done', findRichText: true), findsNothing);
      expect(find.textContaining(', 8 done'), findsOneWidget);
      await tester.tap(find.descendant(of: card(StatCard.category), matching: find.text('Home')));
      await tester.pumpAndSettle();
      expect(find.textContaining(', 2 done'), findsOneWidget);
      expect(card(StatCard.category), findsNothing);
      expect(find.text('nothing late'), findsOneWidget);
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await tester.tap(line('Work'));
      await tester.pumpAndSettle();
      expect(find.textContaining(', 6 done'), findsOneWidget);
    });

    testWidgets('the period changes the tiles and the chart', (tester) async {
      await open(tester, 1200);
      expect(find.text('Added and done each day'), findsOneWidget);
      await tester.tap(find.text('Last 12 months'));
      await tester.pumpAndSettle();
      expect(find.text('Added and done each week'), findsOneWidget);
      expect(find.text('0 in the 12 months before'), findsOneWidget);
    });

    testWidgets('Choose cards takes one out and is kept on this device', (tester) async {
      final s = await open(tester, 1200);
      await tester.tap(find.text('Choose cards'));
      await tester.pumpAndSettle();
      await tester.tap(line('Early or late'));
      await tester.pumpAndSettle();
      expect(card(StatCard.timing), findsNothing);
      // The menu stays open for another one.
      await tester.tap(line('Repeating tasks'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(1190, 890));
      await tester.pumpAndSettle();
      expect(line('Repeating tasks'), findsNothing);
      await tester.tap(find.text('Choose cards'));
      await tester.pumpAndSettle();
      expect(card(StatCard.repeats), findsNothing);
      expect(s.statsHidden, {'timing', 'repeats'});
      final other = AppStore();
      await other.restoreDeviceSettings(DeviceBackup('pc', DateTime.now(), s.deviceSettingsBackup()));
      expect(other.statsHidden, {'timing', 'repeats'});
    });

    testWidgets('long tables open up, and a task opens', (tester) async {
      await open(tester, 1200);
      expect(find.descendant(of: card(StatCard.repeats), matching: find.text('100%')), findsNWidgets(6));
      await tester.tap(find.text('Show all 8'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: card(StatCard.repeats), matching: find.text('100%')), findsNWidgets(8));
      await tester.tap(find.descendant(of: card(StatCard.oldest), matching: find.text('Shed')));
      await tester.pumpAndSettle();
      expect(find.byType(TaskPage), findsOneWidget);
    });

    testWidgets('an empty app shows no broken charts', (tester) async {
      await open(tester, 1200, AppStore());
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('All time'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Choose cards'), findsOneWidget);
    });
  });
}
