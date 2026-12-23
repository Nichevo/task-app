import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:task_blocks/models.dart';
import 'package:task_blocks/store.dart';

/// Item 117: ticking a repeating task off well before it is due.
void main() {
  // Far enough ahead that nothing is in the past.
  final base = DateTime(DateTime.now().year + 1, 3, 1);
  DateTime day(int d, [int h = 9]) => DateTime(base.year, base.month, d, h);

  Task monthly() => Task.create('Water the plants')
    ..dueAt = day(31)
    ..repeat = const Repeat(unit: RepeatUnit.month);
  Task weekly() => Task.create('Bins out')
    ..dueAt = day(20) // a Friday or not, it doesn't matter
    ..repeat = const Repeat(unit: RepeatUnit.week);

  group('Repeat.isEarly', () {
    test('a monthly task three weeks early is early, a week early is not', () {
      const r = Repeat(unit: RepeatUnit.month);
      expect(r.isEarly(day(31), day(5)), isTrue);
      expect(r.isEarly(day(31), day(24)), isFalse);
    });

    test('a weekly task the day before is not early, five days before is', () {
      const r = Repeat(unit: RepeatUnit.week);
      expect(r.isEarly(day(20), day(19)), isFalse);
      expect(r.isEarly(day(20), day(15)), isTrue);
    });

    test('daily repeats and repeats counted from when done are never early', () {
      expect(const Repeat(unit: RepeatUnit.day).isEarly(day(20), day(19)), isFalse);
      expect(const Repeat(unit: RepeatUnit.month, fromCompletion: true).isEarly(day(31), day(2)), isFalse);
    });
  });

  group('nextRepeat', () {
    test('keep the date: a monthly task ticked weeks early stays due on the same day', () {
      final next = monthly().nextRepeat(day(5, 12), early: EarlyTick.keepDate)!;
      expect(next.dueAt, day(31));
    });

    test('count from the tick: a round after the day it was done, at the same time', () {
      final next = monthly().nextRepeat(day(5, 12), early: EarlyTick.fromTick)!;
      expect(next.dueAt, DateTime(base.year, base.month + 1, 5, 9));
    });

    test('always move on: as before, a round after the due date', () {
      final next = monthly().nextRepeat(day(5, 12), early: EarlyTick.moveOn)!;
      expect(next.dueAt, DateTime(base.year, base.month + 1, 30, 9));
    });

    test('a weekly task ticked the day before moves on to next week whatever the setting', () {
      for (final e in EarlyTick.values) {
        expect(weekly().nextRepeat(day(19, 20), early: e)!.dueAt, day(27), reason: e.name);
      }
    });

    test('a monthly task ticked a few days before moves on to next month', () {
      final next = monthly().nextRepeat(day(28), early: EarlyTick.keepDate)!;
      expect(next.dueAt, DateTime(base.year, base.month + 1, 30, 9));
    });

    test('a series that ends still counts the early tick', () {
      final t = monthly()..repeat = const Repeat(unit: RepeatUnit.month, left: 2);
      expect(t.nextRepeat(day(5), early: EarlyTick.keepDate)!.repeat!.left, 1);
    });
  });

  group('store and settings', () {
    test('ticking off uses the setting, keeping the date by default', () {
      final s = AppStore();
      final t = monthly();
      s.data.active.add(t);
      final next = s.complete(t, at: day(5))!;
      expect(next.dueAt, day(31));

      s.data.earlyTick = EarlyTick.moveOn;
      final t2 = monthly();
      s.data.active.add(t2);
      expect(s.complete(t2, at: day(5))!.dueAt, DateTime(base.year, base.month + 1, 30, 9));
    });

    test('the setting is saved and read back', () {
      final d = AppData()..earlyTick = EarlyTick.fromTick;
      final back = AppData.fromJson(jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>);
      expect(back.earlyTick, EarlyTick.fromTick);
      expect(AppData.fromJson(jsonDecode(jsonEncode(AppData().toJson())) as Map<String, dynamic>).earlyTick,
          EarlyTick.keepDate);
    });
  });
}
