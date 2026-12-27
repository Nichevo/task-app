import 'dart:math';

import 'day_plan.dart';
import 'estimates.dart';
import 'gantt.dart' show daysBetween, stepsBefore, takesHours, workdayMinutes;
import 'models.dart';
import 'native.dart' show CalendarEvent;
import 'widgets/task_colors.dart' show ageProgress;

/// Item 114 C: Plan my day and What should I do now. Both rank the same way: what is overdue,
/// then due soonest, the matrix Do box, starred, In progress, then the oldest (reddest).

/// One thing to do: a task, or the next open step of one.
class Pick {
  Pick(this.task, this.step, this.minutes, this.score, this.why);
  final Task task;
  final TaskStep? step;

  /// How long to give it (its estimate, stretched by how far off estimates usually are).
  final int minutes;
  final double score;

  /// Short reasons, most important first ("Due Friday", "Do box"...).
  final List<String> why;

  String get title => step?.title ?? task.title;

  /// "Step 2 of 5" for a step.
  String? get stepLabel {
    final s = step;
    if (s == null) return null;
    return 'Step ${task.steps.indexOf(s) + 1} of ${task.steps.length}';
  }
}

/// A planned suggestion: [pick] at [start]. A long one can have several (item 120).
class PlannedPick {
  PlannedPick(this.pick, this.start, {int? minutes, this.more = false}) : minutes = minutes ?? pick.minutes;
  final Pick pick;
  final DateTime start;
  final int minutes;

  /// Part of the work, with more to do after it.
  bool more;
  DateTime get end => start.add(Duration(minutes: minutes));
}

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

/// Item 116: whether [stageId] is the board's Blocked column.
bool isBlockedStage(AppData data, String? stageId) =>
    stageId != null && (stageId == 'blocked' || data.stage(stageId)?.name.trim().toLowerCase() == 'blocked');

/// The next open step of [t] that isn't waiting for another open step, nor in the board's
/// Blocked column ([data]); null when it has none.
TaskStep? nextStep(Task t, [AppData? data]) {
  for (final s in t.steps) {
    if (s.done) continue;
    if (stepsBefore(t, s).any((b) => !b.done)) continue;
    if (data != null && s.placed && t.boardSteps.contains(s) && isBlockedStage(data, s.stageId)) continue;
    return s;
  }
  return null;
}

/// How much [t] should be done next, with why. [now] is when it would be done.
(double, List<String>) scoreTask(AppData data, Task t, DateTime now) {
  var score = 0.0;
  final why = <String>[];
  final due = t.dueBy;
  if (due != null) {
    // Item 119: say when it is the deadline that presses.
    final last = due == t.deadline && due != t.dueAt;
    final days = daysBetween(now, due);
    if (due.isBefore(now)) {
      score += 100 + min(30, -days * 3);
      why.add(last ? 'Past its deadline' : 'Overdue');
    } else if (days == 0) {
      score += 80;
      why.add(last ? 'Deadline today' : 'Due today');
    } else if (days <= 7) {
      score += 60 - days * 6;
      why.add('${last ? 'Deadline' : 'Due'} ${days == 1 ? 'tomorrow' : 'in $days days'}');
    } else {
      score += max(0, 15 - days / 3);
    }
  }
  switch (MatrixBox.byId(t.matrixBox)) {
    case MatrixBox.doNow:
      score += 30;
      why.add('${data.boxName(MatrixBox.doNow)} box');
    case MatrixBox.decide:
      score += 10;
    case MatrixBox.delete:
      score -= 30;
    default:
      break;
  }
  if (t.starred) {
    score += 20;
    why.add('Starred');
  }
  if (t.kanban && (t.stageId == 'doing' || data.stage(t.stageId)?.name.trim().toLowerCase() == 'in progress')) {
    score += 15;
    why.add('In progress');
  }
  final age = ageProgress(t, data.hoursToRed, byDue: data.colourByDue, now: now);
  score += min(15, age * 12);
  if (age >= 1 && due == null) why.add('Getting old');
  return (score, why);
}

/// The length to give [t] (or [step]), allowing for how far off estimates usually are.
int pickMinutes(AppData data, Task t, TaskStep? step, DateTime now, {double Function(String? categoryId)? factors}) {
  final base = planLength(data, t, step);
  final f = (factors ?? estimateFactors(data, now))(t.categoryId);
  final snap = max(5, data.dayPlan.snap);
  return max(snap, ((base * f) / snap).round() * snap);
}

