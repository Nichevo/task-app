import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../focus_timer.dart';
import '../estimates.dart';
import '../models.dart';
import '../modes.dart';
import '../stats.dart';
import '../store.dart';
import '../task_list.dart' show describeMinutes;
import '../widgets/head_button.dart';
import '../widgets/task_menu.dart' show choiceLines;
import 'stats_board.dart';
import 'task_page.dart';

/// How things are going: done per week, on-time share, time to finish, open trend,
/// per-category totals and the streak.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key, required this.store});

  final AppStore store;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  /// Days back for the period picker; null = all time.
  int? _days = 30;

  /// Category for the added charts: null = all, '' = no category.
  String? _chartCategory;

  static const _periods = {7: 'Last 7 days', 30: 'Last 30 days', 365: 'Last 12 months', null: 'All time'};

  DateTime? get _from => _days == null ? null : DateTime.now().subtract(Duration(days: _days!));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, box) => box.maxWidth >= StatsBoard.from ? _wide(box.maxWidth) : _narrow(context));

  /// Item 129: on a wide screen, everything as cards in columns, for all categories or one.
  Widget _wide(double width) => ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final store = widget.store, data = store.data;
          if (_chartCategory case final id? when id.isNotEmpty && data.category(id) == null) _chartCategory = null;
          final compact = width < 1100;
          return Scaffold(
            appBar: AppBar(
              title: Row(children: [
                const Text('Statistics'),
                const SizedBox(width: 20),
                Flexible(
                  child: SegmentedButton<int?>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: [for (final e in _periods.entries) ButtonSegment(value: e.key, label: Text(e.value))],
                    selected: {_days},
                    onSelectionChanged: (v) => setState(() => _days = v.single),
                  ),
                ),
              ]),
              actions: [
                if (data.categories.isNotEmpty)
                  HeadMenu(
                    icon: Icons.folder_outlined,
                    label: switch (_chartCategory) {
                      null => 'All categories',
                      '' => 'No category',
                      final id => data.category(id)!.name,
                    },
                    compact: compact && _chartCategory == null,
                    lines: choiceLines([
                      for (final (id, name) in [(null, 'All categories'), for (final c in data.categories) (c.id, c.name), ('', 'No category')])
                        (name, _chartCategory == id, () => setState(() => _chartCategory = id), hint: ''),
                    ]),
                  ),
                HeadMenu(
                  icon: Icons.dashboard_customize_outlined,
                  label: 'Choose cards',
                  compact: compact,
                  lines: choiceLines(stay: true, [
                    for (final c in StatCard.values)
                      (c.label, !store.statsHidden.contains(c.name), () => store.toggleStatCard(c.name), hint: ''),
                  ]),
                ),
                const SizedBox(width: 6),
              ],
            ),
            body: StatsBoard(
              store: store,
              days: _days,
              category: _chartCategory,
              onCategory: (id) => setState(() => _chartCategory = id),
              onOpen: (t) =>
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => TaskPage(store: store, task: t))),
            ),
          );
        },
      );

  Widget _narrow(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final s = Stats(widget.store.data, DateTime.now());
        final from = _from;
        final done = s.doneSince(from).length;
        final onTime = s.onTimeShare(from);
        final median = s.medianTimeToFinish(from);
        final scheme = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(title: const Text('Statistics')),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Wrap(spacing: 8, children: [
              for (final e in _periods.entries)
                ChoiceChip(label: Text(e.value), selected: _days == e.key, onSelected: (_) => setState(() => _days = e.key)),
            ]),
            const SizedBox(height: 16),
            Wrap(spacing: 12, runSpacing: 12, children: [
              StatTile('Done', '$done', _days == null ? 'all time' : 'in this period'),
              StatTile('On time', onTime == null ? '–' : '${(onTime * 100).round()}%', 'of tasks with a due date'),
              StatTile('Typical time to finish', median == null ? '–' : _describe(median), 'from adding to ticking off'),
              StatTile('Streak', '${s.streak} day${s.streak == 1 ? '' : 's'}', 'in a row with something done'),
              StatTile('Open now', '${s.openCount}', s.overdueCount == 0 ? 'none overdue' : '${s.overdueCount} overdue'),
            ]),
            const SizedBox(height: 24),
            Text('Done per week', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            StatBars(
              values: [for (final (_, n) in s.donePerWeek()) n.toDouble()],
              labels: [for (final (d, _) in s.donePerWeek()) DateFormat('d MMM').format(d)],
              highlightLast: true,
              color: scheme.primary,
            ),
            const SizedBox(height: 24),
            Text('Open tasks over the last 30 days', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            StatBars(
              values: [for (final n in s.openTrend()) n.toDouble()],
              labels: [for (var i = 29; i >= 0; i--) i % 7 == 1 ? DateFormat('d MMM').format(s.today.subtract(Duration(days: i))) : ''],
              color: scheme.tertiary,
            ),
            ..._addedCharts(context, s, from),
            ..._sources(context, s, from),
            ..._repeats(context, s, from),
            ..._timing(context, s, from),
            ..._kanban(context, s, from),
            ..._modes(context, from),
            ..._focus(context, from),
            ..._estimates(context),
            const SizedBox(height: 24),
            Text('By category', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            if (s.byCategory(from).isEmpty) const Text('No categories yet.'),
            for (final (name, d, o) in s.byCategory(from))
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(name),
                trailing: Text('$d done · $o open'),
              ),
            const SizedBox(height: 16),
            Text(
              'Counts come from a record of every task ticked off, so they survive the archive clean-up. '
              'History starts from when this version was first used (earlier archived tasks are counted as they are now).',
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
          ]),
        );
      },
    );
  }

  Widget _heading(BuildContext context, String text, [String? note]) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: Theme.of(context).textTheme.titleMedium),
          if (note != null) Text(note, style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
        ]),
      );

  static String _bucketLabel(Bucket b) => switch (b.unit) {
        BucketUnit.day => DateFormat('d MMM').format(b.start),
        BucketUnit.week => DateFormat('d MMM').format(b.start),
        BucketUnit.month => DateFormat('MMM yy').format(b.start),
      };

  /// Item 102: time in each focus mode and what got done in it.
  List<Widget> _modes(BuildContext context, DateTime? from) {
    final body = modeStatsBody(context, widget.store.data, from);
    return [
      if (body.isNotEmpty) ...[
        _heading(context, 'Focus modes', modeStatsNote),
        ...body,
      ],
    ];
  }

  /// Item 102, part 4: time on the focus timer: the last 14 days, and the tasks it went on.
  /// Item 114 B: estimates against how long things really took (last 60 days).
  List<Widget> _estimates(BuildContext context) {
    final store = widget.store;
    final data = store.data;
    if (!data.helperOn(Helper.learnEstimates)) return [];
    final s = estimateStats(data, DateTime.now());
    final hint = TextStyle(fontSize: 12, color: Theme.of(context).hintColor);
    final scheme = Theme.of(context).colorScheme;
    if (s.count == 0) {
      return [
        _heading(context, 'How good are your estimates?'),
        Text('Give tasks a "How long" and tick them off; the real time is saved beside the guess. '
            'After about $enoughToLearn this shows how far off you usually are.', style: hint),
      ];
    }
    Color colourFor(double r) => r > 1.25 ? Colors.red.shade400 : r > 1.05 ? Colors.amber.shade600 : Colors.green.shade500;
    final most = s.byCategory.map((c) => c.$2).fold(1.0, (a, b) => a > b ? a : b);
    return [
      _heading(context, 'How good are your estimates?', 'Last 60 days · ${s.count} task${s.count == 1 ? '' : 's'} with both times'),
      Text(describeRatio(s.ratio!), style: Theme.of(context).textTheme.displaySmall),
      Text(s.ratio! >= 1
          ? 'Things take you about ${((s.ratio! - 1) * 100).round()}% longer than you guess.'
          : 'Things take you about ${((1 - s.ratio!) * 100).round()}% less time than you guess.'),
      if (s.count < enoughToLearn)
        Text('Planning starts allowing for this after $enoughToLearn tasks.', style: hint),
      const SizedBox(height: 12),
      for (final (cat, r, n) in s.byCategory)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${data.category(cat)?.name ?? 'No category'} ($n)')),
              Text(describeRatio(r), style: const TextStyle(fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 3),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: r / most,
                minHeight: 8,
                color: colourFor(r),
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
          ]),
        ),
      if (s.misses.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Biggest misses', style: Theme.of(context).textTheme.titleSmall),
        for (final m in s.misses)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(m.title),
            subtitle: Text('Guessed ${describeMinutes(m.est)}'),
            trailing: Text('took ${describeMinutes(m.act)}'),
          ),
      ],
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Allow for it when planning'),
        subtitle: const Text('Plan my day and What now stretch estimates by how far off you usually are'),
        value: data.allowForEstimates,
        onChanged: (v) {
          data.allowForEstimates = v;
          store.changed(settings: true);
        },
      ),
    ];
  }

  List<Widget> _focus(BuildContext context, DateTime? from) {
    final data = widget.store.data;
    final tasks = [...data.active, ...data.archived];
    final byDay = focusByDay(tasks);
    if (byDay.isEmpty) return [];
    final now = DateTime.now();
    final fromKey = from == null ? '' : dayKey(from);
    final inPeriod = <Task, int>{};
    for (final t in tasks) {
      final m = t.focus.entries.where((e) => e.key.compareTo(fromKey) >= 0).fold(0, (a, e) => a + e.value);
      if (m > 0) inPeriod[t] = m;
    }
    final total = inPeriod.values.fold(0, (a, b) => a + b);
    final days = [for (var i = 13; i >= 0; i--) DateTime(now.year, now.month, now.day - i)];
    final most = days.map((d) => byDay[dayKey(d)] ?? 0).fold(0, (a, b) => a > b ? a : b);
    final top = inPeriod.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final best = byDay.entries.where((e) => e.key.compareTo(fromKey) >= 0).fold<MapEntry<String, int>?>(
        null, (b, e) => b == null || e.value > b.value ? e : b);
    final scheme = Theme.of(context).colorScheme;
    final hint = TextStyle(fontSize: 12, color: Theme.of(context).hintColor);
    return [
      _heading(context, 'Focus timer', 'Minutes on the focus timer, by day (last 14 days) and by task'),
      SizedBox(
        height: 90,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final d in days)
            Expanded(
              child: Tooltip(
                message: '${DateFormat('EEE d MMM').format(d)}: ${focusText(byDay[dayKey(d)] ?? 0)}',
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  height: most == 0 ? 2 : 2 + 86 * (byDay[dayKey(d)] ?? 0) / most,
                  decoration: BoxDecoration(
                    color: d.day == now.day ? scheme.primary : scheme.primary.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
        ]),
      ),
      Row(children: [
        Text(DateFormat('d MMM').format(days.first), style: hint),
        const Spacer(),
        Text('Today ${focusText(byDay[dayKey(now)] ?? 0)}', style: hint),
      ]),
      const SizedBox(height: 8),
      Text('${focusText(total)} focused${from == null ? ' in all' : ' in this period'}'
          '${best == null ? '' : ', most on ${DateFormat('EEE d MMM').format(DateTime.parse(best.key))} (${focusText(best.value)})'}.'),
      const SizedBox(height: 4),
      for (final e in top.take(5))
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(e.key.title),
          subtitle: e.key.estimate == null ? null : Text('${focusText(focusTotal(e.key))} of about ${focusText(e.key.estimate!)} in all'),
          trailing: Text(focusText(e.value)),
        ),
    ];
  }

  /// Item 52: time in each stage, moves per week, tasks that went backwards, longest waiting.
  List<Widget> _kanban(BuildContext context, Stats s, DateTime? from) {
    final k = s.kanban(from);
    if (k == null) return [];
    final hint = TextStyle(fontSize: 12, color: Theme.of(context).hintColor);
    String time(num? minutes) => minutes == null ? '–' : _describe(Duration(minutes: minutes.round()));
    Widget table(List<StageRow> rows, String first) => Table(
          columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(1.3), 2: FlexColumnWidth(1.3), 3: FlexColumnWidth(0.8)},
          children: [
            TableRow(children: [
              Text(first, style: hint),
              Text('Average', style: hint),
              Text('Typical', style: hint),
              Text('Spells', style: hint, textAlign: TextAlign.right),
            ]),
            for (final r in rows)
              TableRow(children: [
                Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(r.stage.name)),
                Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(time(r.average))),
                Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(time(r.median))),
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text('${r.count}', textAlign: TextAlign.right)),
              ]),
          ],
        );
    return [
      _heading(context, 'Kanban board', 'Time spent in each stage, counted when a task moves on'),
      Table(
        columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(1.3), 2: FlexColumnWidth(1.3), 3: FlexColumnWidth(0.8)},
        children: [
          TableRow(children: [
            Text('Stage', style: hint),
            Text('Average', style: hint),
            Text('Typical', style: hint),
            Text('Spells', style: hint, textAlign: TextAlign.right),
          ]),
          for (final r in k.stages)
            TableRow(children: [
              Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(r.stage.name)),
              Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(time(r.average))),
              Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(time(r.median))),
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('${r.count}', textAlign: TextAlign.right)),
            ]),
        ],
      ),
      const SizedBox(height: 8),
      Text('${k.movesPerWeek.toStringAsFixed(k.movesPerWeek < 10 ? 1 : 0)} moves a week · '
          '${k.backwards} task${k.backwards == 1 ? '' : 's'} moved backwards'),
      if (k.steps != null) ...[
        const SizedBox(height: 12),
        Text('Checklist steps on the board', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        table(k.steps!, 'Stage (steps)'),
        const SizedBox(height: 4),
        Text('${k.stepMovesPerWeek.toStringAsFixed(k.stepMovesPerWeek < 10 ? 1 : 0)} step moves a week'),
      ],
      if (k.longest.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('Longest in their stage', style: Theme.of(context).textTheme.titleSmall),
        for (final (t, st, d) in k.longest)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(t.title),
            trailing: Text('${st.name} · ${_describe(d)}'),
          ),
      ],
    ];
  }

  /// Item 38: added per day/week, and added vs done with the open line, filtered by category.
  List<Widget> _addedCharts(BuildContext context, Stats s, DateTime? from) {
    final data = widget.store.data;
    if (_chartCategory != null && _chartCategory!.isNotEmpty && data.category(_chartCategory) == null) {
      _chartCategory = null;
    }
    final buckets = s.addedVsDone(from, categoryId: _chartCategory);
    final unit = buckets.isEmpty ? 'day' : buckets.first.unit.name;
    final labels = [
      for (final (i, b) in buckets.indexed)
        buckets.length <= 14 || i % (buckets.length / 6).ceil() == 0 ? _bucketLabel(b) : '',
    ];
    final scheme = Theme.of(context).colorScheme;
    return [
      _heading(context, 'Added per $unit'),
      if (data.categories.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(spacing: 6, runSpacing: 4, children: [
            for (final (key, name) in [(null, 'All'), for (final c in data.categories) (c.id, c.name), ('', 'No category')])
              ChoiceChip(
                label: Text(name),
                visualDensity: VisualDensity.compact,
                selected: _chartCategory == key,
                onSelected: (_) => setState(() => _chartCategory = key),
              ),
          ]),
        ),
      StatBars(values: [for (final b in buckets) b.added.toDouble()], labels: labels, color: scheme.secondary),
      _heading(context, 'Added vs done', 'Bars: added and done each $unit. Line: tasks still open at the end of it.'),
      PairChart(buckets: buckets, labels: labels, added: scheme.secondary, done: scheme.primary, open: scheme.error),
      const SizedBox(height: 6),
      Wrap(spacing: 16, children: [
        ChartKey(color: scheme.secondary, text: 'Added'),
        ChartKey(color: scheme.primary, text: 'Done'),
        ChartKey(color: scheme.error, text: 'Open', line: true),
      ]),
    ];
  }

  /// Item 30: where tasks came from.
  List<Widget> _sources(BuildContext context, Stats s, DateTime? from) {
    final rows = s.bySource(from);
    return [
      _heading(context, 'By source', 'Added in this period, the share of those now done, and all ticked off in it.'),
      if (rows.isEmpty) const Text('Nothing added in this period.'),
      if (rows.isNotEmpty)
        Table(
          columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(1.3), 2: FlexColumnWidth(1.6), 3: FlexColumnWidth(1.3)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            _row(context, ['Source', 'Added', 'Now done', 'Done'], header: true),
            for (final r in rows)
              _row(context, [
                TaskSource.label(r.source),
                '${r.added}',
                r.share == null ? '–' : '${(r.share! * 100).round()}%',
                '${r.done}',
              ]),
          ],
        ),
    ];
  }

  /// Item 36: each repeating series.
  List<Widget> _repeats(BuildContext context, Stats s, DateTime? from) {
    final rows = s.repeats(from);
    if (rows.isEmpty) return const [];
    return [
      _heading(context, 'Repeating tasks',
          'Missed means a whole repeat went by without a tick. Done share = done / (done + skipped + missed).'),
      Table(
        columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(1.2), 2: FlexColumnWidth(1.4), 3: FlexColumnWidth(1.4), 4: FlexColumnWidth(1.2)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          _row(context, ['Task', 'Done', 'Skipped', 'Missed', 'Share'], header: true),
          for (final r in rows)
            _row(context, [r.name ?? '', '${r.done}', '${r.skipped}', '${r.missed}', '${(r.share * 100).round()}%']),
        ],
      ),
    ];
  }

  /// Item 36: early or late against the due date.
  List<Widget> _timing(BuildContext context, Stats s, DateTime? from) {
    final t = s.timing(from);
    final scheme = Theme.of(context).colorScheme;
    if (t.total == 0) {
      return [
        _heading(context, 'Early or late'),
        const Text('No tasks with a due date ticked off in this period since this version.'),
      ];
    }
    final m = t.medianLateMinutes!;
    final typical = m.abs() < 60
        ? 'right on time'
        : '${_describe(Duration(minutes: m.abs()))} ${m < 0 ? 'early' : 'late'}';
    String pct(int n) => '${(n * 100 / t.total).round()}%';
    final max = t.buckets.fold(0, (a, b) => a > b ? a : b);
    return [
      _heading(context, 'Early or late', 'Tasks with a due date, by the day they were ticked off.'),
      Text('Typically $typical. ${pct(t.early)} early, ${pct(t.sameDay)} on the day, ${pct(t.late)} late.'),
      const SizedBox(height: 8),
      for (final (i, n) in t.buckets.indexed)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            SizedBox(width: 130, child: Text(Timing.labels[i], style: const TextStyle(fontSize: 13))),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: max == 0 ? 0 : (n / max).clamp(0.02, 1.0),
                  child: Container(
                    height: 14,
                    decoration: BoxDecoration(
                      color: (i < 2 ? scheme.primary : i == 2 ? scheme.secondary : scheme.error).withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: 36, child: Text('$n', textAlign: TextAlign.right)),
          ]),
        ),
    ];
  }

  TableRow _row(BuildContext context, List<String> cells, {bool header = false}) => TableRow(
        decoration: header ? BoxDecoration(border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor))) : null,
        children: [
          for (final (i, c) in cells.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(c,
                  textAlign: i == 0 ? TextAlign.left : TextAlign.right,
                  style: header ? const TextStyle(fontWeight: FontWeight.w600, fontSize: 13) : null),
            ),
        ],
      );

  static String _describe(Duration d) => describeSpan(d);
}

