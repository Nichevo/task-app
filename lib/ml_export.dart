import 'package:intl/intl.dart';

import 'csv_export.dart' show csvLine;
import 'estimates.dart';
import 'focus_timer.dart' show focusTotal;
import 'modes.dart' show everythingId;
import 'models.dart';

/// Item 121: one table with a row per task, ready for pandas, R or Excel: estimates, real times,
/// focus sessions, focus modes and dates. The columns are described in docs/ML_EXPORT.md.
///
/// Plain values only: times as 2026-12-23T17:00 in the device's own time, lengths in minutes,
/// yes/no as 1/0, and nothing where it isn't known. Finished tasks that were cleaned out of the
/// archive are in it too, with what the statistics kept of them. With [titles] off, task names are
/// left out; notes, places, people and emails are never in it.
String buildMlCsv(AppData data, {DateTime? now, bool titles = true}) {
  final at = now ?? DateTime.now();
  final kept = {for (final t in data.allTasks) t.id};
  final rows = <Map<String, Object?>>[
    for (final t in data.allTasks) _ofTask(data, t, at, titles),
    for (final e in data.done.entries)
      if (!kept.contains(e.key)) _ofRecord(data, e.key, e.value, titles),
  ]..sort((a, b) => (a['created_at'] as String).compareTo(b['created_at'] as String));
  final header = [
    ...mlColumns.where((c) => titles || c != 'title'),
    // A column per board stage, in the board's order.
    for (final s in _stageColumns(data).values) s,
  ];
  return [
    csvLine(header),
    for (final r in rows) csvLine([for (final c in header) _text(r[c])]),
    '',
  ].join('\r\n');
}

/// Every column but the board stages', in order.
const mlColumns = [
  'task_id', 'title', 'kind', 'status', 'category', 'tags', 'source', 'repeats', 'series_id',
  // Dates.
  'created_at', 'start_at', 'due_at', 'deadline_at', 'closed_at', 'first_planned_start', 'first_planned_finish',
  'created_weekday', 'created_hour', 'closed_weekday', 'closed_hour',
  // Estimate against what it took.
  'estimate_min', 'actual_min', 'error_min', 'actual_ratio', 'recorded_min', 'takes_days',
  // Focus timer.
  'focus_min', 'focus_sessions', 'focus_days', 'focus_first_at', 'focus_last_at', 'focus_modes', 'main_focus_mode',
  'closed_in_mode', 'outside_mode',
  // Day plan and days worked.
  'days_worked', 'blocks_planned', 'blocks_done', 'blocks_min',
  // How it went.
  'open_min', 'given_min', 'late_min', 'on_time', 'missed_rounds',
  // What it looks like.
  'steps', 'steps_done', 'comes_after', 'starred', 'matrix_box', 'on_board', 'stage', 'on_gantt', 'waiting',
  'has_place', 'emails', 'notes_length',
];

final _stamp = DateFormat("yyyy-MM-dd'T'HH:mm");

String? _at(DateTime? d) => d == null ? null : _stamp.format(d);

String _text(Object? v) => switch (v) {
      null => '',
      bool b => b ? '1' : '0',
      double d => d.toStringAsFixed(3),
      _ => '$v',
    };

/// Stage id to its column: "stage_min_in_progress". Two stages with the same name get a number.
Map<String, String> _stageColumns(AppData data) {
  final out = <String, String>{};
  for (final s in data.stages) {
    final name = s.name.trim().toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '_');
    var c = 'stage_min_$name';
    for (var i = 2; out.containsValue(c); i++) {
      c = 'stage_min_${name}_$i';
    }
    out[s.id] = c;
  }
  return out;
}

String? _modeName(AppData data, String? id) => switch (id) {
      null => null,
      everythingId => 'Everything',
      _ => data.mode(id)?.name ?? id,
    };

/// The columns worked out from others.
void _derive(Map<String, Object?> r, {required DateTime created, DateTime? due, DateTime? closed}) {
  r['created_weekday'] = created.weekday;
  r['created_hour'] = created.hour;
  r['closed_weekday'] = closed?.weekday;
  r['closed_hour'] = closed?.hour;
  r['open_min'] = closed?.difference(created).inMinutes;
  r['given_min'] = due?.difference(created).inMinutes;
  r['late_min'] = due == null ? null : closed?.difference(due).inMinutes;
  r['on_time'] = due == null || closed == null ? null : !closed.isAfter(due);
  final est = r['estimate_min'] as int?, act = r['actual_min'] as int?;
  if (est != null && act != null) {
    r['error_min'] = act - est;
    if (est > 0) r['actual_ratio'] = act / est;
  }
}

void _stages(AppData data, Map<String, Object?> r, Map<String, int>? minutes) {
  if (minutes == null) return;
  _stageColumns(data).forEach((id, c) => r[c] = minutes[id] ?? 0);
}