/// Every open task worth suggesting (by [score]); a task with steps is suggested as its next
/// open step. Left out: what can't be done now (waiting on someone, or in the Blocked column,
/// item 116). [hidden] says which tasks to leave out (a focus mode, the Day plan's chips).
List<Pick> rankPicks(AppData data, DateTime now, {bool Function(Task t)? hidden}) {
  final out = <Pick>[];
  final factors = estimateFactors(data, now);
  for (final t in data.active) {
    if (t.habit || t.isSnoozed(now) || data.isLocked(t) || (hidden?.call(t) ?? false)) continue;
    if (t.waitingOn?.trim().isNotEmpty ?? false) continue;
    if (t.kanban && isBlockedStage(data, t.stageId)) continue;
    final step = t.steps.isEmpty ? null : nextStep(t, data);
    if (t.steps.isNotEmpty && step == null && t.steps.any((s) => !s.done)) continue;
    final (score, why) = scoreTask(data, t, now);
    out.add(Pick(t, step, pickMinutes(data, t, step, now, factors: factors), score, why));
  }
  out.sort((a, b) => b.score.compareTo(a.score));
  return out;
}

/// Item 114 C: the Plan my day options in [AppData.helperPrefs].
extension PlanPrefs on AppData {
  /// Share of the free time left free (0.15 = 15%).
  double get planLeaveFree => (helperPrefs['planFree'] as num?)?.toDouble() ?? 0.15;
  set planLeaveFree(double v) => helperPrefs['planFree'] = v;

  /// Lunch, minutes after midnight; null start = no lunch kept.
  int? get lunchStart => helperPrefs.containsKey('lunchStart') ? (helperPrefs['lunchStart'] as num?)?.toInt() : 12 * 60;
  set lunchStart(int? v) => helperPrefs['lunchStart'] = v;
  /// Item 120: whether something longer than any free stretch is split over several, and the
  /// shortest block worth planning for it.
  bool get planSplit => helperPrefs['planSplit'] as bool? ?? true;
  set planSplit(bool v) => helperPrefs['planSplit'] = v;
  int get planMinBlock => (helperPrefs['planMin'] as num?)?.toInt() ?? 30;
  set planMinBlock(int v) => helperPrefs['planMin'] = v;

  /// Item 120: whether more than one step of the same task can go on a day.
  bool get planManySteps => helperPrefs['planSteps'] as bool? ?? true;
  set planManySteps(bool v) => helperPrefs['planSteps'] = v;
  int get lunchMinutes => (helperPrefs['lunchLen'] as num?)?.toInt() ?? 60;
  set lunchMinutes(int v) => helperPrefs['lunchLen'] = v;

  /// What now may use where the phone is.
  bool get nowUsesPlace => helperPrefs['nowPlace'] as bool? ?? true;
  set nowUsesPlace(bool v) => helperPrefs['nowPlace'] = v;
}

/// Item 120: how long [t] (or [step]) still needs, less what is planned from [day] on and what
/// was already worked; 0 when all of it is planned. Its whole length also when that is more than
/// a working day, if long ones are split.
int leftToPlan(AppData data, Task t, TaskStep? step, DateTime day, DateTime now,
    {double Function(String? categoryId)? factors}) {
  final snap = max(5, data.dayPlan.snap);
  var need = pickMinutes(data, t, step, now, factors: factors);
  if (data.planSplit) {
    final hours = step == null
        ? (t.estimate == null ? takesHours(t.takesDays, t.takesMinutes, data) : null)
        : takesHours(step.takesDays, step.takesMinutes, data);
    if (hours != null && hours > workdayMinutes(data)) {
      need = (hours * (factors ?? estimateFactors(data, now))(t.categoryId) / snap).round() * snap;
    }
  }
  final slots = step == null ? t.ownSlots : t.slotsOf(step);
  final from = _d(day.isBefore(now) ? day : now);
  final ahead = slots.where((s) => s.doneAt == null && !s.start.isBefore(from));
  var left = need;
  // What was done in ticked blocks or the focus timer (which may be the same time).
  var worked = slots.where((s) => s.doneAt != null).fold(0, (a, s) => a + s.minutes);
  if (step == null && t.estimate != null) worked = max(worked, t.focus.values.fold(0, (a, m) => a + m));
  if (worked > 0) left = max(min(need, data.planMinBlock), need - worked);
  // One set by hand is all of it, however long; parts of a long one leave the rest.
  if (ahead.isNotEmpty) {
    if (ahead.every((s) => !s.part) || !data.planSplit) return 0;
    left -= ahead.fold(0, (a, s) => a + s.minutes);
    if (left < snap) return 0;
  }
  return max(snap, (left / snap).ceil() * snap);
}

