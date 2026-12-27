import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/main.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/summary_page.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/summary_export.dart';
import 'package:task_blocks/work_summary.dart';

/// Item 133: the work summary.
void main() {
  // A Thursday; the week is Monday 11 to Sunday 17 January 2027.
  final now = DateTime(2027, 1, 14, 15);
  DateTime at(int day, [int hour = 17]) => DateTime(2027, 1, day, hour);

  late AppStore s;
  late String work, home;
  setUp(() {
    s = AppStore();
    work = s.addCategory('Work').id;
    home = s.addCategory('Home').id;
  });

  Task open(String title, {String? category, DateTime? due}) =>
      s.addTask(title, categoryId: category ?? work, due: due)..updatedAt = now;

  void finished(String title, DateTime when, {String? category, String? series, int? est, int? act}) =>
      s.data.done['done-$title-$when'] = DoneRecord(
          at: when, tookMinutes: 60, title: title, categoryId: category ?? work, series: series, estMinutes: est, actMinutes: act);

  WorkSummary make([SummaryLook look = const SummaryLook()]) => workSummary(s.data, look, now);
  List<String> lines(WorkSummary w, SummarySection section) => [
        for (final t in w.texts)
          if (t.section == section && t.kind != SummaryKind.heading) t.text,
      ];
  String? heading(WorkSummary w, SummarySection section) =>
      w.texts.where((t) => t.section == section && t.kind == SummaryKind.heading).firstOrNull?.text;
  String counts(WorkSummary w) => w.texts.firstWhere((t) => t.kind == SummaryKind.counts).text;

  group('what goes in', () {
    test('what was finished in the period, in order, a repeating task once', () {
      finished('Freight quote answered', at(13));
      finished('Stock report', at(11), series: 'r');
      finished('Stock report', at(12), series: 'r');
      finished('Last week', at(10));
      finished('Dishes', at(12), category: home);
      final w = make(SummaryLook(categories: {work}));
      expect(lines(w, SummarySection.finished), ['Stock report (2 times)', 'Freight quote answered']);
      expect(counts(w), '3 finished');
      expect(w.title, 'Week of 11 January');
      expect(lines(make(), SummarySection.finished), contains('Dishes'), reason: 'all categories until some are chosen');
    });

    test('in progress: worked on in the period or in that column of the board', () {
      final a = open('Demand forecast');
      for (final x in ['Collect', 'Clean', 'Write-up']) {
        s.addStep(a, x);
      }
      a.steps[0]
        ..done = true
        ..doneAt = at(4);
      open('Not started');
      expect(lines(make(), SummarySection.doing), isEmpty, reason: 'nothing happened this week');
      a.steps[1]
        ..done = true
        ..doneAt = at(12);
      a.steps[2].dueAt = at(18);
      open('Safety stock review')
        ..kanban = true
        ..stageId = 'doing'
        ..waitingOn = 'the planners';
      open('Read the manual').focus['2027-01-13'] = 25;
      expect(lines(make(), SummarySection.doing), [
        'Demand forecast: 2 of 3 steps done, then Write-up on Monday',
        'Safety stock review: waiting on the planners',
        'Read the manual',
      ]);
    });

    test('late or at risk: past its date, blocked or behind', () {
      open('Supplier codes', due: at(11));
      open('This noon', due: at(14, 12));
      open('Merge the lists')
        ..kanban = true
        ..stageId = 'blocked'
        ..waitingOn = 'the system team';
      final w = make();
      expect(lines(w, SummarySection.late), [
        'Supplier codes: due Mon 11, 3 days late',
        'This noon: due Thu 14, not done yet',
        'Merge the lists: blocked, waiting on the system team',
      ]);
      expect(counts(w), 'Nothing finished, 3 late or at risk');
      s.data.active.removeWhere((t) => t.dueAt != null);
      expect(counts(make()), 'Nothing finished, 1 at risk');
    });

    test('next week, or what is coming up when some of it is still this week', () {
      open('Slides', due: at(18));
      open('Dashboard', due: at(24));
      open('Too far', due: at(25));
      final steps = open('Review');
      s.addStep(steps, 'Lead times');
      steps.steps.single.dueAt = at(19);
      expect(lines(make(), SummarySection.next),
          ['Slides, due Mon 18', 'Review: Lead times, due Tue 19', 'Dashboard, due Sun 24']);
      expect(heading(make(), SummarySection.next), 'Next week');
      open('Call').slots.add(TimeSlot.create(at(15, 9), 30));
      expect(lines(make(), SummarySection.next).first, 'Call, planned Fri 15');
      expect(heading(make(), SummarySection.next), 'Coming up');
      // On a Monday, about the week before.
      final monday = workSummary(s.data, const SummaryLook(period: SummaryPeriod.lastWeek), at(18, 9));
      expect(monday.title, 'Week of 11 January');
      expect(heading(monday, SummarySection.next), 'This week');
      expect(lines(monday, SummarySection.next).first, 'Slides, due Mon 18');
    });

    test('dates in another month or year say so', () {
      open('Plan', due: DateTime(2027, 2, 3, 17));
      final w = make(const SummaryLook(period: SummaryPeriod.thisMonth));
      expect(w.title, 'January 2027');
      expect(heading(w, SummarySection.next), 'Next month');
      expect(lines(w, SummarySection.next), ['Plan, due Wed 3 Feb']);
      String title(DateTime a, DateTime b) => make(SummaryLook(period: SummaryPeriod.dates, dates: (a, b))).title;
      expect(title(at(4), at(15)), '4 to 15 January');
      expect(title(at(14), at(14)), 'Thursday 14 January');
      expect(title(DateTime(2026, 12, 21), at(3)), '21 December 2026 to 3 January 2027');
      expect(title(DateTime(2026, 12, 1), DateTime(2026, 12, 4)), '1 to 4 December 2026');
    });

    test('time spent in the period only, with what was planned', () {
      final a = open('Forecast')
        ..focus['2027-01-08'] = 60
        ..focus['2027-01-12'] = 90;
      // The timer ran in this one, so it doesn't count twice.
      a.slots
        ..add(TimeSlot.create(at(12, 9), 120)..doneAt = at(12))
        ..add(TimeSlot.create(at(13, 9), 60)..doneAt = at(13))
        ..add(TimeSlot.create(at(15, 9), 60));
      finished('Stock report', at(13), est: 45, act: 60);
      finished('No time known', at(13));
      final w = make();
      expect([for (final r in w.time) (r.title, r.planned, r.spent)], [('Forecast', 240, 180), ('Stock report', 45, 60)]);
      expect((w.planned, w.spent), (285, 240));
      expect(summaryLength(285), '4 h 45');
      expect([summaryLength(45), summaryLength(120), summaryLength(1505)], ['45 min', '2 h', '25 h 05']);
    });

    test('the real time of a task counts, less what went before the period', () {
      final t = open('Report')..focus['2027-01-08'] = 60;
      s.data.done[t.id] = DoneRecord(at: at(13), tookMinutes: 9, title: 'Report', categoryId: work, actMinutes: 150);
      expect(make().time.single.spent, 90);
    });

    test('notes only when asked for, once for each task', () {
      open('Slides', due: at(18))
        ..notes = 'Ask Sam\n for   the numbers'
        ..focus['2027-01-13'] = 25;
      expect(make().texts.any((t) => t.kind == SummaryKind.note), isFalse);
      final w = make(SummaryLook(sections: {...SummaryLook.usual, SummarySection.notes}));
      expect([for (final t in w.texts) if (t.kind == SummaryKind.note) (t.section, t.text)],
          [(SummarySection.doing, 'Ask Sam for the numbers')]);
    });

    test('habits stay out, and nothing at all is empty', () {
      open('Stretch', due: at(11))
        ..habit = true
        ..focus['2027-01-12'] = 10;
      expect(make().isEmpty, isTrue);
      expect(counts(make()), 'Nothing finished');
    });
  });

  group('the wording', () {
    test('a line worded by hand stays, an empty one goes and leaves the count', () {
      finished('One', at(11), series: 'a');
      finished('Two', at(12), series: 'b');
      final look = const SummaryLook().withEdits(now, {'finished/a': 'One, well done', 'finished/b': ''});
      final w = make(look);
      expect(lines(w, SummarySection.finished), ['One, well done']);
      expect(counts(w), '1 finished');
      // The same week seen as last week, from Monday on, but not another week.
      expect(look.copyWith(period: SummaryPeriod.lastWeek).editsFor(at(18)), hasLength(2));
      expect(look.editsFor(at(18)), isEmpty);
    });

    test('short paragraphs', () {
      for (final (i, x) in ['One', 'Two.', 'Three'].indexed) {
        finished(x, at(11 + i));
      }
      const look = SummaryLook(style: SummaryStyle.paragraphs);
      expect(lines(make(look), SummarySection.finished), ['One, Two and Three.']);
      finished('Four, at last', at(14));
      expect(lines(make(look), SummarySection.finished), ['One; Two; Three; Four, at last.']);
    });

    test('the choices are kept, with the wording of the last six periods', () {
      var look = SummaryLook(
          period: SummaryPeriod.lastWeek, categories: {work, ''}, sections: {SummarySection.finished}, style: SummaryStyle.paragraphs);
      for (var i = 0; i < 8; i++) {
        look = look.withEdits(DateTime(2027, 1, 14 + 7 * i), {'title': '$i'});
      }
      final back = SummaryLook.fromJson(jsonDecode(jsonEncode(look.toJson())) as Map);
      expect((back.period, back.style), (SummaryPeriod.lastWeek, SummaryStyle.paragraphs));
      expect(back.categories, {work, ''});
      expect(back.sections, {SummarySection.finished});
      expect([for (final e in back.edits.values) e['title']], ['2', '3', '4', '5', '6', '7']);
      expect(SummaryLook.fromJson(const {}).sections, SummaryLook.usual);
      expect(SummaryLook.fromJson({'edits': 3, 'period': 'x', 'categories': 'y'}).categories, isNull);
    });
  });

  /// A bit of everything, with letters that need care.
  WorkSummary full([SummaryStyle style = SummaryStyle.bullets]) {
    finished('Prices < €5 & "rest"', at(11), est: 45, act: 60);
    finished('Freight quote answered', at(12));
    open('Demand forecast', due: at(18))
      ..notes = 'Ask Zoë 🌱'
      ..slots.add(TimeSlot.create(at(12, 9), 90)..doneAt = at(12));
    return make(SummaryLook(sections: SummarySection.values.toSet(), style: style));
  }

  group('written out', () {
    test('as plain text', () {
      expect(summaryPlain(full()), '''
Week of 11 January
2 finished, 1 in progress

Finished
- Prices < €5 & "rest"
- Freight quote answered

In progress
- Demand forecast
  Ask Zoë 🌱

Next week
- Demand forecast, due Mon 18

Time spent
- Demand forecast: 1 h 30 (planned 1 h 30)
- Prices < €5 & "rest": 1 h (planned 45 min)
Total: 2 h 30 (planned 2 h 15)''');
    });

    test('for the clipboard of Windows, with the places counted in bytes', () {
      final html = summaryHtml(full()), bytes = clipboardHtml(html);
      final head = ascii.decode(bytes.sublist(0, 105), allowInvalid: true);
      int place(String name) => int.parse(RegExp('$name:(\\d+)').firstMatch(head)!.group(1)!);
      expect(utf8.decode(bytes.sublist(place('StartFragment'), place('EndFragment'))), html);
      expect(utf8.decode(bytes.sublist(place('StartHTML'), place('EndHTML'))), allOf(startsWith('<!DOCTYPE html>'), endsWith('</html>')));
      expect(place('EndHTML'), bytes.length);
      expect(html, contains('Prices &lt; €5 &amp; "rest"'));
      expect('<li'.allMatches(html).length, '</li>'.allMatches(html).length);
      expect('<tr>'.allMatches(html).length, 4);
    });

    test('in a new email, or only the subject when it is long', () {
      final mail = summaryEmail(full());
      expect(mail.full, isTrue);
      expect(mail.uri.scheme, 'mailto');
      expect(mail.uri.queryParameters['subject'], 'Work summary: Week of 11 January');
      expect(mail.uri.queryParameters['body'], contains('- Prices < €5 & "rest"\r\n- Freight'));
      expect('${mail.uri}', isNot(contains('+')), reason: 'mail apps show a plus as a plus');
      for (var i = 0; i < 60; i++) {
        finished('A rather long line about number $i', at(13));
      }
      final long = summaryEmail(make());
      expect(long.full, isFalse);
      expect(long.uri.queryParameters.keys, ['subject']);
    });

    test('as a Word file', () {
      final w = full(), file = summaryDocx(w);
      expect(summaryFileName(w), 'work_summary_2027-01-11.docx');
      final document = _unzip(file)['word/document.xml']!;
      expect(document, contains('Prices &lt; €5 &amp; &quot;rest&quot;'));
      expect('<w:pStyle w:val="ListBullet"/>'.allMatches(document).length, 4);
      expect('<w:tr>'.allMatches(document).length, 4);
    });
  });

  group('the page', () {
    final windows = TargetPlatformVariant.only(TargetPlatform.windows);

    Future<void> show(WidgetTester tester, {Size size = const Size(1200, 900)}) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(colorSchemeSeed: Colors.teal),
        home: SummaryPage(store: s),
      ));
      await tester.pump();
    }

    /// Finished today, so it is there whatever day the test runs.
    void today(String title, {String? category}) => finished(title, DateTime.now(), category: category);

    testWidgets('choosing what goes in', (tester) async {
      today('Freight quote answered');
      today('Dishes', category: home);
      await show(tester);
      expect(find.text('2 finished'), findsOneWidget);
      await tester.tap(find.text('Home'));
      await tester.pump();
      expect(find.text('Dishes'), findsNothing);
      expect(s.summaryLook.categories, {work, ''});
      expect(find.text('No category'), findsNothing, reason: 'every task has one');
      await tester.tap(find.widgetWithText(InkWell, 'Finished').first);
      await tester.pump();
      expect(find.text('Freight quote answered'), findsNothing);
      expect(find.textContaining('Nothing to show'), findsOneWidget);
      await tester.tap(find.text('Last week'));
      await tester.pump();
      expect(find.text('This week'), findsNWidgets(2), reason: 'the period, and the name of what comes next');
    }, variant: windows);

    testWidgets('a click changes a line, and it can go back', (tester) async {
      today('Freight quote answered');
      await show(tester);
      await tester.tap(find.text('Freight quote answered'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Freight quote sent');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Freight quote answered'), findsOneWidget);
      await tester.tap(find.text('Freight quote answered'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Freight quote sent');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Freight quote sent'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.undo));
      await tester.pumpAndSettle();
      expect(find.text('Freight quote answered'), findsOneWidget);
      expect(s.summaryLook.edits, isEmpty);
    }, variant: windows);

    testWidgets('an emptied line goes out, with Undo', (tester) async {
      today('One');
      today('Two');
      await show(tester);
      await tester.tap(find.text('Two'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '');
      // A click somewhere else keeps it too.
      await tester.tap(find.text('One'));
      await tester.pumpAndSettle();
      expect(find.text('Two'), findsNothing);
      expect(find.text('1 finished'), findsOneWidget);
      await tester.tap(find.text('Undo my changes'));
      await tester.pumpAndSettle();
      expect(find.text('Two'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Two'), findsNothing);
    }, variant: windows);

    testWidgets('Copy gives Windows the formatted text, or else plain text', (tester) async {
      today('Freight quote answered');
      final sent = <Map<Object?, Object?>>[];
      String? plain;
      var works = true;
      final messenger = tester.binding.defaultBinaryMessenger;
      const windowsChannel = MethodChannel('app.taskblocks/windows');
      messenger.setMockMethodCallHandler(windowsChannel, (call) async {
        if (call.method == 'copy') sent.add(call.arguments as Map<Object?, Object?>);
        return works;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') plain = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => messenger
        ..setMockMethodCallHandler(windowsChannel, null)
        ..setMockMethodCallHandler(SystemChannels.platform, null));
      await show(tester);
      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(utf8.decode(sent.single['html'] as Uint8List), contains('<li'));
      expect(sent.single['text'], contains('\r\n- Freight quote answered'));
      expect(plain, isNull);
      works = false;
      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(plain, contains('\n- Freight quote answered'));
      await tester.pumpAndSettle();
    }, variant: windows);

    testWidgets('in the app: found with Ctrl K, and what is being typed is kept', (tester) async {
      tester.view
        ..physicalSize = const Size(1400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      today('Freight quote answered');
      await tester.pumpWidget(TaskApp(store: s));
      await tester.pumpAndSettle();
      Future<void> ctrl(LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      await ctrl(LogicalKeyboardKey.keyK);
      await tester.enterText(find.byType(TextField).last, 'weekly report');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(SummaryPage), findsOneWidget);

      await tester.tap(find.text('Freight quote answered'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Freight quote sent');
      await ctrl(LogicalKeyboardKey.digit1);
      expect(find.byType(SummaryPage), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Work summary'));
      await tester.pumpAndSettle();
      expect(find.text('Freight quote sent'), findsOneWidget);
    }, variant: windows);

    testWidgets('a mouse over a line, and a narrow window', (tester) async {
      full();
      today('Freight quote answered');
      await show(tester, size: const Size(620, 800));
      expect(tester.takeException(), isNull);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(find.text('Freight quote answered').first));
      addTearDown(mouse.removePointer);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }, variant: windows);
  });
}

/// The files in a zip file, as text.
Map<String, String> _unzip(Uint8List bytes) {
  final d = ByteData.sublistView(bytes);
  final out = <String, String>{};
  var at = 0;
  while (d.getUint32(at, Endian.little) == 0x04034b50) {
    final packed = d.getUint32(at + 18, Endian.little), name = d.getUint16(at + 26, Endian.little);
    final start = at + 30 + name + d.getUint16(at + 28, Endian.little);
    out[utf8.decode(bytes.sublist(at + 30, at + 30 + name))] =
        utf8.decode(ZLibDecoder(raw: true).convert(bytes.sublist(start, start + packed)));
    at = start + packed;
  }
  return out;
}
