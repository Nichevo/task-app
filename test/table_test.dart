import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/auto_plan.dart';
import 'package:task_blocks/main.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/calendar_page.dart';
import 'package:task_blocks/screens/table_page.dart';
import 'package:task_blocks/screens/task_page.dart';
import 'package:task_blocks/smart_lists.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/task_table.dart';
import 'package:task_blocks/widgets/task_menu.dart';
import 'package:task_blocks/xlsx.dart';

/// Item 128: the Table view.
void main() {
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  /// Garden: Order seeds (tomorrow, 45 min, a tag), Fix the gate (2 h). No category: Write the
  /// report (overdue, starred, on the board), Call the bank.
  AppStore sample() {
    final s = AppStore();
    s.data
      ..groupByCategory = false
      ..sort = ListSort.manual;
    final now = DateTime.now(), garden = s.addCategory('Garden');
    s.addCategory('Work');
    s.addTask('Order seeds', categoryId: garden.id, due: DateTime(now.year, now.month, now.day + 1, 17))
      ..estimate = 45
      ..tags.add('shop');
    s.addTask('Fix the gate', categoryId: garden.id).estimate = 120;
    final report = s.addTask('Write the report', due: now.subtract(const Duration(days: 2)))..starred = true;
    report
      ..kanban = true
      ..stageId = s.data.stages.first.id;
    s.addStep(report, 'Collect the numbers');
    s.addStep(report, 'First draft');
    report.steps.first.done = true;
    s.addTask('Call the bank');
    return s;
  }

  Task named(AppStore s, String title) => s.data.active.firstWhere((t) => t.title == title);
  List<String> titles(List<TableRows> rows) => [for (final g in rows) for (final t in g.tasks) t.title];

  group('the rows', () {
    late AppStore s;
    final now = DateTime.now();
    setUp(() => s = sample());
    List<TableRows> rows(TableLook look, {String query = ''}) => tableRows(s.data, look, now, query: query);

    test('sort both ways, with the empty ones last either way', () {
      expect(titles(rows(TableLook())).take(2), ['Write the report', 'Order seeds']);
      expect(titles(rows(TableLook(up: false))).take(2), ['Order seeds', 'Write the report']);
      expect(titles(rows(TableLook(sort: TableCol.title))),
          ['Call the bank', 'Fix the gate', 'Order seeds', 'Write the report']);
      expect(titles(rows(TableLook(sort: TableCol.length, up: false))).take(2), ['Fix the gate', 'Order seeds']);
      // Every column can be sorted by.
      for (final c in TableCol.values) {
        expect(titles(rows(TableLook(sort: c))), hasLength(4), reason: c.name);
      }
    });

    test('group, and leave empty groups out', () {
      final by = rows(TableLook(group: TableGroup.category));
      expect([for (final g in by) '${g.name} ${g.tasks.length}'], ['Garden 2', 'No category 2']);
      expect([for (final g in rows(TableLook(group: TableGroup.due))) g.name], ['Overdue', 'In the next 7 days', 'No date']);
      expect([for (final g in rows(TableLook(group: TableGroup.stage))) g.name],
          [s.data.stages.first.name, 'Not on the board']);
      expect([for (final g in rows(TableLook(group: TableGroup.box))) g.name], ['Not on the matrix']);
    });

    test('filter as a smart list does, and search', () {
      final short = SmartList(id: 'table', name: '')..maxMinutes = 60;
      expect(titles(rows(TableLook(filter: short))), isNot(contains('Fix the gate')));
      expect(titles(rows(TableLook(filter: SmartList(id: 'table', name: '')..starred = true))), ['Write the report']);
      expect(titles(rows(TableLook(), query: 'gate')), ['Fix the gate']);
    });

    test('snoozed tasks and habits stay out', () {
      named(s, 'Call the bank').snoozedUntil = now.add(const Duration(hours: 3));
      named(s, 'Fix the gate').habit = true;
      expect(titles(rows(TableLook())), ['Write the report', 'Order seeds']);
    });

    test('cells say what is in them', () {
      final seeds = named(s, 'Order seeds'), report = named(s, 'Write the report');
      expect(tableText(seeds, TableCol.due, s.data, now), 'Tomorrow');
      expect(tableText(seeds, TableCol.category, s.data, now), 'Garden');
      expect(tableText(seeds, TableCol.tags, s.data, now), 'shop');
      expect(tableText(report, TableCol.steps, s.data, now), '1/2');
      expect(tableText(report, TableCol.stage, s.data, now), s.data.stages.first.name);
      expect(tableText(report, TableCol.category, s.data, now), '');
      expect(tableDay(DateTime(2027, 1, 12, 9, 30), DateTime(2027, 1, 12, 8)), 'Today 09:30');
      expect(tableDay(DateTime(2027, 1, 20, 9, 30), DateTime(2027, 1, 12, 8)), 'Wed 20 Jan');
      expect(tableDay(DateTime(2027, 6, 1), DateTime(2026, 12, 27)), '1 Jun 2027');
    });
  });

  test('the look is kept, and one that cannot be read becomes the usual one', () async {
    final look = TableLook(
      cols: [TableCol.title, TableCol.length, TableCol.due],
      widths: {TableCol.length: 150},
      sort: null,
      up: false,
      group: TableGroup.due,
      folded: {'late'},
      filter: SmartList(id: 'table', name: '')..starred = true,
    );
    final back = TableLook.fromJson(jsonDecode(jsonEncode(look.toJson())) as Map);
    expect(back.toJson(), look.toJson());
    expect(back.sort, isNull);
    expect(back.filter.starred, isTrue);
    final odd = TableLook.fromJson({'cols': ['gone'], 'widths': {'due': 9999}, 'group': 'gone'});
    expect(odd.cols, TableCol.usual);
    expect(odd.widthOf(TableCol.due), TableCol.most);
    expect(odd.group, TableGroup.nothing);

    final s = AppStore()..setTableLook(look);
    final other = AppStore();
    await other.restoreDeviceSettings(DeviceBackup(
        'pc', DateTime.now(), jsonDecode(jsonEncode(s.deviceSettingsBackup())) as Map<String, dynamic>));
    expect(other.tableLook.toJson(), look.toJson());
  });

  test('the Excel file holds the text, numbers and dates', () {
    final bytes = buildXlsx(
      sheet: 'Tasks',
      header: ['Task', 'Length', 'Due'],
      rows: [
        ['Salt & <pepper>', 45, DateTime(2027, 1, 12, 9, 30)],
        ['空 "x"\u0001', null, null],
      ],
      widths: [30, 10, 18],
    );
    final dir = Directory.systemTemp.createTempSync('xlsx');
    addTearDown(() => dir.deleteSync(recursive: true));
    // A zip: the size of each part and where its text starts are in the part's own header.
    final data = ByteData.sublistView(bytes);
    final parts = <String, String>{};
    var at = 0;
    while (data.getUint32(at, Endian.little) == 0x04034b50) {
      final packed = data.getUint32(at + 18, Endian.little), name = data.getUint16(at + 26, Endian.little);
      final from = at + 30 + name;
      parts[utf8.decode(bytes.sublist(at + 30, from))] =
          utf8.decode(ZLibDecoder(raw: true).convert(bytes.sublist(from, from + packed)));
      at = from + packed;
    }
    expect(parts.keys, containsAll(['[Content_Types].xml', 'xl/workbook.xml', 'xl/worksheets/sheet1.xml']));
    final sheet = parts['xl/worksheets/sheet1.xml']!;
    expect(sheet, contains('Salt &amp; &lt;pepper&gt;'));
    expect(sheet, contains('空 &quot;x&quot;<'));
    expect(sheet, contains('<c r="B2"><v>45</v></c>'));
    // 12 January 2027 is day 46399 in Excel.
    expect(sheet, contains('<c r="C2" s="2"><v>${46399 + 9.5 / 24}</v></c>'));
    expect(sheet, contains('<autoFilter ref="A1:C3"/>'));
  });

  test('the rows of the Excel file', () {
    final s = sample(), now = DateTime.now();
    final out = tableExport([named(s, 'Write the report'), named(s, 'Order seeds')],
        [TableCol.title, TableCol.length, TableCol.steps, TableCol.due], s.data, now);
    expect(out.header, ['Task', 'Length (minutes)', 'Steps done', 'Steps', 'Due']);
    expect(out.rows.first.take(4), ['Write the report', null, 1, 2]);
    expect(out.rows.last, ['Order seeds', 45, null, null, named(s, 'Order seeds').dueAt]);
    expect(out.widths, hasLength(5));
  });

  test('a plan for a few tasks leaves the others out', () {
    final s = sample();
    final day = DateTime.now().add(const Duration(days: 1)), gate = named(s, 'Fix the gate');
    expect(planDay(s.data, day), hasLength(greaterThan(1)));
    expect({for (final p in planDay(s.data, day, only: {gate.id})) p.pick.task.title}, {'Fix the gate'});
  });

  // --- On the screen ---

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

  Future<AppStore> open(WidgetTester tester, {double width = 1600}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = sample();
    await tester.pumpWidget(TaskApp(store: s));
    await tester.pumpAndSettle();
    await ctrl(tester, LogicalKeyboardKey.digit2);
    expect(find.byType(TablePage), findsOneWidget);
    return s;
  }

  Finder inTable(Finder f) => find.descendant(of: find.byType(TablePage), matching: f);
  Finder row(String title) => find.byWidgetPredicate((w) => w is TaskMenuArea && w.task.title == title);
  Finder heading(String label) => inTable(find.descendant(of: find.byType(InkWell), matching: find.text(label)));
  List<String> rowsShown(WidgetTester tester) => [for (final a in tester.widgetList<TaskMenuArea>(inTable(find.byType(TaskMenuArea)))) a.task.title];

  /// The middle of a cell: on the row of [title], under the heading [col].
  Offset cell(WidgetTester tester, String title, String col) =>
      Offset(tester.getRect(heading(col)).left + 30, tester.getRect(row(title)).center.dy);

  Future<void> click(WidgetTester tester, Offset at) async {
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Finder menuLine(String label) => find.widgetWithText(MenuLine, label);

  testWidgets('a click on a heading sorts up, down and as the list is', (tester) async {
    final s = await open(tester);
    expect(find.text('4 tasks'), findsOneWidget);
    expect(rowsShown(tester).first, 'Write the report');
    await tester.tap(heading('Task'));
    await tester.pumpAndSettle();
    expect(rowsShown(tester), ['Call the bank', 'Fix the gate', 'Order seeds', 'Write the report']);
    await tester.tap(heading('Task'));
    await tester.pumpAndSettle();
    expect(rowsShown(tester).first, 'Write the report');
    await tester.tap(heading('Task'));
    await tester.pumpAndSettle();
    expect(s.tableLook.sort, isNull);
  }, variant: windows);

  testWidgets('a name is changed with the mouse, and Ctrl Z puts it back', (tester) async {
    final s = await open(tester);
    final at = cell(tester, 'Call the bank', 'Task');
    await click(tester, at);
    expect(inTable(find.byType(TextField)), findsNothing);
    await click(tester, at);
    await tester.enterText(inTable(find.byType(TextField)), 'Ring the bank');
    await press(tester, LogicalKeyboardKey.enter);
    expect(inTable(find.byType(TextField)), findsNothing);
    expect(rowsShown(tester), contains('Ring the bank'));
    expect(find.text('Renamed "Call the bank" to "Ring the bank"'), findsOneWidget);
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(named(s, 'Call the bank').title, 'Call the bank');
  }, variant: windows);

  testWidgets('a click elsewhere saves too, and Escape does not', (tester) async {
    final s = await open(tester);
    final at = cell(tester, 'Call the bank', 'Task');
    await click(tester, at);
    await click(tester, at);
    await tester.enterText(inTable(find.byType(TextField)), 'Never mind');
    await press(tester, LogicalKeyboardKey.escape);
    expect(named(s, 'Call the bank').title, 'Call the bank');
    await click(tester, at);
    await tester.enterText(inTable(find.byType(TextField)), 'Ring the bank');
    await click(tester, cell(tester, 'Fix the gate', 'Added'));
    expect(named(s, 'Ring the bank').title, 'Ring the bank');
    expect(inTable(find.byType(TextField)), findsNothing);
  }, variant: windows);

  testWidgets('the keyboard moves, edits and goes on to the next row', (tester) async {
    final s = await open(tester);
    s.setTableLook(s.tableLook.copyWith(sort: () => TableCol.title));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.arrowDown); // Call the bank
    for (var i = 0; i < 4; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight); // Length
    }
    await press(tester, LogicalKeyboardKey.enter);
    await tester.enterText(inTable(find.byType(TextField)), 'soon');
    await press(tester, LogicalKeyboardKey.enter);
    // It can't be read, so it stays open.
    expect(inTable(find.byType(TextField)), findsOneWidget);
    await tester.enterText(inTable(find.byType(TextField)), '1h30');
    await press(tester, LogicalKeyboardKey.enter);
    expect(named(s, 'Call the bank').estimate, 90);
    // The ring is a row down, on Fix the gate, in the same column.
    await press(tester, LogicalKeyboardKey.f2);
    expect(tester.widget<TextField>(inTable(find.byType(TextField))).controller!.text, isNotEmpty);
    await tester.enterText(inTable(find.byType(TextField)), '3h');
    await press(tester, LogicalKeyboardKey.tab);
    expect(named(s, 'Fix the gate').estimate, 180);
    // Tab went to Steps; back once and Delete empties the length but keeps the task.
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.delete);
    expect(named(s, 'Fix the gate').estimate, isNull);
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(named(s, 'Fix the gate').estimate, 180);
    // Letters do what they do in the list.
    await press(tester, LogicalKeyboardKey.keyS);
    expect(named(s, 'Fix the gate').starred, isTrue);
    // On the name, Delete deletes the task.
    await press(tester, LogicalKeyboardKey.home);
    await press(tester, LogicalKeyboardKey.delete);
    expect(rowsShown(tester), isNot(contains('Fix the gate')));
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(rowsShown(tester), contains('Fix the gate'));
  }, variant: windows);

  testWidgets('a length left as it reads is not changed', (tester) async {
    final s = await open(tester);
    named(s, 'Fix the gate').estimate = 95;
    final at = cell(tester, 'Fix the gate', 'Length');
    await click(tester, at);
    await click(tester, at);
    await press(tester, LogicalKeyboardKey.enter);
    expect(inTable(find.byType(TextField)), findsNothing);
    expect(named(s, 'Fix the gate').estimate, 95);
  }, variant: windows);

  testWidgets('category, due, stage and tags are picked from a list under the cell', (tester) async {
    final s = await open(tester);
    await click(tester, cell(tester, 'Call the bank', 'Category'));
    await tester.tap(menuLine('Work'));
    await tester.pumpAndSettle();
    expect(s.data.category(named(s, 'Call the bank').categoryId)?.name, 'Work');
    await click(tester, cell(tester, 'Call the bank', 'Due'));
    await tester.tap(menuLine('Tomorrow'));
    await tester.pumpAndSettle();
    expect(named(s, 'Call the bank').dueAt!.day, DateTime.now().add(const Duration(days: 1)).day);
    await click(tester, cell(tester, 'Call the bank', 'Stage'));
    await tester.tap(menuLine(s.data.stages[1].name));
    await tester.pumpAndSettle();
    expect(named(s, 'Call the bank').stageId, s.data.stages[1].id);
    // Tags keep the list open for another one.
    await click(tester, cell(tester, 'Call the bank', 'Tags'));
    await tester.tap(menuLine('#shop'));
    await tester.pumpAndSettle();
    expect(named(s, 'Call the bank').tags, ['shop']);
    expect(menuLine('#shop'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(menuLine('#shop'), findsNothing);
    // The keys are the table's again.
    await press(tester, LogicalKeyboardKey.delete);
    expect(named(s, 'Call the bank').tags, isEmpty);
  }, variant: windows);

  testWidgets('the list under a cell works with the keyboard', (tester) async {
    final s = await open(tester);
    s.setTableLook(s.tableLook.copyWith(sort: () => TableCol.title));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    // No category has the tick, so Down goes to Garden.
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expect(s.data.category(named(s, 'Call the bank').categoryId)?.name, 'Garden');
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.delete);
    expect(named(s, 'Call the bank').categoryId, isNull);
  }, variant: windows);

  testWidgets('several rows change together, with one undo', (tester) async {
    final s = await open(tester);
    await tester.tap(find.descendant(of: row('Order seeds'), matching: find.byType(Checkbox)));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: row('Fix the gate'), matching: find.byType(Checkbox)));
    await tester.pumpAndSettle();
    expect(find.text('2 selected, 2 h 45 of work'), findsOneWidget);
    await tester.tap(inTable(find.text('Category')).last);
    await tester.pumpAndSettle();
    await tester.tap(menuLine('Work'));
    await tester.pumpAndSettle();
    final work = s.data.categories.last.id;
    expect([for (final t in s.data.active) if (t.categoryId == work) t.title], ['Order seeds', 'Fix the gate']);
    await ctrl(tester, LogicalKeyboardKey.keyZ);
    expect([for (final t in s.data.active) if (t.categoryId == work) t.title], isEmpty);
    // Tick off: the rows go and so does the bar.
    await tester.tap(inTable(find.text('Tick off')));
    await tester.pumpAndSettle();
    expect(rowsShown(tester), ['Write the report', 'Call the bank']);
    expect(find.textContaining('selected'), findsNothing);
  }, variant: windows);

  testWidgets('Shift and Ctrl A select, Escape clears', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.textContaining('2 selected'), findsOneWidget);
    await ctrl(tester, LogicalKeyboardKey.keyA);
    expect(find.textContaining('4 selected'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.textContaining('selected'), findsNothing);
    expect(find.byType(TablePage), findsOneWidget);
  }, variant: windows);

  testWidgets('the new row adds one task after another', (tester) async {
    final s = await open(tester);
    await ctrl(tester, LogicalKeyboardKey.keyN);
    await tester.enterText(inTable(find.byType(TextField)), 'Buy stamps #garden');
    await press(tester, LogicalKeyboardKey.enter);
    expect(s.data.category(named(s, 'Buy stamps').categoryId)?.name, 'Garden');
    await tester.enterText(inTable(find.byType(TextField)), 'Post the letter');
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.escape);
    expect(inTable(find.byType(TextField)), findsNothing);
    expect(rowsShown(tester), containsAll(['Buy stamps', 'Post the letter']));
  }, variant: windows);

  testWidgets('filters are put on, taken off and saved as a list', (tester) async {
    final s = await open(tester);
    s.setTableLook(s.tableLook.copyWith(filter: SmartList(id: 'table', name: '')..maxMinutes = 60));
    await tester.pumpAndSettle();
    expect(rowsShown(tester), ['Write the report', 'Order seeds', 'Call the bank']);
    expect(find.text('3 of 4 tasks'), findsOneWidget);
    expect(inTable(find.byType(InputChip)), findsOneWidget);
    expect(find.text('Save as a list'), findsOneWidget);
    await tester.tap(inTable(find.descendant(of: find.byType(InputChip), matching: find.byType(Icon))));
    await tester.pumpAndSettle();
    expect(rowsShown(tester), hasLength(4));
    // Through the menu.
    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(menuLine('Starred'));
    await tester.pumpAndSettle();
    expect(rowsShown(tester), ['Write the report']);
    expect(s.tableLook.filter.starred, isTrue);
    await tester.tap(find.text('Save as a list'));
    await tester.pumpAndSettle();
    expect(s.data.smartLists, isEmpty);
    expect(find.byType(TextField), findsWidgets);
  }, variant: windows);

  testWidgets('groups fold, with their count and work', (tester) async {
    final s = await open(tester);
    await tester.tap(find.text('Group by nothing'));
    await tester.pumpAndSettle();
    await tester.tap(menuLine('Category'));
    await tester.pumpAndSettle();
    expect(find.text('2 tasks, 2 h 45'), findsOneWidget);
    await tester.tap(find.text('2 tasks, 2 h 45'));
    await tester.pumpAndSettle();
    expect(rowsShown(tester), ['Write the report', 'Call the bank']);
    expect(find.text('4 tasks'), findsOneWidget);
    expect(s.tableLook.folded, hasLength(1));
  }, variant: windows);

  testWidgets('columns come and go, get wider and change places', (tester) async {
    final s = await open(tester);
    await tester.tap(find.text('Columns'));
    await tester.pumpAndSettle();
    await tester.tap(menuLine('Waiting on'));
    await tester.pumpAndSettle();
    await tester.tap(menuLine('Added'));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.escape);
    expect(s.tableLook.cols.last, TableCol.waiting);
    expect(s.tableLook.cols, isNot(contains(TableCol.added)));
    // The edge of Due.
    final due = tester.getRect(heading('Due')), stage = tester.getRect(heading('Stage'));
    await tester.dragFrom(Offset(stage.left - 14, stage.center.dy), const Offset(60, 0), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(s.tableLook.widthOf(TableCol.due), greaterThan(TableCol.due.width + 20));
    await tester.dragFrom(due.center, Offset(tester.getRect(heading('Tags')).center.dx - due.center.dx, 0), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(s.tableLook.cols.indexOf(TableCol.due), greaterThan(s.tableLook.cols.indexOf(TableCol.stage)));
    expect(s.tableLook.cols.first, TableCol.title);
  }, variant: windows);

  testWidgets('a click outside closes the Columns menu, and so does its button', (tester) async {
    await open(tester);
    final columns = find.text('Columns'), group = find.textContaining('Group by');
    await tester.tap(columns);
    await tester.pumpAndSettle();
    expect(menuLine('Waiting on'), findsOneWidget);
    // It stays open for more than one.
    await tester.tap(menuLine('Waiting on'));
    await tester.pumpAndSettle();
    expect(menuLine('Waiting on'), findsOneWidget);
    await tester.tapAt(tester.getBottomRight(find.byType(TablePage)) - const Offset(60, 60), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(menuLine('Waiting on'), findsNothing);
    for (final shown in [true, false, true]) {
      await tester.tap(columns);
      await tester.pumpAndSettle();
      expect(menuLine('Waiting on'), shown ? findsOneWidget : findsNothing);
    }
    // Another button closes it and opens its own.
    await tester.tap(group);
    await tester.pumpAndSettle();
    expect(menuLine('Waiting on'), findsNothing);
    expect(menuLine('Category'), findsOneWidget);
  }, variant: windows);

  testWidgets('Ctrl F searches the table and Ctrl C copies rows for Excel', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await open(tester);
    await ctrl(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(inTable(find.byType(TextField)), 'gate');
    await tester.pumpAndSettle();
    expect(rowsShown(tester), ['Fix the gate']);
    await press(tester, LogicalKeyboardKey.escape);
    expect(rowsShown(tester), hasLength(4));
    await ctrl(tester, LogicalKeyboardKey.keyA);
    await ctrl(tester, LogicalKeyboardKey.keyC);
    final lines = copied!.split('\n');
    expect(lines, hasLength(5));
    expect(lines.first.split('\t'), ['Task', 'Category', 'Due', 'Stage', 'Length', 'Steps', 'Tags', 'Added']);
    expect(lines[2].split('\t').take(3), ['Order seeds', 'Garden', 'Tomorrow']);
  }, variant: windows);

  testWidgets('the right-click menu and opening a task', (tester) async {
    await open(tester);
    await tester.tap(row('Fix the gate'), buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(menuLine('Star'));
    await tester.pumpAndSettle();
    expect(inTable(find.byIcon(Icons.star)), findsWidgets);
    await ctrl(tester, LogicalKeyboardKey.enter);
    expect(find.byType(TaskPage), findsOneWidget);
  }, variant: windows);

  testWidgets('Plan suggests times for the ticked rows only', (tester) async {
    final s = await open(tester);
    expect(s.data.helperOn(Helper.planMyDay), isTrue);
    for (final t in ['Order seeds', 'Fix the gate']) {
      await tester.tap(find.descendant(of: row(t), matching: find.byType(Checkbox)));
      await tester.pumpAndSettle();
    }
    await tester.tap(inTable(find.text('Plan')));
    await tester.pumpAndSettle();
    final page = tester.widget<CalendarPage>(find.byType(CalendarPage));
    expect(page.planOnly, {named(s, 'Order seeds').id, named(s, 'Fix the gate').id});
    expect([for (final t in s.data.active) if (t.slots.isNotEmpty) t.title], isNot(contains('Write the report')));
    // A plan that isn't kept goes when the page closes.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }, variant: windows);

  for (final width in [700.0, 1000.0, 2400.0]) {
    testWidgets('fits a window ${width.round()} wide', (tester) async {
      await open(tester, width: width);
      await ctrl(tester, LogicalKeyboardKey.keyA);
      expect(find.textContaining('4 selected'), findsOneWidget);
      for (var i = 0; i < 8; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(tester.takeException(), isNull);
      // The last column has scrolled into view.
      expect(tester.getRect(heading('Added')).left, lessThan(width));
    }, variant: windows);
  }
}
