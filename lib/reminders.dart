import 'dart:convert';
import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'daily_helpers.dart';
import 'focus_timer.dart';
import 'habits.dart';
import 'models.dart';
import 'modes.dart';
import 'stats.dart';

/// A Done or Snooze press on a notification, waiting for the app to apply it.
class PendingAction {
  const PendingAction({required this.taskId, required this.action, required this.at, this.snoozeUntil});

  final String taskId;

  /// 'done', 'skip' or 'snooze'.
  final String action;
  final DateTime at;
  final DateTime? snoozeUntil;

  Map<String, dynamic> toJson() => {
        'task': taskId,
        'action': action,
        'at': at.toIso8601String(),
        if (snoozeUntil != null) 'until': snoozeUntil!.toIso8601String(),
      };

  factory PendingAction.fromJson(Map<String, dynamic> j) => PendingAction(
        taskId: j['task'] as String,
        action: j['action'] as String,
        at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
        snoozeUntil: DateTime.tryParse(j['until'] as String? ?? ''),
      );
}

const _pendingFile = 'pending_actions.json';

/// Works out what a button press means and leaves a note for the app. Runs in the app, or
/// in a separate background isolate when the app isn't open, so it only touches a file.
Future<void> _recordAction(NotificationResponse r) async {
  final payload = r.payload;
  if (payload == null || payload.isEmpty) return;
  final j = jsonDecode(payload) as Map<String, dynamic>;
  final taskId = j['task'] as String?;
  if (taskId == null) return;
  final dir = await _filesDir(j['dir'] as String?);
  if (dir == null) return;
  final now = DateTime.now();
  final action = switch (r.actionId) {
    'done' => PendingAction(taskId: taskId, action: 'done', at: now),
    'skip' => PendingAction(taskId: taskId, action: 'skip', at: now),
    'snooze1' => PendingAction(taskId: taskId, action: 'snooze', at: now, snoozeUntil: now.add(const Duration(hours: 1))),
    'snoozeEve' => PendingAction(
        taskId: taskId,
        action: 'snooze',
        at: now,
        snoozeUntil: now.hour < 18
            ? DateTime(now.year, now.month, now.day, 18)
            : DateTime(now.year, now.month, now.day + 1, 18)),
    'snoozeTmrw' =>
      PendingAction(taskId: taskId, action: 'snooze', at: now, snoozeUntil: DateTime(now.year, now.month, now.day + 1, 8)),
    _ => null,
  };
  if (action == null) return;
  final f = File('$dir/$_pendingFile');
  final list = await f.exists() ? jsonDecode(await f.readAsString()) as List : [];
  list.add(action.toJson());
  await f.writeAsString(jsonEncode(list), flush: true);
  final until = action.snoozeUntil;
  if (until != null) await Reminders.snoozeEnded(taskId, j['title'] as String?, until, repeat: j['repeat'] == true, dir: dir);
}

/// The app's folder, from a notification. An iPad update moves the app's folder, so a reminder
/// set before the update names the old one: then ask where it is now.
Future<String?> _filesDir(String? saved) async {
  if (saved != null && saved.isNotEmpty && await Directory(saved).exists()) return saved;
  try {
    return (await getApplicationSupportDirectory()).path;
  } catch (e) {
    debugPrint('No app folder for a notification button: $e');
    return null;
  }
}

@pragma('vm:entry-point')
void notificationActionInBackground(NotificationResponse r) {
  _recordAction(r);
}

/// Phone and iPad notifications when a task falls due, and for overdue tasks. On a Windows PC
/// [PcReminders] (pc_reminders.dart) shows what [plan] and [dailyHelpers] work out; not on a Mac.
class Reminders {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Called when a button on a notification is pressed while the app is open.
  VoidCallback? onAction;

  /// Called when the weekly review notification is tapped while the app is running.
  VoidCallback? onOpenReview;

  /// The app was started by tapping the weekly review notification.
  bool startedFromReview = false;

  /// Called when a task's reminder (not one of its buttons) is tapped while the app is running.
  void Function(String taskId)? onOpenTask;

  /// The task whose reminder was tapped to start the app, if any.
  String? startedFromTask;