const modeStatsNote = 'Time in each mode (while it was in force, app open or not) and tasks ticked off in it';

/// Item 102: the time in each focus mode and what got done in it; empty when there is nothing yet.
List<Widget> modeStatsBody(BuildContext context, AppData data, DateTime? from) {
  if (data.modes.isEmpty && data.modeLog.isEmpty) return [];
  final now = DateTime.now();
  final m = modeStats(data, now, since: from);
  final total = m.totalMinutes;
  if (total == 0) return [];
  final hint = TextStyle(fontSize: 12, color: Theme.of(context).hintColor);
  String name(String id) => id == everythingId ? 'Everything' : data.mode(id)?.name ?? 'A deleted mode';
  Color colour(String id) => Color(id == everythingId ? 0xFF7FA3A3 : data.mode(id)?.colour ?? 0xFF9E9E9E);
  String hours(int minutes) => minutes < 60 ? '$minutes min' : '${(minutes / 60).toStringAsFixed(minutes < 600 ? 1 : 0)} h';
  final rows = m.minutes.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final ranked = [
    for (final e in rows)
      if (e.key != everythingId && m.perHour(e.key) != null) (e.key, m.perHour(e.key)!),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final facts = <String>[
    if (rows.where((e) => e.key != everythingId).firstOrNull case final top?)
      'Most time in a mode: ${name(top.key)}, ${(top.value * 100 / total).round()}% of the time.',
    if (ranked.isNotEmpty && ranked.first.$2 > 0)
      'Most done per hour in ${name(ranked.first.$1)}: ${ranked.first.$2.toStringAsFixed(1)} tasks an hour.',
    if (m.outside > 0)
      '${m.outside} task${m.outside == 1 ? '' : 's'} from hidden categories got done because ${m.outside == 1 ? 'it' : 'they'} broke through.',
    '${m.switches} change${m.switches == 1 ? '' : 's'} of mode, ${m.byHand} picked by hand.',
    if (m.peeks > 0) 'Peeked at everything ${m.peeks} time${m.peeks == 1 ? '' : 's'}.',
  ];
  return [
    ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 18,
        child: Row(children: [
          for (final e in rows)
            if (e.value > 0) Expanded(flex: e.value, child: Container(color: colour(e.key))),
        ]),
      ),
    ),
    const SizedBox(height: 8),
    Table(
      columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(1.1), 2: FlexColumnWidth(0.8), 3: FlexColumnWidth(1)},
      children: [
        TableRow(children: [
          Text('Mode', style: hint),
          Text('Time', style: hint),
          Text('Done', style: hint, textAlign: TextAlign.right),
          Text('Per hour', style: hint, textAlign: TextAlign.right),
        ]),
        for (final e in rows)
          TableRow(children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: colour(e.key), borderRadius: BorderRadius.circular(3))),
                const SizedBox(width: 6),
                Flexible(child: Text(name(e.key), overflow: TextOverflow.ellipsis)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text('${hours(e.value)} · ${(e.value * 100 / total).round()}%'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text('${m.done[e.key] ?? 0}', textAlign: TextAlign.right),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(m.perHour(e.key)?.toStringAsFixed(1) ?? '–', textAlign: TextAlign.right),
            ),
          ]),
      ],
    ),
    const SizedBox(height: 8),
    for (final f in facts)
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('•  '),
          Expanded(child: Text(f)),
        ]),
      ),
  ];
}

