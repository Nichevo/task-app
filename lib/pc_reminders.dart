import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';

import 'daily_helpers.dart';
import 'focus_timer.dart';
import 'holidays.dart';
import 'models.dart';
import 'modes.dart';
import 'pc_window.dart';
import 'reminders.dart';
import 'store.dart';
import 'task_list.dart' show describeMinutes;

/// Item 131: a pop-up in the corner of the screen. What a click on it, or on one of its [buttons],
/// does is a small map that [PcReminders.press] reads.
class PcToast {
  const PcToast(this.id, this.title, this.body, {required this.tap, this.buttons = const []});

  final int id;
  final String title;
  final String body;
  final Map<String, dynamic> tap;
  final List<(String, Map<String, dynamic>)> buttons;

  @override
  String toString() => '$title | $body | ${buttons.map((b) => b.$1).join(', ')}';
}

/// What puts the pop-ups on the screen; tests use their own.
abstract class PcToasts {
  /// Returns false when this PC can't show any.
  Future<bool> start(void Function(Map<String, dynamic> what) onPressed);
  Future<void> show(PcToast toast);

  /// Takes away the ones still in Windows' notification list.
  Future<void> clear();
}

/// Windows' own notifications. The app isn't a Store app, so a click only reaches it while it runs,
/// and nothing can be left with Windows to show later.
class WindowsToasts implements PcToasts {
  final _plugin = FlutterLocalNotificationsPlugin();

  /// Never change these two: Windows keeps the choices made for the app's notifications under them.
  static const _appId = 'TaskBlocks.App';
  static const _clickedId = '0f3c9a52-6d1e-4b8a-9b57-2a7e41c6d830';

  @override
  Future<bool> start(void Function(Map<String, dynamic> what) onPressed) async {
    try {
      final icon = File('${File(Platform.resolvedExecutable).parent.path}\\data\\flutter_assets\\assets\\notification.png');
      final ok = await _plugin.initialize(
        settings: InitializationSettings(
          windows: WindowsInitializationSettings(
            appName: 'Task Blocks',
            appUserModelId: _appId,
            guid: _clickedId,
            iconPath: icon.existsSync() ? icon.path : null,
          ),
        ),
        onDidReceiveNotificationResponse: (r) {
          final what = _read(r.payload);
          if (what != null) onPressed(what);
        },
      );
      return ok ?? false;
    } catch (e) {
      debugPrint('No notifications on this PC: $e');
      return false;
    }
  }

