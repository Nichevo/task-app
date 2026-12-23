import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint;

import 'changelog.dart';
import 'focus_timer.dart';
import 'holidays.dart';
import 'modes.dart';
import 'native.dart' show CalendarEvent;
import 'work_meetings.dart';

/// Item 72: what happens to the tasks after one that moves later on the Gantt chart.
enum GanttPush { ask, always, never }

/// Item 78: how often a habit is meant to happen.
enum HabitGoal {
  daily('Every day'),
  perWeek('Times a week'),
  weekdays('On chosen days');

  const HabitGoal(this.label);
  final String label;
}

/// A day as yyyy-MM-dd (item 75's worked days).
String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Item 121: one unbroken stretch on the focus timer: when it started, whole minutes, and the
/// focus mode it was in ([everythingId] for none).
class FocusStretch {
  const FocusStretch(this.start, this.minutes, {this.mode});

  final DateTime start;
  final int minutes;
  final String? mode;

  List<Object?> toJson() => [start.toIso8601String(), minutes, if (mode != null) mode];

  static FocusStretch? tryParse(Object? j) {
    if (j is! List || j.length < 2 || j[0] is! String || j[1] is! num) return null;
    final start = DateTime.tryParse(j[0] as String);
    if (start == null) return null;
    return FocusStretch(start, (j[1] as num).toInt(), mode: j.length > 2 && j[2] is String ? j[2] as String : null);
  }
}

/// A single task. Active tasks have [closedAt] == null.
class Task {
  Task({
    required this.id,
    required this.title,
    required this.createdAt,
    this.notes = '',
    this.dueAt,
    this.deadline,
    this.closedAt,
    this.categoryId,
    this.starred = false,
    this.alwaysShow = false,
    this.snoozedUntil,
    this.afterTaskId,
    this.readyAt,
    this.repeat,
    this.remindBefore,
    List<TaskStep>? steps,
    this.eventId,
    this.sourceRef,
    this.splitFrom,
    this.matrixBox,
    this.waitingOn,
    this.source,
    this.addedWhere,
    this.doneWhere,
    this.estimate,
    this.actual,
    this.seriesId,
    this.place,
    this.placeLeave = false,
    this.kanban = false,
    this.stageId,
    List<StageMove>? moves,
    this.stepsOnBoard = false,
    List<TaskEmail>? emails,
    this.gantt = false,
    this.startAt,
    this.takesDays,
    this.takesMinutes,
    this.countWeekends,
    List<String>? alsoAfter,
    this.lagDays,
    this.milestone = false,
    this.progress,
    this.planStart,
    this.planDue,
    Set<String>? worked,
    Map<String, int>? focus,
    List<FocusStretch>? focusLog,
    this.workedAt,
    this.habit = false,
    this.habitGoal = HabitGoal.daily,
    this.habitTimes = 3,
    Set<int>? habitDays,
    this.habitFreeMiss = true,
    this.habitRemind,
    List<String>? habitPauses,
    this.dayPlan = false,
    List<TimeSlot>? slots,
    List<String>? tags,
    DateTime? updatedAt,
    Map<String, dynamic>? extra,
  })  : steps = steps ?? [],
        tags = tags ?? [],
        slots = slots ?? [],
        alsoAfter = alsoAfter ?? [],
        worked = worked ?? {},
        focus = focus ?? {},
        focusLog = focusLog ?? [],
        habitDays = habitDays ?? {1, 2, 3, 4, 5},
        habitPauses = habitPauses ?? [],
        moves = moves ?? [],
        emails = emails ?? [],
        extra = extra ?? {},
        updatedAt = updatedAt ?? createdAt;

  /// Item 62: fields written by a newer version of the app that this one doesn't know. Kept
  /// and written back unchanged, so an older device never drops newer data when it syncs.
  final Map<String, dynamic> extra;

  static const _known = {
    'id', 'title', 'notes', 'createdAt', 'dueAt', 'closedAt', 'updatedAt', 'categoryId', 'starred',
    'snoozedUntil', 'afterTaskId', 'readyAt', 'repeat', 'remindBefore', 'steps', 'eventId', 'source',
    'addedWhere', 'doneWhere', 'estimate', 'actual', 'series', 'place', 'placeLeave', 'kanban', 'stage', 'moves',
    'stepsBoard', 'emails', 'ref', 'box', 'waiting', 'splitFrom', 'gantt', 'start', 'takes', 'takesMin', 'weekends',
    'alsoAfter', 'lag', 'milestone', 'progress', 'planStart', 'planDue', 'worked', 'wAt',
    'habit', 'hGoal', 'hTimes', 'hDays', 'hFree', 'hRemind', 'hPauses', 'dayPlan', 'slots', 'always', 'focus',
    'where', 'driveBefore', 'driveAfter', 'tags', 'timing', 'deadline', 'focusLog',
  };

  final String id;
  String title;
  String notes;
  final DateTime createdAt;
  DateTime? dueAt;

  /// Item 119: the date it really has to be done by, set by hand and never moved by the app. With
  /// one, [dueAt] is the planned finish, which the Gantt chart may shift. Null: [dueAt] is both.
  DateTime? deadline;
  DateTime? closedAt;

  /// The date to hold it to: the deadline, or the due date when it has none.
  DateTime? get finalDue => deadline ?? dueAt;

  /// The next date to have it done for: the due date or the deadline, whichever comes first.
  DateTime? get dueBy {
    final due = dueAt, last = deadline;
    if (due == null || last == null) return due ?? last;
    return last.isBefore(due) ? last : due;
  }

  /// Still open and planned to finish after its deadline.
  bool get planPastDeadline => closedAt == null && deadline != null && dueAt != null && dueAt!.isAfter(deadline!);

  /// The [TaskCategory] it belongs to; null for none.
  String? categoryId;

  /// Item 107: free-form tags ("meeting", "coding"), without the "#", each once whatever the
  /// case. A task has one category but any number of tags. See tags.dart.
  final List<String> tags;

  /// Starred tasks are kept at the top of their list or category.
  bool starred;

  /// Item 102: shows in every focus mode, even one that hides its category.
  bool alwaysShow;

  /// Hidden from the main list until this time.
  DateTime? snoozedUntil;

  /// This task waits for that one to be ticked off ("comes after").
  String? afterTaskId;

  /// When it stopped waiting for [afterTaskId]; its colour starts green again from here.
  DateTime? readyAt;

  /// How it comes back after being ticked off; null if it doesn't repeat.
  Repeat? repeat;

  /// Extra reminder this many minutes before the due time; null uses the default from Settings.
  int? remindBefore;

  /// Checklist of steps inside this task.
  final List<TaskStep> steps;

  /// The calendar event this task was made from, so it isn't offered twice.
  String? eventId;

  /// Item 48: the sending tool's own id for it (an email's Gmail id, a Zapier item...), so the
  /// same thing is never added twice, even by two devices at once. See [mergeData].
  String? sourceRef;

  /// Item 61: the task it was split out of (a step turned into a task of its own).
  String? splitFrom;

  /// Item 60: the urgent / important box it is in ([MatrixBox] id), or null when it isn't on
  /// the matrix. Only tasks put there show on it.
  String? matrixBox;

  /// Item 60: who or what a Delegate task is waiting on.
  String? waitingOn;

  /// How the task got into the app: one of the [TaskSource] names, or another name sent by an
  /// outside tool. Null for tasks made before sources were recorded ("Unknown").
  String? source;

  /// Where the phone was when the task was added and when it was ticked off (if location
  /// recording is on in Settings). Kept for place-based reminders later.
  GeoPoint? addedWhere;
  GeoPoint? doneWhere;

  /// About how long it takes, in minutes; null if not given.
  int? estimate;

  /// Item 114 B: how long it really took, in minutes, as confirmed when it was ticked off (or
  /// the recorded time when nobody was asked); null before then.
  int? actual;

  /// The first task of a repeating series; every repeat carries it so the series can be
  /// counted together. Null on the first one (its own id is the series).
  String? seriesId;

  String get series => seriesId ?? id;

  /// Name of a saved place (Settings, Places) to be reminded at; places themselves stay on the
  /// phone, so only the name travels with the task.
  String? place;

  /// Remind when leaving [place] instead of arriving.
  bool placeLeave;

  /// 1.12.5: where the task happens (an address, a saved place or a pin), apart from any place
  /// reminder. Synced.
  TaskWhere? where;

  /// Minutes of driving before and after each planned time (Day plan). Null = suggested from the
  /// distance when [where] has a pin; 0 = none.
  int? driveBefore, driveAfter;

  /// On the Kanban board (item 52).
  bool kanban;

  /// The [KanbanStage] it is in. Kept when taken off the board, so it goes back there.
  String? stageId;

  /// Every move between stages, oldest first. Never rewritten; synced by joining both copies.
  final List<StageMove> moves;

  /// Item 56: its checklist steps are cards on the board too, each moving through the stages
  /// on its own.
  bool stepsOnBoard;

  /// Item 55: emails attached to it (or that it was made from), newest last.
  final List<TaskEmail> emails;

  /// Item 72: on the Gantt chart. Only tasks put there show on it.
  bool gantt;

  /// Item 72: the day work starts (the bar's left end). Whole days; the time is ignored.
  DateTime? startAt;

  /// Item 72: how many days the work takes, and whether Saturdays and Sundays count ([countWeekends]
  /// null = the default in Settings). With a start it gives the expected end, which can differ
  /// from [dueAt].
  int? takesDays;
  bool? countWeekends;

  /// 1.12.10: when the length was given in hours, those hours (in minutes); [takesDays] is then
  /// the working days they fill. Only counts while [takesDays] still matches (see takesHours in
  /// gantt.dart).
  int? takesMinutes;

  /// Item 72: more tasks this one waits for, besides [afterTaskId] (which older app versions read).
  final List<String> alsoAfter;

  /// Item 72: days to wait after the task(s) it comes after end.
  int? lagDays;

  /// Item 72: a one-day marker, drawn as a diamond.
  bool milestone;

  /// Item 114 D: when it should happen on the Gantt chart, a [Timing] id (null = as it always
  /// has: its own dates, pushed later only).
  String? timing;

  /// Item 72: 0 to 100 set by hand; null = worked out from the steps.
  int? progress;

  /// Item 72: the dates when it first went on the chart, kept to show slips.
  DateTime? planStart;
  DateTime? planDue;

  /// Item 75: the days (yyyy-MM-dd) it was worked on, ticked without finishing it.
  final Set<String> worked;

  /// Item 102: minutes on the focus timer, by day (yyyy-MM-dd).
  final Map<String, int> focus;

  /// Item 121: each unbroken stretch on the focus timer (from 1.14.3 on), oldest first, for the
  /// analysis export. [focus] has the minutes of every version.
  final List<FocusStretch> focusLog;

  /// Item 88: when today's day was last ticked as worked, so an undated task's colour can start
  /// again from that moment (the days in [worked] only hold the date).
  DateTime? workedAt;

  /// Item 78: a habit is never ticked off; its days are ticked instead (in [worked]).
  bool habit;
  HabitGoal habitGoal;

  /// For [HabitGoal.perWeek]: how many days a week.
  int habitTimes;

  /// For [HabitGoal.weekdays]: which days (DateTime.monday..sunday).
  final Set<int> habitDays;

  /// One missed day a week doesn't break an every-day streak.
  bool habitFreeMiss;

  /// Minutes after midnight for a reminder on days it isn't ticked yet; null = none.
  int? habitRemind;

  /// Paused spells as "yyyy-MM-dd/yyyy-MM-dd"; the last one has no end while paused.
  final List<String> habitPauses;

  bool get habitPaused => habitPauses.isNotEmpty && habitPauses.last.endsWith('/');

  /// Item 101: on the Day plan, waiting in its "To plan" tray until it has a time.
  bool dayPlan;

  /// Item 101: its planned times on the Day plan, for the whole task or one of its steps
  /// ([TimeSlot.stepId]). A task can have several, on one day or more.
  final List<TimeSlot> slots;

  /// Item 101: the planned times of the whole task (not of a step).
  Iterable<TimeSlot> get ownSlots => slots.where((s) => s.stepId == null);

  /// Item 101: the planned times of step [s].
  Iterable<TimeSlot> slotsOf(TaskStep s) => slots.where((x) => x.stepId == s.id);

  /// Item 75: whether [day] is ticked as worked.
  bool workedOn(DateTime day) => worked.contains(dayKey(day));

  /// Item 75: days ticked in the week (Monday to Sunday) holding [day].
  int workedInWeek(DateTime day) {
    final monday = DateTime(day.year, day.month, day.day - (day.weekday - 1));
    return [for (var i = 0; i < 7; i++) DateTime(monday.year, monday.month, monday.day + i)].where(workedOn).length;
  }

  /// Every task this one comes after: [afterTaskId] first, then [alsoAfter].
  List<String> get afterIds => [?afterTaskId, ...alsoAfter.where((id) => id != afterTaskId)];

  /// Done share for the chart: set by hand, else from the steps (0 when it has none).
  double get progressShare => progress != null
      ? progress!.clamp(0, 100) / 100
      : steps.isEmpty
          ? 0
          : steps.fold(0.0, (a, s) => a + s.share) / steps.length;

  /// The steps showing on the board: none unless the task is on it with [stepsOnBoard] on.
  List<TaskStep> get boardSteps => kanban && stepsOnBoard ? steps : const [];

  /// When it went into its current stage (null when not on the board or never moved).
  DateTime? get stageSince => kanban && moves.isNotEmpty ? moves.last.at : null;

  int get stepsDone => steps.where((s) => s.done).length;

  /// Last time anything about this task changed; the newer copy wins when syncing.
  DateTime updatedAt;

  void touch() => updatedAt = DateTime.now().toUtc();

  bool isSnoozed(DateTime now) => snoozedUntil != null && snoozedUntil!.isAfter(now);

  /// When the colour clock started: creation, or later if it was waiting or snoozed. Item 88: a
  /// task with no due date starts again (green) from the last time it was ticked as worked.
  DateTime colourStart(DateTime now) {
    var start = createdAt;
    for (final d in [readyAt, snoozedUntil, if (dueAt == null) lastWorked(now)]) {
      if (d != null && d.isAfter(start) && !d.isAfter(now)) start = d;
    }
    return start;
  }

  /// Item 88: the latest moment up to [now] it was ticked as worked: [workedAt] when that day is
  /// still ticked, otherwise the start of the latest ticked day (ticked from a widget, say).
  DateTime? lastWorked(DateTime now) {
    final today = dayKey(now);
    String? latest;
    for (final k in worked) {
      if (k.compareTo(today) <= 0 && (latest == null || k.compareTo(latest) > 0)) latest = k;
    }
    if (latest == null) return null;
    final at = workedAt;
    if (at != null && dayKey(at) == latest && !at.isAfter(now)) return at;
    return DateTime.tryParse(latest);
  }

