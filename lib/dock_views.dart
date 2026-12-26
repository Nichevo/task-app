import 'package:flutter/widgets.dart' show StringCharacters, debugPrint;
import 'package:intl/intl.dart';

import 'daily_helpers.dart' show doneOn;
import 'day_plan.dart';
import 'focus_timer.dart';
import 'models.dart';
import 'modes.dart' show modeNow;
import 'pace.dart';

/// Item 125: views for the card Window Dock opens when you point at the Task Blocks button. Each
/// one answers one question at a glance. To add one, write a function that gives its rows and add
/// it to [dockViews]; its switch in Settings and its place in the file follow from that.
final dockViews = <DockView>[
  DockView('now', 'Now and next', 'What you are on, the focus timer, and how long until the next thing', nowAndNext),
  DockView('today', 'Left today', 'How much of today is done, and whether the rest fits in the time left', leftToday),
  DockView('projects', 'Projects on track', 'Tasks with steps and how far they are, late ones first', projectsOnTrack),
];

/// The dock's limits (docs/WINDOW_DOCK.md).
const dockViewNameLength = 24;
const dockRowLimit = 14;
const dockLabelLength = 40;
const dockValueLength = 20;

/// How many tasks [projectsOnTrack] lists before "3 more".
const dockProjects = 8;

class DockView {
  const DockView(this.id, this.name, this.about, this.rows);

  /// Never changes: the dock remembers by it which view was picked.
  final String id;
  final String name;

  /// One line for Settings.
  final String about;
  final List<DockRow> Function(AppData data, DateTime now) rows;

  /// Always has a row, also when there is nothing to show or something went wrong: without it
  /// the dock would jump to another view.
  Map<String, dynamic> toJson(AppData data, DateTime now) {
    var out = const <DockRow>[];
    try {
      out = rows(data, now);
    } catch (e) {
      debugPrint('Window Dock view $id: $e');
    }
    if (out.isEmpty) out = const [DockRow('Nothing to show')];
    return {
      'id': id,
      'name': name,
      'rows': [for (final r in out.take(dockRowLimit)) r.toJson()],
    };
  }
}

/// The colour of a value: green, yellow, red.
enum DockLevel { ok, warn, bad }

/// A line on the card: [label], [value] at the right, and a bar when there is a [share] (0 to 1).
class DockRow {
  const DockRow(this.label, {this.value, this.level, this.share});
  final String label;
  final String? value;
  final DockLevel? level;
  final double? share;

  Map<String, dynamic> toJson() => {
        'label': dockClip(label, dockLabelLength),
        if (value != null) 'value': dockClip(value!, dockValueLength),
        if (level != null) 'level': level!.name,
        if (share != null && share!.isFinite) 'share': (share!.clamp(0.0, 1.0) * 1000).round() / 1000,
      };
}

/// [s] on one line and at most [n] long, never cut in the middle of an emoji.
String dockClip(String s, int n) {
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.length <= n) return s;
  if (n < 1) return '';
  final out = StringBuffer();
  for (final c in s.characters) {
    if (out.length + c.length > n - 1) break;
    out.write(c);
  }
  return '${out.toString().trimRight()}…';
}

/// Whether [t] is an open task the list would show now: no habits or snoozed ones, nor what the
/// focus mode hides.
bool dockOpen(AppData data, Task t, DateTime now) => !t.habit && !t.isSnoozed(now) && modeNow.shows(data, t, now);

String _hm(DateTime d) => DateFormat('HH:mm').format(d);

/// "2 h 40 min".
String _length(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  return [if (h > 0) '$h h', if (m > 0 || h == 0) '$m min'].join(' ');
}

/// Whole minutes in [d], rounded up, so 11:00 is "in 35 min" all through 10:25.
int _minutes(Duration d) => d.isNegative ? 0 : (d.inSeconds / 60).ceil();

/// Minutes covered by [spans] between [from] and [to], overlaps counted once.
int _covered(Iterable<Span> spans, DateTime from, DateTime to) {
  final sorted = [...spans]..sort((a, b) => a.start.compareTo(b.start));
  var at = from;
  var total = Duration.zero;
  for (final s in sorted) {
    final start = s.start.isAfter(at) ? s.start : at, end = s.end.isBefore(to) ? s.end : to;
    if (!end.isAfter(start)) continue;
    total += end.difference(start);
    at = end;
  }
  return _minutes(total);
}

// --- Now and next ---