/// A rough length of time: "40 min", "5 hours", "9 days", "3 weeks".
String describeSpan(Duration d) {
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  if (d.inHours < 48) return '${d.inHours} hour${d.inHours == 1 ? '' : 's'}';
  if (d.inDays < 14) return '${d.inDays} days';
  return '${(d.inDays / 7).round()} weeks';
}

class StatTile extends StatelessWidget {
  const StatTile(this.label, this.value, this.note, {super.key, this.width = 160, this.color});

  final String label, value, note;
  final double width;

  /// Colour for the value, such as red for overdue; null = the usual text colour.
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: Theme.of(context).textTheme.labelLarge),
              Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: color)),
              Text(note, style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
            ]),
          ),
        ),
      );
}

/// A simple bar chart drawn with plain boxes (no chart library needed).
class StatBars extends StatelessWidget {
  const StatBars({super.key, required this.values, required this.labels, required this.color, this.highlightLast = false});

  final List<double> values;
  final List<String> labels;
  final Color color;
  final bool highlightLast;

  @override
  Widget build(BuildContext context) {
    final max = values.fold(0.0, (a, b) => a > b ? a : b);
    return SizedBox(
      height: 140,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final (i, v) in values.indexed)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.5),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (max > 0 && (values.length <= 14 || v == max))
                  SizedBox(height: 14, child: FittedBox(child: Text('${v.round()}', style: const TextStyle(fontSize: 10)))),
                Tooltip(
                  message: '${labels[i].isEmpty ? '' : '${labels[i]}: '}${v.round()}',
                  child: Container(
                    height: max == 0 ? 2 : 2 + 100 * v / max,
                    decoration: BoxDecoration(
                      color: highlightLast && i == values.length - 1 ? color : color.withValues(alpha: 0.55),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                    ),
                  ),
                ),
                SizedBox(
                  height: 14,
                  child: values.length <= 14 || labels[i].isNotEmpty
                      ? FittedBox(child: Text(labels[i], style: const TextStyle(fontSize: 9)))
                      : null,
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

class ChartKey extends StatelessWidget {
  const ChartKey({super.key, required this.color, required this.text, this.line = false});

  final Color color;
  final String text;
  final bool line;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 14, height: line ? 3 : 10, color: color),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(fontSize: 12)),
      ]);
}

