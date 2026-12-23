import 'dart:math';

import 'package:intl/intl.dart';

import 'holidays.dart';
import 'models.dart';

/// Item 72: the Gantt chart's arithmetic, kept apart from the screens so it can be tested.

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

bool isWeekend(DateTime d) => d.weekday == DateTime.saturday || d.weekday == DateTime.sunday;

/// Item 118: a weekend or a public holiday that counts as a day off (Settings, Public holidays).
bool isDayOff(DateTime d) => isWeekend(d) || Holidays.isOff(d);

/// [d], or the first working day after it when it is a day off.
DateTime onWorkday(DateTime d) {
  var x = d;
  while (isDayOff(x)) {
    x = addDays(x, 1);
  }
  return x;
}

/// Calendar days from [a] to [b] (both taken as whole days); negative when [b] is earlier.
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n, d.hour, d.minute);

/// The last day of [days] days of work starting on [start]. Without [weekends], weekends and
/// public holidays are skipped (a start on a weekend begins on the Monday).
DateTime workEnd(DateTime start, int days, {required bool weekends}) {
  var d = dayOf(start);
  if (!weekends) {
    while (isDayOff(d)) {
      d = addDays(d, 1);
    }
  }
  var left = max(days, 1) - 1;
  while (left > 0) {
    d = addDays(d, 1);
    if (weekends || !isDayOff(d)) left--;
  }
  return d;
}

/// The first day of [days] days of work ending on [end] (counting back, like [workEnd]).
DateTime workStart(DateTime end, int days, {required bool weekends}) {
  var d = dayOf(end);
  if (!weekends) {
    while (isDayOff(d)) {
      d = addDays(d, -1);
    }
  }
  var left = max(days, 1) - 1;
  while (left > 0) {
    d = addDays(d, -1);
    if (weekends || !isDayOff(d)) left--;
  }
  return d;
}

/// Days of work from [start] to [end] inclusive (at least 1).
int workDays(DateTime start, DateTime end, {required bool weekends}) {
  var n = 0;
  for (var d = dayOf(start); !d.isAfter(dayOf(end)); d = addDays(d, 1)) {
    if (weekends || !isDayOff(d)) n++;
  }
  return max(n, 1);
}

bool weekendsFor(Task t, AppData data) => t.countWeekends ?? data.ganttWeekends;

/// 1.12.10: a working day's minutes, from the Day plan's working hours (9 h by default).
int workdayMinutes(AppData data) => max(60, data.dayPlan.workEnd - data.dayPlan.workStart);

/// 1.12.10: the working days [minutes] of work fill (at least one).
int daysForMinutes(int minutes, AppData data) => max(1, (minutes / workdayMinutes(data)).ceil());

/// 1.12.10: the length in minutes when it was given in hours and still matches [days] (it
/// doesn't once the days are changed some other way, a drag on the chart, say).
int? takesHours(int? days, int? minutes, AppData data) =>
    days != null && minutes != null && minutes > 0 && days == daysForMinutes(minutes, data) ? minutes : null;

/// 1.12.10: "6 h", "12 h (2 work days)" or "3 work days" (no "work" when weekends count).
String describeTakes(int days, int? minutes, AppData data, {bool weekends = false}) {
  final d = '$days ${weekends ? '' : 'work '}day${days == 1 ? '' : 's'}';
  final m = takesHours(days, minutes, data);
  if (m == null) return d;
  final h = m % 60 == 0 ? '${m ~/ 60} h' : m < 60 ? '$m min' : '${m ~/ 60} h ${m % 60} min';
  return days == 1 ? h : '$h ($d)';
}

/// Where a task's bar sits: [start] to [end] as whole days. [guessedStart] when there is no start
/// date and the bar counts back from the due date. [due] is the due day (the flag).
class GanttBar {
  const GanttBar(this.task, this.start, this.end, {this.due, this.guessedStart = false});

