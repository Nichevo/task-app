import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/csv_import.dart' show parseCsv;
import 'package:task_blocks/focus_timer.dart';
import 'package:task_blocks/ml_export.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/screens/home_page.dart';
import 'package:task_blocks/store.dart';

/// Item 121: one table with a row per task for data projects.
void main() {
  List<Map<String, String>> read(String csv) {
    final rows = parseCsv(csv);
    for (final r in rows) {
      expect(r.length, rows.first.length);
    }
    return [for (final r in rows.skip(1)) {for (var i = 0; i < r.length; i++) rows.first[i]: r[i]}];
  }

  final now = DateTime(2026, 12, 23, 12);

  test('a finished task: estimate, real time, focus and dates', () {
    final s = AppStore();
    final work = s.addCategory('Work, "main"');
    final t = Task(id: 't1', title: 'Report, draft', createdAt: DateTime(2026, 12, 21, 9), categoryId: work.id)
      ..estimate = 60
      ..dueAt = DateTime(2026, 12, 22, 17)
      ..deadline = DateTime(2026, 12, 24, 17)
      ..notes = 'secret'
      ..tags.add('client')
      ..focus.addAll({'2026-12-21': 50, '2026-12-22': 40})
      ..focusLog.addAll([
        FocusStretch(DateTime(2026, 12, 21, 10), 25, mode: 'all'),
        FocusStretch(DateTime(2026, 12, 21, 10, 30), 25, mode: 'all'),
        FocusStretch(DateTime(2026, 12, 22, 10), 40, mode: 'gone'),
      ]);
    s.data.active.add(t);
    s.complete(t, at: DateTime(2026, 12, 23, 9, 30));
    final csv = buildMlCsv(s.data, now: now);
    final r = read(csv).single;
    expect(r['title'], 'Report, draft');
    expect(r['category'], 'Work, "main"');
    expect((r['status'], r['created_at'], r['closed_at']), ('done', '2026-12-21T09:00', '2026-12-23T09:30'));
    expect((r['due_at'], r['deadline_at']), ('2026-12-22T17:00', '2026-12-24T17:00'));
    expect((r['created_weekday'], r['created_hour'], r['closed_weekday'], r['closed_hour']), ('1', '9', '3', '9'));
    expect((r['estimate_min'], r['actual_min'], r['error_min'], r['actual_ratio']), ('60', '90', '30', '1.500'));
    expect((r['focus_min'], r['focus_sessions'], r['focus_days']), ('90', '3', '2'));
    expect((r['focus_modes'], r['main_focus_mode']), ('Everything:50;gone:40', 'Everything'));
    expect((r['on_time'], r['open_min'], r['given_min']), ('1', '2910', '4800'), reason: 'on time against the deadline');
    expect(r['notes_length'], '6');
    expect(csv, isNot(contains('secret')));
  });

  test('not known is empty, not zero', () {
    final s = AppStore();
    s.data.active.add(Task(id: 'a', title: 'Open one', createdAt: DateTime(2026, 12, 1))..focus['2026-12-02'] = 25);
    final r = read(buildMlCsv(s.data, now: now)).single;
    for (final c in ['closed_at', 'actual_min', 'error_min', 'on_time', 'late_min', 'estimate_min', 'focus_sessions']) {
      expect(r[c], '', reason: c);
    }
    expect((r['status'], r['focus_min'], r['steps']), ('open', '25', '0'));
  });

  test('one cleaned out of the archive keeps its row; names can be left out', () {
    final s = AppStore();
    s.data.done['old'] = DoneRecord(
      at: DateTime(2026, 6, 2, 10), tookMinutes: 60 * 25, lateMinutes: -30, onTime: true, title: 'Old one',
      estMinutes: 30, actMinutes: 45, stageMinutes: {s.data.stages.first.id: 12},
    );
    final t = s.addTask('New one');
    final rows = read(buildMlCsv(s.data, now: now));
    expect(rows.map((r) => r['title']), ['Old one', 'New one'], reason: 'oldest first');
    final r = rows.first;
    expect((r['created_at'], r['due_at'], r['on_time']), ('2026-06-01T09:00', '2026-06-02T10:30', '1'));
    expect((r['actual_ratio'], r['steps']), ('1.500', ''));
    expect(r.entries.where((e) => e.key.startsWith('stage_min_') && e.value == '12'), hasLength(1));
    expect(mlCounts(s.data), (rows: 2, finished: 1, timed: 1));
    final bare = buildMlCsv(s.data, now: now, titles: false);
    expect(bare, isNot(contains('New one')));
    expect(read(bare).first.containsKey('title'), isFalse);
    expect(read(bare).last['task_id'], t.id);
  });

  test('every column is described', () {
    final doc = File('docs/ML_EXPORT.md').readAsStringSync();
    for (final c in mlColumns) {
      expect(doc, contains('`$c`'), reason: c);
    }
  });

  test('the focus timer writes down each stretch', () {
    final s = AppStore();
    final t = s.addTask('Report');
    final from = DateTime(2026, 12, 21, 10);
    s.startFocus(t, at: from);
    s.pauseFocus(at: from.add(const Duration(minutes: 12)));
    s.resumeFocus(at: from.add(const Duration(minutes: 20)));
    s.stopFocus(at: from.add(const Duration(minutes: 27)));
    expect([for (final f in t.focusLog) (f.start, f.minutes)], [(from, 12), (from.add(const Duration(minutes: 20)), 7)]);
    expect(focusTotal(t), 19);
    final back = Task.fromJson(t.toJson());
    expect([for (final f in back.focusLog) (f.start, f.minutes, f.mode)], [for (final f in t.focusLog) (f.start, f.minutes, f.mode)]);
  });

  testWidgets('asks whether names go in', (tester) async {
    final s = AppStore();
    s.addTask('One');
    bool? answer;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => answer = await showDialog<bool>(context: c, builder: (_) => MlExportDialog(data: s.data)),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('1 task, 0 finished, 0 with both an estimate and a real time.'), findsOneWidget);
    await tester.tap(find.text('Include task names'));
    await tester.pump();
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    expect(answer, isFalse);
    expect(tester.takeException(), isNull);
  });
}
