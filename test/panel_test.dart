import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/main.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/side_panel.dart';
import 'package:task_blocks/store.dart';

/// [by] from now, but never past midnight, so a run late in the evening still has the task
/// under Today instead of Tomorrow.
DateTime laterToday(Duration by) {
  final now = DateTime.now();
  final later = now.add(by);
  final midnight = DateTime(now.year, now.month, now.day + 1);
  return later.isBefore(midnight) ? later : now.add(midnight.difference(now) ~/ 2);
}

void main() {
  void wide(WidgetTester tester) {
    tester.view.physicalSize = const Size(900 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  test('the agenda groups overdue, today, tomorrow and the week, with dated steps', () {
    final now = DateTime(2026, 11, 3, 12);
    final s = AppStore();
    s.addTask('Late', due: DateTime(2026, 11, 1, 9));
    s.addTask('Lunch', due: DateTime(2026, 11, 3, 13));
    final t = s.addTask('Move house', due: DateTime(2026, 11, 20));
    s.setStepDue(t, s.addStep(t, 'Book the van'), DateTime(2026, 11, 4, 9));
    s.addTask('Far off', due: DateTime(2026, 12, 1));
    s.addTask('Snoozed', due: DateTime(2026, 11, 5))
      .snoozedUntil = DateTime(2026, 11, 10);
    final g = agendaGroups(s.data, now);
    expect([for (final (n, _) in g) n], ['Overdue', 'Today', 'Tomorrow']);
    expect(g[0].$2.single.task.title, 'Late');
    expect(g[1].$2.single.task.title, 'Lunch');
    expect(g[2].$2.single.step!.title, 'Book the van');
  });

  test('panel choices are saved on the device and with the device backup', () {
    final s = AppStore()
      ..panelStart = PanelView.board
      ..panelRemember = true
      ..unfoldOpens = UnfoldOpens.matrix;
    s.panelHidden.add(PanelView.events);
    s.showPanel(PanelView.calendar);
    final j = s.deviceSettingsBackup();
    expect(j['panelStart'], 'board');
    expect(j['panelLast'], 'calendar');
    expect(j['panelHidden'], ['events']);
    expect(j['unfoldOpens'], 'matrix');
    expect(s.shownPanelViews, isNot(contains(PanelView.events)));
    s.panelHidden.addAll(PanelView.values);
    expect(s.shownPanelViews, [PanelView.agenda]);
  });

  testWidgets('the panel starts on Agenda and the chips switch views; the matrix gets half the screen',
      (tester) async {
    wide(tester);
    final s = AppStore();
    s.addTask('Fix the leak', due: laterToday(const Duration(hours: 1)), box: MatrixBox.doNow);
    await tester.pumpWidget(TaskApp(store: s));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(SidePanel), matching: find.text('Today')), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Board'));
    await tester.pumpAndSettle();
    expect(find.text('Open the whole board'), findsOneWidget);
    expect(s.panelView, PanelView.board);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Matrix'));
    await tester.pumpAndSettle();
    final panel = tester.getRect(find.byType(SidePanel));
    expect(panel.width, closeTo(442, 2)); // half, less half the 16 px divider

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Statistics'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Statistics'));
    await tester.pumpAndSettle();
    expect(find.text('This week'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('All statistics'), 300,
        scrollable: find.descendant(of: find.byType(PanelStats), matching: find.byType(Scrollable)).first);
    expect(find.text('All statistics'), findsOneWidget);
  });

  testWidgets('dragging the divider widens the panel and is remembered; double-tap resets', (tester) async {
    wide(tester);
    final s = AppStore();
    await tester.pumpWidget(TaskApp(store: s));
    await tester.pumpAndSettle();
    final before = tester.getRect(find.byType(SidePanel)).width;
    final grip = tester.getCenter(find.bySemanticsLabel(RegExp('^Drag to resize')));
    await tester.dragFrom(grip, const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(SidePanel)).width, greaterThan(before + 150));
    expect(s.panelFraction, closeTo(0.6, 0.03));
    // Most of the way right, but not shut: the smallest size.
    await tester.dragFrom(tester.getCenter(find.bySemanticsLabel(RegExp('^Drag to resize'))), const Offset(380, 0));
    await tester.pumpAndSettle();
    expect(s.panelFraction, AppStore.panelMinFraction);
    expect(s.panelClosed, isFalse);
    // 1.12.4: all the way to the edge shuts it; the handle on the edge opens it again.
    await tester.dragFrom(tester.getCenter(find.bySemanticsLabel(RegExp('^Drag to resize'))), const Offset(900, 0));
    await tester.pumpAndSettle();
    expect(s.panelClosed, isTrue);
    expect(find.byType(SidePanel), findsNothing);
    await tester.tap(find.bySemanticsLabel('Open the side panel'));
    await tester.pumpAndSettle();
    expect(s.panelClosed, isFalse);
    expect(find.byType(SidePanel), findsOneWidget);
    await tester.dragFrom(tester.getCenter(find.bySemanticsLabel(RegExp('^Drag to resize'))), const Offset(900, 0));
    await tester.pumpAndSettle();
    await tester.dragFrom(tester.getCenter(find.bySemanticsLabel('Open the side panel')), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(s.panelClosed, isFalse);
    expect(s.panelFraction, closeTo(0.55, 0.05));
    s.setPanelFraction(null);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(SidePanel)).width, closeTo(before, 1));
  });

  testWidgets('opening a task from the agenda comes back to it', (tester) async {
    wide(tester);
    final s = AppStore();
    s.addTask('Ring the vet', due: laterToday(const Duration(hours: 2)));
    await tester.pumpWidget(TaskApp(store: s));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(SidePanel), matching: find.text('Ring the vet')));
    await tester.pumpAndSettle();
    expect(find.byType(SidePanel), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(SidePanel), matching: find.text('Today')), findsOneWidget);
  });

  testWidgets('settings page changes the start view and the chips', (tester) async {
    final s = AppStore();
    tester.view.physicalSize = const Size(500 * 3, 2000 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: PanelSettingsPage(store: s)));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Archive'));
    await tester.pump();
    expect(s.panelHidden, contains(PanelView.archive));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'By source'));
    await tester.pump();
    expect(s.panelStats, contains(PanelStat.source));
  });

  testWidgets('item 122: the wide statistics panel shows the fuller dashboard in two columns', (tester) async {
    tester.view.physicalSize = const Size(820 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = AppStore();
    final old = s.addTask('Old one', due: DateTime.now().subtract(const Duration(days: 1)));
    s.addTask('Soon', due: DateTime.now().add(const Duration(days: 2)));
    s.complete(s.addTask('Done one'));
    Task? opened;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PanelStats(store: s, onOpen: (t) => opened = t))));
    for (final title in ['Done today', 'Overdue', 'On time', 'Added vs done, last 14 days', 'Done per week', 'Open tasks',
      'By category this week', 'Due in the next 7 days', 'Early or late', 'Oldest open tasks']) {
      expect(find.text(title), findsWidgets, reason: title);
    }
    // Two columns: the first two cards sit side by side.
    final a = tester.getTopLeft(find.text('Added vs done, last 14 days'));
    final b = tester.getTopLeft(find.text('Done per week'));
    expect(a.dy, b.dy);
    expect(b.dx, greaterThan(a.dx + 300));
    await tester.tap(find.text('Old one').last);
    expect(opened, old);
  });

  test('item 122: older saved panel picks get the new statistics cards once', () async {
    final s = AppStore();
    await s.restoreDeviceSettings(DeviceBackup('pc', DateTime.now(), {'panelStats': ['week', 'source']}));
    expect(s.panelStats, containsAll([PanelStat.week, PanelStat.source, ...PanelStat.addedInV2]));
    expect(s.panelStats, isNot(contains(PanelStat.category)));
    await s.restoreDeviceSettings(DeviceBackup('pc', DateTime.now(), {'panelStats': ['week'], 'panelStatsV': 2}));
    expect(s.panelStats, {PanelStat.week});
  });
}