  final Task task;
  final DateTime start;
  final DateTime end;

  /// The date it is held to: the task's deadline, or its due date when it has none.
  final DateTime? due;
  final bool guessedStart;

  /// Expected to finish after it's due.
  bool get late => due != null && end.isAfter(due!);

  /// Days late (0 when on time).
  int get lateDays => late ? daysBetween(due!, end) : 0;

  int get length => daysBetween(start, end) + 1;
}

/// The bar for [t], or null when it has neither a start nor a due date ("Needs dates").
GanttBar? barFor(Task t, AppData data) {
  // Item 119: drawn to its planned finish, and held to its deadline when it has one.
  final plan = t.dueAt ?? t.deadline;
  final due = plan == null ? null : dayOf(plan);
  final last = t.finalDue == null ? null : dayOf(t.finalDue!);
  final weekends = weekendsFor(t, data);
  if (t.milestone) {
    final day = due ?? (t.startAt == null ? null : dayOf(t.startAt!));
    return day == null ? null : GanttBar(t, day, day, due: last);
  }
  final start = t.startAt == null ? null : dayOf(t.startAt!);
  if (start != null) {
    final takes = t.takesDays;
    final end = takes != null
        ? workEnd(start, takes, weekends: weekends)
        : due != null && !due.isBefore(start)
            ? due
            : start;
    return GanttBar(t, start, end, due: last);
  }
  if (due != null) {
    final takes = t.takesDays;
    return GanttBar(t, takes == null ? due : workStart(due, takes, weekends: weekends), due,
        due: last, guessedStart: true);
  }
  return null;
}

/// Item 72: where a step's bar sits, worked out like a task's (weekends as its task counts
/// them). Null without a start or due date. A step with only a due date is one day (a diamond).
GanttBar? stepBar(Task t, TaskStep s, AppData data) {
  final due = s.dueAt == null ? null : dayOf(s.dueAt!);
  final weekends = weekendsFor(t, data);
  final start = s.startAt == null ? null : dayOf(s.startAt!);
  final takes = s.takesDays;
  if (start != null) {
    final end = takes != null
        ? workEnd(start, takes, weekends: weekends)
        : due != null && !due.isBefore(start)
            ? due
            : start;
    return GanttBar(t, start, end, due: due);
  }
  if (due != null) {
    return GanttBar(t, takes == null ? due : workStart(due, takes, weekends: weekends), due,
        due: due, guessedStart: takes != null);
  }
  return null;
}

// --- Steps that come after other steps (item 85) ---

TaskStep? stepById(Task t, String id) => t.steps.where((s) => s.id == id).firstOrNull;

/// The steps [s] comes after that still exist.
List<TaskStep> stepsBefore(Task t, TaskStep s) => [for (final id in s.afterIds) ?stepById(t, id)];

/// Item 116: the minutes [s] takes when that is part of one day, so steps that come after each
/// other can share a day. Null for a step without a length or of whole days.
int? partDay(TaskStep s, AppData data) =>
    s.takesDays != 1 ? null : takesHours(1, s.takesMinutes, data);

DateTime? _stepEnd(Task t, TaskStep s, AppData data) =>
    s.done && s.doneAt != null ? dayOf(s.doneAt!) : stepBar(t, s, data)?.end;

/// Minutes gone of the day [s] (a part-day step) ends on: its own and those of the part-day
/// steps before it on the same day.
int _usedBy(Task t, TaskStep s, AppData data, Set<String> seen) {
  final mine = partDay(s, data) ?? workdayMinutes(data);
  final day = stepBar(t, s, data)?.start;
  if (s.done || day == null || !seen.add(s.id)) return mine;
  var before = 0;
  for (final p in stepsBefore(t, s)) {
    if (partDay(p, data) == null || p.done || _stepEnd(t, p, data) != day) continue;
    before = max(before, _usedBy(t, p, data, {...seen}));
  }
  return before + mine;
}