  /// A fresh copy for the next time a repeating task comes round.
  /// Item 117: [early] says what a tick well before the due date does (see [EarlyTick]).
  Task? nextRepeat(DateTime completedAt, {EarlyTick early = EarlyTick.moveOn}) {
    final r = repeat!;
    // Item 119: with a deadline the rule counts from that, as the planned finish may have moved.
    final due = finalDue;
    final (nextDue, rule) = due != null && early != EarlyTick.moveOn && r.isEarly(due, completedAt)
        ? (early == EarlyTick.keepDate ? (due, r) : r.fromTick(due, completedAt))
        : r.next(due: due, completedAt: completedAt);
    // Item 114 F: a series with an end stops there.
    if (!r.allows(nextDue)) return null;
    final next = Task.create(title)
      ..notes = notes
      ..categoryId = categoryId
      ..starred = starred
      ..repeat = r.left == null ? rule : rule.copyWith(left: r.left! - 1)
      ..remindBefore = remindBefore
      ..estimate = estimate
      ..place = place
      ..placeLeave = placeLeave
      ..seriesId = series
      ..stepsOnBoard = stepsOnBoard
      ..matrixBox = matrixBox
      ..source = TaskSource.repeat;
    next.tags.addAll(tags);
    // Each repeat starts with the checklist unticked. Step dates (item 61) keep their distance
    // from the task's due date; without one to measure from they are left off.
    final shift = due == null ? null : shiftBetween(due, nextDue);
    next.dueAt = deadline == null || shift == null || dueAt == null ? nextDue : shift(dueAt!);
    if (deadline != null) {
      next.deadline = nextDue;
      // A plan that ran late this time starts out on time the next.
      if (next.dueAt!.isAfter(nextDue)) next.dueAt = nextDue;
    }
    // Item 72: the next copy stays on the Gantt chart, its start the same distance before its due.
    next
      ..gantt = gantt
      ..takesDays = takesDays
      ..takesMinutes = takesMinutes
      ..countWeekends = countWeekends
      ..milestone = milestone
      ..timing = timing
      ..startAt = startAt == null || shift == null ? null : shift(startAt!);
    next.steps.addAll([
      for (final st in steps)
        TaskStep.create(st.title)
          ..note = st.note
          ..tags.addAll(st.tags)
          ..remindBefore = st.remindBefore
          ..dueAt = st.dueAt == null || shift == null ? null : shift(st.dueAt!)
          // Item 116: and its place in the plan: start, length and when it should happen.
          ..startAt = st.startAt == null || shift == null ? null : shift(st.startAt!)
          ..takesDays = st.takesDays
          ..takesMinutes = st.takesMinutes
          ..timing = st.timing,
    ]);
    final newStep = {for (var i = 0; i < steps.length; i++) steps[i].id: next.steps[i].id};
    for (var i = 0; i < steps.length; i++) {
      next.steps[i].afterIds.addAll([for (final id in steps[i].afterIds) ?newStep[id]]);
    }
    // Item 101: the next copy stays on the Day plan, its times moved by as much as its due date
    // (a weekly review at 15:15 stays at 15:15 a week later). Without a due date to measure from
    // they are left off.
    next.dayPlan = dayPlan;
    if (shift != null) {
      for (final sl in slots) {
        if (sl.stepId != null && !newStep.containsKey(sl.stepId)) continue;
        next.slots.add(TimeSlot.create(shift(sl.start), sl.minutes,
            stepId: sl.stepId == null ? null : newStep[sl.stepId], gapAfter: sl.gapAfter, shared: sl.shared)
          ..part = sl.part);
      }
    }
    return next;
  }

  factory Task.create(String title, {String source = TaskSource.typed}) => Task(
        id: '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}',
        title: title,
        createdAt: DateTime.now(),
        source: source,
      );

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        'title': title,
        'notes': notes,
        'createdAt': createdAt.toIso8601String(),
        'dueAt': dueAt?.toIso8601String(),
        if (deadline != null) 'deadline': deadline!.toIso8601String(),
        'closedAt': closedAt?.toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        if (categoryId != null) 'categoryId': categoryId,
        if (starred) 'starred': true,
        if (alwaysShow) 'always': true,
        if (snoozedUntil != null) 'snoozedUntil': snoozedUntil!.toIso8601String(),
        if (afterTaskId != null) 'afterTaskId': afterTaskId,
        if (readyAt != null) 'readyAt': readyAt!.toIso8601String(),
        if (repeat != null) 'repeat': repeat!.toJson(),
        if (remindBefore != null) 'remindBefore': remindBefore,
        if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
        if (eventId != null) 'eventId': eventId,
        if (sourceRef != null) 'ref': sourceRef,
        if (splitFrom != null) 'splitFrom': splitFrom,
        if (matrixBox != null) 'box': matrixBox,
        if (waitingOn != null && waitingOn!.isNotEmpty) 'waiting': waitingOn,
        if (source != null) 'source': source,
        if (addedWhere != null) 'addedWhere': addedWhere!.toJson(),
        if (doneWhere != null) 'doneWhere': doneWhere!.toJson(),
        if (estimate != null) 'estimate': estimate,
        if (actual != null) 'actual': actual,
        if (seriesId != null) 'series': seriesId,
        if (place != null) 'place': place,
        if (placeLeave) 'placeLeave': true,
        if (where != null) 'where': where!.toJson(),
        if (driveBefore != null) 'driveBefore': driveBefore,
        if (driveAfter != null) 'driveAfter': driveAfter,
        if (kanban) 'kanban': true,
        if (stageId != null) 'stage': stageId,
        if (moves.isNotEmpty) 'moves': moves.map((m) => m.toJson()).toList(),
        if (stepsOnBoard) 'stepsBoard': true,
        if (emails.isNotEmpty) 'emails': emails.map((e) => e.toJson()).toList(),
        if (gantt) 'gantt': true,
        if (startAt != null) 'start': startAt!.toIso8601String(),
        if (takesDays != null) 'takes': takesDays,
        if (takesMinutes != null) 'takesMin': takesMinutes,
        if (countWeekends != null) 'weekends': countWeekends,
        if (alsoAfter.isNotEmpty) 'alsoAfter': alsoAfter,
        if (lagDays != null) 'lag': lagDays,
        if (milestone) 'milestone': true,
        if (timing != null) 'timing': timing,
        if (progress != null) 'progress': progress,
        if (planStart != null) 'planStart': planStart!.toIso8601String(),
        if (planDue != null) 'planDue': planDue!.toIso8601String(),
        if (worked.isNotEmpty) 'worked': worked.toList()..sort(),
        if (focus.isNotEmpty) 'focus': focus,
        if (focusLog.isNotEmpty) 'focusLog': [for (final f in focusLog) f.toJson()],
        if (workedAt != null) 'wAt': workedAt!.toIso8601String(),
        if (habit) 'habit': true,
        if (habit) 'hGoal': habitGoal.name,
        if (habit && habitGoal == HabitGoal.perWeek) 'hTimes': habitTimes,
        if (habit && habitGoal == HabitGoal.weekdays) 'hDays': habitDays.toList()..sort(),
        if (habit && !habitFreeMiss) 'hFree': false,
        if (habitRemind != null) 'hRemind': habitRemind,
        if (habitPauses.isNotEmpty) 'hPauses': habitPauses,
        if (dayPlan) 'dayPlan': true,
        if (slots.isNotEmpty) 'slots': [for (final s in slots) s.toJson()],
        if (tags.isNotEmpty) 'tags': tags,
      };

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        notes: j['notes'] as String? ?? '',
        createdAt: DateTime.parse(j['createdAt'] as String),
        dueAt: _date(j['dueAt']),
        deadline: _date(j['deadline']),
        closedAt: _date(j['closedAt']),
        updatedAt: _date(j['updatedAt']),
        categoryId: j['categoryId'] as String?,
        starred: j['starred'] as bool? ?? false,
        alwaysShow: j['always'] as bool? ?? false,
        snoozedUntil: _date(j['snoozedUntil']),
        afterTaskId: j['afterTaskId'] as String?,
        readyAt: _date(j['readyAt']),
        repeat: j['repeat'] is Map ? Repeat.fromJson(j['repeat'] as Map<String, dynamic>) : null,
        remindBefore: (j['remindBefore'] as num?)?.toInt(),
        steps: [for (final st in j['steps'] as List? ?? []) TaskStep.fromJson(st as Map<String, dynamic>)],
        eventId: j['eventId'] as String?,
        sourceRef: j['ref'] as String?,
        splitFrom: j['splitFrom'] as String?,
        matrixBox: MatrixBox.byId(j['box'] as String?)?.id,
        waitingOn: j['waiting'] as String?,
        // Older calendar tasks are known to be from the calendar even without a source.
        source: j['source'] as String? ?? (j['eventId'] != null ? TaskSource.calendar : null),
        addedWhere: GeoPoint.tryParse(j['addedWhere']),
        doneWhere: GeoPoint.tryParse(j['doneWhere']),
        estimate: (j['estimate'] as num?)?.toInt(),
        actual: (j['actual'] as num?)?.toInt(),
        seriesId: j['series'] as String?,
        place: j['place'] as String?,
        placeLeave: j['placeLeave'] as bool? ?? false,
        kanban: j['kanban'] as bool? ?? false,
        stageId: j['stage'] as String?,
        moves: [for (final m in j['moves'] as List? ?? []) StageMove.fromJson(m as Map<String, dynamic>)],
        stepsOnBoard: j['stepsBoard'] as bool? ?? false,
        emails: [for (final e in j['emails'] as List? ?? []) TaskEmail.fromJson(e as Map<String, dynamic>)],
        gantt: j['gantt'] as bool? ?? false,
        startAt: _date(j['start']),
        takesDays: (j['takes'] as num?)?.toInt(),
        takesMinutes: (j['takesMin'] as num?)?.toInt(),
        countWeekends: j['weekends'] as bool?,
        alsoAfter: [for (final id in j['alsoAfter'] as List? ?? []) ?id as String?],
        lagDays: (j['lag'] as num?)?.toInt(),
        milestone: j['milestone'] as bool? ?? false,
        progress: (j['progress'] as num?)?.toInt(),
        planStart: _date(j['planStart']),
        planDue: _date(j['planDue']),
        worked: {for (final d in j['worked'] as List? ?? []) ?d as String?},
        focus: {
          for (final e in (j['focus'] as Map? ?? {}).entries)
            if (e.value is num) e.key as String: (e.value as num).toInt(),
        },
        focusLog: [
          for (final e in j['focusLog'] is List ? j['focusLog'] as List : const []) ?FocusStretch.tryParse(e),
        ],
        workedAt: _date(j['wAt']),
        habit: j['habit'] as bool? ?? false,
        habitGoal: HabitGoal.values.where((g) => g.name == j['hGoal']).firstOrNull ?? HabitGoal.daily,
        habitTimes: (j['hTimes'] as num?)?.toInt() ?? 3,
        habitDays: j['hDays'] is List ? {for (final d in j['hDays'] as List) (d as num).toInt()} : null,
        habitFreeMiss: j['hFree'] as bool? ?? true,
        habitRemind: (j['hRemind'] as num?)?.toInt(),
        habitPauses: [for (final p in j['hPauses'] as List? ?? []) ?p as String?],
        dayPlan: j['dayPlan'] as bool? ?? false,
        slots: [
          for (final s in j['slots'] as List? ?? [])
            if (s is Map<String, dynamic>) ?TimeSlot.tryParse(s),
        ],
        tags: [
          for (final x in j['tags'] as List? ?? [])
            if (x is String && x.trim().isNotEmpty) x.trim(),
        ],
        extra: unknownFields(j, _known),
      )
        ..timing = j['timing'] as String?
        ..where = TaskWhere.tryParse(j['where'])
        ..driveBefore = (j['driveBefore'] as num?)?.toInt()
        ..driveAfter = (j['driveAfter'] as num?)?.toInt();

  static DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;
}

/// 1.12.5: where a task happens: a name or address, and a pin when known (from a saved place,
/// where the phone was, or an address search).
class TaskWhere {
  const TaskWhere(this.name, {this.lat, this.lng});

  final String name;
  final double? lat, lng;

  bool get pinned => lat != null && lng != null;

  Map<String, dynamic> toJson() => {'name': name, if (pinned) 'lat': lat, if (pinned) 'lng': lng};

  static TaskWhere? tryParse(Object? j) {
    if (j is! Map || j['name'] is! String) return null;
    final lat = j['lat'], lng = j['lng'];
    return TaskWhere(j['name'] as String,
        lat: lat is num && lng is num ? lat.toDouble() : null, lng: lat is num && lng is num ? lng.toDouble() : null);
  }

  @override
  bool operator ==(Object other) => other is TaskWhere && other.name == name && other.lat == lat && other.lng == lng;

  @override
  int get hashCode => Object.hash(name, lat, lng);
}

/// Item 101: a planned time on the Day plan: a start, a length in minutes and the gap to leave
/// after it. Kept on its task (so it syncs with it); [stepId] set when it is for one of the steps.
class TimeSlot {
  TimeSlot({
    required this.id,
    required this.start,
    required this.minutes,
    this.stepId,
    this.gapAfter,
    this.shared = false,
    this.doneAt,
    Map<String, dynamic>? extra,
  }) : extra = extra ?? {};

  factory TimeSlot.create(DateTime start, int minutes, {String? stepId, int? gapAfter, bool shared = false}) => TimeSlot(
        id: 's${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}',
        start: start,
        minutes: minutes,
        stepId: stepId,
        gapAfter: gapAfter,
        shared: shared,
      );

  final String id;
  DateTime start;
  int minutes;

  /// The step it is for; null for the whole task.
  String? stepId;

  /// Minutes to keep free after it; null = the default in Settings.
  int? gapAfter;

  /// "Leave room for other tasks": waiting time (a download, paint drying). Things planned
  /// inside it aren't clashes and its time still counts as free.
  bool shared;

  /// When it was ticked on the Day plan.
  DateTime? doneAt;

  /// Fields from a newer app version, kept as they are (item 62).
  final Map<String, dynamic> extra;

  static const _known = {'id', 'start', 'min', 'step', 'gap', 'shared', 'done'};

  DateTime get end => start.add(Duration(minutes: minutes));

  /// Item 111: the work meeting ([WorkMeeting.id]) this time is linked to; it moves with the
  /// meeting when a new photo shows it moved. Kept in [extra] so older versions keep it too.
  String? get meetingId => extra['meeting'] as String?;
  set meetingId(String? id) => id == null ? extra.remove('meeting') : extra['meeting'] = id;

  /// Item 120: only part of the work, with more to do after it: ticking it counts as worked on
  /// that day and leaves the task or step open. Kept in [extra] too.
  bool get part => extra['part'] == true;
  set part(bool v) => v ? extra['part'] = true : extra.remove('part');

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        'start': start.toIso8601String(),
        'min': minutes,
        if (stepId != null) 'step': stepId,
        if (gapAfter != null) 'gap': gapAfter,
        if (shared) 'shared': true,
        if (doneAt != null) 'done': doneAt!.toIso8601String(),
      };

  static TimeSlot? tryParse(Map<String, dynamic> j) {
    final start = j['start'] is String ? DateTime.tryParse(j['start'] as String) : null;
    final minutes = (j['min'] as num?)?.toInt();
    if (j['id'] is! String || start == null || minutes == null || minutes <= 0) return null;
    return TimeSlot(
      id: j['id'] as String,
      start: start,
      minutes: minutes,
      stepId: j['step'] as String?,
      gapAfter: (j['gap'] as num?)?.toInt(),
      shared: j['shared'] as bool? ?? false,
      doneAt: j['done'] is String ? DateTime.tryParse(j['done'] as String) : null,
      extra: unknownFields(j, _known),
    );
  }
}

/// Item 101: what the Day plan shows: tasks and steps, tasks only, or steps only.
enum DayShow { both, tasks, steps }

/// Item 101: the Day plan's settings, synced with the rest. Times are minutes after midnight.
class DayPlanSettings {
  DayPlanSettings({
    this.dayStart = 7 * 60,
    this.dayEnd = 22 * 60,
    this.workStart = 8 * 60,
    this.workEnd = 17 * 60,
    this.snap = 15,
    this.gap,
    this.length = 30,
    this.trayDue = true,
    this.trayGantt = true,
    this.trayInProgress = false,
    this.trayAll = true,
    this.hiddenStrip = true,
    this.show = DayShow.both,
    this.showEvents = true,
    this.remindStart = true,
    this.showTicked = true,
    Set<String>? hiddenCategories,
    Map<String, dynamic>? extra,
  })  : hiddenCategories = hiddenCategories ?? {},
        extra = extra ?? {};

  /// The hours drawn; things outside them still show at the top or bottom edge.
  int dayStart, dayEnd;

  /// Working hours: free time and how full a day is are worked out inside these.
  int workStart, workEnd;

  /// Moving and stretching snap to this many minutes.
  int snap;

  /// The gap after each block; null = the same as [snap] (the owner's choice, so gaps and moves
  /// line up).
  int? gap;
  int get gapMinutes => gap ?? snap;

  /// Length of a new planned time for a task with no estimate.
  int length;