  static Map<String, dynamic>? _read(String? text) {
    try {
      return text == null || text.isEmpty ? null : jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> show(PcToast toast) => _plugin.show(
        id: toast.id,
        title: toast.title,
        body: toast.body,
        payload: jsonEncode(toast.tap),
        notificationDetails: NotificationDetails(
          windows: WindowsNotificationDetails(
            duration: WindowsNotificationDuration.long,
            actions: [
              for (final (label, what) in toast.buttons) WindowsAction(content: label, arguments: jsonEncode(what)),
            ],
          ),
        ),
      );

  @override
  Future<void> clear() => _plugin.cancelAll();
}

/// A reminder put off with "In 1 hour" that the task's own dates won't bring back.
class PcAgain {
  const PcAgain(this.taskId, this.stepId, this.at);

  final String taskId;
  final String? stepId;
  final DateTime at;

  Map<String, dynamic> toJson() => {'task': taskId, 'step': ?stepId, 'at': at.toIso8601String()};

  static PcAgain? tryParse(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse(j['at'] as String? ?? '');
    return at == null || j['task'] is! String ? null : PcAgain(j['task'] as String, j['step'] as String?, at);
  }
}

/// Item 131: this PC's own choices (device settings, never synced).
class PcChoices {
  /// Pop-ups for tasks and steps.
  bool tasks = true;

  /// The morning brief, the wrap-up and the weekly review.
  bool daily = true;

  /// Look on Dropbox for changes just before showing something.
  bool checkFirst = true;

  /// Leave the phone five minutes to have the task ticked or snoozed there.
  bool afterPhone = false;

  /// Open the view, and the window, where they were.
  bool reopen = true;

  /// The day (yyyy-MM-dd) the morning brief last showed here.
  String? briefDay;

  /// Told once that closing the window leaves the app running.
  bool toldRunning = false;

  final again = <PcAgain>[];

  bool get any => tasks || daily;

  void read(Object? j) {
    if (j is! Map) return;
    tasks = j['tasks'] as bool? ?? true;
    daily = j['daily'] as bool? ?? true;
    checkFirst = j['checkFirst'] as bool? ?? true;
    afterPhone = j['afterPhone'] as bool? ?? false;
    reopen = j['reopen'] as bool? ?? true;
    briefDay = j['briefDay'] as String?;
    toldRunning = j['toldRunning'] as bool? ?? false;
    again
      ..clear()
      ..addAll([for (final x in j['again'] as List? ?? []) ?PcAgain.tryParse(x)]);
  }

  /// Only what differs from a new install.
  Map<String, dynamic> toJson() => {
        if (!tasks) 'tasks': false,
        if (!daily) 'daily': false,
        if (!checkFirst) 'checkFirst': false,
        if (afterPhone) 'afterPhone': true,
        if (!reopen) 'reopen': false,
        'briefDay': ?briefDay,
        if (toldRunning) 'toldRunning': true,
        if (again.isNotEmpty) 'again': [for (final a in again) a.toJson()],
      };
}

/// When a reminder shows, and the reminder.
typedef _Due = (DateTime, PlannedReminder);

/// Item 131: reminders on the Windows PC, while the app runs (its window may be closed: it then
/// waits by the clock, see [PcWindow]). What there is to remind about is worked out by [Reminders],
/// the same as on the phone. Here it is looked at again just before it shows, so what was ticked or
/// moved on the phone in the meantime stays away.
class PcReminders extends ChangeNotifier {
  PcReminders(this.store, this.calls, {PcToasts? toasts, PcWindow? window, DateTime Function()? clock})
      : _toasts = toasts ?? WindowsToasts(),
        window = window ?? PcWindow(),
        _now = clock ?? DateTime.now {
    this.window.addListener(notifyListeners);
    this.window.onHidden = _hidden;
  }

  /// For tests: as on Windows.
  @visibleForTesting
  static bool? debugSupported;

  static bool get supported => debugSupported ?? (!kIsWeb && Platform.isWindows);

  final AppStore store;

  /// What the app does when a reminder is opened (set in main.dart, the same as on the phone).
  final Reminders calls;
  final PcToasts _toasts;
  final PcWindow window;
  final DateTime Function() _now;

  AppData get data => store.data;
  PcChoices get choices => store.pcChoices;

  /// How long the phone goes first, with [PcChoices.afterPhone].
  static const phoneFirst = Duration(minutes: 5);

  /// Later than this, the PC was asleep when it should have shown.
  static const _late = Duration(minutes: 10);

  /// More than this many at once become one pop-up.
  static const _most = 3;

  /// The timer never waits longer, as it stands still while the PC sleeps.
  static const _step = Duration(seconds: 30);

  /// Whether Windows takes notifications from the app; null until asked.
  bool? works;

  /// Everything up to here has been looked at.
  late DateTime _seen = _now();

  /// What a focus round or mode holds back.
  final _held = <_Due>[];

  /// The end of the running focus round or break.
  _Due? _focus;
  Timer? _timer;
  Timer? _soon;
  Timer? _poll;
  bool _busy = false;
  bool _closed = false;

  Future<void> start() async {
    works = await _toasts.start(press);
    if (_closed) return;
    // Buttons of an earlier run no longer do anything.
    if (works!) await _toasts.clear().catchError(_failed);
    await window.load();
    if (_closed) return;
    _seen = _now();
    store.addListener(_onChange);
    _poll = Timer.periodic(const Duration(minutes: 5), (_) {
      if (choices.any) unawaited(store.pollDropbox(unlessWithin: const Duration(minutes: 4)));
    });
    notifyListeners();
    await _lateBrief();
    _arm();
  }

  /// The app is closing for good.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    store.removeListener(_onChange);
    for (final t in [_timer, _soon, _poll]) {
      t?.cancel();
    }
    if (works ?? false) await _toasts.clear().catchError(_failed);
  }

  static void _failed(Object e) => debugPrint('PC reminders: $e');

  void set({bool? tasks, bool? daily, bool? checkFirst, bool? afterPhone, bool? reopen}) {
    final c = choices;
    if (tasks != null) c.tasks = tasks;
    if (daily != null) c.daily = daily;
    if (checkFirst != null) c.checkFirst = checkFirst;
    if (afterPhone != null) c.afterPhone = afterPhone;
    if (reopen != null) {
      c.reopen = reopen;
      unawaited(window.setReopen(reopen));
    }
    _keep();
    _seen = _now();
    _arm();
  }

  void _keep() {
    unawaited(store.saveDeviceSettings());
    notifyListeners();
  }

  void _onChange() {
    _soon ??= Timer(const Duration(milliseconds: 700), () {
      _soon = null;
      if (!_closed && !_busy) _arm();
    });
  }

  // When it is time

  Duration _wait(PlannedReminder r) =>
      choices.afterPhone && r.task != null && r.kind != ReminderKind.focus ? phoneFirst : Duration.zero;

  /// Everything still to show after [from], with the time it shows, soonest first.
  List<_Due> _after(DateTime from) {
    final c = choices;
    final back = c.afterPhone ? from.subtract(phoneFirst) : from;
    final all = <PlannedReminder>[
      if (c.tasks) ...Reminders.plan(data, back, hold: false),
      if (c.tasks)
        for (final a in c.again) ?_againOf(a),
      if (c.daily) ...Reminders.dailyHelpers(data, back),
      // Its words are worked out when it shows.
      if (c.daily && data.weeklyReview)
        PlannedReminder(2, Reminders.nextReview(data, back), '', '', null, ReminderKind.summary, payload: 'review'),
    ];
    return [
      for (final r in all)
        if (r.when.add(_wait(r)) case final at when at.isAfter(from)) (at, r),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
  }

  PlannedReminder? _againOf(PcAgain a) {
    final t = data.active.where((t) => t.id == a.taskId).firstOrNull;
    if (t == null) return null;
    final step = t.steps.where((s) => s.id == a.stepId).firstOrNull;
    if (a.stepId != null && (step == null || step.done)) return null;
    if (t.habit && t.workedOn(a.at)) return null;
    return PlannedReminder(Reminders.taskBase(t.id) + 11, a.at, _putOff, t.title, t,
        t.repeat == null || t.habit ? ReminderKind.due : ReminderKind.dueRepeat,
        step: step?.id);
  }

  /// Item 102: a focus round on something else, or a focus mode that hides the task, holds its
  /// reminders back.
  bool _holds(PlannedReminder r, DateTime now) {
    final t = r.task;
    if (t == null || r.kind == ReminderKind.focus) return false;
    return _roundHolds(t, now) || heldBy(data, t, now, now) != null;
  }

  static bool _roundHolds(Task t, DateTime now) {
    final f = focusNow;
    final end = f?.end;
    return end != null && f!.phase == FocusPhase.focus && now.isBefore(end) && f.taskId != t.id;
  }

  void _arm() {
    _timer?.cancel();
    if (_closed || !(works ?? false) || !choices.any) return;
    final now = _now();
    final ahead = _after(_seen);
    _focus = ahead.where((d) => d.$2.kind == ReminderKind.focus).firstOrNull;
    final wait = _released(now) ? Duration.zero : ahead.firstOrNull?.$1.difference(now) ?? _step;
    _timer = Timer(wait > _step ? _step : (wait.isNegative ? Duration.zero : wait), () => unawaited(look()));
  }

  bool _released(DateTime now) => _held.any((d) => !_holds(d.$2, now));

  /// Shows what has come up since the last look.
  @visibleForTesting
  Future<void> look() async {
    if (_busy || _closed) return;
    final now = _now();
    // The clock was put back: start from there.
    if (now.isBefore(_seen)) _seen = now;
    bool past(_Due? d) => d != null && !d.$1.isAfter(now);
    if (!_released(now) && !past(_focus) && !past(_after(_seen).firstOrNull)) {
      _seen = now;
      return _arm();
    }
    _busy = true;
    try {
      // The end of a round or break: at once, as the timer itself has moved on by now.
      if (_focus case (final at, final r) when !at.isAfter(now)) {
        _focus = null;
        if (now.difference(at) <= _late) await _toasts.show(toastFor(r, now)).catchError(_failed);
      }
      if (choices.checkFirst || choices.afterPhone) await _fresh();
      if (_closed) return;
      final due = [
        for (final d in _after(_seen))
          if (!d.$1.isAfter(now) && d.$2.kind != ReminderKind.focus) d,
      ];
      _seen = now;

      // What was held back and still counts.
      final back = <_Due>[];
      if (_held.isNotEmpty) {
        final first = _held.map((d) => d.$1).reduce((a, b) => a.isBefore(b) ? a : b);
        final still = {for (final (at, r) in _after(first.subtract(const Duration(seconds: 1)))) (r.id, at)};
        _held.removeWhere((d) => !still.contains((d.$2.id, d.$1)));
        back.addAll(_held.where((d) => !_holds(d.$2, now)));
        _held.removeWhere((d) => !_holds(d.$2, now));
      }
      for (final d in [...due]) {
        if (!_holds(d.$2, now)) continue;
        due.remove(d);
        // A habit just pauses.
        if (!d.$2.task!.habit) _held.add(d);
      }
      Reminders.heldForFocus = _held.where((d) => _roundHolds(d.$2.task!, now)).length;

      for (final t in _toastsFor(due, back, now)) {
        await _toasts.show(t).catchError(_failed);
      }
      final again = choices.again.length;
      choices.again.removeWhere(
          (a) => !a.at.isAfter(now) && [...due, ...back].any((d) => d.$2.title == _putOff && d.$2.task!.id == a.taskId && d.$2.step == a.stepId));
      final brief = due.any((d) => d.$2.kind == ReminderKind.brief);
      if (brief) choices.briefDay = dayKey(now);
      if (brief || again != choices.again.length) _keep();
    } catch (e) {
      _failed(e);
      _seen = now;
    } finally {
      _busy = false;
      _arm();
    }
  }

  /// The newest from Dropbox, but never holding a reminder up for more than ten seconds.
  Future<void> _fresh() async {
    await Future.any([_synced(), Future<void>.delayed(const Duration(seconds: 10))]);
  }

  Future<void> _synced() async {
    await store.pollDropbox();
    // One that was running already.
    for (var i = 0; store.syncing && i < 50; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// The PC came on after the time of the morning brief: it still shows, for four hours.
  Future<void> _lateBrief() async {
    final now = _now();
    if (!choices.daily || !(works ?? false) || !data.helperOn(Helper.morningBrief)) return;
    if (choices.briefDay == dayKey(now)) return;
    final at = dailyTime(data, data.briefAt, now);
    if (at == null || at.isAfter(now) || now.difference(at) > _briefLasts) return;
    await _fresh();
    if (_closed) return;
    choices.briefDay = dayKey(now);
    _keep();
    await _toasts.show(_brief(now)).catchError(_failed);
  }

  static const _briefLasts = Duration(hours: 4);

  // What it says

  /// The pop-ups for what is [due] and what a focus round or mode held [back].
  List<PcToast> _toastsFor(List<_Due> due, List<_Due> back, DateTime now) {
    final keep = <Object, PlannedReminder>{};
    var asleep = false;
    for (final (at, r) in [...back, ...due]) {
      final late = now.difference(at);
      final gone = switch (r.kind) {
        ReminderKind.brief => late > _briefLasts,
        ReminderKind.wrapUp => dayKey(at) != dayKey(now),
        _ => false,
      };
      if (gone) continue;
      // Of several about one task or step, such as its nudges, the last one says it all.
      final about = r.task == null ? r.id : (r.task!.id, r.step);
      keep.remove(about);
      keep[about] = r;
      if (late > _late && r.task != null && back.isEmpty) asleep = true;
    }
    final tasks = [for (final r in keep.values) if (r.task != null) r];
    final many = tasks.length > _most;
    return [
      for (final r in keep.values)
        if (!many || r.task == null) toastFor(r, now),
      if (many)
        PcToast(
          _manyId,
          '${tasks.length} reminders${back.isNotEmpty ? ' held back till now' : asleep ? ' while this PC was asleep' : ''}',
          _names(tasks.map(_nameOf), 5),
          tap: const {'do': 'show'},
          buttons: const [('Open Task Blocks', {'do': 'show'})],
        ),
    ];
  }

  static const _manyId = 20, _runningId = 21;

  static String _nameOf(PlannedReminder r) =>
      r.task!.steps.where((s) => s.id == r.step).firstOrNull?.title ?? r.task!.title;

  @visibleForTesting
  PcToast toastFor(PlannedReminder r, DateTime now) {
    switch (r.kind) {
      case ReminderKind.brief:
        return _brief(now);
      case ReminderKind.wrapUp:
        final (title, _) = wrapText(data, now);
        final open = leftOpen(data, now);
        return PcToast(r.id, title,
            open.isEmpty ? 'See what tomorrow holds.' : '${_names(open.map((t) => t.title))}.',
            tap: const {'do': 'wrap'}, buttons: const [('Wrap up', {'do': 'wrap'})]);
      case ReminderKind.focus:
        return PcToast(r.id, r.title, r.body,
            tap: const {'do': 'focus'}, buttons: const [('Open the timer', {'do': 'focus'})]);
      case ReminderKind.summary when r.payload == 'review':
        final (title, body) = Reminders.reviewText(data, now);
        return PcToast(r.id, title, body,
            tap: const {'do': 'review'}, buttons: const [('Open the review', {'do': 'review'})]);
      case ReminderKind.summary:
        // The overdue ones of the day.
        return PcToast(r.id, r.title, r.body,
            tap: const {'do': 'overdue'}, buttons: const [('See them', {'do': 'overdue'})]);
      case ReminderKind.due || ReminderKind.dueRepeat || ReminderKind.step || ReminderKind.slot:
        final t = r.task!;
        final slot = r.kind == ReminderKind.slot
            ? t.slots.where((s) => Reminders.slotReminderId(s.id) == r.id).firstOrNull
            : null;
        Map<String, dynamic> what(String what) => {
              'do': what,
              'task': t.id,
              'step': ?r.step,
              'slot': ?slot?.id,
              // A repeating task may have moved on by the time an old pop-up is clicked.
              'due': ?t.dueAt?.toIso8601String(),
            };
        return PcToast(r.id, _nameOf(r), _taskBody(r, slot, now), tap: what('open'), buttons: [
          ('Done', what('done')),
          if (r.kind == ReminderKind.dueRepeat && r.step == null) ('Skip', what('skip')),
          ('In 1 hour', what('later')),
          ('Open', what('open')),
        ]);
    }
  }

  /// "Planned for 13:00. Work, 30 min, one day late."
  String _taskBody(PlannedReminder r, TimeSlot? slot, DateTime now) {
    final t = r.task!;
    final hm = DateFormat('HH:mm');
    String on(DateTime d) => dayKey(d) == dayKey(now) ? hm.format(d) : DateFormat('EEE d MMM, HH:mm').format(d);
    final step = t.steps.where((s) => s.id == r.step).firstOrNull;
    final due = step == null ? t.dueAt : step.dueAt;
    final dates = t.habit
        ? 'Habit for today.'
        : due == null
            ? ''
            : now.difference(due).inMinutes.abs() < 2
                ? 'Due now.'
                : '${due.isBefore(now) ? 'Was due' : 'Due'} ${on(due)}.';
    final lead = switch (r.title) {
      _ when r.kind == ReminderKind.slot => 'Planned for ${hm.format(r.when)}.',
      _putOff || 'Snoozed task' => 'You asked to be reminded again. $dates'.trim(),
      'Still to do' => 'Still to do. $dates',
      _ when r.title.startsWith('Deadline') => 'Deadline ${on(t.deadline ?? r.when)}.',
      _ => dates,
    };
    final minutes = slot?.minutes ?? (step == null ? t.estimate : null);
    final late = due == null ? 0 : _days(due, now);
    final rest = [
      ?data.category(t.categoryId)?.name,
      if (minutes != null && minutes > 0) describeMinutes(minutes),
      if (late > 0 && !t.habit) late == 1 ? 'one day late' : '$late days late',
    ].join(', ');
    return [
      if (step != null) 'Part of ${t.title}.',
      if (lead.isNotEmpty) lead,
      if (rest.isNotEmpty) '${rest[0].toUpperCase()}${rest.substring(1)}.',
    ].join(' ');
  }

  /// Whole days from [due] to [now], by the calendar.
  static int _days(DateTime due, DateTime now) => DateTime.utc(now.year, now.month, now.day)
      .difference(DateTime.utc(due.year, due.month, due.day))
      .inDays;

  static String _names(Iterable<String> all, [int most = 3]) =>
      all.length > most ? '${all.take(most).join(', ')} and ${all.length - most} more' : all.join(', ');

  /// "5 tasks today, 2 overdue. First: Demand forecast for Q1 at 09:45."
  PcToast _brief(DateTime now) {
    final items = dayItems(data, now);
    final meetings = items.where((i) => i.meeting).length;
    final today = {
      for (final t in dueOn(data, now)) t.id,
      for (final t in data.active)
        if (t.slots.any((s) => s.doneAt == null && dayKey(s.start) == dayKey(now))) t.id,
    }.length;
    final overdue = overdueBefore(data, now).length;
    final deadlines = deadlinesOn(data, now);
    final first = items.where((i) => !i.start.isBefore(now)).firstOrNull;
    final counts = [
      if (meetings > 0) '$meetings meeting${meetings == 1 ? '' : 's'}',
      if (today > 0) '$today task${today == 1 ? '' : 's'}',
    ].join(' and ');
    final body = [
      if (Holidays.nameOf(now) case final h?) '$h today.',
      '${counts.isEmpty ? 'Nothing planned today' : '$counts today'}${overdue > 0 ? ', $overdue overdue' : ''}.',
      if (deadlines.isNotEmpty) 'Deadline today: ${_names(deadlines.map((t) => t.title))}.',
      if (first != null) 'First: ${first.title} at ${DateFormat('HH:mm').format(first.start)}.',
    ].join(' ');
    return PcToast(Reminders.briefId(0), now.hour < 12 ? 'Good morning' : 'Your day', body,
        tap: const {'do': 'today'},
        buttons: [
          const ('See today', {'do': 'today'}),
          if (data.helperOn(Helper.planMyDay)) const ('Plan my day', {'do': 'plan'}),
        ]);
  }

  // What a click does

  static const _putOff = 'Again';

  /// A click on a pop-up or one of its buttons.
  void press(Map<String, dynamic> what) {
    final act = what['do'] as String?;
    void open(void Function()? f) {
      unawaited(window.front());
      f?.call();
    }

    switch (act) {
      case 'show':
        return open(null);
      case 'today':
        return open(calls.onOpenBrief);
      case 'plan':
        return open(calls.onPlanDay);
      case 'wrap':
        return open(calls.onOpenWrapUp);
      case 'review':
        return open(calls.onOpenReview);
      case 'overdue':
        return open(calls.onOpenOverdue);
      case 'focus':
        return open(calls.onOpenFocus);
      case 'settings':
        return open(calls.onOpenSettings);
    }
    final id = what['task'] as String?;
    final t = data.active.where((t) => t.id == id).firstOrNull;
    if (act == 'open') return open(id == null ? null : () => calls.onOpenTask?.call(id));
    // Ticked, or gone on to its next date, since the pop-up came.
    if (t == null || (what['due'] as String?) != t.dueAt?.toIso8601String()) return;
    final step = t.steps.where((s) => s.id == what['step']).firstOrNull;
    final slot = t.slots.where((s) => s.id == what['slot']).firstOrNull;
    if (what['step'] != null && (step == null || step.done)) return;
    if (what['slot'] != null && (slot == null || slot.doneAt != null)) return;
    final now = _now();
    switch (act) {
      case 'done':
        if (slot != null) {
          store.tickSlot(t, slot, now: now);
        } else if (step != null) {
          store.toggleStep(t, step);
        } else if (t.habit) {
          store.setWorked(t, now, true);
        } else {
          store.tickFromOutside(t.id);
        }
      case 'skip':
        if (t.repeat != null && store.canSkip(t)) store.skip(t, at: now);
      case 'later':
        _later(t, step, slot, now);
    }
  }

  /// "In 1 hour": a planned time moves there, a task is snoozed, and anything else is kept here.
  void _later(Task t, TaskStep? step, TimeSlot? slot, DateTime now) {
    final at = now.add(const Duration(hours: 1));
    if (slot != null) {
      final snap = data.dayPlan.snap;
      final to = DateTime(at.year, at.month, at.day, at.hour, (at.minute / snap).round() * snap);
      final by = to.difference(slot.start);
      // Steps planned inside it go along.
      final inside = slot.stepId != null
          ? const <TimeSlot>[]
          : [
              for (final s in t.slots)
                if (s.stepId != null && s.doneAt == null && !s.start.isBefore(slot.start) && !s.end.isAfter(slot.end)) s,
            ];
      for (final s in [slot, ...inside]) {
        s.start = s.start.add(by);
      }
      store.changed(task: t);
      return;
    }
    final due = t.dueAt;
    if (step == null && !t.habit) store.snooze(t, at);
    // The end of a snooze only reminds again once the task is due.
    if (step != null || t.habit || due == null || !at.isAfter(due)) {
      choices.again
        ..removeWhere((a) => a.taskId == t.id && a.stepId == step?.id)
        ..add(PcAgain(t.id, step?.id, at));
      _keep();
      _arm();
    }
  }

  /// The window was closed and the app waits by the clock: said once.
  void _hidden() {
    if (choices.toldRunning || !(works ?? false)) return;
    choices.toldRunning = true;
    _keep();
    unawaited(_toasts
        .show(const PcToast(
          _runningId,
          'Task Blocks is still running',
          'It waits by the clock so it can remind you. Click its icon there to open it, or right-click to quit.',
          tap: {'do': 'show'},
          buttons: [('OK', {'do': 'ok'}), ('Change this', {'do': 'settings'})],
        ))
        .catchError(_failed));
  }
}