/// Minutes needed on the day [s] (a part-day step) starts on: its own and those of the part-day
/// steps after it on the same day.
int _neededBy(Task t, TaskStep s, AppData data, Set<String> seen) {
  final mine = partDay(s, data) ?? workdayMinutes(data);
  final day = stepBar(t, s, data)?.end;
  if (day == null || !seen.add(s.id)) return mine;
  var after = 0;
  for (final f in t.steps) {
    if (f.done || !f.afterIds.contains(s.id) || partDay(f, data) == null || stepBar(t, f, data)?.start != day) continue;
    after = max(after, _neededBy(t, f, data, {...seen}));
  }
  return mine + after;
}

/// The day after the latest end of the steps [s] comes after (a ticked one ends the day it was
/// ticked), or that same day when they take a few hours each and still fit in it (item 116).
/// Null when it comes after nothing with dates.
DateTime? stepEarliestStart(Task t, TaskStep s, AppData data) {
  DateTime? latest;
  for (final p in stepsBefore(t, s)) {
    final end = _stepEnd(t, p, data);
    if (end == null) continue;
    if (latest == null || end.isAfter(latest)) latest = end;
  }
  if (latest == null) return null;
  final mine = partDay(s, data);
  if (mine == null) return addDays(latest, 1);
  var used = 0;
  for (final p in stepsBefore(t, s)) {
    if (_stepEnd(t, p, data) != latest) continue;
    if (partDay(p, data) == null) return addDays(latest, 1);
    used = max(used, _usedBy(t, p, data, {s.id}));
  }
  return used + mine <= workdayMinutes(data) ? latest : addDays(latest, 1);
}

/// Item 116: the latest day [s] can end for what comes after it to start when it does: the day
/// before, or the same day when they take a few hours each and fit. Null when nothing that comes
/// after it has dates.
DateTime? stepLatestEnd(Task t, TaskStep s, AppData data) {
  DateTime? out;
  final mine = partDay(s, data);
  for (final f in t.steps) {
    if (f.done || !f.afterIds.contains(s.id)) continue;
    final start = stepBar(t, f, data)?.start;
    if (start == null) continue;
    final share = mine != null &&
        partDay(f, data) != null &&
        mine + _neededBy(t, f, data, {s.id}) <= workdayMinutes(data);
    final l = share ? start : addDays(start, -1);
    if (out == null || l.isBefore(out)) out = l;
  }
  return out;
}

/// Whether open step [s] is planned to start before what it comes after ends.
bool stepClashes(Task t, TaskStep s, AppData data) {
  if (s.done) return false;
  final bar = stepBar(t, s, data);
  final earliest = stepEarliestStart(t, s, data);
  return bar != null && earliest != null && bar.start.isBefore(earliest);
}

/// Would making [s] come after [other] make a loop (or is it itself)?
bool stepWouldLoop(Task t, TaskStep s, TaskStep other) {
  final seen = <String>{};
  var wave = [other.id];
  while (wave.isNotEmpty) {
    final next = <String>[];
    for (final id in wave) {
      if (id == s.id) return true;
      if (!seen.add(id)) continue;
      next.addAll(stepById(t, id)?.afterIds ?? const []);
    }
    wave = next;
  }
  return false;
}

/// Moves each open step that would start before what it comes after ends later, by just enough
/// (to the next working day when the task skips weekends), along whole chains. Its start and due
/// date move together. Never moves anything earlier. Returns how many steps moved.
int pushSteps(Task t, AppData data) {
  final weekends = weekendsFor(t, data);
  final moved = <String>{};
  for (var pass = 0; pass < t.steps.length * 3 + 1; pass++) {
    var any = false;
    for (final s in t.steps) {
      if (s.done || s.afterIds.isEmpty) continue;
      final bar = stepBar(t, s, data);
      final after = stepEarliestStart(t, s, data);
      if (bar == null || after == null || !bar.start.isBefore(after)) continue;
      final days = max(1, daysBetween(bar.start, workEnd(after, 1, weekends: weekends)));
      if (s.startAt != null) s.startAt = addDays(s.startAt!, days);
      if (s.dueAt != null) s.dueAt = addDays(s.dueAt!, days);
      moved.add(s.id);
      any = true;
    }
    if (!any) break;
  }
  return moved.length;
}