typedef _Item = ({DateTime start, DateTime end, String title, Task? task, bool waiting});

/// What is on the Day plan that isn't ticked or hidden, with the work meetings, by start. A task
/// with steps planned inside its time gives way to a step while that step is on.
List<_Item> _planned(DayLayout day, DateTime now) {
  bool open(PlanBlock b) => !b.done && !b.hidden;
  bool on(Placed b) => !b.start.isAfter(now) && b.end.isAfter(now);
  return [
    for (final b in day.all)
      if (open(b) && !b.inside.any((s) => open(s) && (s.start == b.start || on(b) && on(s))))
        (start: b.start, end: b.end, title: b.title, task: b.task, waiting: b.shared),
    for (final e in day.events) (start: e.start, end: e.end, title: e.event.title, task: null, waiting: false),
  ]..sort((a, b) => a.start.compareTo(b.start));
}

/// What am I on, and how long until the next thing?
List<DockRow> nowAndNext(AppData data, DateTime now) {
  final day = layoutDay(data, now);
  final items = _planned(day, now);
  var on = [for (final i in items) if (!i.start.isAfter(now) && i.end.isAfter(now)) i];
  // Waiting time (a download, paint drying) only counts when nothing else is on.
  if (on.any((i) => !i.waiting)) on = [for (final i in on) if (!i.waiting) i];
  final coming = [for (final i in items) if (i.start.isAfter(now)) i];
  final out = <DockRow>[];
  for (final i in on.take(2)) {
    out.add(DockRow('Now: ${i.title}',
        value: 'until ${_hm(i.end)}', share: now.difference(i.start).inSeconds / i.end.difference(i.start).inSeconds));
  }
  if (on.isEmpty) {
    out.add(coming.isNotEmpty
        ? DockRow('Nothing planned now', value: 'until ${_hm(coming.first.start)}')
        : DockRow(day.all.isEmpty && day.events.isEmpty ? 'Nothing planned today' : 'Nothing more planned today'));
  }
  if (_focusRow(data, now, on) case final row?) out.add(row);
  if (coming.firstOrNull case final next?) {
    final wait = _minutes(next.start.difference(now));
    out.add(DockRow('Next: ${next.title}', value: 'in ${_length(wait)}', level: wait < 60 ? DockLevel.warn : null));
    if (coming.length > 1) out.add(DockRow('Then: ${coming[1].title}', value: _hm(coming[1].start)));
  } else {
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final first = _planned(layoutDay(data, tomorrow), now).firstOrNull;
    if (first != null) out.add(DockRow('Tomorrow: ${first.title}', value: _hm(first.start)));
  }
  if (now.isBefore(day.workEnd)) {
    final free = _covered(day.free, now, day.workEnd);
    out.add(DockRow('Free time left today', value: free == 0 ? 'none' : _length(free)));
  }
  return out;
}

DockRow? _focusRow(AppData data, DateTime now, List<_Item> on) {
  final f = focusNow;
  final t = f == null ? null : data.task(f.taskId);
  if (f == null || t == null) return null;
  final round = 'Focus timer, round ${f.round}';
  if (f.heldBreak) return DockRow(round, value: 'ready to start');
  final step = t.steps.where((s) => s.id == f.stepId).firstOrNull;
  final label = f.phase.isBreak
      ? f.phase.label
      : on.any((i) => i.task?.id == t.id)
          ? round
          : 'Focus: ${step?.title ?? t.title}';
  return DockRow(label, value: f.paused ? 'paused' : '${_minutes(f.remaining(now))} min left');
}

// --- Left today ---