Map<String, Object?> _ofTask(AppData data, Task t, DateTime now, bool titles) {
  final done = data.done[t.id];
  final closed = t.closedAt;
  final recorded = recordedMinutes(t);
  final box = MatrixBox.byId(t.matrixBox);
  // Minutes per mode, the most first.
  final modes = <String, int>{};
  for (final f in t.focusLog) {
    final name = _modeName(data, f.mode);
    if (name != null) modes[name] = (modes[name] ?? 0) + f.minutes;
  }
  final byMode = modes.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final log = [...t.focusLog]..sort((a, b) => a.start.compareTo(b.start));
  final r = <String, Object?>{
    'task_id': t.id,
    if (titles) 'title': t.title,
    'kind': t.habit ? 'habit' : t.milestone ? 'milestone' : 'task',
    'status': closed == null ? 'open' : 'done',
    'category': data.category(t.categoryId)?.name,
    'tags': t.tags.join(';'),
    'source': t.source,
    'repeats': t.repeat?.describe(),
    'series_id': t.repeat != null || t.seriesId != null ? t.series : null,
    'created_at': _at(t.createdAt),
    'start_at': _at(t.startAt),
    'due_at': _at(t.dueAt),
    'deadline_at': _at(t.deadline),
    'closed_at': _at(closed),
    'first_planned_start': _at(t.planStart),
    'first_planned_finish': _at(t.planDue),
    // As they were when it was ticked off.
    'estimate_min': done?.estMinutes ?? estimateOf(t, data),
    'actual_min': closed == null ? null : done?.actMinutes ?? t.actual,
    'recorded_min': recorded == 0 ? null : recorded,
    'takes_days': t.takesDays,
    'focus_min': focusTotal(t),
    // Sessions weren't written down before 1.14.3: unknown, not none.
    'focus_sessions': log.isEmpty && t.focus.isNotEmpty ? null : log.length,
    'focus_days': t.focus.length,
    'focus_first_at': _at(log.firstOrNull?.start),
    'focus_last_at': _at(log.lastOrNull?.start),
    'focus_modes': [for (final e in byMode) '${e.key}:${e.value}'].join(';'),
    'main_focus_mode': byMode.firstOrNull?.key,
    'closed_in_mode': _modeName(data, done?.mode),
    'outside_mode': done?.mode == null ? null : done!.outside,
    'days_worked': {...t.worked, for (final s in t.slots) if (s.doneAt != null) dayKey(s.doneAt!)}.length,
    'blocks_planned': t.slots.length,
    'blocks_done': t.slots.where((s) => s.doneAt != null).length,
    'blocks_min': t.slots.fold<int>(0, (a, s) => a + s.minutes),
    'missed_rounds': t.repeat == null && t.seriesId == null ? null : done?.missed ?? missedCycles(t, closed ?? now),
    'steps': t.steps.length,
    'steps_done': t.stepsDone,
    'comes_after': t.afterIds.length,
    'starred': t.starred,
    'matrix_box': box == null ? null : data.boxName(box),
    'on_board': t.kanban,
    'stage': t.kanban ? data.stage(t.stageId)?.name : null,
    'on_gantt': t.gantt,
    'waiting': t.waitingOn?.trim().isNotEmpty ?? false,
    'has_place': t.place != null || t.where != null,
    'emails': t.emails.length,
    'notes_length': t.notes.trim().length,
  };
  _derive(r, created: t.createdAt, due: t.finalDue, closed: closed);
  _stages(data, r, t.moves.isEmpty ? done?.stageMinutes : minutesPerStage(t, closed ?? now));
  return r;
}

/// A finished task that is no longer in the archive.
Map<String, Object?> _ofRecord(AppData data, String id, DoneRecord d, bool titles) {
  final r = <String, Object?>{
    'task_id': id,
    if (titles) 'title': d.title,
    'kind': 'task',
    'status': 'done',
    'category': data.category(d.categoryId)?.name,
    'source': d.source,
    'series_id': d.series,
    'created_at': _at(d.createdAt),
    'due_at': _at(d.due),
    'closed_at': _at(d.at),
    'estimate_min': d.estMinutes,
    'actual_min': d.actMinutes,
    'closed_in_mode': _modeName(data, d.mode),
    'outside_mode': d.mode == null ? null : d.outside,
    'missed_rounds': d.series == null ? null : d.missed,
    'on_board': d.stageMinutes == null ? null : true,
  };
  _derive(r, created: d.createdAt, due: d.due, closed: d.at);
  // Older records only know whether it was on time.
  r['on_time'] ??= d.onTime;
  _stages(data, r, d.stageMinutes);
  return r;
}

/// How much the export has to learn from: finished tasks, and those with both an estimate and a
/// real time.
({int rows, int finished, int timed}) mlCounts(AppData data) {
  final finished = data.done.values;
  return (
    rows: {for (final t in data.allTasks) t.id, ...data.done.keys}.length,
    finished: finished.length,
    timed: finished.where((r) => (r.estMinutes ?? 0) > 0 && (r.actMinutes ?? 0) > 0).length,
  );
}