/// Makes each of [steps] (in that order) come after the one before it.
void chainSteps(List<TaskStep> steps) {
  for (var i = 1; i < steps.length; i++) {
    steps[i].afterIds
      ..clear()
      ..add(steps[i - 1].id);
  }
}

/// Drops "comes after" ids that point at steps no longer in [t].
void tidyStepLinks(Task t) {
  final ids = {for (final s in t.steps) s.id};
  for (final s in t.steps) {
    s.afterIds.removeWhere((id) => !ids.contains(id));
  }
}

/// "After Design", "After 2 steps", or null.
String? stepAfterLabel(Task t, TaskStep s) {
  final before = stepsBefore(t, s);
  if (before.isEmpty) return null;
  return before.length == 1 ? 'After "${before.single.title}"' : 'After ${before.length} steps';
}

/// Whether a step shows as a diamond (a date only) rather than a bar.
bool stepIsPoint(TaskStep s) => s.startAt == null && s.takesDays == null;

/// Finds a task by id, open or ticked off.
Task? anyTask(AppData data, String id) =>
    data.task(id) ?? data.archived.where((t) => t.id == id).firstOrNull;

/// The earliest day [t] can start: the day after the latest end of what it comes after, plus its
/// wait days. Null when it comes after nothing with dates. Ticked-off tasks count from when they
/// were ticked.
DateTime? earliestStart(Task t, AppData data) {
  DateTime? latest;
  for (final id in t.afterIds) {
    final p = anyTask(data, id);
    if (p == null) continue;
    final end = p.closedAt != null ? dayOf(p.closedAt!) : barFor(p, data)?.end;
    if (end == null) continue;
    if (latest == null || end.isAfter(latest)) latest = end;
  }
  return latest == null ? null : addDays(latest, 1 + (t.lagDays ?? 0));
}

/// An arrow on the chart: [to] comes after [from]. [clash] when [to] is planned to start before
/// [from] (plus the wait) ends.
class GanttLink {
  const GanttLink(this.from, this.to, this.clash);

  final Task from;
  final Task to;
  final bool clash;
}

/// The arrows between the tasks in [shown].
List<GanttLink> linksAmong(Iterable<Task> shown, AppData data) {
  final ids = {for (final t in shown) t.id: t};
  final out = <GanttLink>[];
  for (final t in shown) {
    if (t.closedAt != null) continue;
    final bar = barFor(t, data);
    for (final id in t.afterIds) {
      final p = ids[id];
      if (p == null) continue;
      final pEnd = p.closedAt != null ? dayOf(p.closedAt!) : barFor(p, data)?.end;
      final clash = bar != null && pEnd != null && bar.start.isBefore(addDays(pEnd, 1 + (t.lagDays ?? 0)));
      out.add(GanttLink(p, t, clash));
    }
  }
  return out;
}

/// Whether [t] clashes with anything it comes after.
bool clashes(Task t, AppData data) {
  final bar = barFor(t, data);
  final earliest = earliestStart(t, data);
  return t.closedAt == null && bar != null && earliest != null && bar.start.isBefore(earliest);
}

/// Open tasks that come after [t], directly or further down the chain, nearest first.
List<Task> followersOf(Task t, AppData data) {
  final out = <Task>[];
  final seen = {t.id};
  var wave = [t];
  while (wave.isNotEmpty) {
    final next = <Task>[];
    for (final w in wave) {
      for (final f in data.active) {
        if (seen.contains(f.id) || !f.afterIds.contains(w.id)) continue;
        seen.add(f.id);
        out.add(f);
        next.add(f);
      }
    }
    wave = next;
  }
  return out;
}

