import 'package:intl/intl.dart';

import 'day_plan.dart' show describeLength;
import 'gantt.dart' show describeTakes, takesHours, workdayMinutes;
import 'models.dart';
import 'smart_lists.dart';
import 'tags.dart';
import 'task_list.dart';

/// Item 128: the columns of the Table view. [title] is always there, first.
enum TableCol {
  title('Task', 280),
  category('Category', 130),
  due('Due', 130),
  stage('Stage', 124),
  length('Length', 92),
  steps('Steps', 118),
  tags('Tags', 140),
  added('Added', 108),
  star('Starred', 84),
  box('Matrix box', 118),
  deadline('Deadline', 118),
  planned('Planned', 150),
  waiting('Waiting on', 140),
  repeats('Repeats', 150),
  notes('Notes', 220);

  const TableCol(this.label, this.width);

  final String label;

  /// The usual width.
  final double width;

  static const least = 64.0, most = 700.0;

  /// The ones shown until others are picked.
  static const usual = [title, category, due, stage, length, steps, tags, added];

  /// Edited by typing in the cell.
  bool get typed => this == title || this == length || this == waiting;

  /// Edited by picking from a list under the cell.
  bool get picked => this == category || this == due || this == stage || this == tags || this == box || this == deadline;

  static TableCol? byName(Object? name) => values.where((c) => c.name == name).firstOrNull;
}

/// Item 128: what the rows can be grouped by.
enum TableGroup {
  nothing('nothing'),
  category('category'),
  due('due date'),
  stage('board stage'),
  box('matrix box');

  const TableGroup(this.label);
  final String label;
}

/// Item 128: how the Table view looks on this device: its columns, order, groups and filters.
class TableLook {
  TableLook({
    this.cols = TableCol.usual,
    this.widths = const {},
    this.sort = TableCol.due,
    this.up = true,
    this.group = TableGroup.nothing,
    this.folded = const {},
    SmartList? filter,
  }) : filter = filter ?? noFilter;

  final List<TableCol> cols;

  /// Widths dragged by hand.
  final Map<TableCol, double> widths;

  /// The column it is sorted by, A to Z when [up]; null = as the task list is.
  final TableCol? sort;
  final bool up;
  final TableGroup group;

  /// Keys of the groups that are folded.
  final Set<String> folded;

  /// What a smart list can pick, so that a filter can be saved as one.
  final SmartList filter;

  static SmartList get noFilter => SmartList(id: 'table', name: '');

  double widthOf(TableCol c) => widths[c] ?? c.width;

  TableLook copyWith({
    List<TableCol>? cols,
    Map<TableCol, double>? widths,
    TableCol? Function()? sort,
    bool? up,
    TableGroup? group,
    Set<String>? folded,
    SmartList? filter,
  }) =>
      TableLook(
        cols: cols ?? this.cols,
        widths: widths ?? this.widths,
        sort: sort == null ? this.sort : sort(),
        up: up ?? this.up,
        group: group ?? this.group,
        folded: folded ?? this.folded,
        filter: filter ?? this.filter,
      );

  Map<String, dynamic> toJson() => {
        'cols': [for (final c in cols) c.name],
        if (widths.isNotEmpty) 'widths': {for (final e in widths.entries) e.key.name: e.value.roundToDouble()},
        'sort': sort?.name,
        if (!up) 'down': true,
        if (group != TableGroup.nothing) 'group': group.name,
        if (folded.isNotEmpty) 'folded': folded.toList(),
        'filter': filter.toJson(),
      };

  factory TableLook.fromJson(Map j) {
    final cols = {TableCol.title, for (final n in j['cols'] as List? ?? const []) ?TableCol.byName(n)}.toList();
    return TableLook(
      cols: cols.length < 2 ? TableCol.usual : cols,
      widths: {
        if (j['widths'] is Map)
          for (final e in (j['widths'] as Map).entries)
            if ((TableCol.byName(e.key), e.value) case (final c?, final num w))
              c: w.toDouble().clamp(TableCol.least, TableCol.most),
      },
      sort: j.containsKey('sort') ? TableCol.byName(j['sort']) : TableCol.due,
      up: j['down'] != true,
      group: TableGroup.values.where((g) => g.name == j['group']).firstOrNull ?? TableGroup.nothing,
      folded: {for (final x in j['folded'] as List? ?? const []) ?x as String?},
      filter: SmartList.tryParse(j['filter']),
    );
  }
}

/// One group of rows; the only one when they aren't grouped, with an empty [name].
class TableRows {
  const TableRows(this.key, this.name, this.tasks);
  final String key;
  final String name;
  final List<Task> tasks;
}