  /// What else goes in the "To plan" tray: tasks due that day, Gantt bars covering the day, and
  /// cards in the board's In progress stage.
  bool trayDue, trayGantt, trayInProgress;

  /// 1.12.4: the tray also lists every other open task with no time yet (due later or no date),
  /// under "Other open tasks", so things can be planned before they're due.
  bool trayAll;

  /// Hidden categories' blocks shrink to a faint "Hidden" strip (so free time isn't overstated)
  /// rather than disappearing.
  bool hiddenStrip;

  DayShow show;

  /// Item 101 (1.11.1): the phone's calendar events show on the timeline (read-only) and count
  /// as busy time. Turned off in Settings or from the view's filter menu.
  bool showEvents;

  /// Item 101 (1.11.1): a reminder when a planned block is due to start.
  bool remindStart;

  /// Item 101 (1.11.2): ticked blocks stay on the timeline (faded); off hides them.
  bool showTicked;

  /// Categories hidden on the Day plan ('' = tasks with no category).
  final Set<String> hiddenCategories;

  final Map<String, dynamic> extra;

  static const _known = {
    'dayStart', 'dayEnd', 'workStart', 'workEnd', 'snap', 'gap', 'length', 'trayDue', 'trayGantt',
    'trayInProgress', 'trayAll', 'hiddenStrip', 'show', 'hidden', 'events', 'remindStart', 'ticked',
  };

  Map<String, dynamic> toJson() => {
        ...extra,
        'dayStart': dayStart,
        'dayEnd': dayEnd,
        'workStart': workStart,
        'workEnd': workEnd,
        'snap': snap,
        if (gap != null) 'gap': gap,
        'length': length,
        'trayDue': trayDue,
        'trayGantt': trayGantt,
        'trayInProgress': trayInProgress,
        if (!trayAll) 'trayAll': false,
        'hiddenStrip': hiddenStrip,
        'show': show.name,
        'events': showEvents,
        'remindStart': remindStart,
        if (!showTicked) 'ticked': false,
        if (hiddenCategories.isNotEmpty) 'hidden': hiddenCategories.toList()..sort(),
      };

  factory DayPlanSettings.fromJson(Object? v) {
    if (v is! Map<String, dynamic>) return DayPlanSettings();
    int n(String k, int d) => (v[k] as num?)?.toInt() ?? d;
    bool b(String k, bool d) => v[k] as bool? ?? d;
    return DayPlanSettings(
      dayStart: n('dayStart', 7 * 60),
      dayEnd: n('dayEnd', 22 * 60),
      workStart: n('workStart', 8 * 60),
      workEnd: n('workEnd', 17 * 60),
      snap: n('snap', 15).clamp(5, 60),
      gap: (v['gap'] as num?)?.toInt(),
      length: n('length', 30),
      trayDue: b('trayDue', true),
      trayGantt: b('trayGantt', true),
      trayInProgress: b('trayInProgress', false),
      trayAll: b('trayAll', true),
      hiddenStrip: b('hiddenStrip', true),
      show: DayShow.values.where((s) => s.name == v['show']).firstOrNull ?? DayShow.both,
      showEvents: b('events', true),
      remindStart: b('remindStart', true),
      showTicked: b('ticked', true),
      hiddenCategories: {for (final c in v['hidden'] as List? ?? []) ?c as String?},
      extra: unknownFields(v, _known),
    );
  }
}

/// The ways a task can get into the app. Stored as plain names so new ones (another app pushing
/// tasks in, email, ...) can be added later without changing older copies of the app; a name the
/// app doesn't know is shown as it is.
abstract final class TaskSource {
  static const typed = 'typed';
  static const widget = 'widget';
  static const voice = 'voice';
  static const share = 'share';
  static const paste = 'paste';
  static const photo = 'photo';
  static const inbox = 'inbox';
  static const calendar = 'calendar';
  static const csv = 'csv';
  static const repeat = 'repeat';
  static const step = 'step';
  static const kanban = 'kanban';
  static const starredEmail = 'starredEmail';
  static const email = 'email';
  static const intent = 'intent';

  static const labels = {
    typed: 'Typed in the app',
    widget: 'Home screen widget',
    voice: 'Voice',
    share: 'Shared from another app',
    paste: 'Pasted list',
    photo: 'Photo of a list',
    inbox: 'Dropbox inbox',
    calendar: 'Calendar',
    csv: 'CSV import',
    repeat: 'Repeat of an earlier task',
    step: 'Checklist step',
    kanban: 'Kanban board',
    starredEmail: 'Starred email',
    email: 'Email',
    intent: 'Another Android app',
  };

  /// A name for showing; [source] null is a task from before sources were recorded.
  static String label(String? source) {
    if (source == null || source.isEmpty) return 'Unknown';
    return labels[source] ?? source[0].toUpperCase() + source.substring(1);
  }
}

/// Item 55: an email kept on a task. Only these few details are stored, never the whole email,
/// because tasks sync through Dropbox.
class TaskEmail {
  TaskEmail({
    required this.id,
    this.threadId,
    this.subject = '',
    this.from = '',
    this.date,
    this.snippet = '',
    Map<String, dynamic>? extra,
  }) : extra = extra ?? {};

  /// Gmail's message id.
  final String id;
  final String? threadId;
  final String subject;

  /// The From line as Gmail shows it ("Name <address>").
  final String from;
  final DateTime? date;

  /// The first part of the text, as Gmail gives it.
  final String snippet;

  /// Item 62: fields from a newer version, kept as they are.
  final Map<String, dynamic> extra;

  static const _known = {'id', 'thread', 'subject', 'from', 'date', 'snippet'};

  /// Opens the email in Gmail (the app on a phone, the browser on a computer).
  Uri get link => Uri.parse('https://mail.google.com/mail/u/0/#all/${threadId ?? id}');

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        if (threadId != null) 'thread': threadId,
        'subject': subject,
        'from': from,
        if (date != null) 'date': date!.toUtc().toIso8601String(),
        if (snippet.isNotEmpty) 'snippet': snippet,
      };

  factory TaskEmail.fromJson(Map<String, dynamic> j) => TaskEmail(
        id: j['id'] as String,
        threadId: j['thread'] as String?,
        subject: j['subject'] as String? ?? '',
        from: j['from'] as String? ?? '',
        date: DateTime.tryParse(j['date'] as String? ?? '')?.toLocal(),
        snippet: j['snippet'] as String? ?? '',
        extra: unknownFields(j, _known),
      );
}

/// A location fix: latitude and longitude in degrees, accuracy in metres, and when it was taken.
class GeoPoint {
  const GeoPoint({required this.lat, required this.lng, this.accuracy, required this.at});

  final double lat;
  final double lng;
  final double? accuracy;
  final DateTime at;

  Map<String, dynamic> toJson() => {
        'lat': lat,
        'lng': lng,
        if (accuracy != null) 'acc': accuracy!.roundToDouble(),
        'at': at.toUtc().toIso8601String(),
      };

  static GeoPoint? tryParse(Object? j) {
    if (j is! Map) return null;
    final lat = j['lat'], lng = j['lng'];
    if (lat is! num || lng is! num) return null;
    return GeoPoint(
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      accuracy: (j['acc'] as num?)?.toDouble(),
      at: DateTime.tryParse(j['at'] as String? ?? '')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  @override
  String toString() => '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
}

/// One line of a task's checklist. [taskId] is set when it was made into a full task.
class TaskStep {
  TaskStep(
      {required this.id,
      required this.title,
      bool done = false,
      this.doneAt,
      this.carried,
      this.taskId,
      this.linkStepId,
      this.stageId,
      this.dueAt,
      this.remindBefore,
      this.note = '',
      this.eventId,
      this.startAt,
      this.takesDays,
    this.takesMinutes,
      this.progress,
      List<String>? afterIds,
      List<String>? tags,
      List<StageMove>? moves,
      Map<String, dynamic>? extra})
      // ignore: prefer_initializing_formals
      : _done = done,
        afterIds = afterIds ?? [],
        tags = tags ?? [],
        moves = moves ?? [],
        extra = extra ?? {};

  /// Item 62: fields written by a newer version of the app that this one doesn't know. Kept
  /// and written back unchanged, so an older device never drops newer data when it syncs.
  final Map<String, dynamic> extra;

  static const _known = {
    'id', 'title', 'done', 'doneAt', 'carried', 'taskId', 'stage', 'moves', 'due', 'remind', 'note', 'event',
    'start', 'takes', 'takesMin', 'progress', 'after', 'linkStep', 'tags', 'timing',
  };

  final String id;
  String title;
  bool _done;
  String? taskId;

  /// Item 106: the id of another step (in this task or any other) this one is linked to, so
  /// ticking that step ticks this one, like [taskId] does for a whole task. A step has one or
  /// the other, not both.
  String? linkStepId;

  bool get done => _done;

  /// Ticking sets [doneAt] to now; unticking clears it.
  set done(bool v) {
    if (v && !_done) doneAt = DateTime.now();
    if (!v) doneAt = null;
    _done = v;
  }

  /// Item 73: when it was ticked, so a split-out task and the Achievements page get the real
  /// time. Null for steps ticked before this was recorded.
  DateTime? doneAt;

  /// Item 73: the whole task this step was made from ("Make into a step of..."), as that task's
  /// JSON. Split out rebuilds the task from it, so nothing is lost. Null for an ordinary step.
  Map<String, dynamic>? carried;

  /// The task this step carries, rebuilt from [carried] (null when it carries none).
  Task? get carriedTask {
    final c = carried;
    if (c == null) return null;
    try {
      return Task.fromJson(c);
    } catch (_) {
      return null;
    }
  }

  /// Item 61: its own due date, shown in the calendar with the task's name and reminded like a
  /// task's. [remindBefore] is minutes before (null = the default in Settings).
  DateTime? dueAt;
  int? remindBefore;

  /// Item 61: a short note under the step.
  String note;

  /// Item 58: the calendar event it was added from, so the event isn't offered again.
  String? eventId;

  /// Item 72: its own start day and days of work on the Gantt chart, like a task's. With only
  /// a due date it shows as a diamond.
  DateTime? startAt;
  int? takesDays;

  /// 1.12.10: as [Task.takesMinutes]: the length in hours when it was given that way.
  int? takesMinutes;

  /// Item 72: how far along it is, 0 to 100, set by hand; ticked counts as 100.
  int? progress;

  /// Item 85: the ids of other steps of the same task that this one comes after. Moving one of
  /// those later moves this one later too (see pushSteps).
  final List<String> afterIds;

  /// Item 114 D: when it should happen on the Gantt chart, as [Task.timing].
  String? timing;

  /// Item 112: its own tags, like [Task.tags] (without the "#"). A step also counts as having
  /// its task's tags when filtering (see stepPassesTagFilter).
  final List<String> tags;

  /// Done share for the chart: 1 when ticked, else [progress].
  double get share => done ? 1 : (progress ?? 0).clamp(0, 100) / 100;

  /// Item 56: the Kanban stage it is in when its task has steps on the board. Kept while they
  /// are off the board, so it goes back there.
  String? stageId;

  /// Its own moves between stages, oldest first; synced by joining both copies like a task's.
  final List<StageMove> moves;

  /// On the board right now: its last move went into a stage.
  bool get placed => moves.isNotEmpty && moves.last.toId != null;

  /// When it went into its current stage.
  DateTime? get stageSince => moves.isNotEmpty && moves.last.toId != null ? moves.last.at : null;

  factory TaskStep.create(String title) =>
      TaskStep(id: 's${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}', title: title.trim());

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        'title': title,
        if (done) 'done': true,
        if (doneAt != null) 'doneAt': doneAt!.toIso8601String(),
        if (carried != null) 'carried': carried,
        if (taskId != null) 'taskId': taskId,
        if (linkStepId != null) 'linkStep': linkStepId,
        if (stageId != null) 'stage': stageId,
        if (moves.isNotEmpty) 'moves': moves.map((m) => m.toJson()).toList(),
        if (dueAt != null) 'due': dueAt!.toIso8601String(),
        if (remindBefore != null) 'remind': remindBefore,
        if (note.isNotEmpty) 'note': note,
        if (eventId != null) 'event': eventId,
        if (startAt != null) 'start': startAt!.toIso8601String(),
        if (takesDays != null) 'takes': takesDays,
        if (takesMinutes != null) 'takesMin': takesMinutes,
        if (progress != null) 'progress': progress,
        if (afterIds.isNotEmpty) 'after': afterIds,
        if (timing != null) 'timing': timing,
        if (tags.isNotEmpty) 'tags': tags,
      };

  factory TaskStep.fromJson(Map<String, dynamic> j) => TaskStep(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        done: j['done'] as bool? ?? false,
        doneAt: DateTime.tryParse(j['doneAt'] as String? ?? ''),
        carried: j['carried'] is Map ? Map<String, dynamic>.from(j['carried'] as Map) : null,
        taskId: j['taskId'] as String?,
        linkStepId: j['linkStep'] as String?,
        stageId: j['stage'] as String?,
        dueAt: DateTime.tryParse(j['due'] as String? ?? ''),
        remindBefore: (j['remind'] as num?)?.toInt(),
        note: j['note'] as String? ?? '',
        eventId: j['event'] as String?,
        moves: [for (final m in j['moves'] as List? ?? []) StageMove.fromJson(m as Map<String, dynamic>)],
        startAt: DateTime.tryParse(j['start'] as String? ?? ''),
        takesDays: (j['takes'] as num?)?.toInt(),
        takesMinutes: (j['takesMin'] as num?)?.toInt(),
        progress: (j['progress'] as num?)?.toInt(),
        afterIds: [for (final id in j['after'] as List? ?? []) id as String],
        tags: [for (final x in j['tags'] as List? ?? []) if (x is String && x.trim().isNotEmpty) x],
        extra: unknownFields(j, _known),
      )..timing = j['timing'] as String?;
}

/// Item 114 F: one step of a project template: its length, when it starts against the new
/// task's date, and which earlier steps (by place in the list) it comes after.
class TemplateStep {
  TemplateStep({required this.title, this.days, this.minutes, this.offset, List<int>? after}) : after = after ?? [];

  String title;

  /// Days of work (null: not set).
  int? days;

  /// A length in minutes, when given in hours (then [days] is the working days they fill).
  int? minutes;

  /// Days from the task's date to the step's start (negative: before; null: not timed).
  int? offset;

  /// Places (0-based) of the steps it comes after.
  final List<int> after;

  bool get timed => offset != null || days != null || minutes != null || after.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'title': title,
        if (days != null) 'days': days,
        if (minutes != null) 'min': minutes,
        if (offset != null) 'offset': offset,
        if (after.isNotEmpty) 'after': after,
      };

  factory TemplateStep.fromJson(Map<String, dynamic> j) => TemplateStep(
        title: j['title'] as String? ?? '',
        days: (j['days'] as num?)?.toInt(),
        minutes: (j['min'] as num?)?.toInt(),
        offset: (j['offset'] as num?)?.toInt(),
        after: [for (final x in j['after'] as List? ?? []) (x as num).toInt()],
      );
}

/// A saved checklist that can be added to any task. Item 114 F: a project template also has
/// timed steps ([items]), a category, tags and a name for its date ("departure date").
class ChecklistTemplate {
  ChecklistTemplate(
      {required this.id,
      required this.name,
      List<String>? steps,
      List<TemplateStep>? items,
      this.categoryId,
      List<String>? tags,
      this.dateLabel,
      Map<String, dynamic>? extra})
      : steps = steps ?? [],
        items = items ?? [],
        tags = tags ?? [],
        extra = extra ?? {};

  /// Item 62: fields written by a newer version of the app that this one doesn't know. Kept
  /// and written back unchanged, so an older device never drops newer data when it syncs.
  final Map<String, dynamic> extra;

  static const _known = {'id', 'name', 'steps', 'items', 'category', 'tags', 'dateLabel'};

  final String id;
  String name;

  /// The step titles (all a plain checklist template has; older versions read only these).
  final List<String> steps;