/// How many days each follower of [t] has to move later so none starts before what it comes
/// after ends (only the ones that would clash, by just enough). Works on a copy of the dates.
Map<Task, int> pushPlan(Task t, AppData data) {
  final out = <Task, int>{};
  for (final f in followersOf(t, data)) {
    final bar = barFor(f, data);
    if (bar == null) continue;
    // Ends of earlier tasks as they will be after the pushes worked out so far.
    DateTime? latest;
    for (final id in f.afterIds) {
      final p = anyTask(data, id);
      if (p == null) continue;
      var end = p.closedAt != null ? dayOf(p.closedAt!) : barFor(p, data)?.end;
      if (end == null) continue;
      final moved = out[p];
      if (moved != null) end = addDays(end, moved);
      if (latest == null || end.isAfter(latest)) latest = end;
    }
    if (latest == null) continue;
    final earliest = addDays(latest, 1 + (f.lagDays ?? 0));
    if (bar.start.isBefore(earliest)) out[f] = daysBetween(bar.start, earliest);
  }
  return out;
}

// --- Deadlines (item 119) ---

DateTime _onDayOf(DateTime day, DateTime time) => DateTime(day.year, day.month, day.day, time.hour, time.minute);

/// With a deadline of its own, [t]'s due date is its planned finish: puts it where the bar ends.
void finishWithBar(Task t, AppData data) {
  if (!t.gantt || t.deadline == null || t.milestone || t.startAt == null || t.takesDays == null) return;
  t.dueAt = _onDayOf(barFor(t, data)!.end, t.dueAt ?? t.deadline!);
}

/// Moves the bar and planned finish of [t], which has a deadline of its own, so it starts on
/// [start] and takes as many days of work as now.
void movePlanTo(Task t, DateTime start, AppData data) {
  final bar = barFor(t, data)!;
  final weekends = weekendsFor(t, data);
  final end = t.milestone ? start : workEnd(start, workDays(bar.start, bar.end, weekends: weekends), weekends: weekends);
  if (t.startAt != null || !t.milestone && bar.length > 1) t.startAt = dayOf(start);
  t.dueAt = _onDayOf(end, t.dueAt ?? t.deadline!);
}

/// What is wrong with [t]'s deadline, or null: it has passed, or the plan ends after it.
String? deadlineTrouble(Task t, AppData data, DateTime now) {
  final last = t.deadline;
  if (last == null || t.closedAt != null) return null;
  if (last.isBefore(now)) return 'The deadline has passed';
  var end = t.dueAt;
  final bar = t.gantt ? barFor(t, data) : null;
  if (bar != null && (end == null || bar.end.isAfter(end))) end = bar.end;
  if (end == null || !end.isAfter(last)) return null;
  final days = daysBetween(last, end);
  return days == 0 ? 'Planned to finish later that day' : 'Planned to finish $days day${days == 1 ? '' : 's'} after the deadline';
}

/// Moves [t]'s start and due date by [days] (its time of day stays). A deadline stays put.
void shiftDates(Task t, int days) {
  if (t.deadline != null) t.dueAt ??= t.deadline;
  if (t.startAt != null) t.startAt = addDays(t.startAt!, days);
  if (t.dueAt != null) t.dueAt = addDays(t.dueAt!, days);
}

/// Would making [t] come after [other] make a loop?
bool wouldLoop(Task t, Task other, AppData data) =>
    other.id == t.id || followersOf(t, data).any((f) => f.id == other.id);