/// Item 120: the first open step of [t] that isn't planned yet ([ends]: the planned ones and when
/// each ends) and only waits for steps that are.
TaskStep? _stepToPlan(AppData data, Task t, Map<String, DateTime> ends) {
  for (final s in t.steps) {
    if (s.done || ends.containsKey(s.id)) continue;
    if (stepsBefore(t, s).any((b) => !b.done && !ends.containsKey(b.id))) continue;
    if (s.placed && t.boardSteps.contains(s) && isBlockedStage(data, s.stageId)) continue;
    return s;
  }
  return null;
}

/// Item 114 C: fills [day]'s free working time with the most important open tasks and steps,
/// best first, each in the first free stretch it fits. Leaves [AppData.planLeaveFree] of the
/// free time free and keeps lunch. [attempt] > 0 tries a different mix (Try again). Nothing is
/// saved: the caller plans the result. [tooLong] is given the picks that no free stretch of the
/// day is long enough for (item 116).
///
/// Item 120: one longer than any free stretch is split over several, in blocks of at least
/// [AppData.planMinBlock]; [unfinished] is given the ones only partly planned with the minutes
/// left for another day. After a step the next one of its task can follow, later in the day.
///
/// Item 128: with [only], just the tasks with these ids.
List<PlannedPick> planDay(AppData data, DateTime day,
    {DateTime? now,
    List<CalendarEvent> events = const [],
    int attempt = 0,
    List<Pick>? tooLong,
    List<(Pick, int)>? unfinished,
    Set<String>? only}) {
  now ??= DateTime.now();
  final layout = layoutDay(data, day, events: events);
  final snap = max(5, data.dayPlan.snap);
  final gap = data.dayPlan.gapMinutes;
  // Free stretches, from now on when it's today, without lunch.
  var free = <(DateTime, DateTime)>[
    for (final f in layout.free) (f.start, f.end),
  ];
  if (_d(day) == _d(now)) {
    final from = snapUp(now, snap);
    free = [
      for (final (s, e) in free)
        if (e.isAfter(from)) (s.isBefore(from) ? from : s, e),
    ];
  }
  final ls = data.lunchStart;
  if (ls != null) {
    final l0 = DateTime(day.year, day.month, day.day).add(Duration(minutes: ls));
    final l1 = l0.add(Duration(minutes: data.lunchMinutes));
    free = [
      for (final (s, e) in free) ...[
        if (s.isBefore(l0)) (s, e.isBefore(l0) ? e : l0),
        if (e.isAfter(l1)) (s.isAfter(l1) ? s : l1, e),
      ],
    ].where((x) => x.$2.difference(x.$1).inMinutes >= snap).toList();
  }
  final total = free.fold(0, (a, x) => a + x.$2.difference(x.$1).inMinutes);
  var budget = (total * (1 - data.planLeaveFree)).round();
  final longest = free.fold(0, (a, x) => max(a, x.$2.difference(x.$1).inMinutes));
  final split = data.planSplit;
  final least = max(snap, (data.planMinBlock / snap).ceil() * snap);
  final factors = estimateFactors(data, now);
  // Already planned on this day: not again.
  final planned = {
    for (final b in layout.all) '${b.task.id}/${b.step?.id ?? ''}',
  };
  final at = day.isAfter(now) ? DateTime(day.year, day.month, day.day, 9) : now;
  // When each planned step ends, by task, so the ones after it go later.
  final ends = <String, Map<String, DateTime>>{};
  Pick? pickOf(Task t, double score, List<String> why) {
    if (t.steps.every((s) => s.done)) {
      if (planned.contains('${t.id}/')) return null;
      final left = leftToPlan(data, t, null, day, now!, factors: factors);
      return left == 0 ? null : Pick(t, null, left, score, why);
    }
    // Item 130: all of it has a time on another day already.
    if (t.ownSlots.isNotEmpty && leftToPlan(data, t, null, day, now!, factors: factors) == 0) return null;
    final done = ends.putIfAbsent(t.id, () => {});
    while (true) {
      final s = _stepToPlan(data, t, done);
      if (s == null || planned.contains('${t.id}/')) return null;
      final left = leftToPlan(data, t, s, day, now!, factors: factors);
      if (left > 0 && !planned.contains('${t.id}/${s.id}')) return Pick(t, s, left, score, why);
      if (!data.planManySteps) return null;
      // Planned already: the next one can come after it.
      final from = _d(day);
      done[s.id] = t.slotsOf(s).where((x) => x.doneAt == null && !x.start.isBefore(from)).fold(from, (a, x) => x.end.isAfter(a) ? x.end : a);
    }
  }

  var picks = [
    for (final p in rankPicks(data, at, hidden: (t) => only != null ? !only.contains(t.id) : planHides(data, t, now: now)))
      ?pickOf(p.task, p.score, p.why),
  ];
  if (attempt > 0) {
    // A different mix: the order shaken among picks of about the same weight.
    final rnd = Random(attempt);
    picks = [for (final p in picks) Pick(p.task, p.step, p.minutes, p.score + rnd.nextDouble() * 40, p.why)]
        .sorted((a, b) => b.score.compareTo(a.score));
  }
  bool splits(Pick p) => split && p.minutes > longest && p.minutes >= 2 * least && longest >= least;
  // Said even when the day is full before their turn; on a day without free time everything is.
  if (longest > 0) tooLong?.addAll(picks.where((p) => p.minutes > longest && !splits(p)));
  final out = <PlannedPick>[];
  // Takes [m] minutes at [start] out of the stretch [i]. Returns how many stretches it leaves.
  int take(int i, DateTime start, int m) {
    final (s, e) = free[i];
    final next = start.add(Duration(minutes: m + gap));
    final rest = [
      if (start.difference(s).inMinutes >= snap) (s, start.subtract(Duration(minutes: gap))),
      if (next.isBefore(e)) (next, e),
    ].where((x) => x.$2.isAfter(x.$1)).toList();
    free.replaceRange(i, i + 1, rest);
    budget -= m;
    return rest.length;
  }

  // Where something can start in a stretch, no sooner than [after], and how long it has there.
  (DateTime, int) room((DateTime, DateTime) x, DateTime? after) {
    final start = after == null || !after.isAfter(x.$1) ? x.$1 : snapUp(after, snap);
    return (start, x.$2.difference(start).inMinutes);
  }

  // Spreads [need] minutes of [p] over the stretches, at most [cap] of them. Returns what is left.
  int spread(Pick p, int need, int cap, DateTime? after, List<PlannedPick> parts) {
    for (var i = 0; i < free.length && need > 0 && min(budget, cap) >= least;) {
      final (start, length) = room(free[i], after);
      var m = min(need, min(length, min(budget, cap)) ~/ snap * snap);
      // No last bit too short to be worth it.
      if (m < need && need - m < least) m = need - least;
      if (m < least) {
        i++;
        continue;
      }
      parts.add(PlannedPick(p, start, minutes: m, more: true));
      need -= m;
      cap -= m;
      i += take(i, start, m);
    }
    return need;
  }

  // What can't be done that day even with all of it, and isn't due by then, gets half of it at
  // first, and at the end what the rest doesn't use.
  final share = budget ~/ 2;
  final whole = budget;
  final tomorrow = DateTime(day.year, day.month, day.day + 1);
  final big = <(Pick, int, DateTime?)>[];
  while (picks.isNotEmpty && budget >= snap) {
    final p = picks.removeAt(0);
    final steps = ends[p.task.id];
    final after = p.step == null || steps == null || steps.isEmpty
        ? null
        : steps.values.reduce((a, b) => a.isAfter(b) ? a : b).add(Duration(minutes: gap));
    final parts = <PlannedPick>[];
    if (splits(p)) {
      final due = p.task.dueBy;
      final waits = p.minutes > whole && (due == null || !due.isBefore(tomorrow));
      final need = spread(p, p.minutes, waits ? share : budget, after, parts);
      if (need > 0) {
        big.add((p, need, after));
        out.addAll(parts);
        continue;
      }
      parts.last.more = false;
    } else {
      if (p.minutes > budget + snap) continue;
      final i = free.indexWhere((x) => room(x, after).$2 >= p.minutes);
      if (i < 0) continue;
      final (start, _) = room(free[i], after);
      take(i, start, p.minutes);
      parts.add(PlannedPick(p, start));
    }
    out.addAll(parts);
    // The next step of the same task, a little less pressing than this one.
    if (p.step == null || !data.planManySteps) continue;
    steps![p.step!.id] = parts.last.end;
    final next = pickOf(p.task, p.score - 12, p.why);
    if (next == null) continue;
    final i = picks.indexWhere((x) => x.score < next.score);
    picks.insert(i < 0 ? picks.length : i, next);
  }
  for (final (p, need, after) in big) {
    final left = spread(p, need, budget, after, out);
    final mine = out.where((x) => identical(x.pick, p)).toList()..sort((a, b) => a.start.compareTo(b.start));
    if (mine.isEmpty) continue;
    if (left > 0) {
      unfinished?.add((p, left));
    } else {
      mine.last.more = false;
    }
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  // Two parts with only the gap between them are one.
  for (var i = out.length - 1; i > 0; i--) {
    final a = out[i - 1], b = out[i];
    if (!a.more || !identical(a.pick, b.pick) || b.start.difference(a.end).inMinutes > gap) continue;
    out.replaceRange(i - 1, i + 1, [PlannedPick(a.pick, a.start, minutes: b.end.difference(a.start).inMinutes, more: b.more)]);
  }
  return out;
}

extension<T> on List<T> {
  List<T> sorted(int Function(T a, T b) compare) => [...this]..sort(compare);
}

/// Item 114 C: what fits now.
class NowAdvice {
  NowAdvice(this.picks, {this.freeMinutes, this.until, this.planned = false, this.busyWith, this.busyUntil});

  /// Best first; empty when there is nothing to suggest.
  final List<Pick> picks;

  /// Minutes until the next meeting, event or planned time (null: nothing else today).
  final int? freeMinutes;

  /// What comes next ("Team lunch").
  final String? until;

  /// The first pick is planned for now on the Day plan.
  final bool planned;

  /// Item 116: the meeting or event on now and when it ends; the picks (and [freeMinutes]) are
  /// then for after it.
  final String? busyWith;
  final DateTime? busyUntil;
}

/// Item 114 C: one thing to do now (and a few more), from the time to the next fixed thing
/// today, the focus mode and where the phone is ([place], a saved place's name).
NowAdvice whatNow(AppData data, DateTime now, {List<CalendarEvent> events = const [], String? place}) {
  final layout = layoutDay(data, now, events: events);
  // Something planned right now comes first.
  final current = layout.all
      .where((b) => !b.done && !b.start.isAfter(now) && b.end.isAfter(now) && !b.shared)
      .firstOrNull;
  // Item 116: in a meeting (or several, one after the other): what to do once it's over.
  String? busyWith;
  var from = now;
  for (var again = true; again;) {
    again = false;
    for (final e in layout.events) {
      if (e.start.isAfter(from) || !e.end.isAfter(from)) continue;
      busyWith ??= e.event.title;
      from = e.end;
      again = true;
    }
  }
  // The next fixed thing: a block, a work meeting or a phone event starting later today.
  final starts = <(DateTime, String)>[
    for (final b in layout.all)
      if (!b.done && !b.start.isBefore(from) && b.start.isAfter(now) && !identical(b, current)) (b.start, b.step?.title ?? b.task.title),
    for (final e in layout.events)
      if (e.start.isAfter(from)) (e.start, e.event.title),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final next = starts.firstOrNull;
  final free = next?.$1.difference(from).inMinutes;
  final picks = <Pick>[];
  for (final p in rankPicks(data, now, hidden: (t) => !data.inMode(t))) {
    var score = p.score;
    final why = [...p.why];
    if (free != null) {
      if (p.minutes <= free) {
        score += 25;
        why.insert(0, next == null ? 'Fits' : 'Fits before ${next.$2}');
      } else {
        score -= 20;
      }
      if (free <= 30 && p.minutes <= 15) {
        score += 10;
        why.add('Quick win');
      }
    }
    final at = p.task.place ?? p.task.where?.name;
    if (place != null && at != null) {
      if (at.toLowerCase() == place.toLowerCase()) {
        score += 30;
        why.insert(0, 'You\'re at $place');
      } else {
        score -= 40;
      }
    }
    picks.add(Pick(p.task, p.step, p.minutes, score, why));
  }
  picks.sort((a, b) => b.score.compareTo(a.score));
  if (current != null) {
    final t = current.task;
    final step = current.step;
    picks.removeWhere((p) => identical(p.task, t) && p.step == step);
    picks.insert(0, Pick(t, step, current.end.difference(now).inMinutes, double.infinity, ['Planned now']));
  }
  return NowAdvice(picks.take(4).toList(),
      freeMinutes: free,
      until: next?.$2,
      planned: current != null,
      busyWith: busyWith,
      busyUntil: busyWith == null ? null : from);
}
