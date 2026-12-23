import 'dart:async';

import 'package:task_blocks/holidays.dart';

/// Many tests plan from today's date, so public holidays are off unless a test turns them on
/// (otherwise they'd fail around Christmas).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  HolidayPrefs.nzDefault = HolidayUse.off;
  await testMain();
}