  /// Item 114 F: the steps with their timing, in the same order as [steps] (empty for a plain
  /// checklist).
  final List<TemplateStep> items;
  String? categoryId;
  final List<String> tags;

  /// What its date is called ("departure date"); null: "due date".
  String? dateLabel;

  /// Has timed steps (a project).
  bool get project => items.any((i) => i.timed);

  /// The steps with their timing, falling back to plain titles when [items] is out of step.
  List<TemplateStep> get stepSpecs {
    final ok = items.length == steps.length && [for (var i = 0; i < steps.length; i++) items[i].title == steps[i]].every((x) => x);
    return ok ? items : [for (final s in steps) TemplateStep(title: s)];
  }

  factory ChecklistTemplate.create(String name, List<String> steps) => ChecklistTemplate(
      id: 'tpl${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}', name: name.trim(), steps: steps);

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        'name': name,
        'steps': steps,
        if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
        if (categoryId != null) 'category': categoryId,
        if (tags.isNotEmpty) 'tags': tags,
        if (dateLabel != null) 'dateLabel': dateLabel,
      };

  factory ChecklistTemplate.fromJson(Map<String, dynamic> j) => ChecklistTemplate(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        steps: [for (final s in j['steps'] as List? ?? []) s as String],
        items: [for (final i in j['items'] as List? ?? []) TemplateStep.fromJson(Map<String, dynamic>.from(i as Map))],
        categoryId: j['category'] as String?,
        tags: [for (final t in j['tags'] as List? ?? []) t as String],
        dateLabel: j['dateLabel'] as String?,
        extra: unknownFields(j, _known),
      );
}

/// A note that a task was ticked off, kept for the statistics after the archive is cleaned up.
class DoneRecord {
  const DoneRecord({
    required this.at,
    required this.tookMinutes,
    this.onTime,
    this.categoryId,
    this.source,
    this.title,
    this.series,
    this.lateMinutes,
    this.missed = 0,
    this.stageMinutes,
    this.mode,
    this.outside = false,
    this.estMinutes,
    this.actMinutes,
    this.actAt,
    this.extra = const {},
  });

  /// Item 62: fields written by a newer version of the app that this one doesn't know. Kept
  /// and written back unchanged, so an older device never drops newer data when it syncs.
  final Map<String, dynamic> extra;

  static const _known = {'at', 'took', 'onTime', 'cat', 'src', 'title', 'series', 'late', 'missed', 'stages', 'mode', 'outside', 'est', 'act', 'actAt'};

  /// Item 114 B: the estimate when it was ticked off and how long it really took (minutes).
  final int? estMinutes;
  final int? actMinutes;

  /// Item 116: when [actMinutes] was answered (null: worked out when it was ticked off).
  final DateTime? actAt;

  /// Whether this copy of the same tick has a later answer for the real time than [other].
  bool answeredAfter(DoneRecord other) {
    final a = actAt, b = other.actAt;
    if (a != null && b != null) return a.isAfter(b);
    if (a == null && b == null) return actMinutes != null && other.actMinutes == null;
    return a != null;
  }

  DoneRecord withActual(int? minutes) => DoneRecord(
        at: at,
        tookMinutes: tookMinutes,
        onTime: onTime,
        categoryId: categoryId,
        source: source,
        title: title,
        series: series,
        lateMinutes: lateMinutes,
        missed: missed,
        stageMinutes: stageMinutes,
        mode: mode,
        outside: outside,
        estMinutes: estMinutes,
        actMinutes: minutes,
        actAt: DateTime.now().toUtc(),
        extra: extra,
      );

  /// Item 102: the focus mode it was ticked off in ([everythingId] for none); null on older records.
  final String? mode;

  /// Item 102: the mode hid its category (it broke through).
  final bool outside;

  final DateTime at;

  /// From when it was added to when it was ticked off.
  final int tookMinutes;

  /// Null when it had no due date.
  final bool? onTime;
  final String? categoryId;

  /// How the task got into the app ([Task.source]); null on records from before 1.4.
  final String? source;

  /// The task's name, so a repeating series can still be named after its tasks are cleaned up.
  final String? title;

  /// [Task.series] when the task repeats.
  final String? series;

  /// How long after the due time it was ticked off, in minutes; negative = early. Null without
  /// a due date, and on records from before 1.4.
  final int? lateMinutes;

  /// Whole repeat cycles that went by without a tick before this one was done (fixed schedules).
  final int missed;

  /// Minutes spent in each Kanban stage (by stage id) for a board task, so the Kanban
  /// statistics survive the archive clean-up. Null for other tasks.
  final Map<String, int>? stageMinutes;

  /// When the task was added.
  DateTime get createdAt => at.subtract(Duration(minutes: tookMinutes));

  /// The due time, when it had one and the record is new enough to know it.
  DateTime? get due => lateMinutes == null ? null : at.subtract(Duration(minutes: lateMinutes!));

  factory DoneRecord.of(Task t, DateTime at, {String? mode, bool outside = false, int? est, int? act}) => DoneRecord(
        at: at,
        tookMinutes: at.difference(t.createdAt).inMinutes,
        onTime: t.finalDue == null ? null : !at.isAfter(t.finalDue!),
        categoryId: t.categoryId,
        source: t.source,
        title: t.title,
        series: t.repeat != null || t.seriesId != null ? t.series : null,
        lateMinutes: t.finalDue == null ? null : at.difference(t.finalDue!).inMinutes,
        missed: missedCycles(t, at),
        stageMinutes: t.moves.isEmpty ? null : minutesPerStage(t, at),
        mode: mode,
        outside: outside,
        estMinutes: est,
        actMinutes: act,
      );

  Map<String, dynamic> toJson() => {
        ...extra,
        'at': at.toUtc().toIso8601String(),
        'took': tookMinutes,
        if (onTime != null) 'onTime': onTime,
        if (categoryId != null) 'cat': categoryId,
        if (source != null) 'src': source,
        if (title != null) 'title': title,
        if (series != null) 'series': series,
        if (lateMinutes != null) 'late': lateMinutes,
        if (missed > 0) 'missed': missed,
        if (stageMinutes != null) 'stages': stageMinutes,
        if (mode != null) 'mode': mode,
        if (outside) 'outside': true,
        if (estMinutes != null) 'est': estMinutes,
        if (actMinutes != null) 'act': actMinutes,
        if (actAt != null) 'actAt': actAt!.toUtc().toIso8601String(),
      };

  factory DoneRecord.fromJson(Map<String, dynamic> j) => DoneRecord(
        at: DateTime.parse(j['at'] as String).toLocal(),
        tookMinutes: (j['took'] as num?)?.toInt() ?? 0,
        onTime: j['onTime'] as bool?,
        categoryId: j['cat'] as String?,
        source: j['src'] as String?,
        title: j['title'] as String?,
        series: j['series'] as String?,
        lateMinutes: (j['late'] as num?)?.toInt(),
        missed: (j['missed'] as num?)?.toInt() ?? 0,
        stageMinutes: j['stages'] is Map
            ? {for (final e in (j['stages'] as Map).entries) e.key as String: (e.value as num).toInt()}
            : null,
        mode: j['mode'] as String?,
        outside: j['outside'] as bool? ?? false,
        estMinutes: (j['est'] as num?)?.toInt(),
        actMinutes: (j['act'] as num?)?.toInt(),
        actAt: DateTime.tryParse(j['actAt'] as String? ?? ''),
        extra: unknownFields(j, _known),
      );
}

/// Item 116: moves a date by as many calendar days as [from] is from [to], keeping its time of
/// day also across a clock change.
DateTime Function(DateTime) shiftBetween(DateTime from, DateTime to) {
  final days = DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
  return (d) => DateTime(d.year, d.month, d.day + days, d.hour, d.minute);
}

/// How many whole cycles of a fixed-schedule repeating task went by, unticked, between its
/// due date and [at] (not counting the one it is due for). 0 for other tasks.
int missedCycles(Task t, DateTime at) {
  var r = t.repeat;
  final due = t.finalDue;
  if (r == null || r.fromCompletion || due == null) return 0;
  var n = 0;
  var d = due;
  while (n < 1000) {
    final (next, rule) = r!.next(due: d, completedAt: d);
    if (next.isAfter(at)) break;
    n++;
    d = next;
    r = rule;
  }
  return n;
}

/// A column of the Kanban board.
class KanbanStage {
  KanbanStage({required this.id, required this.name, this.colour, this.limit, Map<String, dynamic>? extra})
      : extra = extra ?? {};

  /// Item 62: fields written by a newer version of the app that this one doesn't know. Kept
  /// and written back unchanged, so an older device never drops newer data when it syncs.
  final Map<String, dynamic> extra;

  static const _known = {'id', 'name', 'colour', 'limit'};

  final String id;
  String name;

  /// ARGB colour for the column heading; null for none.
  int? colour;

  /// Most tasks it should hold; the heading turns amber above it. Null for no limit.
  int? limit;

  factory KanbanStage.create(String name) =>
      KanbanStage(id: 'k${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}', name: name.trim());

  /// Fixed ids, so two devices set up separately share the same stages.
  static List<KanbanStage> defaults() => [
        KanbanStage(id: 'backlog', name: 'Backlog'),
        KanbanStage(id: 'next', name: 'Up next'),
        KanbanStage(id: 'doing', name: 'In progress'),
        KanbanStage(id: 'blocked', name: 'Blocked'),
        KanbanStage(id: 'done', name: 'Done'),
      ];

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        'name': name,
        if (colour != null) 'colour': colour,
        if (limit != null) 'limit': limit,
      };

  factory KanbanStage.fromJson(Map<String, dynamic> j) => KanbanStage(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        colour: (j['colour'] as num?)?.toInt(),
        limit: (j['limit'] as num?)?.toInt(),
        extra: unknownFields(j, _known),
      );
}

/// How a task was moved between stages. Plain names, like [TaskSource].
abstract final class MoveHow {
  static const added = 'added';
  static const dragged = 'dragged';
  static const swiped = 'swiped';
  static const menu = 'menu';
  static const taskPage = 'task';
  static const done = 'done';
  static const reopened = 'reopened';
  static const removed = 'removed';
  static const stageRemoved = 'stageRemoved';
  static const repeat = 'repeat';
  static const widget = 'widget';

  static const labels = {
    added: 'Put on the board',
    dragged: 'Dragged',
    swiped: 'Swiped',
    menu: 'Move to…',
    taskPage: 'On the task page',
    done: 'Ticked off',
    reopened: 'Reopened',
    removed: 'Taken off the board',
    stageRemoved: 'Stage removed',
    repeat: 'Next repeat',
    widget: 'Widget',
  };

  static String label(String how) => labels[how] ?? how;
}

/// One move of a task on the Kanban board. [toId] is null when it was taken off the board,
/// [fromId] null when it was put on. Stage names are kept as they were at the time.
class StageMove {
  StageMove({
    required this.id,
    this.fromId,
    this.fromName,
    this.toId,
    this.toName,
    required this.at,
    required this.how,
    this.where,
    this.device,
    this.note,
    Map<String, dynamic>? extra,
  }) : extra = extra ?? {};

  /// Item 62: fields written by a newer version of the app that this one doesn't know. Kept
  /// and written back unchanged, so an older device never drops newer data when it syncs.
  final Map<String, dynamic> extra;

  static const _known = {'id', 'from', 'fromName', 'to', 'toName', 'at', 'how', 'where', 'device', 'note'};

  final String id;
  final String? fromId;
  final String? fromName;
  final String? toId;
  final String? toName;
  final DateTime at;

  /// One of the [MoveHow] names.
  final String how;

  /// Where the phone was, when location recording is on. Filled in once the fix arrives.
  GeoPoint? where;

  /// Which device made the move (Android, Windows, Mac, ...).
  final String? device;

  /// Optional words from "Move to…" ("waiting on parts").
  final String? note;

  factory StageMove.create({
    KanbanStage? from,
    KanbanStage? to,
    required DateTime at,
    required String how,
    String? device,
    String? note,
  }) =>
      StageMove(
        id: 'm${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}',
        fromId: from?.id,
        fromName: from?.name,
        toId: to?.id,
        toName: to?.name,
        at: at,
        how: how,
        device: device,
        note: note == null || note.trim().isEmpty ? null : note.trim(),
      );

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        if (fromId != null) 'from': fromId,
        if (fromName != null) 'fromName': fromName,
        if (toId != null) 'to': toId,
        if (toName != null) 'toName': toName,
        'at': at.toUtc().toIso8601String(),
        'how': how,
        if (where != null) 'where': where!.toJson(),
        if (device != null) 'device': device,
        if (note != null) 'note': note,
      };

  factory StageMove.fromJson(Map<String, dynamic> j) => StageMove(
        id: j['id'] as String,
        fromId: j['from'] as String?,
        fromName: j['fromName'] as String?,
        toId: j['to'] as String?,
        toName: j['toName'] as String?,
        at: DateTime.parse(j['at'] as String).toLocal(),
        how: j['how'] as String? ?? MoveHow.menu,
        where: GeoPoint.tryParse(j['where']),
        device: j['device'] as String?,
        note: j['note'] as String?,
        extra: unknownFields(j, _known),
      );
}

/// One spell of a task in a stage: from [start] to [end] (null = still there).
typedef StageStint = ({String stageId, DateTime start, DateTime? end});

/// The spells [t] spent in each stage, from its moves. Time off the board isn't counted.
List<StageStint> stageStints(Task t) => moveStints(t.moves);

/// The spells in each stage from a list of moves (a task's or a step's).
List<StageStint> moveStints(List<StageMove> moves) {
  final out = <StageStint>[];
  String? current;
  DateTime? since;
  for (final m in moves) {
    if (current != null && since != null) out.add((stageId: current, start: since, end: m.at));
    current = m.toId;
    since = m.at;
  }
  if (current != null && since != null) out.add((stageId: current, start: since, end: null));
  return out;
}

/// Minutes in each stage up to [until], by stage id.
Map<String, int> minutesPerStage(Task t, DateTime until) {
  final out = <String, int>{};
  for (final s in stageStints(t)) {
    final end = s.end ?? until;
    if (end.isBefore(s.start)) continue;
    out[s.stageId] = (out[s.stageId] ?? 0) + end.difference(s.start).inMinutes;
  }
  return out;
}

/// What happens when a task is moved into the last stage.
enum KanbanDone { ask, always, never }

/// A repeating task moved on to its next date without being done ("Skip").
class SkipRecord {
  const SkipRecord({required this.taskId, required this.series, required this.at, this.due, this.missed = 0});

  final String taskId;

  /// [Task.series] of the repeating task.
  final String series;

  /// When Skip was pressed.
  final DateTime at;

  /// The due date that was skipped, if it had one.
  final DateTime? due;

  /// Whole cycles that had already gone by unticked when it was skipped (see [missedCycles]).
  final int missed;

  /// One record per skipped due date, so the same skip synced from two devices counts once.
  String get key => '$taskId@${(due ?? at).toUtc().toIso8601String()}';

  Map<String, dynamic> toJson() => {
        'task': taskId,
        'series': series,
        'at': at.toUtc().toIso8601String(),
        if (due != null) 'due': due!.toUtc().toIso8601String(),
        if (missed > 0) 'missed': missed,
      };

  factory SkipRecord.fromJson(Map<String, dynamic> j) => SkipRecord(
        taskId: j['task'] as String? ?? '',
        series: j['series'] as String? ?? j['task'] as String? ?? '',
        at: DateTime.parse(j['at'] as String).toLocal(),
        due: DateTime.tryParse(j['due'] as String? ?? '')?.toLocal(),
        missed: (j['missed'] as num?)?.toInt() ?? 0,
      );
}

/// How the main list is ordered (Settings, List).
enum ListSort { manual, due, age, newest, categoryDue }

/// What a drag does in a sorted list (Settings, List, "When you drag a task").
/// [auto]: a drop into another category keeps the sort and re-sorts; a drop inside the same
/// category switches to hand-made order. [handMade]: every drop switches to hand-made order.
/// [keepSort]: the sort always stays; a drag only changes the category.
enum DragInSort { auto, handMade, keepSort }