/// Every open task the table could show: not a habit, not snoozed, and in the focus mode in use.
List<Task> tableTasks(AppData data, DateTime now) =>
    [for (final t in data.active) if (!t.habit && !t.isSnoozed(now) && data.inMode(t)) t];

/// The rows of the table, sorted and grouped as [look] says. [tags] and [list] are the tag filter
/// and smart list in use everywhere; [query] is what was typed in the search box.
List<TableRows> tableRows(AppData data, TableLook look, DateTime now,
    {Set<String> tags = const {}, SmartList? list, String query = ''}) {
  final shown = [
    for (final t in tableTasks(data, now))
      if (passesTagFilter(t, tags) &&
          (list == null || passesSmartList(t, list, data, now)) &&
          passesSmartList(t, look.filter, data, now) &&
          matchesSearch(t, query, data))
        t,
  ];
  final tasks = _sorted(sortTasks(shown, data, now), look, data, now);
  if (look.group == TableGroup.nothing) return [TableRows('', '', tasks)];

  final groups = switch (look.group) {
    TableGroup.nothing => const <(String, String)>[],
    TableGroup.category => [for (final c in data.categories) (c.id, c.name), ('', 'No category')],
    TableGroup.stage => [for (final s in data.stages) (s.id, s.name), ('', 'Not on the board')],
    TableGroup.box => [for (final b in MatrixBox.values) (b.id, data.boxName(b)), ('', 'Not on the matrix')],
    TableGroup.due => [for (final w in _When.values) (w.name, w.label)],
  };
  final keys = {for (final (key, _) in groups) key};
  String keyOf(Task t) {
    final key = switch (look.group) {
      TableGroup.nothing => '',
      TableGroup.category => t.categoryId ?? '',
      TableGroup.stage => t.kanban ? t.stageId ?? '' : '',
      TableGroup.box => t.matrixBox ?? '',
      TableGroup.due => _When.of(t.dueAt, now).name,
    };
    return keys.contains(key) ? key : '';
  }

  final by = <String, List<Task>>{};
  for (final t in tasks) {
    (by[keyOf(t)] ??= []).add(t);
  }
  return [for (final (key, name) in groups) if (by[key] case final rows?) TableRows(key, name, rows)];
}

enum _When {
  late('Overdue'),
  today('Today'),
  week('In the next 7 days'),
  month('In the next 30 days'),
  later('Later'),
  none('No date');

  const _When(this.label);
  final String label;

  static _When of(DateTime? due, DateTime now) {
    if (due == null) return none;
    if (due.isBefore(now)) return late;
    final days = _daysTo(due, now);
    return days <= 0 ? today : days <= 7 ? week : days <= 30 ? month : later;
  }
}

/// Whole days from today to the day of [d].
int _daysTo(DateTime d, DateTime now) =>
    DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

/// [tasks] by the column picked; the ones with nothing in it come last either way round, and equals
/// stay in the order of the task list.
List<Task> _sorted(List<Task> tasks, TableLook look, AppData data, DateTime now) {
  final by = look.sort;
  if (by == null) return tasks;
  final keys = {for (final t in tasks) t.id: _sortKey(t, by, data, now)};
  final place = {for (final (i, t) in tasks.indexed) t.id: i};
  return [...tasks]..sort((a, b) {
      final x = keys[a.id], y = keys[b.id];
      final c = x == null || y == null
          ? (x == null ? 1 : 0) - (y == null ? 1 : 0)
          : look.up
              ? x.compareTo(y)
              : y.compareTo(x);
      return c != 0 ? c : place[a.id]!.compareTo(place[b.id]!);
    });
}

Comparable? _sortKey(Task t, TableCol c, AppData data, DateTime now) {
  String? text(String? s) => s == null || s.trim().isEmpty ? null : foldText(s.trim());
  int? index(int i) => i < 0 ? null : i;
  return switch (c) {
    TableCol.title => text(t.title),
    TableCol.category => text(data.category(t.categoryId)?.name),
    TableCol.due => t.dueAt,
    TableCol.stage => t.kanban ? index(data.stages.indexWhere((s) => s.id == t.stageId)) : null,
    TableCol.length => tableLength(t, data),
    TableCol.steps => t.steps.isEmpty ? null : t.steps.where((s) => s.done).length / t.steps.length,
    TableCol.tags => text(t.tags.join(' ')),
    TableCol.added => t.createdAt,
    TableCol.star => t.starred ? 0 : null,
    TableCol.box => index(MatrixBox.values.indexWhere((b) => b.id == t.matrixBox)),
    TableCol.deadline => t.deadline,
    TableCol.planned => nextPlanned(t, now)?.start,
    TableCol.waiting => text(t.waitingOn),
    TableCol.repeats => text(t.repeat?.describe()),
    TableCol.notes => text(t.notes),
  };
}

