import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../gantt.dart' show addDays, daysBetween, deadlineTrouble;
import '../holidays.dart';
import '../desktop.dart';
import '../models.dart';
import '../stats.dart';
import '../store.dart';
import '../widgets/mouse_drag.dart';
import '../widgets/task_block.dart';
import '../widgets/task_colors.dart';
import '../widgets/task_menu.dart';
import 'day_plan_page.dart';
import 'task_page.dart';

/// Tasks by due date: a month grid (or a week strip) with coloured dots, and the chosen
/// day's tasks below it, or beside it on a wide screen. Drag a task onto a day to move it.
///
/// Item 101: a third mode, Day, is the Day plan. The page opens in the mode last used on this
/// device ([AppStore.calendarMode]) unless [mode] says.
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.store, this.initialDay, this.mode, this.autoPlan = false, this.planOnly});

  final AppStore store;
  final DateTime? initialDay;
  final String? mode;

  /// Item 114 E: run Plan my day on opening (from the weekly review).
  final bool autoPlan;

  /// Item 128: with [autoPlan], plan just the tasks with these ids.
  final Set<String>? planOnly;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime _day = Stats.dayOf(widget.initialDay ?? DateTime.now());
  late DateTime _month = DateTime(_day.year, _day.month);
  late String _mode = widget.mode ?? widget.store.calendarMode;
  bool get _week => _mode == 'week';

  void _setMode(String m) {
    setState(() => _mode = m);
    store.setCalendarMode(m);
  }
  final _expanded = <String>{};

  AppStore get store => widget.store;
  AppData get data => store.data;

  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Open tasks due on each day in [from]..[to], plus faded future repeats.
  Map<DateTime, List<_Due>> _dueByDay(DateTime from, DateTime to) {
    final out = <DateTime, List<_Due>>{};
    void add(DateTime d, Task t, bool faded) =>
        out.putIfAbsent(_dayOf(d), () => []).add(_Due(t, faded));
    for (final t in data.active) {
      final due = t.dueAt;
      if (due == null || !data.inMode(t)) continue;
      if (!due.isBefore(from) && due.isBefore(to)) add(due, t, false);
      final r = t.repeat;
      if (r == null || r.fromCompletion) continue;
      var (next, rule) = r.next(due: due, completedAt: due);
      for (var i = 0; i < 60 && next.isBefore(to) && r.allows(next, i + 1); i++) {
        if (!next.isBefore(from)) add(next, t, true);
        (next, rule) = rule.next(due: next, completedAt: next);
      }
    }
    // Item 61: steps with their own date, shown with their task's name.
    for (final t in data.active.where(data.inMode)) {
      for (final st in t.steps) {
        final due = st.dueAt;
        if (due == null || st.done || due.isBefore(from) || !due.isBefore(to)) continue;
        out.putIfAbsent(_dayOf(due), () => []).add(_Due(t, false, step: st));
      }
    }
    // Item 119: deadlines that are on another day than the due date.
    for (final t in data.active.where(data.inMode)) {
      final last = t.deadline;
      if (last == null || last.isBefore(from) || !last.isBefore(to)) continue;
      if (t.dueAt != null && _dayOf(t.dueAt!) == _dayOf(last)) continue;
      out.putIfAbsent(_dayOf(last), () => []).add(_Due(t, false, deadline: last));
    }
    for (final l in out.values) {
      l.sort((a, b) => a.when.compareTo(b.when));
    }
    return out;
  }

  void _moveTo(Task t, DateTime day) {
    final old = t.dueAt ?? DateTime(day.year, day.month, day.day, 17);
    store.setDue(t, DateTime(day.year, day.month, day.day, old.hour, old.minute));
    setState(() => _day = day);
  }

  @override
  Widget build(BuildContext context) {
    if (_mode == 'day') {
      return DayPlanPage(
        key: ValueKey(_day),
        store: store,
        initialDay: _day,
        onMode: _setMode,
        autoPlan: widget.autoPlan && _day == Stats.dayOf(widget.initialDay ?? DateTime.now()),
        planOnly: widget.planOnly,
      );
    }
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 700;
        // Item 127: on a wide screen the month view shows one or more whole months, stacked,
        // filling the height; a narrow one keeps the single small month above the day's list.
        final months = wide && !_week ? _monthsShown(box.maxHeight - kToolbarHeight - 16) : 1;
        final grid = _week
            ? _weekStrip()
            : wide
                ? _months(months)
                : _monthGrid(_month);
        final dayList = _dayTasks();
        final last = DateTime(_month.year, _month.month + months - 1);
        return Scaffold(
          appBar: AppBar(
            title: Text(_week
                ? 'Week of ${DateFormat('d MMM').format(_startOfWeek(_day))}'
                : months == 1
                    ? DateFormat('MMMM yyyy').format(_month)
                    : '${DateFormat(_month.year == last.year ? 'MMMM' : 'MMMM yyyy').format(_month)} – ${DateFormat('MMMM yyyy').format(last)}'),
            actions: [
              if (wide && !_week) _monthsChooser(box.maxWidth >= 1000),
              IconButton(tooltip: 'Previous', icon: const Icon(Icons.chevron_left), onPressed: () => _shift(-1)),
              IconButton(
                tooltip: 'Today',
                icon: const Icon(Icons.today),
                onPressed: () => setState(() {
                  _day = _dayOf(DateTime.now());
                  _month = DateTime(_day.year, _day.month);
                }),
              ),
              IconButton(tooltip: 'Next', icon: const Icon(Icons.chevron_right), onPressed: () => _shift(1)),
              IconButton(
                tooltip: _week ? 'Month view' : 'Week view',
                icon: Icon(_week ? Icons.calendar_view_month : Icons.calendar_view_week),
                onPressed: () => _setMode(_week ? 'month' : 'week'),
              ),
              IconButton(
                tooltip: 'Day plan',
                icon: const Icon(Icons.view_day_outlined),
                onPressed: () => _setMode('day'),
              ),
            ],
          ),
          body: wide
              ? Row(children: [
                  Expanded(flex: 3, child: Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: grid)),
                  const VerticalDivider(width: 1),
                  Expanded(flex: 2, child: dayList),
                ])
              : Column(children: [
                  Padding(padding: const EdgeInsets.all(8), child: grid),
                  const Divider(height: 1),
                  Expanded(child: dayList),
                ]),
        );
      }),
    );
  }

  void _shift(int n) => setState(() {
        if (_week) {
          _day = _day.add(Duration(days: 7 * n));
          _month = DateTime(_day.year, _day.month);
        } else {
          _month = DateTime(_month.year, _month.month + n);
          _day = DateTime(_month.year, _month.month, 1);
        }
      });

  static DateTime _startOfWeek(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

  /// Item 127: the space one month needs to be readable (its name, the day names, six weeks).
  static const _monthHeader = 46.0;
  static const _minWeekRow = 58.0;

  /// How many months the wide month view shows in [height]: the device setting, or as many as
  /// fit when it is 'Fit window' (0).
  int _monthsShown(double height) {
    final set = store.calendarMonths;
    if (set > 0) return set;
    return (height / (_monthHeader + 6 * _minWeekRow)).floor().clamp(1, 3);
  }

  Widget _monthsChooser(bool roomy) {
    const choices = {1: '1 month', 2: '2 months', 3: '3 months', 0: 'Fit window'};
    final set = store.calendarMonths;
    if (roomy) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: SegmentedButton<int>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [for (final e in choices.entries) ButtonSegment(value: e.key, label: Text(e.value))],
          selected: {set},
          onSelectionChanged: (v) => store.setCalendarMonths(v.single),
        ),
      );
    }
    return PopupMenuButton<int>(
      tooltip: 'Months to show',
      icon: const Icon(Icons.view_agenda_outlined),
      initialValue: set,
      onSelected: store.setCalendarMonths,
      itemBuilder: (_) => [for (final e in choices.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
    );
  }

  double _wheel = 0;
  DateTime _lastWheel = DateTime(2000);

  /// [count] months from [_month], stacked and sharing the height. The mouse wheel moves a
  /// month at a time; if they don't fit they scroll instead.
  Widget _months(int count) {
    return LayoutBuilder(builder: (context, box) {
      final needs = count * (_monthHeader + 6 * _minWeekRow);
      final fits = needs <= box.maxHeight;
      final each = fits ? box.maxHeight / count : _monthHeader + 6 * _minWeekRow;
      final column = Column(children: [
        for (var i = 0; i < count; i++)
          SizedBox(
            height: each,
            child: _monthGrid(DateTime(_month.year, _month.month + i), titled: true, cellWidth: box.maxWidth / 7),
          ),
      ]);
      if (!fits) return SingleChildScrollView(child: column);
      return Listener(
        onPointerSignal: (e) {
          if (e is! PointerScrollEvent) return;
          final now = DateTime.now();
          if (now.difference(_lastWheel) > const Duration(milliseconds: 400)) _wheel = 0;
          _lastWheel = now;
          _wheel += e.scrollDelta.dy;
          if (_wheel.abs() >= 40) {
            _shift(_wheel.sign.toInt());
            _wheel = 0;
            // One step per flick of a touchpad, not one per event.
            _lastWheel = now.add(const Duration(milliseconds: 250));
          }
        },
        child: column,
      );
    });
  }

  /// One month as a grid with light lines between the days. [titled] adds the month's name above
  /// it and fills the height given (the wide view); otherwise each week is a fixed 48 high.
  Widget _monthGrid(DateTime month, {bool titled = false, double cellWidth = 0}) {
    final first = month;
    final start = _startOfWeek(first);
    final end = DateTime(first.year, first.month + 1, 1);
    final weeks = (daysBetween(start, end) / 7).ceil();
    final due = _dueByDay(start, addDays(start, 7 * weeks));
    final theme = Theme.of(context);
    // Room for task names when the days are wide enough (a computer window); dots otherwise.
    final names = titled && cellWidth >= 84;
    Widget week(int w) => Row(crossAxisAlignment: titled ? CrossAxisAlignment.stretch : CrossAxisAlignment.center, children: [
          for (var i = 0; i < 7; i++)
            Expanded(
                child: _cell(start.add(Duration(days: 7 * w + i)), due, titled ? null : 48,
                    month: month, names: names, keepMonth: titled)),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (titled)
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 8, 0, 4),
          child: Text(DateFormat('MMMM yyyy').format(month),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: theme.colorScheme.primary)),
        ),
      Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Row(children: [
          for (final d in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])
            Expanded(child: Center(child: Text(d, style: TextStyle(fontSize: 11, color: theme.hintColor)))),
        ]),
      ),
      _flexIf(
        titled,
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: _line), left: BorderSide(color: _line)),
          ),
          child: Column(mainAxisSize: titled ? MainAxisSize.max : MainAxisSize.min, children: [
            for (var w = 0; w < weeks; w++) titled ? Expanded(child: week(w)) : week(w),
          ]),
        ),
      ),
    ]);
  }

  static Widget _flexIf(bool flex, Widget child) => flex ? Expanded(child: child) : child;

  /// Item 127: the light lines between the days.
  Color get _line => Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.7);

  Widget _weekStrip() {
    final start = _startOfWeek(_day);
    final due = _dueByDay(start, start.add(const Duration(days: 7)));
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: _line), left: BorderSide(color: _line))),
      child: Row(children: [
        for (var i = 0; i < 7; i++) Expanded(child: _cell(start.add(Duration(days: i)), due, 72)),
      ]),
    );
  }

  Widget _cell(DateTime day, Map<DateTime, List<_Due>> due, double? height, {DateTime? month, bool names = false, bool keepMonth = false}) {
    final now = DateTime.now();
    final today = _dayOf(now);
    final items = due[day] ?? const [];
    final selected = day == _day;
    final outside = month != null && day.month != month.month;
    final overdue = items.any((d) => !d.faded && d.when.isBefore(now));
    final holiday = Holidays.nameOf(day);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final weekend = day.weekday >= DateTime.saturday;
    final number = Text(
      '${day.day}',
      style: TextStyle(
        fontSize: names ? 12.5 : null,
        fontWeight: day == today ? FontWeight.bold : null,
        color: outside
            ? theme.disabledColor
            : overdue
                ? const Color(0xFFC62828)
                : day == today
                    ? scheme.primary
                    : null,
      ),
    );
    final holidayText = holiday == null
        ? null
        : Text(
            holiday,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: names ? 10 : 8, color: outside ? theme.disabledColor : scheme.tertiary),
          );
    Color colourOf(_Due d) =>
        d.faded ? theme.disabledColor.withValues(alpha: 0.4) : ageColor(d.task, data.hoursToRed, byDue: data.colourByDue, now: now);
    return DragTarget<Task>(
      onWillAcceptWithDetails: (d) => true,
      onAcceptWithDetails: (d) => _moveTo(d.data, day),
      builder: (context, candidates, _) => InkWell(
        onTap: () => setState(() {
          _day = day;
          // With several months showing, picking a day doesn't move them.
          if (!keepMonth) _month = DateTime(day.year, day.month);
        }),
        child: Container(
          height: height,
          foregroundDecoration: day == today ? BoxDecoration(border: Border.all(color: scheme.primary, width: 2)) : null,
          decoration: BoxDecoration(
            color: candidates.isNotEmpty
                ? scheme.primaryContainer
                : selected
                    ? scheme.secondaryContainer
                    : outside
                        ? scheme.onSurface.withValues(alpha: 0.035)
                        : weekend
                            ? scheme.onSurface.withValues(alpha: 0.02)
                            : null,
            border: Border(right: BorderSide(color: _line), bottom: BorderSide(color: _line)),
          ),
          child: names
              ? _namedCell(items, number, holidayText, colourOf, outside)
              : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  number,
                  ?holidayText,
                  if (items.isNotEmpty)
                    Wrap(spacing: 2, children: [
                      for (final d in items.take(4))
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: colourOf(d)),
                        ),
                      if (items.length > 4) const Text('+', style: TextStyle(fontSize: 9)),
                    ]),
                ]),
        ),
      ),
    );
  }

  /// Item 127: a day on a computer: the date top left, then as many task names as fit, each with
  /// its age colour, and "+2 more" for the rest. Drag a name to another day to move it, or
  /// right-click it for the task menu.
  Widget _namedCell(List<_Due> items, Widget number, Widget? holiday, Color Function(_Due) colourOf, bool outside) {
    return LayoutBuilder(builder: (context, box) {
      const line = 17.0;
      final free = box.maxHeight - 8 - 17 - (holiday == null ? 0 : 13);
      var fit = (free / line).floor().clamp(0, items.length);
      if (fit < items.length) fit = (((free - 13) / line).floor()).clamp(0, items.length);
      final more = items.length - fit;
      return Opacity(
        opacity: outside ? 0.55 : 1,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(5, 3, 4, 2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            number,
            ?holiday,
            for (final d in items.take(fit)) _chip(d, colourOf(d)),
            if (more > 0)
              Text('+$more more', style: TextStyle(fontSize: 10, color: Theme.of(context).hintColor)),
          ]),
        ),
      );
    });
  }

  Widget _chip(_Due d, Color colour) {
    final label = d.step?.title ?? (d.deadline != null ? '⚑ ${d.task.title}' : d.task.title);
    final chip = Container(
      height: 15,
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.only(left: 4, right: 2),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: d.faded ? 0.12 : 0.2),
        border: Border(left: BorderSide(color: colour, width: 3)),
        borderRadius: BorderRadius.circular(2),
      ),
      alignment: Alignment.centerLeft,
      child: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10.5, height: 1.1, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: d.faded ? 0.6 : 0.9))),
    );
    final tip = Tooltip(message: d.step != null ? 'Step of ${d.task.title}' : d.task.title, waitDuration: const Duration(milliseconds: 600), child: chip);
    if (d.faded || d.step != null || d.deadline != null) return tip;
    return TaskMenuArea(
      task: d.task,
      child: SlipDraggable<Task>(
        data: d.task,
        feedback: Material(
          elevation: 4,
          child: SizedBox(width: 200, child: Padding(padding: const EdgeInsets.all(8), child: Text(d.task.title))),
        ),
        childWhenDragging: Opacity(opacity: 0.4, child: chip),
        child: tip,
      ),
    );
  }

  Widget _dayTasks() {
    final now = DateTime.now();
    final items = _dueByDay(_day, _day.add(const Duration(days: 1)))[_day] ?? const [];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
        child: Row(children: [
          Expanded(child: Text([DateFormat('EEEE d MMMM').format(_day), ?Holidays.nameOf(_day)].join(' · '), style: Theme.of(context).textTheme.titleMedium)),
          TextButton.icon(
            icon: const Icon(Icons.view_day_outlined, size: 18),
            label: const Text('Day plan'),
            onPressed: () => _setMode('day'),
          ),
        ]),
      ),
      Expanded(
        child: items.isEmpty
            ? Center(child: Text('Nothing due. Drag a task onto a day to move it here.',
                textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor)))
            : ListView(children: [
                for (final d in items)
                  if (d.deadline case final last?)
                    ListTile(
                      leading: const Icon(Icons.flag),
                      title: Text(d.task.title),
                      subtitle: Text(['Deadline ${DateFormat('HH:mm').format(last)}', ?deadlineTrouble(d.task, data, now)].join(' · ')),
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => TaskPage(store: store, task: d.task))),
                    )
                  else if (d.step case final st?)
                    ListTile(
                      leading: Checkbox(value: st.done, onChanged: (_) => store.toggleStep(d.task, st)),
                      title: Text(st.title),
                      subtitle: Text('${DateFormat('HH:mm').format(st.dueAt!)} · Step of ${d.task.title}'),
                      trailing: const Icon(Icons.checklist, size: 18),
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => TaskPage(store: store, task: d.task))),
                    )
                  else
                  HoldDraggable<Task>(
                    data: d.task,
                    feedback: Material(
                      elevation: 4,
                      child: SizedBox(width: 240, child: Padding(padding: const EdgeInsets.all(12), child: Text(d.task.title))),
                    ),
                    child: Opacity(
                      opacity: d.faded ? 0.5 : 1,
                      child: TaskMenuArea(
                        task: d.task,
                        child: TaskBlock(
                          task: d.task,
                          color: ageColor(d.task, data.hoursToRed, byDue: data.colourByDue, now: now),
                          categoryName: data.category(d.task.categoryId)?.name,
                          data: data,
                          expanded: _expanded.contains(d.task.id),
                          onTap: () => setState(() =>
                              _expanded.contains(d.task.id) ? _expanded.remove(d.task.id) : _expanded.add(d.task.id)),
                          onOpen: () => Navigator.of(context)
                              .push(MaterialPageRoute(builder: (_) => TaskPage(store: store, task: d.task))),
                          onCheck: d.faded ? null : () => store.complete(d.task),
                          onStep: (s) => store.toggleStep(d.task, s),
                          trailing: d.faded
                              ? const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 10),
                                  child: Tooltip(message: 'A later repeat', child: Icon(Icons.repeat, size: 18, color: Color(0x99000000))))
                              : const SizedBox(width: 12),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Center(
                  child: Text('${isComputer ? 'Drag a task to' : 'Long-press a task and drop it on'} another day to move it.',
                      style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
                ),
              ]),
      ),
    ]);
  }
}

class _Due {
  const _Due(this.task, this.faded, {this.step, this.deadline});
  final Task task;

  /// Set when it is one of [task]'s steps with its own date (item 61), not the task itself.
  final TaskStep? step;

  /// Item 119: set when it is [task]'s deadline.
  final DateTime? deadline;

  DateTime get when => deadline ?? step?.dueAt ?? task.dueAt!;

  /// A future occurrence of a repeating task, not the task itself.
  final bool faded;
}