/// Item 117: what ticking a fixed-schedule repeating task off more than half a round before its
/// due date does (Settings, List). [keepDate]: the next one is still due on that date, so a
/// monthly task done three weeks early doesn't skip a month. [fromTick]: the next one is a round
/// after the day it was done. [moveOn]: the next one is a round after the due date (as before).
/// Ticked in the last half of the round (a weekly task the day before), it always moves on.
enum EarlyTick { keepDate, fromTick, moveOn }

/// Item 96: how Kanban cards are shaded to show work done and time left (Settings, Kanban board).
/// [fill]: the done share of the card in full colour, the rest pale, a strip for time left.
/// [bars]: two labelled bars, work done and time left. [pace]: one bar with a tick for time
/// gone and a verdict (behind, on pace, ahead). [ring] (item 100): a small ring, time left round
/// the outside and work done as a pie inside. [off]: plain cards as before.
enum CardShading { off, fill, bars, pace, ring }

/// What happens to the category of a task added without one.
enum AutoCategory { off, suggest, apply }

/// How often the app offers tasks from upcoming calendar events on its own.
enum EventSuggest { off, daily, weekly }

/// Reminders for tasks that are overdue.
enum OverdueMode { off, daily, nudge }

enum RepeatUnit { day, week, month, year }

/// How a task repeats.
class Repeat {
  const Repeat({
    required this.unit,
    this.every = 1,
    this.weekdays = const {},
    this.fromCompletion = false,
    this.nth,
    this.nthWeekday,
    this.lastWorkday = false,
    this.skipWeekends = false,
    this.until,
    this.left,
    this.planned,
    this.monthDay,
  });

  /// Item 114 F: monthly (or yearly) on the [nth] [nthWeekday] of the month (1 to 4, or -1 for
  /// the last), e.g. the last Friday.
  final int? nth;
  final int? nthWeekday;

  /// Item 114 F: monthly on the last working day (Monday to Friday) of the month.
  final bool lastWorkday;

  /// Item 114 F: a date that falls on a weekend (item 118: or a public holiday that counts as a
  /// day off) moves to the next working day.
  final bool skipWeekends;

  /// Item 114 F: no repeats after this day.
  final DateTime? until;

  /// Item 114 F: how many more times it comes round after this one (null: no end).
  final int? left;

  /// Item 116: weekly, monthly and yearly: the day this round fell on before it moved off a weekend, and
  /// the day of the month it is really for (31 while it is due on 28 February). Only used while
  /// the due date is still the one worked out from them, so a date changed by hand starts afresh.
  final DateTime? planned;
  final int? monthDay;

  Repeat copyWith({int? left}) => Repeat(
        unit: unit,
        every: every,
        weekdays: weekdays,
        fromCompletion: fromCompletion,
        nth: nth,
        nthWeekday: nthWeekday,
        lastWorkday: lastWorkday,
        skipWeekends: skipWeekends,
        until: until,
        left: left,
        planned: planned,
        monthDay: monthDay,
      );

  Repeat _onDay(DateTime? planned, int? monthDay) => Repeat(
        unit: unit,
        every: every,
        weekdays: weekdays,
        fromCompletion: fromCompletion,
        nth: nth,
        nthWeekday: nthWeekday,
        lastWorkday: lastWorkday,
        skipWeekends: skipWeekends,
        until: until,
        left: left,
        planned: planned,
        monthDay: monthDay,
      );

  /// Whether the [k]th repeat after this one (1 = the next), due [next], still comes round.
  bool allows(DateTime next, [int k = 1]) {
    final l = left, u = until;
    if (l != null && k > l) return false;
    if (u != null && DateTime(next.year, next.month, next.day).isAfter(DateTime(u.year, u.month, u.day))) return false;
    return true;
  }

  bool get _byMonthRule => (unit == RepeatUnit.month || unit == RepeatUnit.year) && (lastWorkday || (nth != null && nthWeekday != null));

  /// The day the month rule picks in [year]/[month], at [like]'s time of day.
  DateTime _ruleDay(int year, int month, DateTime like) {
    if (lastWorkday) {
      var d = DateTime(year, month + 1, 0, like.hour, like.minute);
      while (d.weekday > DateTime.friday || Holidays.isOff(d)) {
        d = DateTime(d.year, d.month, d.day - 1, d.hour, d.minute);
      }
      return d;
    }
    final wd = nthWeekday!;
    if (nth! < 0) {
      var d = DateTime(year, month + 1, 0, like.hour, like.minute);
      while (d.weekday != wd) {
        d = DateTime(d.year, d.month, d.day - 1, d.hour, d.minute);
      }
      return d;
    }
    var d = DateTime(year, month, 1, like.hour, like.minute);
    while (d.weekday != wd) {
      d = DateTime(d.year, d.month, d.day + 1, d.hour, d.minute);
    }
    return DateTime(d.year, d.month, d.day + 7 * (nth! - 1), d.hour, d.minute);
  }

  DateTime _workday(DateTime d) {
    var x = d;
    while (skipWeekends && (x.weekday > DateTime.friday || Holidays.isOff(x))) {
      x = DateTime(x.year, x.month, x.day + 1, x.hour, x.minute);
    }
    return x;
  }

  /// Whether [due] can be [p] moved past weekends and holidays (also ones not counted any more).
  static bool _movedFrom(DateTime p, DateTime due) {
    var x = p;
    for (var i = 0; i < 15 && !_sameDay(x, due); i++) {
      if (x.weekday <= DateTime.friday && !Holidays.isAny(x)) return false;
      x = DateTime(x.year, x.month, x.day + 1);
    }
    return _sameDay(x, due);
  }

  /// [d], or the Monday after when it is on a weekend.
  static DateTime _monday(DateTime d) {
    var x = d;
    while (x.weekday > DateTime.friday) {
      x = DateTime(x.year, x.month, x.day + 1, x.hour, x.minute);
    }
    return x;
  }

  final RepeatUnit unit;

  /// Every this many [unit]s.
  final int every;

  /// For weekly repeats every week: which days (DateTime.monday..sunday). Empty = same weekday.
  final Set<int> weekdays;

  /// Count from when it was ticked off (e.g. "7 days after I last did it") instead of
  /// keeping to a fixed schedule from the previous due date.
  final bool fromCompletion;

  /// The next due date. Fixed schedules step on from the old due date until in the future;
  /// otherwise one step from [completedAt], keeping the old due time of day if there was one.
  DateTime nextDue({DateTime? due, required DateTime completedAt}) => next(due: due, completedAt: completedAt).$1;

  /// The next due date, and this rule as the next round carries it (item 116: with the day it was
  /// meant for, so "the 31st" comes back after February and "the 21st" after a weekend).
  (DateTime, Repeat) next({DateTime? due, required DateTime completedAt}) {
    if (fromCompletion || due == null) {
      final base = due == null
          ? completedAt
          : DateTime(completedAt.year, completedAt.month, completedAt.day, due.hour, due.minute);
      return (_workday(_step(base)), _onDay(null, null));
    }
    if (unit == RepeatUnit.day) {
      var next = _step(due);
      while (!_workday(next).isAfter(completedAt)) {
        next = _step(next);
      }
      return (_workday(next), _onDay(null, null));
    }
    final from = _plannedFor(due);
    if (unit == RepeatUnit.week) {
      var next = _step(from ?? due);
      while (!_workday(next).isAfter(completedAt) || !_workday(next).isAfter(due)) {
        next = _step(next);
      }
      // Item 118: the day it was meant for, so "every Monday" stays Monday after a holiday.
      final at = _workday(next);
      return (at, _onDay(_sameDay(at, next) ? null : DateTime(next.year, next.month, next.day), null));
    }
    final day = from == null ? due.day : monthDay ?? from.day;
    var next = _step(from ?? due, day);
    while (!_workday(next).isAfter(completedAt) || !_workday(next).isAfter(due)) {
      next = _step(next, day);
    }
    return (_workday(next), _onDay(DateTime(next.year, next.month, next.day), _byMonthRule ? null : day));
  }

  /// Item 117: whether a tick at [at] comes more than half a round before [due], so it belongs to
  /// the round before rather than this one. Only fixed schedules of two days or more; a weekly
  /// task ticked the day before is not early.
  bool isEarly(DateTime due, DateTime at) {
    if (fromCompletion) return false;
    int days(DateTime a, DateTime b) =>
        DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
    final round = days(due, next(due: due, completedAt: due).$1);
    return round >= 2 && days(at, due) * 2 > round;
  }

  /// Item 117: the next due date counted a round on from the day of [at], at [due]'s time of day.
  (DateTime, Repeat) fromTick(DateTime due, DateTime at) {
    final base = DateTime(at.year, at.month, at.day, due.hour, due.minute);
    var next = _workday(_step(base));
    if (!next.isAfter(due)) next = this.next(due: due, completedAt: due).$1;
    return (next, _onDay(null, null));
  }

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  /// The day [due] was worked out from, at its time of day; null when it was set by hand.
  DateTime? _plannedFor(DateTime due) {
    final p = planned;
    if (p != null && _movedFrom(p, due)) {
      return DateTime(p.year, p.month, p.day, due.hour, due.minute);
    }
    if (_byMonthRule && skipWeekends) {
      // Moved off a weekend at the end of last month by a version that didn't keep the day.
      final x = _ruleDay(due.year, due.month - 1, due);
      if (_sameDay(_monday(x), due)) return x;
    }
    return null;
  }

  DateTime _step(DateTime d, [int? monthDay]) {
    if (_byMonthRule) {
      // Item 114 F: counted in whole months from the start of [d]'s month.
      final first = _addMonths(DateTime(d.year, d.month, 1, d.hour, d.minute), unit == RepeatUnit.year ? 12 * every : every);
      return _ruleDay(first.year, first.month, d);
    }
    switch (unit) {
      case RepeatUnit.day:
        return DateTime(d.year, d.month, d.day + every, d.hour, d.minute);
      case RepeatUnit.week:
        if (weekdays.isEmpty) return DateTime(d.year, d.month, d.day + 7 * every, d.hour, d.minute);
        // A later chosen day in the same (Monday-first) week, else the first chosen day of the
        // week [every] weeks on.
        for (var i = 1; i <= 7 - d.weekday; i++) {
          final c = DateTime(d.year, d.month, d.day + i, d.hour, d.minute);
          if (weekdays.contains(c.weekday)) return c;
        }
        final monday = d.day - (d.weekday - 1) + 7 * every;
        for (var i = 0; i < 7; i++) {
          final c = DateTime(d.year, d.month, monday + i, d.hour, d.minute);
          if (weekdays.contains(c.weekday)) return c;
        }
        return DateTime(d.year, d.month, d.day + 7 * every, d.hour, d.minute);
      case RepeatUnit.month:
        return _addMonths(d, every, monthDay);
      case RepeatUnit.year:
        return _addMonths(d, 12 * every, monthDay);
    }
  }

  static DateTime _addMonths(DateTime d, int months, [int? monthDay]) {
    final day = monthDay ?? d.day;
    final m = d.month - 1 + months;
    final year = d.year + m ~/ 12;
    final month = m % 12 + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, day > lastDay ? lastDay : day, d.hour, d.minute);
  }

  String describe() {
    final n = every;
    final base = switch (unit) {
      RepeatUnit.day => n == 1 ? 'Every day' : 'Every $n days',
      RepeatUnit.week => switch ((n, weekdays.isEmpty)) {
          (1, true) => 'Every week',
          (1, false) => 'Every $_dayList',
          (_, true) => 'Every $n weeks',
          (_, false) => 'Every $n weeks on $_dayList',
        },
      RepeatUnit.month => n == 1 ? 'Every month' : 'Every $n months',
      RepeatUnit.year => n == 1 ? 'Every year' : 'Every $n years',
    };
    final rule = !_byMonthRule
        ? ''
        : lastWorkday
            ? ' on the last working day'
            : ' on the ${nthName(nth!)} ${_fullDays[nthWeekday! - 1]}';
    final ends = [
      if (skipWeekends) Holidays.skipping ? 'weekends and holidays moved on' : 'weekends moved to Monday',
      if (left != null) left == 0 ? 'last time' : '$left more time${left == 1 ? '' : 's'}',
      if (until != null) 'until ${until!.day} ${_months[until!.month - 1]} ${until!.year}',
    ];
    final text = '$base$rule${fromCompletion ? ' after done' : ''}';
    return ends.isEmpty ? text : '$text (${ends.join(', ')})';
  }

  /// "first", "second", "third", "fourth", "last".
  static String nthName(int n) => switch (n) { 1 => 'first', 2 => 'second', 3 => 'third', 4 => 'fourth', _ => 'last' };

  static const _fullDays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String get _dayList => (weekdays.toList()..sort()).map((d) => _dayNames[d - 1]).join(', ');

  Map<String, dynamic> toJson() => {
        'unit': unit.name,
        'every': every,
        if (weekdays.isNotEmpty) 'weekdays': (weekdays.toList()..sort()),
        if (fromCompletion) 'fromCompletion': true,
        if (nth != null) 'nth': nth,
        if (nthWeekday != null) 'nthDay': nthWeekday,
        if (lastWorkday) 'lastWorkday': true,
        if (skipWeekends) 'skipWeekends': true,
        if (until != null) 'until': until!.toIso8601String(),
        if (left != null) 'left': left,
        if (planned != null) 'planned': planned!.toIso8601String(),
        if (monthDay != null) 'monthDay': monthDay,
      };

  factory Repeat.fromJson(Map<String, dynamic> j) => Repeat(
        unit: RepeatUnit.values.firstWhere((u) => u.name == j['unit'], orElse: () => RepeatUnit.day),
        every: (j['every'] as num?)?.toInt() ?? 1,
        weekdays: {for (final d in j['weekdays'] as List? ?? []) (d as num).toInt()},
        fromCompletion: j['fromCompletion'] as bool? ?? false,
        nth: (j['nth'] as num?)?.toInt(),
        nthWeekday: (j['nthDay'] as num?)?.toInt(),
        lastWorkday: j['lastWorkday'] as bool? ?? false,
        skipWeekends: j['skipWeekends'] as bool? ?? false,
        until: DateTime.tryParse(j['until'] as String? ?? ''),
        left: (j['left'] as num?)?.toInt(),
        planned: DateTime.tryParse(j['planned'] as String? ?? ''),
        monthDay: (j['monthDay'] as num?)?.toInt(),
      );
}

class TaskCategory {
  TaskCategory(
      {required this.id,
      required this.name,
      List<String>? keywords,
      this.boardByDefault = false,
      this.boardStage,
      this.stepsOnBoard = false,
      this.dayPlan = false,
      Map<String, dynamic>? extra})
      : keywords = keywords ?? [],
        extra = extra ?? {};

  /// Item 67: tasks that get this category go on the Kanban board, in [boardStage] (the first
  /// stage when null), with their steps on it too when [stepsOnBoard].
  bool boardByDefault;
  String? boardStage;
  bool stepsOnBoard;

  /// Item 101: every open task in this category is on the Day plan (in its tray until planned).
  bool dayPlan;

  /// Item 62: fields written by a newer version of the app that this one doesn't know. Kept
  /// and written back unchanged, so an older device never drops newer data when it syncs.
  final Map<String, dynamic> extra;

  static const _known = {'id', 'name', 'keywords', 'board', 'boardStage', 'boardSteps', 'dayPlan'};

  final String id;
  String name;

  /// Words that always put a new task in this category.
  final List<String> keywords;

  factory TaskCategory.create(String name) =>
      TaskCategory(id: 'c${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}', name: name);

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        'name': name,
        if (keywords.isNotEmpty) 'keywords': keywords,
        if (boardByDefault) 'board': true,
        if (boardStage != null) 'boardStage': boardStage,
        if (stepsOnBoard) 'boardSteps': true,
        if (dayPlan) 'dayPlan': true,
      };

  factory TaskCategory.fromJson(Map<String, dynamic> j) => TaskCategory(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        keywords: [for (final k in j['keywords'] as List? ?? []) k as String],
        boardByDefault: j['board'] as bool? ?? false,
        boardStage: j['boardStage'] as String?,
        stepsOnBoard: j['boardSteps'] as bool? ?? false,
        dayPlan: j['dayPlan'] as bool? ?? false,
        extra: unknownFields(j, _known),
      );
}