/// How many minutes [t] takes: its estimate, else how long its Gantt bar is.
int? tableLength(Task t, AppData data) =>
    t.estimate ??
    takesHours(t.takesDays, t.takesMinutes, data) ??
    (t.takesDays == null ? null : t.takesDays! * workdayMinutes(data));

/// The next time planned for [t] on the Day plan.
TimeSlot? nextPlanned(Task t, DateTime now) {
  TimeSlot? next;
  for (final s in t.slots) {
    if (s.doneAt != null || s.end.isBefore(now)) continue;
    if (next == null || s.start.isBefore(next.start)) next = s;
  }
  return next;
}

/// "Today 15:00", "Yesterday", "Wed 13 Jan" or "13 Mar 2027": the time only for days close by, when
/// it isn't the usual 17:00.
String tableDay(DateTime d, DateTime now) {
  final days = _daysTo(d, now);
  final near = switch (days) { -1 => 'Yesterday', 0 => 'Today', 1 => 'Tomorrow', _ => null };
  if (near != null) return d.hour == 17 && d.minute == 0 ? near : '$near ${DateFormat('HH:mm').format(d)}';
  if (d.year != now.year && days.abs() > 60) return DateFormat('d MMM yyyy').format(d);
  return DateFormat('EEE d MMM').format(d);
}

/// What a cell says; empty when there is nothing in it.
String tableText(Task t, TableCol c, AppData data, DateTime now) => switch (c) {
      TableCol.title => t.title,
      TableCol.category => data.category(t.categoryId)?.name ?? '',
      TableCol.due => t.dueAt == null ? '' : tableDay(t.dueAt!, now),
      TableCol.stage => t.kanban ? data.stage(t.stageId)?.name ?? '' : '',
      TableCol.length => t.estimate != null
          ? describeLength(t.estimate!)
          : t.takesDays != null
              ? describeTakes(t.takesDays!, t.takesMinutes, data)
              : '',
      TableCol.steps => t.steps.isEmpty ? '' : '${t.steps.where((s) => s.done).length}/${t.steps.length}',
      TableCol.tags => t.tags.join(', '),
      TableCol.added => t.createdAt.year == now.year || _daysTo(t.createdAt, now) > -60
          ? DateFormat('d MMM').format(t.createdAt)
          : DateFormat('d MMM yyyy').format(t.createdAt),
      TableCol.star => t.starred ? 'Yes' : '',
      TableCol.box => switch (MatrixBox.byId(t.matrixBox)) { final b? => data.boxName(b), _ => '' },
      TableCol.deadline => t.deadline == null ? '' : tableDay(t.deadline!, now),
      TableCol.planned => switch (nextPlanned(t, now)) {
          final s? => '${tableDay(DateTime(s.start.year, s.start.month, s.start.day, 17), now)} ${DateFormat('HH:mm').format(s.start)}',
          _ => '',
        },
      TableCol.waiting => t.waitingOn ?? '',
      TableCol.repeats => t.repeat?.describe() ?? '',
      TableCol.notes => t.notes.trim().replaceAll(RegExp(r'\s*\n\s*'), ' · '),
    };

/// The header, rows and column widths of the Excel file: the columns of the table, with dates as
/// dates, lengths in minutes, and the steps in two columns.
({List<String> header, List<List<Object?>> rows, List<double> widths}) tableExport(
    List<Task> tasks, List<TableCol> cols, AppData data, DateTime now) {
  final out = [
    for (final c in cols)
      ...switch (c) {
        TableCol.length => [('Length (minutes)', 16.0, (Task t) => tableLength(t, data) as Object?)],
        TableCol.steps => [
            ('Steps done', 11.0, (Task t) => t.steps.isEmpty ? null : t.steps.where((s) => s.done).length as Object?),
            ('Steps', 8.0, (Task t) => t.steps.isEmpty ? null : t.steps.length as Object?),
          ],
        TableCol.due => [(c.label, 18.0, (Task t) => t.dueAt as Object?)],
        TableCol.added => [(c.label, 18.0, (Task t) => t.createdAt.toLocal() as Object?)],
        TableCol.deadline => [(c.label, 18.0, (Task t) => t.deadline as Object?)],
        TableCol.planned => [(c.label, 18.0, (Task t) => nextPlanned(t, now)?.start as Object?)],
        TableCol.notes => [(c.label, 60.0, (Task t) => t.notes as Object?)],
        _ => [(c.label, c == TableCol.title ? 44.0 : 18.0, (Task t) => tableText(t, c, data, now) as Object?)],
      },
  ];
  return (
    header: [for (final (name, _, _) in out) name],
    rows: [for (final t in tasks) [for (final (_, _, value) in out) value(t)]],
    widths: [for (final (_, w, _) in out) w],
  );
}
