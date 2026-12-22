import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/critical_path.dart';
import 'package:task_blocks/gantt.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/store.dart';
import 'package:task_blocks/templates.dart';

/// Item 116: fixes from the December review: due dates, step plans and repeats.
void main() {
  final today = dayOf(DateTime.now());

  /// The first Monday at least [n] days ahead.
  DateTime monday(int n) {
    final d = addDays(today, n);
    return addDays(d, (DateTime.monday - d.weekday + 7) % 7);
  }

  group('due dates on the Gantt chart', () {
    (AppStore, Task, Task) pair({int? takes}) {
      final s = AppStore();
      final a = s.addTask('A')
        ..gantt = true
        ..dueAt = addDays(today, -35);
      s.complete(a, at: addDays(today, -35));
      final b = s.addTask('B')
        ..gantt = true
        ..takesDays = takes
        ..dueAt = addDays(today, 30).add(const Duration(hours: 17))
        ..afterTaskId = a.id;
      return (s, a, b);
    }

    test('moving another task leaves a due date alone', () {
      for (final takes in [null, 3]) {
        final (s, _, b) = pair(takes: takes);
        final due = b.dueAt;
        final c = s.addTask('C')
          ..gantt = true
          ..startAt = today
          ..takesDays = 1;
        s.moveOnGantt(c, 1);
        expect(b.dueAt, due);
        final bar = barFor(b, s.data)!;
        expect(bar.start.isBefore(today), isFalse, reason: 'nothing is planned in the past');
        if (takes != null) expect(bar.start, workEnd(today, 1, weekends: false));
        // And stays put the next time.
        expect(s.keepTaskTimings(), isEmpty);
      }
    });

    test('one that has started stays; one that would start too early moves later', () {
      final s = AppStore();
      final a = s.addTask('A')
        ..gantt = true
        ..startAt = addDays(today, -10)
        ..takesDays = 1
        ..countWeekends = true;
      final b = s.addTask('B')
        ..gantt = true
        ..startAt = addDays(today, -4)
        ..takesDays = 30
        ..countWeekends = true
        ..dueAt = addDays(today, 40)
        ..afterTaskId = a.id;
      s.keepTaskTimings();
      expect(b.startAt, addDays(today, -4));
      s.moveOnGantt(a, 15);
      expect(b.startAt, addDays(today, 6));
      expect(b.dueAt, addDays(today, 40));
    });

    test('a step keeps a due date set by hand', () {
      final s = AppStore();
      final t = s.addTask('T')..countWeekends = true;
      final a = s.addStep(t, 'a')
        ..startAt = monday(7)
        ..takesDays = 1;
      final b = s.addStep(t, 'b')
        ..takesDays = 2
        ..afterIds.add(a.id);
      s.setStepDue(t, b, addDays(monday(7), 20));
      expect(b.dueAt, addDays(monday(7), 20));
      expect(b.startAt, addDays(monday(7), 1));
    });
  });

  group('steps', () {
    test('ticking a task or step early brings what follows forward', () {
      final s = AppStore();
      final t = s.addTask('T')..countWeekends = true;
      final a = s.addStep(t, 'a')
        ..startAt = addDays(today, 5)
        ..takesDays = 2;
      final b = s.addStep(t, 'b')
        ..takesDays = 1
        ..afterIds.add(a.id);
      s.keepStepOrder(t);
      expect(b.startAt, addDays(today, 7));
      s.toggleStep(t, a);
      expect(b.startAt, addDays(today, 1));
      s.toggleStep(t, a);
      expect(b.startAt, addDays(today, 7));

      final x = s.addTask('X')
        ..gantt = true
        ..countWeekends = true
        ..startAt = addDays(today, 5)
        ..takesDays = 1;
      final y = s.addTask('Y')
        ..gantt = true
        ..countWeekends = true
        ..takesDays = 1
        ..afterTaskId = x.id;
      s.keepTaskTimings();
      expect(y.startAt, addDays(today, 6));
      s.complete(x);
      expect(y.startAt, addDays(today, 1));
      s.uncomplete(x, 0, null);
      expect(y.startAt, addDays(today, 6));
    });

    test('short linked steps share a day until it is full', () {
      final s = AppStore();
      final t = s.addTask('T');
      final mon = monday(7);
      TaskStep? last;
      final steps = [
        for (final m in [60, 180, 240, 120])
          () {
            final x = s.addStep(t, '$m')
              ..takesDays = 1
              ..takesMinutes = m;
            if (last != null) x.afterIds.add(last!.id);
            return last = x;
          }(),
      ];
      s.setTiming(t, steps[0], Timing.fixed);
      s.setStepPlan(t, steps[0], start: mon, takes: 1, minutes: 60);
      // 60 + 180 + 240 fill 8 of the 9 hours; 2 more don't fit.
      expect(steps.map((x) => x.startAt), [mon, mon, mon, addDays(mon, 1)]);
      expect(steps.any((x) => stepClashes(t, x, s.data)), isFalse);
      t.dueAt = addDays(mon, 1).add(const Duration(hours: 17));
      final r = taskStepPath(t, s.data)!;
      // The two in the middle could each wait a day: they'd still fit in with the last one.
      expect(r.path.map((n) => n.slack), everyElement(0));
      expect(r.order.map((n) => n.slack), [0, 1, 1, 0]);
      // Worked back from Friday they share days too.
      final back = criticalPath(stepItems(t, s.data, undated: true),
          weekends: false, from: mon, anchor: addDays(mon, 4), dayMinutes: workdayMinutes(s.data));
      expect(back.order.map((n) => n.ls), [addDays(mon, 3), addDays(mon, 4), addDays(mon, 4), addDays(mon, 4)]);
    });

    test('latest starts from Plan back stay after another change', () {
      final s = AppStore();
      final mon = monday(7);
      final t = s.addTask('T')..dueAt = addDays(mon, 11).add(const Duration(hours: 17));
      final a = s.addStep(t, 'a')..takesDays = 1;
      final b = s.addStep(t, 'b')
        ..takesDays = 2
        ..takesMinutes = null
        ..afterIds.add(a.id);
      s.setStepDates(t, {a.id: addDays(mon, 9), b.id: addDays(mon, 10)}, {a.id: 1, b.id: 2}, timing: Timing.alap);
      s.addStep(t, 'c');
      s.keepStepOrder(t);
      expect((a.startAt, b.startAt), (addDays(mon, 9), addDays(mon, 10)));
    });

    test('every starter template finishes by its date, on working days', () {
      for (final tpl in starterTemplates()) {
        for (var i = 0; i < 7; i++) {
          final s = AppStore();
          final due = addDays(monday(90), i);
          final t = s.newFromTemplate(tpl, title: 'x', date: due);
          for (final st in t.steps) {
            final bar = stepBar(t, st, s.data)!;
            expect(isWeekend(bar.start), isFalse, reason: '${tpl.name} $i ${st.title}');
            expect(bar.end.isAfter(due), isFalse, reason: '${tpl.name} $i ${st.title}');
            expect(stepClashes(t, st, s.data), isFalse, reason: '${tpl.name} $i ${st.title}');
          }
        }
      }
    });
  });

  group('repeats', () {
    List<DateTime> run(Repeat r, DateTime due, int n) {
      final out = <DateTime>[];
      var t = Task.create('x')
        ..dueAt = due
        ..repeat = r;
      for (var i = 0; i < n; i++) {
        t = Task.fromJson(t.nextRepeat(t.dueAt!)!.toJson());
        out.add(t.dueAt!);
      }
      return out;
    }

    test('the 31st comes back after a short month', () {
      expect(run(const Repeat(unit: RepeatUnit.month), DateTime(2027, 1, 31, 9), 4),
          [DateTime(2027, 2, 28, 9), DateTime(2027, 3, 31, 9), DateTime(2027, 4, 30, 9), DateTime(2027, 5, 31, 9)]);
      expect(run(const Repeat(unit: RepeatUnit.year), DateTime(2028, 2, 29), 4).last, DateTime(2032, 2, 29));
    });

    test('a date moved off a weekend goes back to its day', () {
      expect(run(const Repeat(unit: RepeatUnit.month, skipWeekends: true), DateTime(2026, 10, 21), 4),
          [DateTime(2026, 11, 23), DateTime(2026, 12, 21), DateTime(2027, 1, 21), DateTime(2027, 2, 22)]);
    });

    test('the last Saturday with weekends skipped misses no month', () {
      const r = Repeat(unit: RepeatUnit.month, nth: -1, nthWeekday: DateTime.saturday, skipWeekends: true);
      expect(run(r, DateTime(2026, 9, 28), 4),
          [DateTime(2026, 11, 2), DateTime(2026, 11, 30), DateTime(2026, 12, 28), DateTime(2027, 2, 1)]);
      // One already moved by an older version, which didn't keep the day.
      expect(r.nextDue(due: DateTime(2026, 11, 2), completedAt: DateTime(2026, 11, 2)), DateTime(2026, 11, 30));
    });

    test('a due date changed by hand starts afresh', () {
      final t = Task.create('x')
        ..dueAt = DateTime(2027, 1, 31)
        ..repeat = const Repeat(unit: RepeatUnit.month);
      final next = t.nextRepeat(DateTime(2027, 1, 31))!..dueAt = DateTime(2027, 2, 10);
      expect(next.nextRepeat(DateTime(2027, 2, 10))!.dueAt, DateTime(2027, 3, 10));
    });

    test('the next copy keeps its step plan, also across a clock change', () {
      final s = AppStore();
      final t = s.addTask('Forecast')
        ..dueAt = DateTime(2027, 3, 26, 17)
        ..startAt = DateTime(2027, 3, 22)
        ..repeat = const Repeat(unit: RepeatUnit.week);
      final a = s.addStep(t, 'a')
        ..startAt = DateTime(2027, 3, 22)
        ..takesDays = 2
        ..timing = 'fixed';
      s.addStep(t, 'b')
        ..startAt = DateTime(2027, 3, 24)
        ..takesDays = 1
        ..takesMinutes = 90
        ..timing = 'asap'
        ..afterIds.add(a.id);
      // Two weeks on: over the change in most of the world, New Zealand's too.
      final n = s.complete(t, at: DateTime(2027, 4, 5, 9))!;
      expect((n.dueAt, n.startAt), (DateTime(2027, 4, 9, 17), DateTime(2027, 4, 5)));
      expect(n.steps.map((x) => x.startAt), [DateTime(2027, 4, 5), DateTime(2027, 4, 7)]);
      expect(n.steps.map((x) => (x.takesDays, x.takesMinutes, x.timing)), [(2, null, 'fixed'), (1, 90, 'asap')]);
      expect(n.steps[1].afterIds, [n.steps[0].id]);
      expect(n.steps[0].id, isNot(a.id));
    });

    test('skipping moves the step plan and stops at the last round', () {
      final s = AppStore();
      final t = s.addTask('x')
        ..dueAt = DateTime(2027, 1, 4, 9)
        ..repeat = Repeat(unit: RepeatUnit.week, until: DateTime(2027, 1, 12));
      final a = s.addStep(t, 'a')..startAt = DateTime(2027, 1, 1);
      final undo = s.skip(t, at: DateTime(2027, 1, 4));
      expect((t.dueAt, a.startAt), (DateTime(2027, 1, 11, 9), DateTime(2027, 1, 8)));
      expect(s.canSkip(t, at: DateTime(2027, 1, 11)), isFalse);
      s.skip(t, at: DateTime(2027, 1, 11));
      expect(t.dueAt, DateTime(2027, 1, 11, 9));
      expect(s.data.skips.length, 1);
      undo();
      expect((t.dueAt, a.startAt), (DateTime(2027, 1, 4, 9), DateTime(2027, 1, 1)));
    });
  });
}