/// Everything that gets saved locally and synced to Dropbox.
class AppData {
  AppData({
    List<Task>? active,
    List<Task>? archived,
    this.hoursToRed = 72,
    this.colourByDue = true,
    this.archiveKeepDays = 0,
    List<TaskCategory>? categories,
    this.groupByCategory = false,
    Set<String>? collapsed,
    this.focusNext30 = false,
    this.defaultRemindBefore = 0,
    List<ChecklistTemplate>? templates,
    Map<String, DoneRecord>? done,
    this.autoCategory = AutoCategory.suggest,
    this.eventSuggest = EventSuggest.off,
    Set<String>? eventCalendars,
    Set<String>? dismissedEvents,
    this.eventDays = 14,
    this.overdueMode = OverdueMode.off,
    this.overdueAt = 8 * 60,
    this.nudgeHours = 3,
    this.quietStart = 22 * 60,
    this.quietEnd = 7 * 60,
    this.weeklyReview = false,
    this.weeklyDay = DateTime.sunday,
    this.weeklyAt = 18 * 60,
    this.sort = ListSort.due,
    this.starredTop = true,
    this.dragInSort = DragInSort.auto,
    this.earlyTick = EarlyTick.keepDate,
    this.showQuickFilters = true,
    List<KanbanStage>? stages,
    this.kanbanDone = KanbanDone.ask,
    this.kanbanHideFromList = false,
    this.boardSortLikeList = false,
    this.cardShading = CardShading.pace,
    this.stepShading,
    this.ganttWeekends = false,
    this.ganttPush = GanttPush.ask,
    this.ganttStartOnProgress = true,
    DayPlanSettings? dayPlan,
    Map<String, SkipRecord>? skips,
    Map<String, bool>? helpers,
    Map<String, dynamic>? helperPrefs,
    Map<String, String>? helperTimes,
    DateTime? updatedAt,
    DateTime? orderUpdatedAt,
    DateTime? settingsUpdatedAt,
    Map<String, DateTime>? deleted,
    this.newestApp,
    Map<String, dynamic>? extra,
    Set<String>? hiddenEmails,
    this.starredDays = 30,
    this.starredAfter = StarredAfter.keep,
    this.starredLine = false,
    this.emailTasks = false,
    List<String>? allowedSenders,
    Map<String, String>? matrixNames,
    this.urgentDays = 0,
    Map<String, String>? quickWords,
    List<dynamic>? unreadable,
    List<FocusMode>? modes,
    List<ModeSlot>? modeSchedule,
    this.modeChoice,
    List<ModeLog>? modeLog,
    this.modeAsk = false,
    this.modeWidgets = true,
    FocusSettings? focusSettings,
    List<WorkMeeting>? workMeetings,
    DateTime? workUpdatedAt,
  })  : workMeetings = workMeetings ?? [],
        workUpdatedAt = workUpdatedAt ?? _epoch,
        focusSettings = focusSettings ?? FocusSettings(),
        active = active ?? [],
        modes = modes ?? [],
        modeSchedule = modeSchedule ?? [],
        modeLog = modeLog ?? [],
        dayPlan = dayPlan ?? DayPlanSettings(),
        unreadable = unreadable ?? [],
        hiddenEmails = hiddenEmails ?? {},
        allowedSenders = allowedSenders ?? [],
        matrixNames = matrixNames ?? {},
        quickWords = quickWords ?? {},
        extra = extra ?? {},
        archived = archived ?? [],
        deleted = deleted ?? {},
        categories = categories ?? [],
        collapsed = collapsed ?? {},
        templates = templates ?? [],
        done = done ?? {},
        skips = skips ?? {},
        helperTimes = helperTimes ??= {},
        helpers = _Stamped(helpers, helperTimes, 'on:'),
        helperPrefs = _Stamped(helperPrefs, helperTimes),
        stages = stages ?? KanbanStage.defaults(),
        eventCalendars = eventCalendars ?? {},
        dismissedEvents = dismissedEvents ?? {},
        updatedAt = updatedAt ?? _epoch,
        orderUpdatedAt = orderUpdatedAt ?? _epoch,
        settingsUpdatedAt = settingsUpdatedAt ?? _epoch;

  static final _epoch = DateTime.utc(1970);

  /// In the order the user has dragged them into.
  final List<Task> active;

  /// Most recently closed first.
  final List<Task> archived;

  /// How many hours a task takes to go from green to red.
  double hoursToRed;

  /// Tasks with a due date go green to red between creation and the due date instead.
  bool colourByDue;

  /// Archived tasks closed longer ago than this are deleted; 0 keeps them forever.
  int archiveKeepDays;

  /// In the order their headings are shown.
  final List<TaskCategory> categories;

  /// Show the list under category headings.
  bool groupByCategory;

  /// TaskCategory ids (or '' for "No category") whose headings are collapsed.
  final Set<String> collapsed;

  /// Only show tasks with no due date or due within the next 30 days. Replaced by the
  /// "Next 30 days" quick filter in 1.4; still read so a device that had it on starts there.
  bool focusNext30;

  /// A notification once a week with last week's numbers and what's coming up.
  bool weeklyReview;

  /// Day of the week for it (DateTime.monday..sunday) and minutes after midnight.
  int weeklyDay;
  int weeklyAt;

  /// How the main list is ordered. A fresh install sorts by due date; older data keeps the
  /// hand-made order it had.
  ListSort sort;

  /// Starred tasks go first, whatever the sort.
  bool starredTop;

  /// What dragging a task does when the list is sorted.
  DragInSort dragInSort;

  /// Item 117: what ticking a repeating task off well before it is due does.
  EarlyTick earlyTick;

  /// Show the row of quick filter chips (All, Today, Next 7 days, ...) above the list.
  bool showQuickFilters;

  /// Kanban board columns, in order. The last one is the "done" end.
  final List<KanbanStage> stages;

  /// Whether moving a task into the last stage ticks it off too.
  KanbanDone kanbanDone;

  /// Leave board tasks out of the main list.
  bool kanbanHideFromList;

  /// Item 92: sort each board column like the main list. Off: a task moved into a column goes
  /// to its top and the rest keep their places, so a move never reshuffles the column.
  bool boardSortLikeList;

  /// Item 96: how board cards show work done and time left.
  CardShading cardShading;

  /// Item 98: the same for step cards on the board; null = like the task cards.
  CardShading? stepShading;

  /// How step cards are shaded.
  CardShading get stepCardShading => stepShading ?? cardShading;

  /// Item 72: whether a task's "Takes N days" counts Saturdays and Sundays unless the task says.
  bool ganttWeekends;

  /// Item 72: when a task on the chart moves later, move the tasks after it too.
  GanttPush ganttPush;

  /// Item 72: moving a card into In progress fills in its start date when it has none.
  bool ganttStartOnProgress;

  /// Item 72: tasks on the Gantt chart.
  Iterable<Task> get ganttTasks => active.where((t) => t.gantt && inMode(t));

  /// Item 102: whether [t] shows in the focus mode in force (always, in Everything).
  bool inMode(Task t) => modeNow.shows(this, t, DateTime.now());

  /// Item 101: the Day plan's settings.
  DayPlanSettings dayPlan;

  /// Item 101: on the Day plan: switched on, in a category that puts its tasks there, or with a
  /// planned time.
  bool onDayPlan(Task t) =>
      !t.habit && (t.dayPlan || t.slots.isNotEmpty || (category(t.categoryId)?.dayPlan ?? false));

  /// Item 78: habits, which live with the open tasks but stay out of the list.
  Iterable<Task> get habits => active.where((t) => t.habit);

  /// Open tasks that aren't habits.
  Iterable<Task> get tasksNotHabits => active.where((t) => !t.habit);

  KanbanStage? stage(String? id) => stages.where((s) => s.id == id).firstOrNull;

  /// Open tasks on the board.
  Iterable<Task> get boardTasks => active.where((t) => t.kanban && inMode(t));

  /// Repeating tasks moved on without being done, by [SkipRecord.key], for the statistics.
  final Map<String, SkipRecord> skips;

  /// Item 114: the Smart helpers switches in Settings, by [Helper] name. A name not here is at
  /// its default ([Helper.offByDefault] lists those that start off).
  final Map<String, bool> helpers;

  /// Item 116: when each of [helperPrefs] (and of [helpers], as "on:name") was last changed, for
  /// merging them one by one.
  final Map<String, String> helperTimes;

  /// Item 114: each helper's own options (times, days...), by name; see [HelperPrefs].
  final Map<String, dynamic> helperPrefs;

  bool helperOn(String name) => helpers[name] ?? !Helper.offByDefault.contains(name);

  /// Default extra reminder before the due time, in minutes (0 = only at the due time).
  int defaultRemindBefore;

  /// Saved checklists.
  final List<ChecklistTemplate> templates;

  /// Every task ever ticked off, by task id, for the statistics.
  final Map<String, DoneRecord> done;

  AutoCategory autoCategory;

  EventSuggest eventSuggest;

  /// Calendars (ids on the phone) to take events from; empty means all.
  final Set<String> eventCalendars;

  /// Calendar events the user chose not to make tasks from.
  final Set<String> dismissedEvents;

  /// How many days ahead to look in the calendar for events to make tasks from.
  int eventDays;

  OverdueMode overdueMode;

  /// Minutes after midnight for the daily overdue summary.
  int overdueAt;

  /// Hours between nudges for an overdue task.
  int nudgeHours;

  /// Quiet hours (minutes after midnight) when no overdue reminders are sent.
  int quietStart;
  int quietEnd;

  /// When anything was last changed.
  DateTime updatedAt;

  /// When a setting above was last changed; the newer copy's settings win on sync.
  DateTime settingsUpdatedAt;

  /// When the order of [active] was last changed (add or drag).
  DateTime orderUpdatedAt;

  /// Ids of deleted tasks and when, so a sync doesn't bring them back.
  final Map<String, DateTime> deleted;

  /// Item 55: starred emails the user chose to hide from the Starred emails page.
  final Set<String> hiddenEmails;

  /// How far back the Starred emails page looks, in days; 0 for all of them.
  int starredDays;

  /// What happens to an email's star once it has been made into a task or attached to one.
  StarredAfter starredAfter;

  /// Show "N starred emails not yet tasks" at the top of the list.
  bool starredLine;

  /// Item 54: turn emails from [allowedSenders] into tasks.
  bool emailTasks;

  /// Exact addresses ("me@work.example"), or a whole domain when written "@work.example".
  final List<String> allowedSenders;

  /// Item 60: names given to the matrix boxes in Settings, by [MatrixBox] id.
  final Map<String, String> matrixNames;

  /// Item 60: show "Urgent?" on a task in a not-urgent box when it is due within this many
  /// days; 0 for off.
  int urgentDays;

  /// Item 64: the quick-add words changed in Settings, by [QuickWord] id. An empty string turns
  /// that word off; a missing entry means its usual word.
  final Map<String, String> quickWords;

  /// Review fix H2: tasks in the saved file that this version couldn't read, kept exactly as they
  /// were so they are saved back unchanged (a newer version, or a fix, may read them).
  final List<dynamic> unreadable;

  /// The name of a matrix box, as renamed in Settings.
  String boxName(MatrixBox b) {
    final n = matrixNames[b.id]?.trim();
    return n == null || n.isEmpty ? b.label : n;
  }

  /// Open tasks on the matrix.
  Iterable<Task> get matrixTasks => active.where((t) => t.matrixBox != null && inMode(t));

  /// Whether [address] is on the allowed list.
  bool senderAllowed(String address) {
    final a = address.trim().toLowerCase();
    return allowedSenders.any((e) {
      final x = e.trim().toLowerCase();
      return x.isNotEmpty && (x.startsWith('@') ? a.endsWith(x) : a == x);
    });
  }

  /// The task an email (by Gmail id) was made into or attached to, if any.
  Task? taskForEmail(String id) => allTasks.where((t) => t.emails.any((e) => e.id == id)).firstOrNull;

  /// Item 62: the newest app version that has saved this data (as read; this device's own
  /// version is added when it is written). Newer than [currentAppVersion] means another
  /// device runs a newer Task Blocks and this one should be updated.
  String? newestApp;

  /// Item 62: top-level fields from a newer version that this one doesn't know; kept as they are.
  final Map<String, dynamic> extra;

  /// Item 102: focus modes, in the order shown (Everything is not stored).
  final List<FocusMode> modes;

  /// Item 102: the weekly schedule of modes.
  final List<ModeSlot> modeSchedule;

  /// Item 102: a mode picked by hand for every device ("Switch my other devices too").
  ModeChoice? modeChoice;

  /// Item 102: stretches of time in each mode, for the statistics.
  final List<ModeLog> modeLog;

  /// Item 102: ask before a place or calendar event switches mode (otherwise it just switches).
  bool modeAsk;

  /// Item 102: home screen widgets show only what the mode in force shows.
  bool modeWidgets;

  /// Item 102: the focus timer's lengths and Do not disturb choice.
  final FocusSettings focusSettings;

  /// Item 111: work meetings read from photos of the Outlook calendar, oldest first, and when
  /// they last changed (the newer list wins when two devices sync).
  List<WorkMeeting> workMeetings;
  DateTime workUpdatedAt;

  /// Item 111: the work meetings as calendar events, for the Day plan and the widgets.
  List<CalendarEvent> workEvents(DateTime from, DateTime to) => [
        for (final m in workMeetings)
          if (m.start.isBefore(to) && (m.allDay ? DateTime(m.start.year, m.start.month, m.start.day + 1) : m.end).isAfter(from)) m.toEvent(),
      ];

  WorkMeeting? workMeeting(String id) => workMeetings.where((m) => m.id == id).firstOrNull;

  /// Item 111: the task and planned time linked to work meeting [id], if any.
  (Task, TimeSlot)? linkedToMeeting(String id) {
    for (final t in active) {
      for (final s in t.slots) {
        if (s.meetingId == id) return (t, s);
      }
    }
    return null;
  }

  FocusMode? mode(String? id) => modes.where((m) => m.id == id).firstOrNull;

  /// Another device has saved this data with a newer version of the app.
  bool get newerAppElsewhere => newestApp != null && compareVersions(newestApp!, currentAppVersion) > 0;

  static const _known = {
    'version', 'newestApp', 'hoursToRed', 'colourByDue', 'archiveKeepDays', 'categories',
    'groupByCategory', 'collapsed', 'focusNext30', 'weeklyReview', 'weeklyDay', 'weeklyAt', 'sort',
    'starredTop', 'dragInSort', 'earlyTick', 'showQuickFilters', 'stages', 'kanbanDone', 'kanbanHideFromList', 'boardSortLikeList', 'cardShading', 'stepShading', 'skips', 'helpers', 'helperPrefs', 'helperTimes',
    'ganttWeekends', 'ganttPush', 'ganttStartOnProgress', 'dayPlan',
    'defaultRemindBefore', 'templates', 'done', 'autoCategory', 'eventSuggest', 'eventCalendars',
    'dismissedEvents', 'eventDays', 'overdueMode', 'overdueAt', 'nudgeHours', 'quietStart', 'quietEnd',
    'updatedAt', 'orderUpdatedAt', 'settingsUpdatedAt', 'deleted', 'active', 'archived',
    'hiddenEmails', 'starredDays', 'starredAfter', 'starredLine', 'emailTasks', 'allowedSenders',
    'matrixNames', 'urgentDays', 'quickWords', 'unreadable', 'modes', 'modeSchedule', 'modeChoice', 'modeLog', 'modeAsk', 'modeWidgets', 'focusTimer', 'work',
  };