  /// Item 102: the focus timer's notification was tapped (open the Focus screen), or "Start
  /// focus" pressed on a Day plan reminder (task id, step id).
  VoidCallback? onOpenFocus;
  void Function(String taskId, String? stepId)? onStartFocus;
  bool startedFromFocus = false;

  /// Item 114 B: the wrap up notification (opens the Wrap up screen) and the morning brief
  /// (opens the Day plan) were tapped, while running or to start the app.
  VoidCallback? onOpenWrapUp;
  VoidCallback? onOpenBrief;
  bool startedFromWrapUp = false;
  bool startedFromBrief = false;

  /// Item 131: more buttons on the Windows PC's pop-ups (lib/pc_reminders.dart).
  VoidCallback? onPlanDay;
  VoidCallback? onOpenOverdue;
  VoidCallback? onOpenSettings;
  (String, String?)? startedFocusOn;

  static Map? _payload(String? p) {
    if (p == null || p.isEmpty) return null;
    try {
      return jsonDecode(p) as Map;
    } catch (_) {
      return null;
    }
  }

  /// The task a tapped reminder is about (none for the summaries and button presses).
  static String? tappedTask(NotificationResponse? r) {
    final payload = r?.payload;
    if (r == null || r.actionId != null || payload == null || payload.isEmpty) return null;
    if (_payload(payload)?['focus'] == true) return null;
    try {
      return (jsonDecode(payload) as Map)['task'] as String?;
    } catch (_) {
      return null;
    }
  }

  static bool _isReview(String? payload) {
    if (payload == null || payload.isEmpty) return false;
    try {
      return (jsonDecode(payload) as Map)['review'] == true;
    } catch (_) {
      return false;
    }
  }

  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// The Done / snooze buttons on an iPhone or iPad notification (long-press to see them).
  static final _darwin = DarwinInitializationSettings(notificationCategories: [
    DarwinNotificationCategory('due', actions: [
      DarwinNotificationAction.plain('done', 'Done'),
      DarwinNotificationAction.plain('snooze1', '1 hour'),
      DarwinNotificationAction.plain('snoozeEve', 'This evening'),
      DarwinNotificationAction.plain('snoozeTmrw', 'Tomorrow'),
    ]),
    // Repeating tasks: Skip moves it to the next date without ticking it off.
    // Item 102: a Day plan block starting.
    DarwinNotificationCategory('slot', actions: [
      DarwinNotificationAction.plain('focus', 'Start focus', options: {DarwinNotificationActionOption.foreground}),
    ]),
    DarwinNotificationCategory('dueRepeat', actions: [
      DarwinNotificationAction.plain('done', 'Done'),
      DarwinNotificationAction.plain('skip', 'Skip'),
      DarwinNotificationAction.plain('snooze1', '1 hour'),
      DarwinNotificationAction.plain('snoozeTmrw', 'Tomorrow'),
    ]),
  ]);

  Future<void> init() async {
    if (!supported) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: InitializationSettings(android: const AndroidInitializationSettings('@drawable/ic_notification'), iOS: _darwin),
      onDidReceiveNotificationResponse: (r) async {
        final p = _payload(r.payload);
        if (r.actionId == 'focus' && p?['task'] is String) {
          onStartFocus?.call(p!['task'] as String, p['step'] as String?);
          return;
        }
        if (r.actionId == null && p?['focus'] == true) {
          onOpenFocus?.call();
          return;
        }
        if (r.actionId == null && p?['wrap'] == true) {
          onOpenWrapUp?.call();
          return;
        }
        if (r.actionId == null && p?['brief'] == true) {
          onOpenBrief?.call();
          return;
        }
        if (r.actionId == null && _isReview(r.payload)) {
          onOpenReview?.call();
          return;
        }
        // M2 (review, Nov 2026): tapping a task's reminder opens that task.
        final open = tappedTask(r);
        if (open != null) {
          onOpenTask?.call(open);
          return;
        }
        await _recordAction(r);
        onAction?.call();
      },
      onDidReceiveBackgroundNotificationResponse: notificationActionInBackground,
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    startedFromReview =
        (launch?.didNotificationLaunchApp ?? false) && _isReview(launch?.notificationResponse?.payload);
    if (launch?.didNotificationLaunchApp ?? false) {
      startedFromTask = tappedTask(launch?.notificationResponse);
      final r = launch!.notificationResponse;
      final p = _payload(r?.payload);
      startedFromFocus = r?.actionId == null && p?['focus'] == true;
      startedFromWrapUp = r?.actionId == null && p?['wrap'] == true;
      startedFromBrief = r?.actionId == null && p?['brief'] == true;
      if (r?.actionId == 'focus' && p?['task'] is String) startedFocusOn = (p!['task'] as String, p['step'] as String?);
    }
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    _ready = true;
  }

