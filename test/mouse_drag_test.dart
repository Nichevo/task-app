import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/main.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/day_plan_page.dart';
import 'package:task_blocks/screens/gantt_page.dart';
import 'package:task_blocks/screens/matrix_page.dart';
import 'package:task_blocks/screens/task_page.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/widgets/task_block.dart';

/// Item 132: a mouse drags at once, a finger still holds first.
void main() {
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  final today = DateTime.now();
  DateTime at(int h, [int m = 0]) => DateTime(today.year, today.month, today.day, h, m);
  Finder block(String title) => find.byWidgetPredicate((w) => w is TaskBlock && w.task.title == title);

  Future<void> show(WidgetTester tester, Widget app, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
  }

  /// Presses, goes [by] in small moves at once, and lets go.
  Future<void> drag(WidgetTester tester, Offset from, Offset by, {PointerDeviceKind kind = PointerDeviceKind.mouse}) async {
    final g = await tester.startGesture(from, kind: kind);
    for (var i = 0; i < 20; i++) {
      await g.moveBy(by / 20);
      await tester.pump(const Duration(milliseconds: 10));
    }
    await g.up();
    await tester.pumpAndSettle();
  }

  AppStore three() {
    final s = AppStore();
    s.data
      ..groupByCategory = false
      ..sort = ListSort.manual;
    for (final t in ['one', 'two', 'three']) {
      s.addTask(t);
    }
    return s;
  }

  List<String> titles(AppStore s) => [for (final t in s.data.active) t.title];

  testWidgets('the task list: a drag moves a task, a click that slips opens it', (tester) async {
    final s = three()..showPanel(PanelView.agenda);
    await show(tester, TaskApp(store: s), const Size(1440, 900));
    final before = titles(s);
    final first = tester.getRect(block(before.first)), second = tester.getRect(block(before[1]));
    await drag(tester, first.center, Offset(0, second.center.dy - first.center.dy + 8));
    expect(titles(s), [before[1], before[0], before[2]]);

    final g = await tester.startGesture(tester.getCenter(block('two')), kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(2, 3));
    await g.up();
    await tester.pumpAndSettle();
    expect(tester.widget<TaskPage>(find.byType(TaskPage)).task.title, 'two');
  }, variant: windows);

  testWidgets('sideways with the mouse goes to the Day plan and never ticks off', (tester) async {
    final s = three()..showPanel(PanelView.dayPlan);
    await show(tester, TaskApp(store: s), const Size(1440, 900));
    final from = tester.getCenter(block('two'));
    await drag(tester, from, const Offset(250, 0));
    expect(s.data.active, hasLength(3));
    final plan = tester.getRect(find.byType(DayPlanPage));
    await drag(tester, from, Offset(plan.center.dx, plan.top + plan.height * 0.6) - from);
    expect(s.data.active, hasLength(3));
    expect(s.data.active.firstWhere((t) => t.title == 'two').slots, hasLength(1));
  }, variant: windows);

  testWidgets('the Day plan: the mouse moves a block, a finger has to hold', (tester) async {
    final s = AppStore();
    final t = s.addTask('Mow lawn');
    s.planTime(t, at(10), 60);
    await show(tester, MaterialApp(home: DayPlanPage(store: s, initialDay: at(0), events: const [])), const Size(400, 900));
    await tester.ensureVisible(find.text('Mow lawn'));
    await tester.pumpAndSettle();
    // 1.5 pixels a minute on a phone: 45 px is 30 minutes.
    await drag(tester, tester.getCenter(find.text('Mow lawn')), const Offset(0, 45));
    expect(t.slots.single.start, at(10, 30));
    expect(t.slots.single.minutes, 60);
    await drag(tester, tester.getCenter(find.text('Mow lawn')), const Offset(0, 45), kind: PointerDeviceKind.touch);
    expect(t.slots.single.start, at(10, 30));
  });

  testWidgets('the Matrix: the mouse puts a task in another box', (tester) async {
    final s = AppStore();
    final t = s.addTask('Mow lawn');
    t.matrixBox = MatrixBox.delegate.id;
    await show(tester, MaterialApp(home: MatrixPage(store: s)), const Size(1000, 800));
    final to = find.textContaining('${s.data.boxName(MatrixBox.doNow)} · ');
    await drag(tester, tester.getCenter(find.text('Mow lawn')), tester.getCenter(to) + const Offset(0, 80) - tester.getCenter(find.text('Mow lawn')));
    expect(t.matrixBox, MatrixBox.doNow.id);
  }, variant: windows);

  testWidgets('the Gantt chart: the mouse moves a bar', (tester) async {
    final s = AppStore();
    final t = s.addTask('Mow lawn', due: at(17))
      ..gantt = true
      ..startAt = at(9);
    await show(tester, MaterialApp(home: GanttPage(store: s)), const Size(1000, 800));
    final bar = find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Mow lawn'));
    final due = t.dueAt!;
    await drag(tester, tester.getCenter(bar), const Offset(200, 0));
    expect(t.dueAt!.isAfter(due), isTrue);
  }, variant: windows);

  testWidgets('on a phone a swipe still ticks off', (tester) async {
    final s = three();
    await show(tester, TaskApp(store: s), const Size(400, 900));
    await drag(tester, tester.getCenter(block('two')), const Offset(300, 0), kind: PointerDeviceKind.touch);
    expect(titles(s), isNot(contains('two')));
  });
}