  /// [lists] false leaves out the tasks and their records (L8: the reminders only need the rest).
  Map<String, dynamic> toJson({bool lists = true}) => {
        ...extra,
        'version': 1,
        'newestApp': newerVersion(newestApp, currentAppVersion),
        'hoursToRed': hoursToRed,
        'colourByDue': colourByDue,
        'archiveKeepDays': archiveKeepDays,
        'categories': categories.map((c) => c.toJson()).toList(),
        'groupByCategory': groupByCategory,
        'collapsed': collapsed.toList(),
        'focusNext30': focusNext30,
        'weeklyReview': weeklyReview,
        'weeklyDay': weeklyDay,
        'weeklyAt': weeklyAt,
        'sort': sort.name,
        'starredTop': starredTop,
        if (dragInSort != DragInSort.auto) 'dragInSort': dragInSort.name,
        if (earlyTick != EarlyTick.keepDate) 'earlyTick': earlyTick.name,
        'showQuickFilters': showQuickFilters,
        'stages': stages.map((s) => s.toJson()).toList(),
        'kanbanDone': kanbanDone.name,
        if (kanbanHideFromList) 'kanbanHideFromList': true,
        if (boardSortLikeList) 'boardSortLikeList': true,
        if (cardShading != CardShading.pace) 'cardShading': cardShading.name,
        if (stepShading != null) 'stepShading': stepShading!.name,
        if (ganttWeekends) 'ganttWeekends': true,
        if (ganttPush != GanttPush.ask) 'ganttPush': ganttPush.name,
        if (!ganttStartOnProgress) 'ganttStartOnProgress': false,
        'dayPlan': dayPlan.toJson(),
        if (helpers.isNotEmpty) 'helpers': helpers,
        if (helperPrefs.isNotEmpty) 'helperPrefs': helperPrefs,
        if (helperTimes.isNotEmpty) 'helperTimes': helperTimes,
        if (lists && skips.isNotEmpty) 'skips': skips.map((k, v) => MapEntry(k, v.toJson())),
        'defaultRemindBefore': defaultRemindBefore,
        'templates': templates.map((t) => t.toJson()).toList(),
        if (lists) 'done': done.map((k, v) => MapEntry(k, v.toJson())),
        'autoCategory': autoCategory.name,
        'eventSuggest': eventSuggest.name,
        'eventCalendars': eventCalendars.toList(),
        'dismissedEvents': dismissedEvents.toList(),
        'eventDays': eventDays,
        'overdueMode': overdueMode.name,
        'overdueAt': overdueAt,
        'nudgeHours': nudgeHours,
        'quietStart': quietStart,
        'quietEnd': quietEnd,
        if (hiddenEmails.isNotEmpty) 'hiddenEmails': hiddenEmails.toList(),
        'starredDays': starredDays,
        'starredAfter': starredAfter.name,
        if (starredLine) 'starredLine': true,
        if (emailTasks) 'emailTasks': true,
        if (allowedSenders.isNotEmpty) 'allowedSenders': allowedSenders,
        if (matrixNames.isNotEmpty) 'matrixNames': matrixNames,
        if (urgentDays > 0) 'urgentDays': urgentDays,
        if (quickWords.isNotEmpty) 'quickWords': quickWords,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'orderUpdatedAt': orderUpdatedAt.toUtc().toIso8601String(),
        'settingsUpdatedAt': settingsUpdatedAt.toUtc().toIso8601String(),
        if (lists) 'deleted': deleted.map((k, v) => MapEntry(k, v.toUtc().toIso8601String())),
        if (lists) 'active': active.map((t) => t.toJson()).toList(),
        if (lists) 'archived': archived.map((t) => t.toJson()).toList(),
        if (unreadable.isNotEmpty) 'unreadable': unreadable,
        if (modes.isNotEmpty) 'modes': [for (final m in modes) m.toJson()],
        if (modeSchedule.isNotEmpty) 'modeSchedule': [for (final m in modeSchedule) m.toJson()],
        if (modeChoice != null) 'modeChoice': modeChoice!.toJson(),
        if (modeAsk) 'modeAsk': true,
        if (!modeWidgets) 'modeWidgets': false,
        if (!focusSettings.isDefault) 'focusTimer': focusSettings.toJson(),
        if (lists && modeLog.isNotEmpty) 'modeLog': [for (final l in modeLog) l.toJson()],
        if (lists && (workMeetings.isNotEmpty || workUpdatedAt != _epoch))
          'work': {'at': workUpdatedAt.toUtc().toIso8601String(), 'list': [for (final m in workMeetings) m.toJson()]},
      };

  TaskCategory? category(String? id) => categories.where((c) => c.id == id).firstOrNull;

  Task? task(String? id) => id == null
      ? null
      : active.where((t) => t.id == id).firstOrNull ?? archived.where((t) => t.id == id).firstOrNull;

  /// Waiting for an earlier task that is still open.
  bool isLocked(Task t) => t.afterIds.any((id) => active.any((a) => a.id == id));

  /// Open and archived tasks together.
  Iterable<Task> get allTasks => active.followedBy(archived);

  /// The task made from a calendar event, if any.
  Task? taskForEvent(String eventId) => allTasks.where((t) => t.eventId == eventId).firstOrNull;

  /// Item 58: the task holding a step added from a calendar event, if any.
  Task? stepTaskForEvent(String eventId) => allTasks.where((t) => t.steps.any((s) => s.eventId == eventId)).firstOrNull;

  static T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
      values.where((v) => v.name == name).firstOrNull ?? fallback;

  /// One task that can't be read no longer stops the whole file loading (H2): it is kept in
  /// [unreadable] instead.
  factory AppData.fromJson(Map<String, dynamic> j) {
    final unreadable = <dynamic>[...?(j['unreadable'] as List?)];
    List<Task> read(Object? list) {
      final out = <Task>[];
      for (final t in list is List ? list : const []) {
        try {
          out.add(Task.fromJson(t as Map<String, dynamic>));
        } catch (e) {
          debugPrint('Unreadable task kept as it was: $e');
          unreadable.add(t);
        }
      }
      return out;
    }

    final active = read(j['active']), archived = read(j['archived']);
    return AppData(
        unreadable: unreadable,
        hoursToRed: (j['hoursToRed'] as num?)?.toDouble() ?? 72,
        colourByDue: j['colourByDue'] as bool? ?? true,
        archiveKeepDays: (j['archiveKeepDays'] as num?)?.toInt() ?? 0,
        categories: [for (final c in j['categories'] as List? ?? []) TaskCategory.fromJson(c)],
        groupByCategory: j['groupByCategory'] as bool? ?? false,
        collapsed: {for (final c in j['collapsed'] as List? ?? []) c as String},
        focusNext30: j['focusNext30'] as bool? ?? false,
        // Saved before sorting existed: keep the hand-made order.
        weeklyReview: j['weeklyReview'] as bool? ?? false,
        weeklyDay: (j['weeklyDay'] as num?)?.toInt() ?? DateTime.sunday,
        weeklyAt: (j['weeklyAt'] as num?)?.toInt() ?? 18 * 60,
        sort: _enum(ListSort.values, j['sort'], ListSort.manual),
        starredTop: j['starredTop'] as bool? ?? true,
        dragInSort: _enum(DragInSort.values, j['dragInSort'], DragInSort.auto),
        earlyTick: _enum(EarlyTick.values, j['earlyTick'], EarlyTick.keepDate),
        showQuickFilters: j['showQuickFilters'] as bool? ?? true,
        stages: j['stages'] is List
            ? [for (final s in j['stages'] as List) KanbanStage.fromJson(s as Map<String, dynamic>)]
            : null,
        kanbanDone: _enum(KanbanDone.values, j['kanbanDone'], KanbanDone.ask),
        kanbanHideFromList: j['kanbanHideFromList'] as bool? ?? false,
        boardSortLikeList: j['boardSortLikeList'] as bool? ?? false,
        cardShading: _enum(CardShading.values, j['cardShading'], CardShading.pace),
        stepShading: CardShading.values.where((v) => v.name == j['stepShading']).firstOrNull,
        ganttWeekends: j['ganttWeekends'] as bool? ?? false,
        ganttPush: GanttPush.values.where((v) => v.name == j['ganttPush']).firstOrNull ?? GanttPush.ask,
        ganttStartOnProgress: j['ganttStartOnProgress'] as bool? ?? true,
        dayPlan: DayPlanSettings.fromJson(j['dayPlan']),
        helperPrefs: j['helperPrefs'] is Map ? Map<String, dynamic>.from(j['helperPrefs'] as Map) : null,
        helperTimes: j['helperTimes'] is Map ? {for (final e in (j['helperTimes'] as Map).entries) '${e.key}': '${e.value}'} : null,
        helpers: {
          for (final e in (j['helpers'] as Map? ?? {}).entries)
            if (e.value is bool) e.key as String: e.value as bool,
        },
        skips: {
          for (final e in (j['skips'] as Map? ?? {}).entries)
            e.key as String: SkipRecord.fromJson(e.value as Map<String, dynamic>),
        },
        defaultRemindBefore: (j['defaultRemindBefore'] as num?)?.toInt() ?? 0,
        templates: [for (final t in j['templates'] as List? ?? []) ChecklistTemplate.fromJson(t)],
        done: {
          for (final e in (j['done'] as Map? ?? {}).entries)
            e.key as String: DoneRecord.fromJson(e.value as Map<String, dynamic>),
        },
        autoCategory: _enum(AutoCategory.values, j['autoCategory'], AutoCategory.suggest),
        eventSuggest: _enum(EventSuggest.values, j['eventSuggest'], EventSuggest.off),
        eventCalendars: {for (final c in j['eventCalendars'] as List? ?? []) c as String},
        dismissedEvents: {for (final c in j['dismissedEvents'] as List? ?? []) c as String},
        eventDays: (j['eventDays'] as num?)?.toInt() ?? 14,
        overdueMode: _enum(OverdueMode.values, j['overdueMode'], OverdueMode.off),
        overdueAt: (j['overdueAt'] as num?)?.toInt() ?? 8 * 60,
        nudgeHours: (j['nudgeHours'] as num?)?.toInt() ?? 3,
        quietStart: (j['quietStart'] as num?)?.toInt() ?? 22 * 60,
        quietEnd: (j['quietEnd'] as num?)?.toInt() ?? 7 * 60,
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
        orderUpdatedAt: DateTime.tryParse(j['orderUpdatedAt'] as String? ?? ''),
        settingsUpdatedAt: DateTime.tryParse(j['settingsUpdatedAt'] as String? ?? ''),
        deleted: {
          for (final e in (j['deleted'] as Map? ?? {}).entries)
            e.key as String: ?DateTime.tryParse(e.value as String),
        },
        active: active,
        archived: archived,
        newestApp: j['newestApp'] as String?,
        hiddenEmails: {for (final e in j['hiddenEmails'] as List? ?? []) e as String},
        starredDays: (j['starredDays'] as num?)?.toInt() ?? 30,
        starredAfter: _enum(StarredAfter.values, j['starredAfter'], StarredAfter.keep),
        starredLine: j['starredLine'] as bool? ?? false,
        emailTasks: j['emailTasks'] as bool? ?? false,
        allowedSenders: [for (final a in j['allowedSenders'] as List? ?? []) a as String],
        matrixNames: {for (final e in (j['matrixNames'] as Map? ?? {}).entries) e.key as String: '${e.value}'},
        urgentDays: (j['urgentDays'] as num?)?.toInt() ?? 0,
        quickWords: {for (final e in (j['quickWords'] as Map? ?? {}).entries) e.key as String: '${e.value}'},
        modes: [
          for (final m in j['modes'] as List? ?? [])
            if (m is Map<String, dynamic> && m['id'] is String) FocusMode.fromJson(m),
        ],
        modeSchedule: [for (final m in j['modeSchedule'] as List? ?? []) ?ModeSlot.tryParse(m)],
        modeChoice: ModeChoice.tryParse(j['modeChoice']),
        modeLog: [for (final l in j['modeLog'] as List? ?? []) ?ModeLog.tryParse(l)],
        modeAsk: j['modeAsk'] as bool? ?? false,
        workMeetings: [for (final m in (j['work'] is Map ? j['work']['list'] as List? : null) ?? []) ?WorkMeeting.tryParse(m)],
        workUpdatedAt: j['work'] is Map ? DateTime.tryParse(j['work']['at'] as String? ?? '') : null,
        modeWidgets: j['modeWidgets'] as bool? ?? true,
        focusSettings: FocusSettings.parse(j['focusTimer']),
        extra: unknownFields(j, _known),
      );
  }
}

/// The version of this copy of the app (the newest entry in the changelog, which a test keeps
/// in step with pubspec.yaml).
String get currentAppVersion => releases.first.version;

