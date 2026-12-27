import 'dart:math';

import 'package:intl/intl.dart';

import 'auto_plan.dart';
import 'day_plan.dart';
import 'gantt.dart' show addDays;
import 'holidays.dart';
import 'models.dart';

/// Item 130: the week planner. Everything here is plain logic, so it can be tested without a
/// screen; lib/screens/week_plan_page.dart draws it.

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

/// The Monday of [day]'s week.
DateTime mondayOf(DateTime day) => addDays(_d(day), 1 - day.weekday);

/// "11 to 17 January", "28 December to 3 January" ("28 Dec to 3 Jan" when [short]), with the year
/// when it isn't [now]'s.
String weekTitle(DateTime monday, {DateTime? now, bool short = false}) {
  final sunday = addDays(monday, 6);
  final month = DateFormat(short ? 'd MMM' : 'd MMMM'), year = DateFormat(short ? 'd MMM yyyy' : 'd MMMM yyyy');
  final from = monday.month == sunday.month ? '${monday.day}' : month.format(monday);
  final to = sunday.year == (now ?? DateTime.now()).year || monday.year == (now ?? DateTime.now()).year
      ? month.format(sunday)
      : year.format(sunday);
  return '$from to $to';
}

/// A day planned by itself only when asked: a Saturday, a Sunday or a public holiday.
bool dayOff(DateTime day) => day.weekday > DateTime.friday || Holidays.isOff(day);

/// Something in the week planner's "To plan" list.
class WeekItem {
  const WeekItem(this.task, this.minutes, this.why, {this.step, this.missed, this.more = false, this.late = false});

  final Task task;
  final TaskStep? step;

  /// How long is still to plan.
  final int minutes;

  /// When it is due, or that its time went by.
  final String why;

  /// A planned time that went by without a tick: planning it again moves that one.
  final TimeSlot? missed;

  /// Part of it is planned already.
  final bool more;

  /// Overdue or missed.
  final bool late;

  String get title => step?.title ?? task.title;
}

/// How long [t] (or its [step]) still needs a time for, from today on; 0 when all of it has one.
int _left(AppData data, Task t, TaskStep? step, DateTime now) =>
    leftToPlan(data, t, step, now, now, factors: (_) => 1);

bool _ahead(TimeSlot s, DateTime now) => s.doneAt == null && !s.start.isBefore(_d(now));

/// When something is due, in few words: "Thu 14", "22 Jan" once it is weeks away.
String shortDue(DateTime? due, DateTime now) => due == null
    ? 'No date'
    : due.isBefore(now)
        ? 'Overdue'
        : DateFormat(due.isBefore(addDays(_d(now), 21)) ? 'EEE d' : due.year == now.year ? 'd MMM' : 'd MMM y').format(due);

/// The open tasks without a time from today on (or with only part of them planned): the ones whose
/// time went by first, then by due date. Left out: what the Day plan leaves out, what is snoozed
/// past the week and, when Settings keep other tasks out of the "To plan" list, what isn't due in
/// the week or on the Day plan.
List<WeekItem> weekTray(AppData data, DateTime monday, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final end = addDays(monday, 7);
  final out = <WeekItem>[];
  for (final t in data.active) {
    if (t.habit || planHides(data, t, now: at) || t.isSnoozed(end)) continue;
    final left = _left(data, t, null, at);
    if (left == 0) continue;
    // Each step has its own time.
    final open = t.steps.where((s) => !s.done);
    if (open.isNotEmpty && open.every((s) => _left(data, t, s, at) == 0)) continue;
    final more = t.ownSlots.any((s) => _ahead(s, at));
    final missed = more
        ? null
        : (t.ownSlots.where((s) => s.doneAt == null && s.end.isBefore(at)).toList()..sort((a, b) => b.start.compareTo(a.start)))
            .firstOrNull;
    final due = t.dueBy;
    if (!data.dayPlan.trayAll && !more && missed == null && !data.onDayPlan(t) && (due == null || !due.isBefore(end))) continue;
    out.add(WeekItem(
      t,
      missed == null ? left : missed.minutes,
      missed == null ? shortDue(due, at) : 'Missed ${DateFormat('EEE d').format(missed.start)}',
      missed: missed,
      more: more,
      late: missed != null || (due != null && due.isBefore(at)),
    ));
  }
  final far = DateTime(9999);
  out.sort((a, b) {
    if ((a.missed == null) != (b.missed == null)) return a.missed == null ? 1 : -1;
    final c = (a.task.dueBy ?? far).compareTo(b.task.dueBy ?? far);
    if (c != 0) return c;
    if (a.task.starred != b.task.starred) return a.task.starred ? -1 : 1;
    return a.task.title.toLowerCase().compareTo(b.task.title.toLowerCase());
  });
  return out;
}

/// The open steps of [t] still without a time, to drag one by one.
List<WeekItem> weekTraySteps(AppData data, Task t, {DateTime? now}) {
  final at = now ?? DateTime.now();
  return [
    for (final s in t.steps)
      if (!s.done)
        if (_left(data, t, s, at) case final left when left > 0)
          WeekItem(t, left, s.dueAt == null ? 'Step' : shortDue(s.dueAt, at),
              step: s, more: t.slotsOf(s).any((x) => _ahead(x, at)), late: s.dueAt?.isBefore(at) ?? false),
  ];
}