/// Will I get today finished? Counts open tasks due by the end of today (or with their deadline
/// by then) and tasks with a time planned today that isn't ticked.
List<DockRow> leftToday(AppData data, DateTime now) {
  final day = layoutDay(data, now);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  var minutes = 0, overdue = 0, unplanned = 0, left = 0;
  for (final t in data.active) {
    if (!dockOpen(data, t, now)) continue;
    final due = t.dueBy;
    final planned = _openToday(t, now);
    final dueToday = due != null && due.isBefore(tomorrow);
    if (!dueToday && planned.isEmpty) continue;
    left++;
    if (dueToday && due.isBefore(now)) overdue++;
    if (dueToday && !due.isBefore(now) && planned.isEmpty) unplanned++;
    minutes += planned.isEmpty ? planLength(data, t) : _toDo(planned, now);
  }
  final done = doneOn(data, now);
  if (left == 0) {
    return [
      if (done > 0) DockRow('Done', value: '$done of $done', level: DockLevel.ok, share: 1),
      DockRow(done > 0 ? 'Nothing left today' : 'Nothing is due or planned today'),
    ];
  }
  // Until working hours end; in the evening until the end of the Day plan's day.
  final midnight = DateTime(now.year, now.month, now.day);
  final evening = midnight.add(Duration(minutes: data.dayPlan.dayEnd));
  final end = now.isBefore(day.workEnd) ? day.workEnd : evening;
  final from = now.isBefore(day.workStart) ? day.workStart : now;
  final busy = [for (final e in day.events) Span(e.start, e.end), ...day.drives];
  final time = _minutes(end.difference(from)) - _covered(busy, from, end);
  return [
    DockRow('Done', value: '$done of ${done + left}', share: done / (done + left)),
    DockRow('Work left', value: _length(minutes)),
    if (end.isAfter(now))
      DockRow('Time left until ${_hm(end)}',
          value: time <= 0 ? 'none' : _length(time), level: time >= minutes ? DockLevel.ok : DockLevel.bad),
    if (overdue > 0) DockRow('Overdue', value: '$overdue', level: DockLevel.bad),
    if (unplanned > 0) DockRow('Due today, no time planned', value: '$unplanned', level: DockLevel.warn),
  ];
}

/// [t]'s times planned today that aren't ticked.
List<TimeSlot> _openToday(Task t, DateTime now) => [
      for (final s in t.slots)
        if (s.doneAt == null &&
            s.start.year == now.year &&
            s.start.month == now.month &&
            s.start.day == now.day &&
            !t.steps.any((x) => x.id == s.stepId && x.done))
          s,
    ];

/// Minutes of work still in [slots]: the rest of the one that is on, and all of one that went by
/// without a tick. Waiting time is no work, and a step inside its task's time counts once.
int _toDo(List<TimeSlot> slots, DateTime now) {
  final work = slots.where((s) => !s.shared);
  final missed = [for (final s in work) if (!s.end.isAfter(now)) Span(s.start, s.end)];
  final ahead = [for (final s in work) if (s.end.isAfter(now)) Span(s.start, s.end)];
  final midnight = DateTime(now.year, now.month, now.day), later = DateTime(now.year, now.month, now.day + 2);
  return _covered(missed, midnight, later) + _covered(ahead, now, later);
}

// --- Projects on track ---

/// Which bigger task is slipping? Open tasks with steps: late ones first, then ones behind (as on
/// the board, see [taskPace]), then the rest, each by due date.
List<DockRow> projectsOnTrack(AppData data, DateTime now) {
  final far = DateTime(9999);
  var order = 0;
  final all = [
    for (final t in data.active)
      if (t.steps.isNotEmpty && dockOpen(data, t, now)) (task: t, pace: taskPace(t, now), order: order++),
  ];
  if (all.isEmpty) return const [DockRow('No open tasks with steps')];
  int rank(PaceInfo p) => p.verdict != Pace.behind ? 2 : (p.overdue ? 0 : 1);
  all.sort((a, b) {
    var c = rank(a.pace).compareTo(rank(b.pace));
    if (c == 0) c = (a.task.finalDue ?? far).compareTo(b.task.finalDue ?? far);
    return c == 0 ? a.order.compareTo(b.order) : c;
  });
  // Not "1 more" on a line that could show that task.
  final shown = all.length <= dockProjects + 1 ? all : all.take(dockProjects).toList();
  final rest = all.skip(shown.length);
  return [
    for (final p in shown) _projectRow(p.task, p.pace),
    if (rest.isNotEmpty)
      DockRow('${rest.length} more${rest.every((p) => rank(p.pace) == 2) ? ', on track' : ''}'),
  ];
}

DockRow _projectRow(Task t, PaceInfo pace) {
  final far = t.progress != null
      ? '${(t.progressShare * 100).round()}%'
      : '${t.steps.where((s) => s.done).length}/${t.steps.length}';
  if (pace.verdict != Pace.behind) return DockRow(t.title, value: far, share: t.progressShare);
  final behind = pace.stepsBehind ?? 0;
  return DockRow(t.title,
      value: '$far, ${pace.overdue ? 'late' : pace.pastDeadline ? 'plan too late' : behind > 0 ? '$behind behind' : 'behind'}',
      level: pace.overdue ? DockLevel.bad : DockLevel.warn,
      share: t.progressShare);
}