/// Paired bars (added, done) per day/week/month with a line for how many were open.
class PairChart extends StatelessWidget {
  const PairChart({super.key, required this.buckets, required this.labels, required this.added, required this.done, required this.open});

  final List<Bucket> buckets;
  final List<String> labels;
  final Color added, done, open;

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    return Column(children: [
      SizedBox(
        height: 150,
        width: double.infinity,
        child: CustomPaint(painter: _PairPainter(buckets, added, done, open, hint)),
      ),
      SizedBox(
        height: 14,
        child: Row(children: [
          for (final l in labels)
            Expanded(child: l.isEmpty ? const SizedBox() : FittedBox(child: Text(l, style: const TextStyle(fontSize: 9)))),
        ]),
      ),
    ]);
  }
}

class _PairPainter extends CustomPainter {
  _PairPainter(this.buckets, this.added, this.done, this.open, this.hint);

  final List<Bucket> buckets;
  final Color added, done, open, hint;

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty) return;
    final top = 14.0;
    final h = size.height - top;
    final maxBar = buckets.fold<int>(1, (m, b) => [m, b.added, b.done].reduce((x, y) => x > y ? x : y));
    final maxOpen = buckets.fold<int>(1, (m, b) => b.open > m ? b.open : m);
    final w = size.width / buckets.length;
    final bar = (w * 0.38).clamp(1.0, 14.0);
    final pa = Paint()..color = added.withValues(alpha: 0.75);
    final pd = Paint()..color = done.withValues(alpha: 0.85);
    for (final (i, b) in buckets.indexed) {
      final cx = w * i + w / 2;
      final ha = h * b.added / maxBar, hd = h * b.done / maxBar;
      canvas.drawRect(Rect.fromLTWH(cx - bar - 0.5, size.height - ha, bar, ha), pa);
      canvas.drawRect(Rect.fromLTWH(cx + 0.5, size.height - hd, bar, hd), pd);
    }
    // The open line uses its own scale (labelled at its highest point).
    final path = Path();
    Offset? peak;
    for (final (i, b) in buckets.indexed) {
      final p = Offset(w * i + w / 2, size.height - h * b.open / maxOpen);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      if (b.open == maxOpen) peak ??= p;
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = open
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    if (peak != null) {
      final tp = TextPainter(
        text: TextSpan(text: '$maxOpen open', style: TextStyle(fontSize: 10, color: open)),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (peak.dx - tp.width / 2).clamp(0.0, size.width - tp.width);
      tp.paint(canvas, Offset(x, peak.dy - tp.height - 1));
    }
    final tb = TextPainter(
      text: TextSpan(text: 'max $maxBar', style: TextStyle(fontSize: 10, color: hint)),
      textDirection: TextDirection.ltr,
    )..layout();
    tb.paint(canvas, Offset(size.width - tb.width, 0));
  }

  @override
  bool shouldRepaint(_PairPainter old) => true;
}