/// Where something dropped on a day would go.
class WeekDrop {
  const WeekDrop(this.start, this.minutes, {this.of, this.into});

  final DateTime start;
  final int minutes;

  /// How long all of it is, when only part of it goes here.
  final int? of;

  /// What it would run into.
  final String? into;

  DateTime get end => start.add(Duration(minutes: minutes));
}

/// What is planned on [l]'s day that something at [start] has to stay clear of, [but] itself.
Iterable<Placed> _solid(DayLayout l, TimeSlot? but) => <Placed>[
      ...l.blocks.where((b) => !b.shared && !b.hidden && !identical(b.slot, but)),
      ...l.events,
    ];

/// Item [i] (or, with [moving], a planned time) dropped at [start] on [l]'s day. Something long is
/// split when Settings allow it: what fits before the next planned time or the end of working
/// hours goes here, and the rest stays to plan.
WeekDrop weekDrop(AppData data, DayLayout l, DateTime start, int minutes, {TimeSlot? moving, bool shared = false}) {
  final others = _solid(l, moving);
  if (moving == null && data.planSplit) {
    final least = max(data.planMinBlock, data.dayPlan.snap);
    var room = l.workEnd.isAfter(start) ? l.workEnd.difference(start).inMinutes : 0;
    for (final o in others) {
      if (!o.end.isAfter(start)) continue;
      room = o.start.isAfter(start) ? min(room, o.start.difference(start).inMinutes - data.dayPlan.gapMinutes) : 0;
    }
    // Only what takes over two hours: something shorter goes where it was dropped, whole.
    if (minutes >= 2 * least && minutes > 120 && room >= least && room < minutes) {
      final snap = data.dayPlan.snap;
      var m = room ~/ snap * snap;
      // No last bit too short to be worth it.
      if (minutes - m < least) m = minutes - least;
      if (m >= least) return WeekDrop(start, m, of: minutes);
    }
  }
  final end = start.add(Duration(minutes: minutes));
  final into = shared
      ? null
      : others.where((o) => o.start.isBefore(end) && start.isBefore(o.end)).fold<Placed?>(
          null, (a, o) => a == null || o.start.isBefore(a.start) ? o : a);
  return WeekDrop(start, minutes, into: switch (into) {
    null => null,
    EventBlock e => e.event.title,
    PlanBlock b => b.title,
    _ => '',
  });
}

/// The planned times "Clear the plan" takes away: the ones shown in the week that are still to
/// come. What is ticked, has started or belongs to a work meeting stays.
List<(Task, TimeSlot)> clearableIn(AppData data, DateTime monday, {DateTime? now}) {
  final at = now ?? DateTime.now();
  return [
    for (var i = 0; i < 7; i++)
      for (final b in blocksOn(data, addDays(monday, i)))
        if (!b.done && b.start.isAfter(at) && b.slot.meetingId == null && !planHides(data, b.task, now: at)) (b.task, b.slot),
  ];
}

/// The days "Plan my week" fills: from today on, and days off only with [daysOff].
List<DateTime> daysToPlan(DateTime monday, {required bool daysOff, DateTime? now}) {
  final today = _d(now ?? DateTime.now());
  return [
    for (var i = 0; i < 7; i++)
      if (addDays(monday, i) case final d when !d.isBefore(today) && (daysOff || !dayOff(d))) d,
  ];
}

/// "Wednesday is nearly full." for the fullest of the days ([load] 1 = full), or null when there is
/// room everywhere.
String? fullDays(List<DateTime> days, List<double> load) {
  String names(Iterable<DateTime> d) => d.map((x) => DateFormat('EEEE').format(x)).join(' and ');
  final over = [for (final (i, d) in days.indexed) if (load[i] > 1.001) d];
  final nearly = [for (final (i, d) in days.indexed) if (load[i] > 0.9 && load[i] <= 1.001) d];
  if (over.length + nearly.length > 3) return '${over.length + nearly.length} days are full.';
  final said = [
    if (over.isNotEmpty) '${names(over)} ${over.length == 1 ? 'is' : 'are'} too full',
    if (nearly.isNotEmpty) '${names(nearly)} ${nearly.length == 1 ? 'is' : 'are'} nearly full',
  ];
  return said.isEmpty ? null : '${said.join(', ')}.';
}

/// What of a plan is left for after the week: each task planned only in part, with the minutes.
List<(String, int)> leftOver(AppData data, List<(Task, TimeSlot)> plan, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final seen = <String>{};
  return [
    for (final (t, s) in plan)
      if (s.part && seen.add('${t.id}/${s.stepId ?? ''}'))
        if (t.steps.where((x) => x.id == s.stepId).firstOrNull case final step)
          if (_left(data, t, step, at) case final left when left > 0) (step?.title ?? t.title, left),
  ];
}

extension WeekPrefs on AppData {
  /// "Plan my week" also fills the days off.
  bool get planDaysOff => helperPrefs['planOff'] as bool? ?? false;
  set planDaysOff(bool v) => helperPrefs['planOff'] = v;
}