  /// Button presses made since the app last looked; clears them.
  Future<List<PendingAction>> takeActions(String? dir) async {
    if (dir == null) return const [];
    final f = File('$dir/$_pendingFile');
    if (!await f.exists()) return const [];
    try {
      final list = jsonDecode(await f.readAsString()) as List;
      // L4: a button may have been pressed since; keep anything added after what was read.
      final again = jsonDecode(await f.readAsString()) as List;
      if (again.length > list.length) {
        await f.writeAsString(jsonEncode(again.sublist(list.length)), flush: true);
      } else {
        await f.delete();
      }
      return [for (final j in list) PendingAction.fromJson(j as Map<String, dynamic>)];
    } catch (e) {
      debugPrint('Could not read notification actions: $e');
      return const [];
    }
  }

  /// Where the app keeps its files, passed along in each notification so a button press
  /// can be noted down even when the app isn't running.
  String? dir;

  String? _lastKey;

  /// Everything the scheduled reminders depend on: the settings, each open task's name, dates
  /// and reminder, how much is done (for the weekly review) and today's date.
  static String scheduleKey(AppData data, DateTime now) {
    final j = data.toJson(lists: false)
      ..removeWhere((k, _) => const {
            'active', 'archived', 'done', 'deleted', 'skips', 'updatedAt', 'orderUpdatedAt', 'hiddenEmails',
          }.contains(k));
    return jsonEncode([
      '${now.year}-${now.month}-${now.day}',
      j,
      // Item 102: reminders a mode holds back depend on the mode in force and how long it lasts.
      modeNow.mode?.id,
      modeNow.reach?.toIso8601String(),
      // Item 102: the focus timer's end, and the reminders it holds till the break.
      focusNow?.toJson(),
      data.done.length,
      data.archived.length,
      for (final t in data.active)
        if (t.deadline != null) [t.id, t.title, t.deadline!.toIso8601String(), t.dueAt?.toIso8601String()],
      for (final t in data.active)
        if (t.dueAt != null)
          [t.id, t.title, t.dueAt!.toIso8601String(), t.remindBefore, t.snoozedUntil?.toIso8601String()],
      for (final t in data.active)
        for (final st in t.steps)
          if (st.dueAt != null) [st.id, st.title, st.done, st.dueAt!.toIso8601String(), st.remindBefore, t.title],
      // Item 78: a habit's reminder moves on once today is ticked.
      for (final t in data.habits)
        if (nextHabitReminder(t, now) case final at?) [t.id, t.title, at.toIso8601String()],
      // Item 101: planned times on the Day plan.
      for (final t in data.active)
        for (final sl in t.slots)
          if (sl.doneAt == null && sl.start.isAfter(now))
            [sl.id, t.title, sl.stepId, sl.start.toIso8601String(), sl.minutes],
    ]);
  }