/// The date range a chart of [bars] needs: a few days either side, always including today.
(DateTime, DateTime) chartRange(Iterable<GanttBar> bars, DateTime now) {
  var first = dayOf(now), last = dayOf(now);
  for (final b in bars) {
    if (b.start.isBefore(first)) first = b.start;
    if (b.end.isAfter(last)) last = b.end;
    if (b.due != null && b.due!.isAfter(last)) last = b.due!;
    final ps = b.task.planStart;
    if (ps != null && dayOf(ps).isBefore(first)) first = dayOf(ps);
  }
  // Start on a Monday a few days back, run at least three weeks.
  first = addDays(first, -3);
  first = addDays(first, -(first.weekday - 1));
  last = addDays(last, 7);
  if (daysBetween(first, last) < 20) last = addDays(first, 20);
  return (first, last);
}

// --- Burn-down (item 77) ---

/// What a burn-down counts: tasks and steps left, or days of work left.
enum BurnUnit { items, days }

/// A burn-down of a set of chart tasks: work left each day from [start] to today, the ideal line
/// from [total] at [start] to nothing at [end], and when it would finish at the pace of the last
/// two weeks ([projected], null when nothing was done lately).
class BurnDown {
  const BurnDown(this.start, this.end, this.total, this.left, this.projected, this.unit);

  final DateTime start;

  /// The planned finish: the latest bar end.
  final DateTime end;
  final double total;

  /// Work left at the end of each day from [start] to today.
  final List<double> left;
  final DateTime? projected;
  final BurnUnit unit;

  double get now => left.isEmpty ? total : left.last;

  /// The ideal amount left on [d].
  double idealOn(DateTime d) {
    final span = max(daysBetween(start, end), 1);
    return (total * (1 - daysBetween(start, d) / span)).clamp(0, total).toDouble();
  }

  /// Days the projected finish is after the plan (negative when early); null without a projection.
  int? get daysLate => projected == null ? null : daysBetween(end, projected!);
}

/// Every chart task in [categoryId] (null = all, '' = no category), open or ticked off.
List<Task> burnTasks(AppData data, String? categoryId) {
  bool inCat(Task t) => categoryId == null ||
      (categoryId.isEmpty ? data.category(t.categoryId) == null : t.categoryId == categoryId);
  return [
    for (final t in data.active)
      if (t.gantt && inCat(t)) t,
    for (final t in data.archived)
      if (t.gantt && inCat(t)) t,
  ];
}

/// The burn-down for [tasks] (see [burnTasks]), or null when none has dates.
BurnDown? burnDown(List<Task> tasks, AppData data, DateTime now, {BurnUnit unit = BurnUnit.items}) {
  // Each piece of work: how much it is worth and when it was done (null = not yet).
  final pieces = <(double, DateTime?)>[];
  DateTime? start, end;
  for (final t in tasks) {
    final bar = barFor(t, data);
    if (bar == null) continue;
    final s = t.planStart != null ? dayOf(t.planStart!) : bar.start;
    if (start == null || s.isBefore(start)) start = s;
    if (end == null || bar.end.isAfter(end)) end = bar.end;
    final weight = unit == BurnUnit.items ? null : workDays(bar.start, bar.end, weekends: weekendsFor(t, data)).toDouble();
    if (t.steps.isEmpty) {
      pieces.add((weight ?? 1, t.closedAt));
    } else {
      final each = weight == null ? 1.0 : weight / t.steps.length;
      for (final st in t.steps) {
        // A step ticked before tick times were kept (1.8.6) counts as done from the start.
        pieces.add((each, st.done ? (st.doneAt ?? t.closedAt ?? DateTime(2000)) : t.closedAt));
      }
    }
  }
  if (start == null || end == null) return null;
  return _burnOf(pieces, start, end, now, unit);
}

