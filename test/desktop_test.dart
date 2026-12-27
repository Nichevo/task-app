import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/desktop.dart';
import 'package:task_blocks/task_list.dart';
import 'package:task_blocks/main.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/kanban_page.dart';
import 'package:task_blocks/screens/side_panel.dart';
import 'package:task_blocks/screens/stats_page.dart';
import 'package:task_blocks/screens/task_page.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/task_actions.dart';
import 'package:task_blocks/widgets/command_box.dart';
import 'package:task_blocks/widgets/desk_sidebar.dart';
import 'package:task_blocks/widgets/task_block.dart';
import 'package:task_blocks/widgets/task_menu.dart';

/// Item 124: the sidebar, three columns, the command box, the right-click menu and the keyboard.
void main() {
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  AppStore sample() {
    final s = AppStore();
    s.data
      ..groupByCategory = false
      ..sort = ListSort.manual;
    final home = s.addCategory('Garden');
    s.addTask('Order seeds', categoryId: home.id);
    s.addTask('Fix the gate', categoryId: home.id);
    s.addTask('Write the report', due: DateTime.now().subtract(const Duration(days: 1)));
    s.addTask('Call the bank');
    return s;
  }

  Future<AppStore> start(WidgetTester tester, {double width = 1440, AppStore? store}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = store ?? sample();
    await tester.pumpWidget(TaskApp(store: s));
    await tester.pumpAndSettle();
    return s;
  }

  Finder block(String title) => find.byWidgetPredicate((w) => w is TaskBlock && w.task.title == title);
  Finder side(String text) => find.descendant(of: find.byType(DeskSidebar), matching: find.text(text));
  List<String> ringed(WidgetTester tester) =>
      [for (final b in tester.widgetList<TaskBlock>(find.byType(TaskBlock))) if (b.ring) b.task.title];
  List<String> listed(WidgetTester tester) =>
      [for (final b in tester.widgetList<TaskBlock>(find.byType(TaskBlock))) b.task.title];

  Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> rightClick(WidgetTester tester, Finder at) async {
    await tester.tap(at, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  testWidgets('a phone or tablet keeps its layout however wide it is', (tester) async {
    await start(tester);
    expect(find.byType(DeskSidebar), findsNothing);
    expect(find.byType(SidePanel), findsOneWidget);
  });

  testWidgets('three columns: a click opens the task between the list and the side panel', (tester) async {
    await start(tester);
    expect(find.byType(DeskSidebar), findsOneWidget);
    expect(find.text('4 open, 1 overdue'), findsOneWidget);
    await tester.tap(find.text('Fix the gate'));
    await tester.pumpAndSettle();
    final list = tester.getRect(block('Fix the gate'));
    final task = tester.getRect(find.byType(TaskPage));
    final panel = tester.getRect(find.byType(SidePanel));
    expect(list.right, lessThan(task.left));
    expect(task.right, lessThan(panel.left + 1));
    expect(task.width, greaterThan(300));
    expect(ringed(tester), ['Fix the gate']);
    // Closing it gives the list and the panel the room back.
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(TaskPage), findsNothing);
    expect(find.byType(SidePanel), findsOneWidget);
  }, variant: windows);

  testWidgets('the lines between the columns drag, and their places are kept', (tester) async {
    final s = await start(tester);
    await tester.tap(find.text('Fix the gate'));
    await tester.pumpAndSettle();
    final before = tester.getRect(find.byType(TaskPage));
    await tester.dragFrom(Offset(before.left - 8, 450), const Offset(-60, 0), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(TaskPage)).left, lessThan(before.left - 20));
    expect(s.deviceSettingsBackup()['deskListShare'], closeTo(s.deskListShare!, 0.0001));
    // All the way right hides the side panel; the handle on the edge brings it back.
    await tester.dragFrom(Offset(before.right + 8, 450), const Offset(400, 0), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(s.panelClosed, isTrue);
    expect(find.byType(SidePanel), findsNothing);
    expect(find.byType(TaskPage), findsOneWidget);
    await tester.tapAt(const Offset(1432, 450));
    await tester.pumpAndSettle();
    expect(find.byType(SidePanel), findsOneWidget);
  }, variant: windows);

  testWidgets('a narrower window shows the open task in place of the panel, and the menu in place of the sidebar',
      (tester) async {
    await start(tester, width: 860);
    expect(find.byType(DeskSidebar), findsNothing);
    await tester.tap(find.text('Fix the gate'));
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(TaskPage), findsOneWidget);
    expect(find.byType(SidePanel), findsNothing);
    await ctrl(tester, LogicalKeyboardKey.keyB);
    expect(find.byType(Drawer), findsOneWidget);
  }, variant: windows);

  testWidgets('the sidebar opens the views beside it, and Ctrl with a number does the same', (tester) async {
    final s = await start(tester);
    await tester.tap(side('Board'));
    await tester.pumpAndSettle();
    expect(find.byType(KanbanPage), findsOneWidget);
    expect(find.byType(DeskSidebar), findsOneWidget);
    expect(tester.getRect(find.byType(KanbanPage)).left, DeskSidebar.width + 1);
    expect(s.deskView, 'board');

    await ctrl(tester, LogicalKeyboardKey.digit9);
    expect(find.byType(StatsPage), findsOneWidget);
    expect(find.byType(KanbanPage), findsNothing);

    await ctrl(tester, LogicalKeyboardKey.digit1);
    expect(find.byType(StatsPage), findsNothing);
    expect(s.deskView, 'tasks');

    await ctrl(tester, LogicalKeyboardKey.keyB);
    expect(find.byType(DeskSidebar), findsNothing);
    expect(s.sidebarHidden, isTrue);
    await tester.tap(find.byTooltip('Show the sidebar (Ctrl B)'));
    await tester.pumpAndSettle();
    expect(find.byType(DeskSidebar), findsOneWidget);
  }, variant: windows);

  testWidgets('a category in the sidebar narrows the list, and new tasks go in it', (tester) async {
    final s = await start(tester);
    await tester.tap(side('Garden'));
    await tester.pumpAndSettle();
    expect(listed(tester), ['Order seeds', 'Fix the gate']);
    expect(find.text('2 open'), findsOneWidget);
    await ctrl(tester, LogicalKeyboardKey.keyN);
    await tester.enterText(find.byWidgetPredicate((w) => w is TextField && w.controller?.text == '' && w.maxLines == 3).first,
        'Prune the roses');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(s.data.active.last.title, 'Prune the roses');
    expect(s.data.category(s.data.active.last.categoryId)!.name, 'Garden');
    await tester.tap(side('Tasks'));
    await tester.pumpAndSettle();
    expect(listed(tester), hasLength(5));
  }, variant: windows);

  testWidgets('the keyboard moves, opens, ticks off, stars, deletes and undoes', (tester) async {
    final s = await start(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(ringed(tester), ['Order seeds']);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.keyS);
    expect(s.data.active[1].starred, isTrue);
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(s.data.active[1].starred, isFalse);

    await press(tester, LogicalKeyboardKey.enter);
    expect(tester.widget<TaskPage>(find.byType(TaskPage)).task.title, 'Fix the gate');
    // The open task goes along with the arrows, and the next one opens when it is ticked off.
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(tester.widget<TaskPage>(find.byType(TaskPage)).task.title, 'Order seeds');
    await press(tester, LogicalKeyboardKey.space);
    expect(s.data.archived.single.title, 'Order seeds');
    expect(tester.widget<TaskPage>(find.byType(TaskPage)).task.title, 'Fix the gate');
    expect(ringed(tester), ['Fix the gate']);
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect([for (final t in s.data.active) t.title].first, 'Order seeds');

    await press(tester, LogicalKeyboardKey.delete);
    expect([for (final t in s.data.active) t.title], isNot(contains('Fix the gate')));
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(s.data.active[1].title, 'Fix the gate');
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(find.text('Nothing to undo'), findsOneWidget);
  }, variant: windows);

  testWidgets('keys typed in a text box stay in it', (tester) async {
    final s = await start(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await ctrl(tester, LogicalKeyboardKey.keyN);
    await press(tester, LogicalKeyboardKey.keyS);
    await press(tester, LogicalKeyboardKey.delete);
    await press(tester, LogicalKeyboardKey.space);
    expect(s.data.active, hasLength(4));
    expect(s.data.active.any((t) => t.starred), isFalse);
    // Esc gives the keys back to the list.
    await press(tester, LogicalKeyboardKey.escape);
    await press(tester, LogicalKeyboardKey.keyS);
    expect(s.data.active.first.starred, isTrue);
  }, variant: windows);

  testWidgets('the right-click menu acts on the task under the mouse', (tester) async {
    final s = await start(tester);
    await rightClick(tester, find.text('Call the bank'));
    expect(ringed(tester), ['Call the bank']);
    expect(find.text('Start focus timer'), findsOneWidget);
    await tester.tap(find.text('Due'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In two weeks'));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    expect(s.data.active.last.dueAt, DateTime(now.year, now.month, now.day + 14, 17));
    // The keys still work after the menu has closed.
    await press(tester, LogicalKeyboardKey.keyW);
    expect(s.data.active.last.workedOn(now), isTrue);
    // And while it is open.
    await rightClick(tester, find.text('Order seeds'));
    await press(tester, LogicalKeyboardKey.keyS);
    expect(s.data.active.first.starred, isTrue);
    expect(find.text('Start focus timer'), findsNothing);
  }, variant: windows);

  testWidgets('a click anywhere outside closes the right-click menu', (tester) async {
    await start(tester);
    final menu = find.text('Start focus timer');
    final list = tester.getRect(find.byType(TaskBlock).last);
    for (final Offset outside in [
      // Under the last task, in the sidebar, and on another task.
      list.bottomLeft + const Offset(40, 120),
      tester.getBottomLeft(find.byType(DeskSidebar)) + const Offset(100, -90),
      tester.getCenter(block('Order seeds')),
    ]) {
      await rightClick(tester, find.text('Call the bank'));
      expect(menu, findsOneWidget);
      await tester.tapAt(outside, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(menu, findsNothing, reason: 'click at $outside');
    }
    // A right-click elsewhere moves it there, also at the same spot.
    await rightClick(tester, block('Fix the gate'));
    await rightClick(tester, block('Order seeds'));
    expect(menu, findsOneWidget);
    expect(ringed(tester), ['Order seeds']);
    await rightClick(tester, block('Order seeds'));
    expect(menu, findsOneWidget);
    // A click in the menu that opens more lines keeps it.
    await tester.tap(find.widgetWithText(MenuMore, 'Due'));
    await tester.pumpAndSettle();
    expect(menu, findsOneWidget);
  }, variant: windows);

  testWidgets('a click on the sidebar closes a menu of the page beside it', (tester) async {
    await start(tester);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Starred'), findsOneWidget);
    await tester.tapAt(tester.getBottomLeft(find.byType(DeskSidebar)) + const Offset(100, -90), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text('Starred'), findsNothing);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(side('Board'));
    await tester.pumpAndSettle();
    expect(find.byType(KanbanPage), findsOneWidget);
    expect(find.text('Starred'), findsNothing);
  }, variant: windows);

  testWidgets('the board has the right-click menu too', (tester) async {
    final s = sample()..addTask('Paint the shed', board: true);
    await start(tester, store: s);
    await tester.tap(side('Board'));
    await tester.pumpAndSettle();
    await rightClick(tester, find.descendant(of: find.byType(KanbanPage), matching: find.text('Paint the shed')));
    await tester.tap(find.text('Star'));
    await tester.pumpAndSettle();
    expect(s.data.active.last.starred, isTrue);
  }, variant: windows);

  testWidgets('the filters that are used less are under More', (tester) async {
    final s = await start(tester);
    expect(find.widgetWithText(ChoiceChip, 'Starred'), findsNothing);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Starred'));
    await tester.pumpAndSettle();
    expect(s.quickFilter, QuickFilter.starred);
    expect(find.widgetWithText(ChoiceChip, 'Starred'), findsOneWidget);
  }, variant: windows);

  testWidgets('several tasks picked with Ctrl and Shift change together, with one undo', (tester) async {
    final s = await start(tester);
    final garden = s.data.categories.last.id;
    await tester.tap(find.text('Order seeds'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.descendant(of: block('Write the report'), matching: find.text('Write the report')));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(ringed(tester), ['Order seeds', 'Fix the gate', 'Write the report']);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.descendant(of: block('Order seeds'), matching: find.text('Order seeds')));
    await tester.tap(find.text('Call the bank'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(ringed(tester), ['Fix the gate', 'Write the report', 'Call the bank']);
    expect(find.text('3 tasks selected'), findsOneWidget);

    await rightClick(tester, find.text('Call the bank'));
    expect(find.text('3 tasks'), findsOneWidget);
    expect(find.text('Start focus timer'), findsNothing);
    await tester.tap(find.widgetWithText(SubmenuButton, 'Category'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Garden'));
    await tester.pumpAndSettle();
    expect(s.data.active.every((t) => t.categoryId == garden), isTrue);
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect([for (final t in s.data.active) t.categoryId], [garden, garden, null, null]);

    await press(tester, LogicalKeyboardKey.space);
    expect([for (final t in s.data.active) t.title], ['Order seeds']);
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect([for (final t in s.data.active) t.title], ['Order seeds', 'Fix the gate', 'Write the report', 'Call the bank']);
  }, variant: windows);

  testWidgets('the command box finds a task, goes to a view and adds a task', (tester) async {
    final s = await start(tester);
    await ctrl(tester, LogicalKeyboardKey.keyK);
    expect(find.byType(CommandBox), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byType(CommandBox), matching: find.byType(TextField)), 'gate');
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(CommandBox), findsNothing);
    expect(tester.widget<TaskPage>(find.byType(TaskPage)).task.title, 'Fix the gate');

    await ctrl(tester, LogicalKeyboardKey.keyK);
    await tester.enterText(find.descendant(of: find.byType(CommandBox), matching: find.byType(TextField)), 'statist');
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(StatsPage), findsOneWidget);

    await ctrl(tester, LogicalKeyboardKey.keyK);
    await tester.enterText(
        find.descendant(of: find.byType(CommandBox), matching: find.byType(TextField)), 'Order more ink tomorrow');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches. Press Enter to add it as a task.'), findsOneWidget);
    await ctrl(tester, LogicalKeyboardKey.enter);
    final now = DateTime.now();
    expect(s.data.active.last.title, 'Order more ink');
    expect(s.data.active.last.dueAt, DateTime(now.year, now.month, now.day + 1, 17));
  }, variant: windows);

  testWidgets('F1 lists the shortcuts and Esc closes them', (tester) async {
    await start(tester);
    await press(tester, LogicalKeyboardKey.f1);
    expect(find.byType(ShortcutsSheet), findsOneWidget);
    expect(find.text('Find or do anything'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(ShortcutsSheet), findsNothing);
  }, variant: windows);

  testWidgets('the view that was open comes back', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = sample()..deskView = 'board';
    await tester.pumpWidget(TaskApp(store: s, ready: Future.value()));
    await tester.pumpAndSettle();
    expect(find.byType(KanbanPage), findsOneWidget);
    expect(find.byType(DeskSidebar), findsOneWidget);
  }, variant: windows);

  test('board stage and matrix box undo back to where they were', () {
    final s = AppStore();
    final a = s.addTask('A', board: true), b = s.addTask('B', box: MatrixBox.decide);
    final acts = TaskActions(s);
    final to = s.data.stages[2];
    final deed = acts.stage([a, b], to)!;
    expect([a.stageId, b.stageId, b.kanban], [to.id, to.id, true]);
    deed.undo();
    expect([a.stageId, a.kanban, b.kanban], [s.data.stages.first.id, true, false]);
    final box = acts.box([a, b], MatrixBox.doNow)!;
    expect(box.said, 'Moved 2 tasks to Do');
    box.undo();
    expect([a.matrixBox, b.matrixBox], [null, 'decide']);
    expect(acts.box([b], MatrixBox.decide), isNull);
  });

  test('the days offered under Due', () {
    // A Tuesday.
    expect([for (final (n, d) in dueChoices(DateTime(2027, 1, 12, 15))) '$n ${d.day}'],
        ['Today 12', 'Tomorrow 13', 'This weekend 16', 'Next Monday 18', 'In two weeks 26']);
    // A Friday: the weekend starts tomorrow.
    expect([for (final (n, _) in dueChoices(DateTime(2027, 1, 15))) n], isNot(contains('This weekend')));
  });

  test('a mode that turns a tool off takes its view out', () {
    expect(DeskView.shown, DeskView.values);
  });

  test('the best match comes first: names before steps before notes', () {
    final s = AppStore();
    s.addTask('Tidy', notes: 'ask about paint');
    final t = s.addTask('Do up the hall');
    s.addStep(t, 'Buy paint');
    s.addTask('Choose the paint');
    s.addTask('Paint the fence');
    expect([for (final (t, st) in findTasks(s.data, 'paint')) st?.title ?? t.title],
        ['Paint the fence', 'Choose the paint', 'Buy paint', 'Tidy']);
  });
}