  /// Every one-off reminder to set, worked out from the data: one at each open task's due time,
  /// an earlier one if asked for, overdue nudges, a reminder when a snooze ends, steps with their
  /// own date, habits, and the daily overdue summary for the coming week. Kept apart from the
  /// plugin so it can be tested. Without [hold] nothing waits for a focus round or mode to end:
  /// a PC looks at that as each one comes up (item 131).
  static List<PlannedReminder> plan(AppData data, DateTime now, {bool hold = true}) {
    final out = <PlannedReminder>[];
    // Android allows ~500 alarms per app; stay well inside it. iOS keeps the soonest 64.
    var budget = 200;
    // Item 102: reminders a focus mode holds back, by the mode and when it ends.
    final held = <(String, DateTime), List<String>>{};
    // Item 102: while a focus round runs, other tasks' reminders wait till the break.
    final focus = focusNow;
    final focusEnd = hold && focus != null && focus.phase == FocusPhase.focus ? focus.end : null;
    if (hold) heldForFocus = 0;
    bool add(int id, DateTime when, String title, String body, Task t, ReminderKind kind,
        {bool habit = false, String? step}) {
      if (!when.isAfter(now)) return false;
      if (focusEnd != null && when.isBefore(focusEnd) && t.id != focus!.taskId) {
        when = focusEnd.add(const Duration(seconds: 5));
        heldForFocus++;
      }
      final by = hold ? heldBy(data, t, when, now) : null;
      if (by != null) {
        // Habits just pause; the rest are listed when the mode ends.
        final end = forecastEnd(data, when, now);
        if (!habit && end != null) (held[(by.name, end)] ??= []).add(t.title);
        return false;
      }
      out.add(PlannedReminder(id, when, title, body, t, kind, step: step));
      budget--;
      return true;
    }

    // Item 119: a deadline that isn't the due date too is told the day before and when it comes.
    for (final t in data.active) {
      final last = t.deadline;
      if (last == null || last == t.dueAt || budget <= 0) continue;
      final base = taskBase(t.id);
      add(base + 9, last, 'Deadline now', t.title, t, ReminderKind.due);
      add(base + 10, DateTime(last.year, last.month, last.day - 1, last.hour, last.minute), 'Deadline tomorrow', t.title, t, ReminderKind.due);
    }
    for (final t in data.active) {
      final due = t.dueAt;
      if (due == null) continue;
      final before = t.remindBefore ?? data.defaultRemindBefore;
      final base = taskBase(t.id);
      final snoozed = t.snoozedUntil;
      // Snoozed past a reminder's time: that reminder waits for the snooze to end instead.
      bool hidden(DateTime when) => snoozed != null && when.isBefore(snoozed);
      final kind = t.repeat == null ? ReminderKind.due : ReminderKind.dueRepeat;
      if (!hidden(due)) add(base, due, 'Task due', t.title, t, kind);
      final early = due.subtract(Duration(minutes: before));
      if (before > 0 && !hidden(early)) add(base + 1, early, 'Due ${_describe(before)}', t.title, t, kind);
      // Item H1 (review, Nov 2026): a snooze that ends after the due time reminds again then.
      if (snoozed != null && snoozed.isAfter(due)) add(base + 8, snoozed, 'Snoozed task', t.title, t, kind);
      if (data.overdueMode == OverdueMode.nudge) {
        var when = snoozed != null && snoozed.isAfter(due) ? snoozed : due;
        for (var k = 2; k < 8 && budget > 0; k++) {
          when = _afterQuiet(when.add(Duration(hours: data.nudgeHours)), data);
          add(base + k, when, 'Still to do', t.title, t, kind);
        }
      }
      if (budget <= 0) break;
    }
    // Item 61: steps with their own date, reminded with the task's name.
    for (final t in data.active) {
      for (final st in t.steps) {
        final due = st.dueAt;
        if (due == null || st.done || budget <= 0) continue;
        final before = st.remindBefore ?? data.defaultRemindBefore;
        // Negative ids, so they never meet a task's (0 and up).
        final base = -2 - (st.id.hashCode & 0x0fffffff) * 2;
        final body = '${st.title}\nPart of: ${t.title}';
        add(base, due, 'Step due', body, t, ReminderKind.step, step: st.id);
        if (before > 0) {
          add(base + 1, due.subtract(Duration(minutes: before)), 'Step due ${_describe(before)}', body, t, ReminderKind.step,
              step: st.id);
        }
      }
    }
    // Item 78: each habit's next reminder, only on a day it isn't ticked yet.
    for (final t in data.habits) {
      final at = nextHabitReminder(t, now);
      if (at == null || budget <= 0) continue;
      add(taskBase(t.id) + 7, at, 'Habit', t.title, t, ReminderKind.step, habit: true);
    }
    // Item 101: a reminder as each planned block on the Day plan starts (the coming week).
    if (data.dayPlan.remindStart) {
      final until = now.add(const Duration(days: 7));
      final hm = DateFormat('HH:mm');
      for (final t in data.active) {
        if (t.habit) continue;
        for (final sl in t.slots) {
          if (budget <= 0) break;
          if (sl.doneAt != null || !sl.start.isBefore(until)) continue;
          final step = sl.stepId == null ? null : t.steps.where((x) => x.id == sl.stepId).firstOrNull;
          if (sl.stepId != null && (step == null || step.done)) continue;
          add(slotReminderId(sl.id), sl.start, 'Planned now, ${hm.format(sl.start)} to ${hm.format(sl.end)}',
              step == null ? t.title : '${step.title}\nPart of: ${t.title}', t, ReminderKind.slot,
              step: sl.stepId);
        }
      }
    }
    if (data.overdueMode == OverdueMode.daily) out.addAll(dailySummaries(data, now));
    out.addAll(heldSummaries(held));
    // Item 102: the end of the focus round or break.
    if (focus != null && focus.end != null && focus.end!.isAfter(now)) {
      final t = data.task(focus.taskId);
      if (t != null) {
        out.add(PlannedReminder(
          focusEndId,
          focus.end!,
          focus.phase == FocusPhase.focus ? 'Time for a break' : 'Break\'s over',
          focus.phase == FocusPhase.focus
              ? 'Round ${focus.round} on "${t.title}" is done. ${focusLengthsNow(data).lengthOf(focus.round % focusLengthsNow(data).every == 0 ? FocusPhase.longBreak : FocusPhase.shortBreak).inMinutes} minutes off.'
              : 'Ready for round ${focus.round + 1} on "${t.title}"?',
          t,
          ReminderKind.focus,
        ));
      }
    }
    return out;
  }