/// Item 86: the burn-down of one task's steps, for tasks with two or more steps and a planned
/// finish (the task's bar end, else its steps' latest end), on the Gantt chart or not. Starts
/// at the first plan start, the task's or a step's start, or when the task was added.
/// Counting days of work, a step counts its own days when it has a bar, and steps without
/// share what is left of the task's days.
BurnDown? taskBurnDown(Task t, AppData data, DateTime now, {BurnUnit unit = BurnUnit.items}) {
  if (t.steps.length < 2) return null;
  final weekends = weekendsFor(t, data);
  final taskBar = barFor(t, data);
  final stepBars = {for (final st in t.steps) st.id: stepBar(t, st, data)};
  DateTime? end = taskBar?.end;
  DateTime? start = t.planStart != null ? dayOf(t.planStart!) : taskBar?.start;
  for (final b in stepBars.values) {
    if (b == null) continue;
    if (taskBar == null && (end == null || b.end.isAfter(end))) end = b.end;
    if (start == null || b.start.isBefore(start)) start = b.start;
  }
  if (end == null) return null;
  start ??= dayOf(t.createdAt);
  if (start.isAfter(end)) start = end;
  final weights = <String, double>{};
  if (unit == BurnUnit.days) {
    var own = 0.0;
    final without = <String>[];
    for (final st in t.steps) {
      final b = stepBars[st.id];
      if (b != null && !stepIsPoint(st)) {
        final w = workDays(b.start, b.end, weekends: weekends).toDouble();
        weights[st.id] = w;
        own += w;
      } else {
        without.add(st.id);
      }
    }
    if (without.isNotEmpty) {
      final rest = workDays(start, end, weekends: weekends) - own;
      final each = rest > without.length ? rest / without.length : 1.0;
      for (final id in without) {
        weights[id] = each;
      }
    }
  }
  final pieces = [
    for (final st in t.steps)
      (weights[st.id] ?? 1.0, st.done ? (st.doneAt ?? t.closedAt ?? DateTime(2000)) : t.closedAt),
  ];
  return _burnOf(pieces, start, end, now, unit);
}

BurnDown _burnOf(List<(double, DateTime?)> pieces, DateTime start, DateTime end, DateTime now, BurnUnit unit) {
  final today = dayOf(now);
  if (start.isAfter(today)) start = today;
  final total = pieces.fold(0.0, (a, p) => a + p.$1);
  final left = <double>[];
  for (var d = start; !d.isAfter(today); d = addDays(d, 1)) {
    final next = addDays(d, 1);
    left.add(total - pieces.where((p) => p.$2 != null && p.$2!.isBefore(next)).fold(0.0, (a, p) => a + p.$1));
  }
  // Pace over the last 14 days (or since the start, if sooner).
  final from = addDays(today, -13).isBefore(start) ? start : addDays(today, -13);
  final days = daysBetween(from, today) + 1;
  final doneLately =
      pieces.where((p) => p.$2 != null && !p.$2!.isBefore(from)).fold(0.0, (a, p) => a + p.$1);
  final remaining = left.last;
  DateTime? projected;
  if (remaining <= 0) {
    projected = today;
  } else if (doneLately > 0) {
    projected = addDays(today, (remaining / (doneLately / days)).ceil());
  }
  return BurnDown(start, end, total, left, projected, unit);
}

/// One line about a burn-down, for the chart's caption and for sharing.
String burnSummary(BurnDown b) {
  final left = b.now == b.now.roundToDouble() ? b.now.toInt().toString() : b.now.toStringAsFixed(1);
  final unit = b.unit == BurnUnit.items
      ? (left == '1' ? 'task or step' : 'tasks and steps')
      : (left == '1' ? 'day of work' : 'days of work');
  final fmt = DateFormat('EEE d MMM');
  final late = b.daysLate;
  final pace = b.projected == null
      ? 'nothing done in the last two weeks'
      : b.now <= 0
          ? 'all done'
          : 'at this pace done ${fmt.format(b.projected!)}'
              '${late == null || late == 0 ? ', on plan' : late > 0 ? ', $late day${late == 1 ? '' : 's'} after the plan' : ', ${-late} day${late == -1 ? '' : 's'} early'}';
  return '$left $unit left, planned to finish ${fmt.format(b.end)}; $pace';
}
