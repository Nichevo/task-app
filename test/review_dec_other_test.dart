import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:task_blocks/ai_breakdown.dart';
import 'package:task_blocks/auto_plan.dart';
import 'package:task_blocks/estimates.dart';
import 'package:task_blocks/home_widgets.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/native.dart';
import 'package:task_blocks/quick_date.dart';
import 'package:task_blocks/screens/day_plan_page.dart';
import 'package:task_blocks/smart_lists.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/week_widgets.dart';
import 'package:task_blocks/widgets/task_block.dart' show daysFrom, shortWhen;
import 'package:task_blocks/work_meetings.dart';

/// Item 116: fixes from the December review: sync, planning, widgets, AI steps and clock changes.
void main() {
  final mon = () {
    final n = DateTime.now();
    final d = DateTime(n.year, n.month, n.day + 7);
    return DateTime(d.year, d.month, d.day + (DateTime.monday - d.weekday + 7) % 7);
  }();
  DateTime at(int h, [int m = 0]) => DateTime(mon.year, mon.month, mon.day, h, m);
  final morning = at(7);

  AppData copy(AppData d) => AppData.fromJson(jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>);
  Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 5));

  group('sync', () {
    test('smart lists from both devices are kept, whatever setting changed last', () async {
      final a = AppStore();
      a.saveSmartList(SmartList.create('Shared'));
      await tick();
      final b = AppStore()..data = copy(a.data);
      a.saveSmartList(SmartList.create('From phone'));
      await tick();
      b.saveSmartList(SmartList.create('From iPad'));
      await tick();
      b.setHelper(Helper.whatNow, false);
      for (final m in [mergeData(a.data, b.data), mergeData(b.data, a.data)]) {
        expect(m.smartLists.map((l) => l.name).toSet(), {'Shared', 'From phone', 'From iPad'});
        expect(m.helperOn(Helper.whatNow), isFalse);
      }
    });

    test('the last change to a list wins, and a deleted one stays away', () async {
      final a = AppStore();
      a.saveSmartList(SmartList.create('One'));
      a.saveSmartList(SmartList.create('Two'));
      await tick();
      final b = AppStore()..data = copy(a.data);
      a.saveSmartList(a.data.smartLists.first..name = 'One, renamed');
      await tick();
      b.deleteSmartList(b.data.smartLists.last.id);
      for (final m in [mergeData(a.data, b.data), mergeData(b.data, a.data)]) {
        expect(m.smartLists.map((l) => l.name), ['One, renamed']);
      }
    });

    test('the starters added on two devices are not doubled', () async {
      final a = AppStore()..addStarterSmartLists();
      await tick();
      final b = AppStore()..addStarterSmartLists();
      expect(mergeData(a.data, b.data).smartLists, hasLength(a.data.smartLists.length));
    });

    test('a switch and an option changed on different devices both count', () async {
      final a = AppStore();
      await tick();
      final b = AppStore()..data = copy(a.data);
      a.setHelper(Helper.criticalPath, false);
      await tick();
      b.setHelper(Helper.whatNow, false);
      final m = copy(mergeData(a.data, b.data));
      expect((m.helperOn(Helper.criticalPath), m.helperOn(Helper.whatNow)), (false, false));
    });

    test('the real time answered after the other device synced is kept', () async {
      final a = AppStore();
      final t = a.addTask('Report')..estimate = 60;
      a.complete(t);
      final b = AppStore()..data = copy(a.data);
      a.setActual(t, 95);
      for (final m in [mergeData(a.data, b.data), mergeData(b.data, a.data)]) {
        expect(copy(m).done[t.id]!.actMinutes, 95);
      }
    });
  });

  group('plan my day and what now', () {
    test('nothing that waits on someone or sits in Blocked', () {
      final s = AppStore();
      s.addTask('Chase supplier').waitingOn = 'Sam';
      s.addTask('Stuck', board: true).stageId = 'blocked';
      final half = s.addTask('Half stuck', board: true)..stepsOnBoard = true;
      final x = s.addStep(half, 'Blocked step');
      s.addStep(half, 'Free step');
      s.moveStepToStage(half, x, s.data.stage('blocked')!, how: MoveHow.dragged);
      final fine = s.addTask('Fine', board: true);
      final picks = rankPicks(s.data, morning);
      expect(picks.map((p) => p.task).toSet(), {half, fine});
      expect(picks.firstWhere((p) => p.task == half).step!.title, 'Free step');
      expect(planDay(s.data, mon, now: morning).map((p) => p.pick.task).toSet(), {half, fine});
    });

    test('says which tasks are too long for the day', () {
      final s = AppStore();
      s.data.planSplit = false; // Item 120 splits them otherwise.
      final long = s.addTask('Weekly report')..estimate = 15 * 60;
      final short = s.addTask('Call')..estimate = 15;
      final tooLong = <Pick>[];
      final plan = planDay(s.data, mon, now: morning, tooLong: tooLong);
      expect(plan.map((p) => p.pick.task), [short]);
      expect(tooLong.map((p) => p.task), [long]);
    });

    test('in a meeting it looks at the time after it', () {
      final s = AppStore();
      s.data.workMeetings
        ..add(WorkMeeting(title: 'Stand-up', start: at(9), end: at(9, 30)))
        ..add(WorkMeeting(title: 'Review', start: at(9, 30), end: at(10)))
        ..add(WorkMeeting(title: 'Supplier call', start: at(10, 40), end: at(11)));
      s.addTask('Email').estimate = 20;
      final a = whatNow(s.data, at(9, 10));
      expect((a.busyWith, a.busyUntil), ('Stand-up', at(10)));
      expect((a.freeMinutes, a.until), (40, 'Supplier call'));
      expect(whatNow(s.data, at(10, 5)).busyWith, isNull);
    });

    test('estimates are worked out once for all categories', () {
      final s = AppStore();
      for (var i = 0; i < 12; i++) {
        s.data.done['d$i'] = DoneRecord(
            at: morning.subtract(Duration(days: i + 1)),
            tookMinutes: 1,
            estMinutes: 60,
            actMinutes: i < 6 ? 120 : 60,
            categoryId: i < 6 ? 'slow' : 'fast');
      }
      final f = estimateFactors(s.data, morning);
      for (final c in ['slow', 'fast', null]) {
        expect(f(c), estimateFactor(s.data, c, morning));
      }
      expect(f('slow'), greaterThan(f('fast')));
    });

    testWidgets('leaving the Day plan takes suggestions back that were not kept', (tester) async {
      final s = AppStore();
      s.addTask('Write report').estimate = 60;
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      Widget page() => MaterialApp(home: DayPlanPage(key: UniqueKey(), store: s, initialDay: mon, events: const []));
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Plan my day'));
      await tester.pumpAndSettle();
      expect(s.data.active.single.slots, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(s.data.active.single.slots, isEmpty);

      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Plan my day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(s.data.active.single.slots, hasLength(1));
    });

    testWidgets('planning on opening goes around the calendar events', (tester) async {
      final s = AppStore();
      s.addTask('Write report').estimate = 60;
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final work = s.data.dayPlan.workStart;
      final busy = CalendarEvent(
          id: 'e', calendarId: '1', title: 'Workshop', start: at(0, work), end: at(0, work + 180), allDay: false);
      await tester.pumpWidget(MaterialApp(home: DayPlanPage(store: s, initialDay: mon, events: [busy], autoPlan: true)));
      await tester.pumpAndSettle();
      expect(s.data.active.single.slots.single.start.isBefore(busy.end), isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });

  group('widget data', () {
    test('the week widgets get three weeks, and the rule for their days', () {
      final s = AppStore();
      final now = DateTime(2026, 11, 23, 9);
      for (final d in [0, 8, 20, 21]) {
        s.addTask('In $d').dueAt = DateTime(2026, 11, 23 + d, 12);
      }
      s.data
        ..weekShown = 'monday'
        ..weekNoWeekend = true;
      final w = weekWidgetData(s.data, now);
      expect((w['shown'], w['noWeekend']), ('monday', true));
      expect([for (final i in w['items'] as List) (i as Map)['title']], ['In 0', 'In 8', 'In 20']);
    });

    test('Do now gets what it needs to choose for itself', () {
      final s = AppStore();
      final t = s.addTask('Tender')..dueAt = at(17);
      s.addStep(t, 'Pricing');
      s.addTask('Call').estimate = 30;
      final picks = (HomeWidgets.doNowData(s.data, at(10))['picks'] as List).cast<Map<String, dynamic>>();
      expect(picks.first, containsPair('stepTitle', 'Pricing'));
      expect(picks.first['score'], greaterThan(picks.last['score'] as num));
      expect((picks.last['title'], picks.last['min'], picks.last['len']), ('Call', 30, '30 min'));
      expect(picks.first['why'], isNot(contains(startsWith('Due'))));
    });
  });

  group('AI steps', () {
    http.Response json(Object body) =>
        http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});

    test('a step without a title does not shift what the others come after', () async {
      final s = AppStore()..setHelper(Helper.aiBreakdown, true);
      final c = MockClient((_) async => json({
            'stop_reason': 'end_turn',
            'content': [
              {
                'type': 'text',
                'text': jsonEncode({
                  'steps': [
                    {'title': 'Pull data', 'minutes': 60, 'after': []},
                    {'title': ' ', 'minutes': 10, 'after': [0]},
                    {'title': 'Clean', 'minutes': 60, 'after': [0]},
                    {'title': 'Fit', 'minutes': 60, 'after': [1, 2]},
                  ],
                }),
              },
            ],
          }));
      final steps = await breakDown(s.data, s.addTask('Forecast'), claudeKey: 'k', client: c);
      expect(steps.map((x) => x.title), ['Pull data', 'Clean', 'Fit']);
      expect(steps.map((x) => x.after), [
        <int>[],
        [0],
        [1],
      ]);
    });

    test('an answer that got too long says so', () async {
      final s = AppStore()..setHelper(Helper.aiBreakdown, true);
      final c = MockClient((_) async => json({
            'stop_reason': 'max_tokens',
            'content': [
              {'type': 'text', 'text': '{"steps":[{"title":"Pull'},
            ],
          }));
      await expectLater(breakDown(s.data, s.addTask('X'), claudeKey: 'k', client: c),
          throwsA(isA<AiError>().having((e) => e.message, 'message', contains('cut off'))));
    });
  });

  // New Zealand's clocks go back on 4 April 2027 and forward on 26 September 2027 (only a real
  // test with TZ=Pacific/Auckland, but it holds everywhere).
  test('days are counted right around a clock change', () {
    for (final (now, next) in [
      (DateTime(2027, 4, 3, 12), DateTime(2027, 4, 4, 9)),
      (DateTime(2027, 4, 4, 12), DateTime(2027, 4, 5, 9)),
      (DateTime(2027, 9, 25, 12), DateTime(2027, 9, 26, 9)),
      (DateTime(2027, 9, 26, 12), DateTime(2027, 9, 27, 9)),
    ]) {
      expect(daysFrom(next, now), 'tomorrow');
      expect(daysFrom(now, next), 'yesterday');
      expect(shortWhen(next, now), 'Tomorrow 09:00');
      expect(QuickDate.parse('Call tomorrow', now).due?.day, next.day);
      expect(weekDays(AppData(), now).map((d) => (d.hour, d.day)), [
        for (var i = 0; i < 7; i++) (0, DateTime(now.year, now.month, now.day + i).day),
      ]);
    }
  });
}