  /// Item 102: one notification as each focus mode ends, listing the reminders it held back.
  static List<PlannedReminder> heldSummaries(Map<(String, DateTime), List<String>> held) {
    final keys = held.keys.toList()..sort((a, b) => a.$2.compareTo(b.$2));
    final out = <PlannedReminder>[];
    for (final (i, k) in keys.take(20).indexed) {
      final names = {...held[k]!}.toList();
      out.add(PlannedReminder(
        heldSummaryId(i),
        k.$2,
        '${k.$1} is over: ${names.length} reminder${names.length == 1 ? '' : 's'} held',
        names.length > 4 ? '${names.take(4).join(', ')}…' : names.join(', '),
        null,
        ReminderKind.summary,
      ));
    }
    return out;
  }

  /// Item 102: how many reminders the running focus round holds till the break (from the last
  /// [plan]).
  static int heldForFocus = 0;

  /// Item 102: the focus timer's notifications.
  static const focusEndId = -950000001, focusOngoingId = -950000002;

  /// Item 102: the ongoing notification while the focus timer runs (Android counts down in it);
  /// null [f] takes it away.
  Future<void> showFocus(FocusTimer? f, Task? t) async {
    if (!_ready) return;
    try {
      if (f == null || t == null || !Platform.isAndroid) {
        await _plugin.cancel(id: focusOngoingId);
        return;
      }
      final now = DateTime.now();
      final step = f.stepId == null ? null : t.steps.where((s) => s.id == f.stepId).firstOrNull;
      final what = f.phase == FocusPhase.focus ? 'Round ${f.round}' : f.phase.label;
      await _plugin.show(
        id: focusOngoingId,
        title: f.running ? '$what · ${t.title}' : '$what · paused · ${t.title}',
        body: step?.title ?? (f.running ? 'Tap to open the timer' : '${clockText(f.remaining(now))} left'),
        payload: jsonEncode({'focus': true}),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'focus',
            'Focus timer',
            channelDescription: 'The countdown while the focus timer runs',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            showWhen: f.running,
            when: f.end?.millisecondsSinceEpoch,
            usesChronometer: f.running,
            chronometerCountDown: f.running,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Could not show the focus timer: $e');
    }
  }

  /// Item 102: the ids of the "mode is over" summaries, below the Day plan's.
  static int heldSummaryId(int i) => -900000000 - i;

  /// Item 101: a planned time's reminder id, below every step's (which go down to about
  /// -537 million), so they never meet.
  static int slotReminderId(String slotId) => -600000000 - (slotId.hashCode & 0x0fffffff);

  /// The first of a task's notification ids (16 each: due, early, nudges, habit, snooze end).
  static int taskBase(String id) => (id.hashCode & 0x07ffffff) * 16;

  /// What a task's reminder carries: the task, the app's folder and, for its snooze buttons,
  /// the task's name and whether it repeats.
  static String payloadFor(PlannedReminder r, String? dir) => jsonEncode({
        'task': r.task!.id,
        'dir': dir,
        if (r.kind == ReminderKind.due || r.kind == ReminderKind.dueRepeat) 'title': r.task!.title,
        if (r.kind == ReminderKind.dueRepeat) 'repeat': true,
        if (r.step != null) 'step': r.step,
        if (r.kind == ReminderKind.focus) 'focus': true,
      });

  /// A snooze from a reminder's button reminds again when it ends, set right away, so it comes
  /// even if the app isn't opened before then (the app sets the same one when it next opens).
  /// Runs where the button was pressed, also in the background with the app closed.
  static Future<void> snoozeEnded(String taskId, String? title, DateTime until,
      {required bool repeat, required String dir}) async {
    if (title == null || title.isEmpty || !until.isAfter(DateTime.now())) return;
    try {
      // In the background the plugins may not be set up yet.
      DartPluginRegistrant.ensureInitialized();
      tzdata.initializeTimeZones();
      final r = PlannedReminder(taskBase(taskId) + 8, until, 'Snoozed task', title, null,
          repeat ? ReminderKind.dueRepeat : ReminderKind.due);
      await FlutterLocalNotificationsPlugin().zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        payload: jsonEncode({'task': taskId, 'dir': dir, 'title': title, if (repeat) 'repeat': true}),
        scheduledDate: tz.TZDateTime.from(until.toUtc(), tz.UTC),
        notificationDetails: repeat ? _dueRepeat : _due,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint('Could not set the snooze reminder: $e');
    }
  }

  /// Replaces all scheduled reminders with [plan], plus the weekly review.
  Future<void> schedule(AppData data) async {
    if (!_ready) return;
    final now = DateTime.now();
    // Rescheduling means up to a few hundred calls into the system, so skip it when nothing a
    // reminder depends on has changed (at least once a day, for the daily and weekly ones).
    final key = scheduleKey(data, now);
    if (key == _lastKey) return;
    _lastKey = key;
    try {
      await _plugin.cancelAllPendingNotifications();
      // Item 114 B: the morning brief and wrap up are set beside the task reminders.
      for (final r in [...plan(data, now), ...dailyHelpers(data, now)]) {
        Future<void> set(AndroidScheduleMode mode) => _plugin.zonedSchedule(
              id: r.id,
              title: r.title,
              body: r.body,
              payload: r.task == null ? r.payload : payloadFor(r, dir),
              // A UTC time is the same moment wherever the phone is.
              scheduledDate: tz.TZDateTime.from(r.when.toUtc(), tz.UTC),
              notificationDetails: switch (r.kind) {
                ReminderKind.due => _due,
                ReminderKind.dueRepeat => _dueRepeat,
                ReminderKind.step => _stepDue,
                ReminderKind.summary => _summary(r.body),
                ReminderKind.slot => _slot,
                ReminderKind.focus => _focusEnd,
                ReminderKind.brief => _daily('brief', 'Morning brief', 'The day ahead, each morning', r.body),
                ReminderKind.wrapUp => _daily('wrapUp', 'Wrap up the day', 'What is left at the end of the day', r.body),
              },
              androidScheduleMode: mode,
            );
        if (r.kind == ReminderKind.focus) {
          // Item 102: a timer should ring on time; without exact alarms it rings when Android lets it.
          try {
            await set(AndroidScheduleMode.exactAllowWhileIdle);
          } catch (_) {
            await set(AndroidScheduleMode.inexactAllowWhileIdle);
          }
        } else {
          await set(AndroidScheduleMode.inexactAllowWhileIdle);
        }
      }
      if (data.weeklyReview) await _weeklyReview(data, now);
    } catch (e) {
      _lastKey = null; // Try again on the next change.
      debugPrint('Could not schedule reminders: $e');
    }
  }

  /// One notification a day listing what is overdue at that moment, for the next 7 days. Each
  /// day is worked out on its own (L3: a repeating one kept showing the list from when it was set),
  /// and the app sets them again whenever anything changes or a new day starts.
  static List<PlannedReminder> dailySummaries(AppData data, DateTime now) {
    final out = <PlannedReminder>[];
    var at = DateTime(now.year, now.month, now.day, data.overdueAt ~/ 60, data.overdueAt % 60);
    if (!at.isAfter(now)) at = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
    for (var i = 0; i < 7; i++) {
      final day = DateTime(at.year, at.month, at.day + i, at.hour, at.minute);
      final overdue =
          data.active.where((t) => t.dueAt != null && t.dueAt!.isBefore(day) && !t.isSnoozed(day)).toList();
      if (overdue.isEmpty) continue;
      final names = overdue.take(4).map((t) => t.title).join(', ');
      out.add(PlannedReminder(i == 0 ? 1 : 2 + i, day, '${overdue.length} task${overdue.length == 1 ? '' : 's'} overdue',
          overdue.length > 4 ? '$names…' : names, null, ReminderKind.summary));
    }
    return out;
  }

  /// Item 114 B: ids of the morning brief and the wrap up, one per day for the next week.
  static int briefId(int day) => 30 + day;
  static int wrapId(int day) => 40 + day;

  /// Item 114 B: the morning brief and the wrap up for the next 7 days, each worked out from the
  /// tasks as they are now (they are set again on every change and each new day).
  static List<PlannedReminder> dailyHelpers(AppData data, DateTime now) {
    final out = <PlannedReminder>[];
    final today = DateTime(now.year, now.month, now.day);
    for (var i = 0; i < 7; i++) {
      final day = DateTime(today.year, today.month, today.day + i);
      if (data.helperOn(Helper.morningBrief)) {
        final at = dailyTime(data, data.briefAt, day);
        if (at != null && at.isAfter(now)) {
          final (title, body) = briefText(data, at);
          out.add(PlannedReminder(briefId(i), at, title, body, null, ReminderKind.brief,
              payload: jsonEncode({'brief': true})));
        }
      }
      if (data.helperOn(Helper.wrapUp)) {
        final at = dailyTime(data, data.wrapAt, day, end: true);
        if (at != null && at.isAfter(now)) {
          final (title, body) = wrapText(data, at);
          out.add(PlannedReminder(wrapId(i), at, title, body, null, ReminderKind.wrapUp,
              payload: jsonEncode({'wrap': true})));
        }
      }
    }
    return out;
  }

  static NotificationDetails _daily(String channel, String name, String about, String body) => NotificationDetails(
        iOS: const DarwinNotificationDetails(),
        android: AndroidNotificationDetails(
          channel,
          name,
          channelDescription: about,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          styleInformation: BigTextStyleInformation(body),
        ),
      );

  static NotificationDetails _summary(String body) => NotificationDetails(
        iOS: const DarwinNotificationDetails(),
        android: AndroidNotificationDetails(
          'overdue',
          'Overdue tasks',
          channelDescription: 'A daily summary of overdue tasks',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          styleInformation: BigTextStyleInformation(body),
        ),
      );

  /// Next time the weekly review is due: the chosen weekday and time, after [now].
  static DateTime nextReview(AppData data, DateTime now) {
    var at = DateTime(now.year, now.month, now.day, data.weeklyAt ~/ 60, data.weeklyAt % 60);
    at = DateTime(at.year, at.month, at.day + (data.weeklyDay - at.weekday) % 7, at.hour, at.minute);
    if (!at.isAfter(now)) at = DateTime(at.year, at.month, at.day + 7, at.hour, at.minute);
    return at;
  }

  /// The words of the weekly review, worked out from the tasks as they are when scheduling
  /// (it is re-scheduled whenever anything changes, so it is up to date as of the last use).
  static (String, String) reviewText(AppData data, DateTime at) {
    final r = Stats(data, at).weekReview(at);
    String n(int c, String one) => '$c $one${c == 1 ? '' : 's'}';
    return (
      'Weekly review: ${r.done} done, ${r.added} added',
      [
        'Last 7 days: ${n(r.added, 'task')} added, ${r.done} ticked off.',
        if (r.overdue > 0) '${n(r.overdue, 'task')} overdue.',
        r.dueNext == 0 ? 'Nothing due in the coming week.' : '${n(r.dueNext, 'task')} due in the coming week.',
      ].join(' '),
    );
  }

  /// One notification a week (day and time from Settings) with last week's numbers.
  Future<void> _weeklyReview(AppData data, DateTime now) async {
    final at = nextReview(data, now);
    final (title, body) = reviewText(data, at);
    await _plugin.zonedSchedule(
      id: 2,
      title: title,
      body: body,
      payload: jsonEncode({'review': true}),
      scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
      notificationDetails: NotificationDetails(
        iOS: const DarwinNotificationDetails(),
        android: AndroidNotificationDetails(
          'review',
          'Weekly review',
          channelDescription: 'Last week\'s numbers and what is coming up',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          styleInformation: BigTextStyleInformation(body),
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  /// Pushes a time inside the quiet hours to when they end.
  static DateTime _afterQuiet(DateTime t, AppData data) {
    final m = t.hour * 60 + t.minute;
    final s = data.quietStart, e = data.quietEnd;
    if (s == e) return t;
    final overnight = s > e;
    final quiet = overnight ? (m >= s || m < e) : (m >= s && m < e);
    if (!quiet) return t;
    final day = overnight && m >= s ? t.day + 1 : t.day;
    return DateTime(t.year, t.month, day, e ~/ 60, e % 60);
  }

  static String _describe(int minutes) => minutes < 60
      ? 'in $minutes min'
      : minutes < 1440
      ? 'in ${minutes ~/ 60} hour${minutes >= 120 ? 's' : ''}'
      : minutes < 10080
      ? 'in ${minutes ~/ 1440} day${minutes >= 2880 ? 's' : ''}'
      : 'in a week';

  static const _due = NotificationDetails(
    iOS: DarwinNotificationDetails(categoryIdentifier: 'due'),
    android: AndroidNotificationDetails(
      'due',
      'Due tasks',
      channelDescription: 'Reminders when a task is due',
      importance: Importance.high,
      priority: Priority.high,
      actions: [
        AndroidNotificationAction('done', 'Done'),
        AndroidNotificationAction('snooze1', '1 hour'),
        AndroidNotificationAction('snoozeEve', 'This evening'),
        AndroidNotificationAction('snoozeTmrw', 'Tomorrow'),
      ],
    ),
  );

  /// Android shows at most three buttons, so a repeating task trades "This evening" and
  /// "Tomorrow" for Skip.
  static const _dueRepeat = NotificationDetails(
    iOS: DarwinNotificationDetails(categoryIdentifier: 'dueRepeat'),
    android: AndroidNotificationDetails(
      'due',
      'Due tasks',
      channelDescription: 'Reminders when a task is due',
      importance: Importance.high,
      priority: Priority.high,
      actions: [
        AndroidNotificationAction('done', 'Done'),
        AndroidNotificationAction('skip', 'Skip'),
        AndroidNotificationAction('snooze1', '1 hour'),
      ],
    ),
  );

  /// A step's reminder: opens its task, with no Done or Snooze buttons (those act on a task).
  /// Item 102: a Day plan block starting, with a button to start the focus timer on it.
  static const _slot = NotificationDetails(
    iOS: DarwinNotificationDetails(categoryIdentifier: 'slot'),
    android: AndroidNotificationDetails(
      'due',
      'Due tasks',
      channelDescription: 'Reminders when a task is due',
      importance: Importance.high,
      priority: Priority.high,
      actions: [AndroidNotificationAction('focus', 'Start focus', showsUserInterface: true)],
    ),
  );

  /// Item 102: a focus round or break ending.
  static const _focusEnd = NotificationDetails(
    iOS: DarwinNotificationDetails(interruptionLevel: InterruptionLevel.timeSensitive),
    android: AndroidNotificationDetails(
      'focusEnd',
      'Focus timer: round and break ends',
      channelDescription: 'When a focus round or break is over',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  static const _stepDue = NotificationDetails(
    iOS: DarwinNotificationDetails(),
    android: AndroidNotificationDetails(
      'due',
      'Due tasks',
      channelDescription: 'Reminders when a task is due',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

}

enum ReminderKind { due, dueRepeat, step, summary, slot, focus, brief, wrapUp }

/// One reminder to set: when, what it says and the task it opens (none for the daily summary).
class PlannedReminder {
  const PlannedReminder(this.id, this.when, this.title, this.body, this.task, this.kind, {this.step, this.payload});

  /// Item 114 B: what a reminder without a task opens when tapped ({"brief": true}...).
  final String? payload;

  final int id;
  final DateTime when;
  final String title;
  final String body;
  final Task? task;
  final ReminderKind kind;

  /// Item 102: the step a Day plan block is for (its "Start focus" button focuses on it).
  final String? step;

  @override
  String toString() => '$title at $when ($body)';
}