/// Compares version names like "1.6.2" part by part: negative when [a] is older than [b].
int compareVersions(String a, String b) {
  List<int> parts(String v) => [for (final p in v.split('+').first.split('.')) int.tryParse(p.trim()) ?? 0];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < max(x.length, y.length); i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// The newer of two version names; null only when both are.
String? newerVersion(String? a, String? b) {
  if (a == null) return b;
  if (b == null) return a;
  return compareVersions(a, b) >= 0 ? a : b;
}

/// Item 62: the entries of [j] whose keys aren't in [known], i.e. what a newer version added.
Map<String, dynamic> unknownFields(Map<String, dynamic> j, Set<String> known) =>
    {for (final e in j.entries) if (!known.contains(e.key)) e.key: e.value};

/// Combines two copies of the data (this device's and Dropbox's) task by task, so edits
/// made on both devices between syncs are kept. For each task the most recently changed
/// copy wins; a deletion wins over edits made before it.
AppData mergeData(AppData a, AppData b) {
  final settingsFrom = b.settingsUpdatedAt.isAfter(a.settingsUpdatedAt) ? b : a;
  final olderSettings = identical(settingsFrom, a) ? b : a;
  final orderFrom = b.orderUpdatedAt.isAfter(a.orderUpdatedAt) ? b : a;

  final deleted = <String, DateTime>{...a.deleted};
  b.deleted.forEach((id, at) {
    final mine = deleted[id];
    if (mine == null || at.isAfter(mine)) deleted[id] = at;
  });

  final tasks = <String, Task>{};
  // Board moves from both copies, so a move made on either device is never lost.
  final moves = <String, Map<String, StageMove>>{};
  // The same for checklist steps on the board (item 56): task id → step id → moves.
  final stepMoves = <String, Map<String, Map<String, StageMove>>>{};
  for (final t in [...a.active, ...a.archived, ...b.active, ...b.archived]) {
    final seen = tasks[t.id];
    if (seen == null || t.updatedAt.isAfter(seen.updatedAt)) tasks[t.id] = t;
    if (t.moves.isNotEmpty) moves.putIfAbsent(t.id, () => {}).addAll({for (final m in t.moves) m.id: m});
    for (final st in t.steps) {
      if (st.moves.isEmpty) continue;
      stepMoves.putIfAbsent(t.id, () => {}).putIfAbsent(st.id, () => {}).addAll({for (final m in st.moves) m.id: m});
    }
  }
  // Copies, so this device's data isn't changed before the merge is accepted.
  final copied = <String>{};
  Task own(String id) {
    if (copied.add(id)) tasks[id] = Task.fromJson(tasks[id]!.toJson());
    return tasks[id]!;
  }

  moves.forEach((id, all) {
    final t = tasks[id]!;
    if (all.length == t.moves.length) return;
    final joined = own(id);
    joined.moves
      ..clear()
      ..addAll(all.values.toList()..sort((x, y) => x.at.compareTo(y.at)));
    final last = joined.moves.last;
    joined.kanban = last.toId != null;
    joined.stageId = last.toId ?? last.fromId ?? joined.stageId;
  });
  stepMoves.forEach((id, bySteps) {
    bySteps.forEach((stepId, all) {
      final st = tasks[id]!.steps.where((s) => s.id == stepId).firstOrNull;
      if (st == null || all.length == st.moves.length) return;
      final joined = own(id).steps.firstWhere((s) => s.id == stepId);
      joined.moves
        ..clear()
        ..addAll(all.values.toList()..sort((x, y) => x.at.compareTo(y.at)));
      final last = joined.moves.last;
      joined.stageId = last.toId ?? last.fromId ?? joined.stageId;
    });
  });
  tasks.removeWhere((id, t) {
    final at = deleted[id];
    return at != null && !t.updatedAt.isAfter(at);
  });
  // Item 48: the same outside item added on two devices before they synced: keep the first.
  final byRef = <String, Task>{};
  for (final t in tasks.values.toList()..sort((x, y) => x.createdAt.compareTo(y.createdAt))) {
    final ref = t.sourceRef;
    if (ref == null) continue;
    final key = '${t.source}|$ref';
    if (byRef.containsKey(key)) {
      tasks.remove(t.id);
      deleted[t.id] = DateTime.now().toUtc();
    } else {
      byRef[key] = t;
    }
  }
  // Forget deletions after a year to keep the file small (L1: it was 90 days, so a device not
  // synced for three months brought deleted tasks back).
  final cutoff = DateTime.now().toUtc().subtract(const Duration(days: 365));
  deleted.removeWhere((_, at) => at.isBefore(cutoff));

  final open = tasks.values.where((t) => t.closedAt == null).toSet();
  final active = <Task>[
    for (final t in orderFrom.active)
      if (tasks[t.id] case final m? when open.contains(m)) m,
  ];
  final placed = active.toSet();
  active.addAll(open.where((t) => !placed.contains(t)).toList()
    ..sort((x, y) => x.createdAt.compareTo(y.createdAt)));

  final archived = tasks.values.where((t) => t.closedAt != null).toList()
    ..sort((x, y) => y.closedAt!.compareTo(x.closedAt!));

  // Completion records: keep every one from either side (newest if both have it).
  final done = <String, DoneRecord>{...a.done};
  b.done.forEach((id, r) {
    final mine = done[id];
    if (mine == null) {
      done[id] = r;
      return;
    }
    // Item 116: the same tick: the real time answered last wins, on whichever device.
    final same = r.at.isAtSameMomentAs(mine.at);
    if (same ? r.answeredAfter(mine) : r.at.isAfter(mine.at)) done[id] = r;
  });

  final skips = <String, SkipRecord>{...a.skips, ...b.skips};

  // Item 116: each Smart helpers switch and option on its own, the one changed last winning, so a
  // list or option from one device isn't lost when another changed some other setting later.
  final helperTimes = <String, String>{...olderSettings.helperTimes};
  settingsFrom.helperTimes.forEach((k, at) {
    if (at.compareTo(helperTimes[k] ?? '') > 0) helperTimes[k] = at;
  });
  AppData helperFrom(String key) {
    final n = settingsFrom.helperTimes[key] ?? '', o = olderSettings.helperTimes[key] ?? '';
    return o.compareTo(n) > 0 ? olderSettings : settingsFrom;
  }

  final helpers = <String, bool>{
    for (final k in {...settingsFrom.helpers.keys, ...olderSettings.helpers.keys})
      k: ?(helperFrom('on:$k').helpers[k] ?? settingsFrom.helpers[k] ?? olderSettings.helpers[k]),
  };
  final helperPrefs = <String, dynamic>{};
  for (final k in {...settingsFrom.helperPrefs.keys, ...olderSettings.helperPrefs.keys}) {
    final side = helperFrom(k), from = side.helperPrefs;
    // Taken away on the side that changed it last.
    if (!from.containsKey(k) && side.helperTimes.containsKey(k)) continue;
    helperPrefs[k] = from.containsKey(k) ? from[k] : settingsFrom.helperPrefs[k] ?? olderSettings.helperPrefs[k];
  }
  if (helperPrefs.containsKey('smartLists')) {
    final from = helperFrom('smartLists');
    helperPrefs['smartLists'] = _mergeLists(from.helperPrefs['smartLists'],
        (identical(from, settingsFrom) ? olderSettings : settingsFrom).helperPrefs['smartLists'], deleted);
  }

  return AppData(
    active: active,
    archived: archived,
    hoursToRed: settingsFrom.hoursToRed,
    colourByDue: settingsFrom.colourByDue,
    archiveKeepDays: settingsFrom.archiveKeepDays,
    categories: _mergeById(settingsFrom.categories, olderSettings.categories, (c) => c.id, deleted),
    groupByCategory: settingsFrom.groupByCategory,
    collapsed: settingsFrom.collapsed,
    focusNext30: settingsFrom.focusNext30,
    weeklyReview: settingsFrom.weeklyReview,
    weeklyDay: settingsFrom.weeklyDay,
    weeklyAt: settingsFrom.weeklyAt,
    sort: settingsFrom.sort,
    starredTop: settingsFrom.starredTop,
    dragInSort: settingsFrom.dragInSort,
    earlyTick: settingsFrom.earlyTick,
    showQuickFilters: settingsFrom.showQuickFilters,
    stages: _mergeById(settingsFrom.stages, olderSettings.stages, (c) => c.id, deleted),
    kanbanDone: settingsFrom.kanbanDone,
    kanbanHideFromList: settingsFrom.kanbanHideFromList,
    boardSortLikeList: settingsFrom.boardSortLikeList,
    cardShading: settingsFrom.cardShading,
    stepShading: settingsFrom.stepShading,
    ganttWeekends: settingsFrom.ganttWeekends,
    ganttPush: settingsFrom.ganttPush,
    ganttStartOnProgress: settingsFrom.ganttStartOnProgress,
    dayPlan: settingsFrom.dayPlan,
    skips: skips,
    helpers: helpers,
    helperPrefs: helperPrefs,
    helperTimes: helperTimes,
    defaultRemindBefore: settingsFrom.defaultRemindBefore,
    templates: _mergeById(settingsFrom.templates, olderSettings.templates, (c) => c.id, deleted),
    done: done,
    autoCategory: settingsFrom.autoCategory,
    eventSuggest: settingsFrom.eventSuggest,
    eventCalendars: settingsFrom.eventCalendars,
    dismissedEvents: {...a.dismissedEvents, ...b.dismissedEvents},
    eventDays: settingsFrom.eventDays,
    overdueMode: settingsFrom.overdueMode,
    overdueAt: settingsFrom.overdueAt,
    nudgeHours: settingsFrom.nudgeHours,
    quietStart: settingsFrom.quietStart,
    quietEnd: settingsFrom.quietEnd,
    settingsUpdatedAt: settingsFrom.settingsUpdatedAt,
    updatedAt: b.updatedAt.isAfter(a.updatedAt) ? b.updatedAt : a.updatedAt,
    orderUpdatedAt: orderFrom.orderUpdatedAt,
    deleted: deleted,
    newestApp: newerVersion(a.newestApp, b.newestApp),
    hiddenEmails: {...a.hiddenEmails, ...b.hiddenEmails},
    starredDays: settingsFrom.starredDays,
    starredAfter: settingsFrom.starredAfter,
    starredLine: settingsFrom.starredLine,
    emailTasks: settingsFrom.emailTasks,
    allowedSenders: settingsFrom.allowedSenders,
    matrixNames: settingsFrom.matrixNames,
    urgentDays: settingsFrom.urgentDays,
    quickWords: settingsFrom.quickWords,
    modes: _mergeById(settingsFrom.modes, olderSettings.modes, (m) => m.id, deleted),
    modeSchedule: settingsFrom.modeSchedule,
    // The newer hand choice wins, whichever side changed settings last.
    modeChoice: switch ((a.modeChoice, b.modeChoice)) {
      (final x?, final y?) => y.at.isAfter(x.at) ? y : x,
      (final x, final y) => x ?? y,
    },
    modeLog: mergeModeLogs(a.modeLog, b.modeLog),
    modeAsk: settingsFrom.modeAsk,
    modeWidgets: settingsFrom.modeWidgets,
    focusSettings: settingsFrom.focusSettings,
    // Work meetings: the list changed last wins as a whole (photos are taken on one device).
    workMeetings: b.workUpdatedAt.isAfter(a.workUpdatedAt) ? b.workMeetings : a.workMeetings,
    workUpdatedAt: b.workUpdatedAt.isAfter(a.workUpdatedAt) ? b.workUpdatedAt : a.workUpdatedAt,
    unreadable: {for (final u in [...a.unreadable, ...b.unreadable]) jsonEncode(u): u}.values.toList(),
    // Fields only a newer version understands: keep them from both, the newer copy winning.
    extra: b.updatedAt.isAfter(a.updatedAt) ? {...a.extra, ...b.extra} : {...b.extra, ...a.extra},
  );
}

/// H3 (review, Nov 2026): categories, board columns and checklist templates are merged one by
/// one, so one added on a device whose other settings are older isn't lost. The newer copy's
/// items come first, in its order, then any only the older copy has, unless deleted ([deleted]
/// keeps their ids like a deleted task's).
List<T> _mergeById<T>(List<T> newer, List<T> older, String Function(T) id, Map<String, DateTime> deleted) {
  final have = {for (final x in newer) id(x)};
  return [
    for (final x in newer)
      if (!deleted.containsKey(id(x))) x,
    for (final x in older)
      if (!have.contains(id(x)) && !deleted.containsKey(id(x))) x,
  ];
}

/// Item 116: a map that notes in [_times] when each of its values changes.
class _Stamped<V> extends MapBase<String, V> {
  _Stamped(Map<String, V>? from, this._times, [this._prefix = '']) : _map = {...?from};

  final Map<String, V> _map;
  final Map<String, String> _times;
  final String _prefix;

  void _stamp(String key) => _times['$_prefix$key'] = DateTime.now().toUtc().toIso8601String();

  @override
  V? operator [](Object? key) => _map[key];

  @override
  void operator []=(String key, V value) {
    if (_map.containsKey(key) && jsonEncode(_map[key]) == jsonEncode(value)) return;
    _map[key] = value;
    _stamp(key);
  }

  @override
  void clear() => _map.clear();

  @override
  Iterable<String> get keys => _map.keys;

  @override
  V? remove(Object? key) {
    if (key is String && _map.containsKey(key)) _stamp(key);
    return _map.remove(key);
  }
}

/// Item 116: the smart lists of both copies: [newer]'s order, each list as it was changed last.
List<Object?> _mergeLists(Object? newer, Object? older, Map<String, DateTime> deleted) {
  List<Map> maps(Object? l) => [for (final x in l as List? ?? const []) if (x is Map && x['id'] is String) x];
  final n = maps(newer), o = {for (final x in maps(older)) x['id'] as String: x};
  String at(Map x) => x['at'] as String? ?? '';
  final joined = [
    for (final x in n)
      if (o[x['id']] case final y? when at(y).compareTo(at(x)) > 0) y else x,
  ];
  // The starters added on both devices before they synced have different ids: keep one of each.
  String same(Map x) => jsonEncode({...x}..remove('id')..remove('at'));
  final have = {for (final x in joined) same(x)};
  return _mergeById<Map>(joined, [for (final x in o.values) if (!have.contains(same(x))) x], (x) => x['id'] as String, deleted);
}

/// Item 55: what happens to a starred email's star after it is used for a task.
enum StarredAfter {
  keep('Keep the star'),
  unstar('Remove the star'),
  unstarLabel('Remove the star and add the label "Tasked"');

  const StarredAfter(this.label);
  final String label;
}

/// Item 60: the four boxes of the urgent / important matrix.
enum MatrixBox {
  doNow('do', 'Do', 'Urgent and important', true, true),
  decide('decide', 'Decide', 'Important, not urgent', false, true),
  delegate('delegate', 'Delegate', 'Urgent, not important', true, false),
  delete('delete', 'Delete', 'Neither urgent nor important', false, false);

  const MatrixBox(this.id, this.label, this.meaning, this.urgent, this.important);

  /// Saved on the task; never changes, whatever the box is called.
  final String id;
  final String label;
  final String meaning;
  final bool urgent;
  final bool important;

  static MatrixBox? byId(String? id) => values.where((b) => b.id == id).firstOrNull;
}

/// Item 114: the features under Settings → Smart helpers, each with its own switch. Turning one
/// off hides it everywhere (buttons, menus, notifications); turning it back on keeps what it had.
abstract final class Helper {
  /// The simple card view button on the task list (item 114).
  static const simpleView = 'simpleView';

  /// Item 114 B: after ticking off a task with an estimate, ask how long it really took, and
  /// show how good the estimates are on the Statistics page.
  static const learnEstimates = 'learnEstimates';

  /// Item 114 B: a notification each morning with the day ahead.
  static const morningBrief = 'morningBrief';

  /// Item 114 B: a notification at the end of the day to wrap it up, and the Wrap up screen.
  static const wrapUp = 'wrapUp';

  /// Item 114 C: the ✨ Plan my day button on the Day plan.
  static const planMyDay = 'planMyDay';

  /// Item 114 C: the "What should I do now?" button and widget.
  static const whatNow = 'whatNow';

  /// Item 114 D: the critical path button on the Gantt chart, the When should it happen? choices
  /// on a bar, and Plan back from the due date.
  static const criticalPath = 'criticalPath';

  /// Item 114 E: the weekly review screen (from its notification or the ⋮ menu).
  static const weeklyReview = 'weeklyReview';

  /// Item 114 F: project templates (timed steps, New from template).
  static const projectTemplates = 'projectTemplates';

  /// Item 114 G: break a task into steps with AI (a Claude key, or Ollama on the home network).
  static const aiBreakdown = 'aiBreakdown';

  /// Item 114 (11): saved smart lists in the ☰ menu.
  static const smartLists = 'smartLists';

  static const all = [
    simpleView, learnEstimates, morningBrief, wrapUp, planMyDay, whatNow, criticalPath, weeklyReview, projectTemplates, aiBreakdown,
    smartLists,
  ];

  /// Helpers that start switched off (AI sends task text away, so it waits for a key).
  static const offByDefault = <String>{aiBreakdown};
}

/// Item 114 B: when a daily helper notification (morning brief, wrap up) comes.
class DailyAt {
  const DailyAt({required this.at, required this.days, required this.follow});

  /// Minutes after midnight.
  final int at;

  /// Weekdays (1 = Monday) it comes on.
  final Set<int> days;

  /// Follow the focus mode schedule: only on days that have a scheduled mode, the brief at its
  /// time and the wrap up when the day's last scheduled mode ends (at [at] when that is later).
  final bool follow;

  static const weekdays = {1, 2, 3, 4, 5};

  Map<String, dynamic> toJson() => {'at': at, 'days': (days.toList()..sort()), 'follow': follow};

  static DailyAt from(Object? j, int defaultAt) {
    if (j is! Map) return DailyAt(at: defaultAt, days: weekdays, follow: true);
    return DailyAt(
      at: (j['at'] as num?)?.toInt() ?? defaultAt,
      days: {for (final d in j['days'] as List? ?? weekdays.toList()) if (d is num) d.toInt()},
      follow: j['follow'] as bool? ?? true,
    );
  }
}

/// Item 114: the options of the Smart helpers, kept in [AppData.helperPrefs].
extension HelperPrefs on AppData {
  /// Morning brief, 7:30 by default.
  DailyAt get briefAt => DailyAt.from(helperPrefs['brief'], 7 * 60 + 30);
  set briefAt(DailyAt v) => helperPrefs['brief'] = v.toJson();

  /// Wrap up the day, 17:30 by default.
  DailyAt get wrapAt => DailyAt.from(helperPrefs['wrap'], 17 * 60 + 30);
  set wrapAt(DailyAt v) => helperPrefs['wrap'] = v.toJson();

  /// Item 114 B: ask how long a task really took: 'always' (the owner's choice), 'unrecorded'
  /// (only when nothing was recorded) or 'never' (keep the recorded time).
  String get askActual => helperPrefs['askActual'] as String? ?? 'always';
  set askActual(String v) => helperPrefs['askActual'] = v;

  /// Item 114 B: let planning (Plan my day, What now) allow for how far off estimates usually are.
  bool get allowForEstimates => helperPrefs['allowEst'] as bool? ?? true;
  set allowForEstimates(bool v) => helperPrefs['allowEst'] = v;
}
