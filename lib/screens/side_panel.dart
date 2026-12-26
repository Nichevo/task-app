import 'achievements_page.dart' show AchievementsView;
import 'gantt_page.dart' show GanttTimeline;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models.dart';
import '../native.dart';
import '../stats.dart';
import '../desktop.dart';
import '../store.dart';
import '../widgets/task_menu.dart';
import '../task_list.dart' show sortTasks;
import 'archive_page.dart';
import 'calendar_page.dart';
import 'day_plan_page.dart';
import 'events_page.dart';
import 'kanban_page.dart' show KanbanPage, boardColumnOrder, describeSpell, moveWithRule;
import 'matrix_page.dart';
import 'starred_page.dart' show pickTask;
import 'stats_page.dart';

/// Item 59: the right-hand panel on a wide screen (the unfolded Fold, a tablet, a computer)
/// when no task is open. A row of chips picks the view; the choice is remembered on this device
/// and opening a task comes back to it.
class SidePanel extends StatelessWidget {
  const SidePanel({super.key, required this.store, required this.onOpen, this.onHide});

  final AppStore store;
  final void Function(Task t) onOpen;

  /// Item 124, on a computer: hides the panel. The views are then a menu rather than a row of
  /// chips, as a mouse can't swipe the row.
  final VoidCallback? onHide;

  @override
  Widget build(BuildContext context) {
    final views = [for (final v in store.shownPanelViews) if (v != PanelView.events || Native.supported) v];
    final view = views.contains(store.panelView) ? store.panelView : views.first;
    return Material(child: Column(children: [
      Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: SafeArea(
          bottom: false,
          left: false,
          child: onHide != null
              ? _menuBar(context, views, view)
              : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: Row(children: [
              for (final v in views)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(v.label),
                    selected: v == view,
                    onSelected: (_) => store.showPanel(v),
                  ),
                ),
            ]),
          ),
        ),
      ),
      const Divider(height: 1),
      Expanded(
        child: switch (view) {
          PanelView.agenda => AgendaView(store: store, onOpen: onOpen),
          PanelView.matrix => MatrixPage(store: store),
          PanelView.board => MiniBoard(store: store, onOpen: onOpen),
          PanelView.timeline => GanttTimeline(store: store, onOpen: onOpen),
          PanelView.calendar => CalendarPage(store: store, mode: 'month'),
          PanelView.dayPlan => DayPlanPage(store: store, embedded: true),
          PanelView.events => EventsPage(store: store),
          PanelView.stats => PanelStats(store: store, onOpen: onOpen),
          PanelView.achievements => AchievementsView(store: store, onOpen: onOpen),
          PanelView.archive => ArchivePage(store: store, embedded: true, onOpen: onOpen),
        },
      ),
    ]));
  }

  Widget _menuBar(BuildContext context, List<PanelView> views, PanelView view) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Row(children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: PopupMenuButton<PanelView>(
                tooltip: 'Change what the side panel shows',
                initialValue: view,
                onSelected: store.showPanel,
                itemBuilder: (_) => [for (final v in views) PopupMenuItem(value: v, height: 36, child: Text(v.label))],
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(
                      child: Text(view.label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    ),
                    const Icon(Icons.arrow_drop_down),
                  ]),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Hide the side panel',
            visualDensity: VisualDensity.compact,
            iconSize: 20,
            icon: const Icon(Icons.keyboard_double_arrow_right),
            onPressed: onHide,
          ),
        ]),
      );
}

/// One line in the agenda: a task, or a step with its own date.
class AgendaItem {
  const AgendaItem(this.task, this.when, {this.step});

  final Task task;
  final TaskStep? step;
  final DateTime when;
}

/// The agenda's groups: Overdue, Today, Tomorrow, then each of the next days up to a week.
/// Snoozed tasks and ticked steps are left out.
List<(String, List<AgendaItem>)> agendaGroups(AppData data, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final end = today.add(const Duration(days: 8));
  final items = <AgendaItem>[
    for (final t in data.active)
      if (t.dueBy case final due? when due.isBefore(end) && !t.isSnoozed(now) && data.inMode(t)) AgendaItem(t, due),
    for (final t in data.active.where(data.inMode))
      for (final s in t.steps)
        if (s.dueAt != null && !s.done && s.dueAt!.isBefore(end)) AgendaItem(t, s.dueAt!, step: s),
  ]..sort((a, b) => a.when.compareTo(b.when));
  final fmt = DateFormat('EEEE d MMM');
  final groups = <String, List<AgendaItem>>{};
  for (final i in items) {
    final day = DateTime(i.when.year, i.when.month, i.when.day);
    final name = i.when.isBefore(now) && day.isBefore(today)
        ? 'Overdue'
        : day == today
            ? 'Today'
            : day == today.add(const Duration(days: 1))
                ? 'Tomorrow'
                : fmt.format(day);
    groups.putIfAbsent(name, () => []).add(i);
  }
  return [for (final e in groups.entries) (e.key, e.value)];
}

/// Item 59: what is overdue, due today and in the next 7 days, steps with dates included.
class AgendaView extends StatelessWidget {
  const AgendaView({super.key, required this.store, required this.onOpen});

  final AppStore store;
  final void Function(Task t) onOpen;

  @override
  Widget build(BuildContext context) {
    final data = store.data;
    final now = DateTime.now();
    final groups = agendaGroups(data, now);
    final hint = Theme.of(context).hintColor;
    final time = DateFormat('HH:mm');
    if (groups.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Nothing due in the next 7 days.', style: TextStyle(color: hint)),
        ),
      );
    }
    return ListView(padding: const EdgeInsets.only(bottom: 16), children: [
      for (final (name, items) in groups) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
          child: Text(name,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(color: name == 'Overdue' ? Colors.red : null)),
        ),
        for (final i in items)
          TaskMenuArea(
            task: i.task,
            child: ListTile(
              dense: true,
              leading: Checkbox(
                value: false,
                onChanged: (_) => i.step == null ? store.complete(i.task) : store.toggleStep(i.task, i.step!),
              ),
              title: Text(i.step?.title ?? i.task.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text([
                if (name == 'Overdue') DateFormat('EEE d MMM').format(i.when),
                time.format(i.when),
                if (i.step != null) 'Step of ${i.task.title}',
                if (i.step == null) ?data.category(i.task.categoryId)?.name,
              ].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: i.task.starred ? const Icon(Icons.star, size: 18, color: Colors.amber) : null,
              onTap: () => onOpen(i.task),
            ),
          ),
      ],
    ]);
  }
}

/// Item 59: the Kanban board in a narrow panel: one row per stage with its count, unfolding to
/// its tasks, with + to put a task in that stage.
class MiniBoard extends StatefulWidget {
  const MiniBoard({super.key, required this.store, required this.onOpen});

  final AppStore store;
  final void Function(Task t) onOpen;

  @override
  State<MiniBoard> createState() => _MiniBoardState();
}

class _MiniBoardState extends State<MiniBoard> {
  final _open = <String>{};

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final data = store.data;
    final hint = Theme.of(context).hintColor;
    if (data.stages.isEmpty) return const Center(child: Text('No board stages. Add them in Settings.'));
    return ListView(padding: const EdgeInsets.only(bottom: 16), children: [
      for (final st in data.stages)
        Builder(builder: (context) {
          final tasks = boardColumnOrder(
              sortTasks([for (final t in data.boardTasks) if ((data.stage(t.stageId) ?? data.stages.first).id == st.id) t],
                  data, DateTime.now()),
              data);
          final open = _open.contains(st.id);
          return Column(children: [
            ListTile(
              leading: Icon(open ? Icons.expand_more : Icons.chevron_right),
              title: Text(st.name),
              subtitle: st.limit != null && tasks.length > st.limit!
                  ? Text('Over the limit of ${st.limit}', style: const TextStyle(color: Colors.red))
                  : null,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Put a task in ${st.name}',
                  icon: const Icon(Icons.add, size: 20),
                  onPressed: () async {
                    final t = await pickTask(context, data, title: 'Put in ${st.name}');
                    if (t == null || !context.mounted) return;
                    if (!t.kanban) {
                      store.setOnBoard(t, true, stage: st);
                    } else {
                      await moveWithRule(context, store, t, st, MoveHow.menu);
                    }
                  },
                ),
                CircleAvatar(radius: 14, child: Text('${tasks.length}', style: const TextStyle(fontSize: 13))),
              ]),
              onTap: () => setState(() => open ? _open.remove(st.id) : _open.add(st.id)),
            ),
            if (open)
              for (final t in tasks)
                TaskMenuArea(
                  task: t,
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 56, right: 16),
                    title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: t.stageSince == null
                        ? null
                        : Text('For ${describeSpell(DateTime.now().difference(t.stageSince!))}',
                            style: TextStyle(fontSize: 12, color: hint)),
                    onTap: () => widget.onOpen(t),
                  ),
                ),
          ]);
        }),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Text('Tap a stage to see its tasks, or + to put a task there.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: hint)),
      ),
      Center(
        child: OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              // The name marks Board in a computer's sidebar (item 124).
              settings: RouteSettings(name: DeskView.board.name),
              builder: (_) => KanbanPage(store: store))),
          icon: const Icon(Icons.open_in_full, size: 18),
          label: const Text('Open the whole board'),
        ),
      ),
    ]);
  }
}

/// Item 59: the statistics picked in Settings, stacked to fit the panel.
/// Item 122: a fuller dashboard: headline tiles across the top, then charts and lists, in two
/// columns when the panel is wide (a computer screen), one column when it is narrow.
class PanelStats extends StatelessWidget {
  const PanelStats({super.key, required this.store, this.onOpen});

  final AppStore store;
  final void Function(Task t)? onOpen;

  /// Panel width from which the cards sit in two columns.
  static const twoColumnsFrom = 700.0;

  @override
  Widget build(BuildContext context) {
    final data = store.data;
    final now = DateTime.now();
    final stats = Stats(data, now);
    final week = Stats.weekOf(now);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hint = theme.hintColor;
    final small = TextStyle(fontSize: 12, color: hint);
    final picked = store.panelStats;
    final month = stats.today.subtract(const Duration(days: 30));

    Widget card(String title, List<Widget> body, {String? note}) => Card(
          key: ValueKey('panel-stat-$title'),
          margin: const EdgeInsets.fromLTRB(6, 6, 6, 6),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: theme.textTheme.titleSmall),
              if (note != null) Text(note, style: small),
              const SizedBox(height: 8),
              ...body,
            ]),
          ),
        );
    Widget row(String a, String b) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [Expanded(child: Text(a)), Text(b, style: const TextStyle(fontWeight: FontWeight.w600))]),
        );
    String plural(int n, String one) => '$n $one${n == 1 ? '' : 's'}';

    final cards = <Widget>[];

    if (picked.contains(PanelStat.addedDone)) {
      final from = stats.today.subtract(const Duration(days: 13));
      final buckets = stats.addedVsDone(from);
      final added = buckets.fold(0, (a, b) => a + b.added);
      final done = buckets.fold(0, (a, b) => a + b.done);
      final labels = [
        for (final (i, b) in buckets.indexed) i.isEven ? DateFormat('d MMM').format(b.start) : '',
      ];
      cards.add(card('Added vs done, last 14 days', [
        PairChart(buckets: buckets, labels: labels, added: scheme.secondary, done: scheme.primary, open: scheme.error),
        const SizedBox(height: 6),
        Wrap(spacing: 14, runSpacing: 4, children: [
          ChartKey(color: scheme.secondary, text: 'Added $added'),
          ChartKey(color: scheme.primary, text: 'Done $done'),
          ChartKey(color: scheme.error, text: 'Open', line: true),
        ]),
        const SizedBox(height: 4),
        Text(
          done == added
              ? 'Keeping level: as many done as added.'
              : done > added
                  ? 'Getting ahead: ${done - added} more done than added.'
                  : 'Falling behind: ${added - done} more added than done.',
          style: small,
        ),
      ]));
    }

    if (picked.contains(PanelStat.donePerWeek)) {
      final weeks = stats.donePerWeek();
      final counts = [for (final (_, n) in weeks) n];
      final earlier = counts.take(counts.length - 1).toList();
      final avg = earlier.isEmpty ? 0.0 : earlier.reduce((a, b) => a + b) / earlier.length;
      final best = counts.fold(0, (a, b) => a > b ? a : b);
      cards.add(card('Done per week', note: 'Last 12 weeks, this week on the right', [
        StatBars(
          values: [for (final n in counts) n.toDouble()],
          labels: [for (final (i, (d, _)) in weeks.indexed) i.isEven ? DateFormat('d MMM').format(d) : ''],
          highlightLast: true,
          color: scheme.primary,
        ),
        Text('Average ${avg.toStringAsFixed(avg < 10 ? 1 : 0)} a week · best week $best', style: small),
      ]));
    }

    if (picked.contains(PanelStat.openTrend)) {
      final trend = stats.openTrend();
      final change = trend.last - trend.first;
      cards.add(card('Open tasks', note: 'At the end of each of the last 30 days', [
        StatBars(
          values: [for (final n in trend) n.toDouble()],
          labels: [
            for (var i = 29; i >= 0; i--) i % 7 == 1 ? DateFormat('d MMM').format(stats.today.subtract(Duration(days: i))) : '',
          ],
          highlightLast: true,
          color: scheme.tertiary,
        ),
        Text(
          change == 0
              ? 'The same as 30 days ago.'
              : '${change.abs()} ${change > 0 ? 'more' : 'fewer'} than 30 days ago.',
          style: small,
        ),
      ]));
    }

    if (picked.contains(PanelStat.category)) {
      final rows = [for (final r in stats.byCategory(week)) if (r.$2 + r.$3 > 0) r];
      final most = rows.fold(1, (a, r) => a > r.$2 + r.$3 ? a : r.$2 + r.$3);
      cards.add(card('By category this week', [
        if (rows.isEmpty) Text('Nothing open or done yet.', style: small),
        for (final (name, done, open) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
                Text('$done done · $open open', style: const TextStyle(fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 3),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 8,
                  child: Row(children: [
                    if (done > 0) Expanded(flex: done, child: Container(color: scheme.primary)),
                    if (open > 0) Expanded(flex: open, child: Container(color: scheme.primary.withValues(alpha: 0.25))),
                    if (most - done - open > 0)
                      Expanded(flex: most - done - open, child: Container(color: scheme.surfaceContainerHighest)),
                  ]),
                ),
              ),
            ]),
          ),
        if (rows.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 14, children: [
            ChartKey(color: scheme.primary, text: 'Done this week'),
            ChartKey(color: scheme.primary.withValues(alpha: 0.25), text: 'Open'),
          ]),
        ],
      ]));
    }

    if (picked.contains(PanelStat.dueSoon)) {
      final days = [for (var i = 0; i < 7; i++) stats.today.add(Duration(days: i))];
      final dated = [for (final t in data.active) if (t.dueAt != null) t];
      int dueOn(DateTime d) => dated.where((t) => Stats.dayOf(t.dueAt!) == d && !t.dueAt!.isBefore(now)).length;
      final counts = [for (final d in days) dueOn(d)];
      final total = counts.fold(0, (a, b) => a + b);
      cards.add(card('Due in the next 7 days', [
        StatBars(
          values: [for (final n in counts) n.toDouble()],
          labels: [for (final (i, d) in days.indexed) i == 0 ? 'Today' : DateFormat('EEE').format(d)],
          color: scheme.secondary,
        ),
        Text(
          '${plural(total, 'task')} due'
          '${stats.overdueCount == 0 ? ', none overdue' : ', plus ${stats.overdueCount} overdue'}.',
          style: small,
        ),
      ]));
    }

    if (picked.contains(PanelStat.timing)) {
      final t = stats.timing(month);
      final max = t.buckets.fold(0, (a, b) => a > b ? a : b);
      String pct(int n) => '${(n * 100 / t.total).round()}%';
      cards.add(card('Early or late', note: 'Tasks with a due date ticked off in the last 30 days', [
        if (t.total == 0) Text('Nothing with a due date ticked off yet.', style: small),
        if (t.total > 0) ...[
          for (final (i, n) in t.buckets.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                SizedBox(width: 120, child: Text(Timing.labels[i], style: const TextStyle(fontSize: 12))),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: max == 0 ? 0 : (n / max).clamp(0.02, 1.0),
                      child: Container(
                        height: 12,
                        decoration: BoxDecoration(
                          color: (i < 2 ? scheme.primary : i == 2 ? scheme.secondary : scheme.error).withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 30, child: Text('$n', textAlign: TextAlign.right)),
              ]),
            ),
          const SizedBox(height: 4),
          Text('${pct(t.early)} early · ${pct(t.sameDay)} on the day · ${pct(t.late)} late', style: small),
        ],
      ]));
    }

    if (picked.contains(PanelStat.oldest)) {
      final open = data.tasksNotHabits.toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      cards.add(card('Oldest open tasks', note: 'Waiting longest since they were added', [
        if (open.isEmpty) Text('Nothing open.', style: small),
        for (final t in open.take(5))
          InkWell(
            onTap: onOpen == null ? null : () => onOpen!(t),
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 8),
                Text(describeSpan(now.difference(t.createdAt)), style: const TextStyle(fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
      ]));
    }

    if (picked.contains(PanelStat.source)) {
      cards.add(card('By source this week', [
        for (final r in stats.bySource(week))
          if (r.added + r.done > 0) row(TaskSource.label(r.source), '${r.added} added · ${r.done} done'),
      ]));
    }

    if (picked.contains(PanelStat.board)) {
      if (stats.kanban(null) case final k?) {
        cards.add(card('Typical time in each stage', [
          for (final st in k.stages)
            if (st.median != null) row(st.stage.name, describeSpell(Duration(minutes: st.median!))),
        ]));
      }
    }

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= twoColumnsFrom;
      final List<Widget> body;
      if (wide && cards.length > 1) {
        final left = [for (final (i, c) in cards.indexed) if (i.isEven) c];
        final right = [for (final (i, c) in cards.indexed) if (i.isOdd) c];
        body = [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(children: left)),
            Expanded(child: Column(children: right)),
          ]),
        ];
      } else {
        body = cards;
      }
      return ListView(padding: const EdgeInsets.fromLTRB(6, 6, 6, 16), children: [
        if (picked.contains(PanelStat.week)) _headline(context, stats, box.maxWidth - 12),
        ...body,
        if (picked.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Pick what shows here in Settings, Right-hand panel.', style: TextStyle(color: hint)),
          ),
        const SizedBox(height: 8),
        Center(
          child: OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => StatsPage(store: store))),
            icon: const Icon(Icons.bar_chart, size: 18),
            label: const Text('All statistics'),
          ),
        ),
      ]);
    });
  }

  /// The headline numbers as tiles, sized to fill the row (3 to 6 to a row).
  Widget _headline(BuildContext context, Stats stats, double width) {
    final now = stats.now;
    final week = Stats.weekOf(now);
    final lastWeek = week.subtract(const Duration(days: 7));
    // Last week up to the same point in the week, so the comparison is fair mid-week.
    final lastWeekSoFar = stats
        .doneSince(lastWeek)
        .where((r) => r.at.isBefore(now.subtract(const Duration(days: 7))))
        .length;
    final diff = stats.doneThisWeek - lastWeekSoFar;
    final onTime = stats.onTimeShare(stats.today.subtract(const Duration(days: 30)));
    final error = Theme.of(context).colorScheme.error;
    final tiles = [
      ('Done today', '${stats.doneToday}', 'ticked off so far', null),
      (
        'This week',
        '${stats.doneThisWeek} done',
        diff == 0 ? 'same as last week' : '${diff.abs()} ${diff > 0 ? 'more' : 'fewer'} than last week',
        null,
      ),
      ('Streak', '${stats.streak} day${stats.streak == 1 ? '' : 's'}', 'in a row with something done', null),
      ('Open', '${stats.openCount}', 'tasks not yet done', null),
      ('Overdue', '${stats.overdueCount}', stats.overdueCount == 0 ? 'nothing late' : 'past their due time',
          stats.overdueCount > 0 ? error : null),
      ('On time', onTime == null ? '–' : '${(onTime * 100).round()}%', 'of dated tasks, last 30 days', null),
    ];
    // 6, 3 or 2 to a row so no tile is left on its own, all tiles in a row the same height.
    final perRow = width >= 6 * 125 ? 6 : width >= 3 * 115 ? 3 : 2;
    final tileWidth = width / perRow;
    return Column(children: [
      for (var i = 0; i < tiles.length; i += perRow)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (label, value, note, colour) in tiles.skip(i).take(perRow))
              StatTile(label, value, note, width: tileWidth, color: colour),
          ]),
        ),
    ]);
  }
}

/// Item 59: Settings → Right-hand panel.
class PanelSettingsPage extends StatelessWidget {
  const PanelSettingsPage({super.key, required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Right-hand panel')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final hint = TextStyle(fontSize: 12, color: Theme.of(context).hintColor);
          Widget heading(String t) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                child: Text(t, style: Theme.of(context).textTheme.titleMedium),
              );
          return ListView(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                  'On a wide screen (the Fold unfolded, a tablet or a computer) the right-hand side shows this when no '
                  'task is open. These settings are for this device only.',
                  style: hint),
            ),
            ListTile(
              title: const Text('Starts on'),
              trailing: DropdownButton<PanelView>(
                value: store.panelStart,
                items: [for (final v in PanelView.values) DropdownMenuItem(value: v, child: Text(v.label))],
                onChanged: (v) {
                  if (v == null) return;
                  store
                    ..panelStart = v
                    ..panelView = v
                    ..panelHidden.remove(v)
                    ..panelSettingsChanged();
                },
              ),
            ),
            SwitchListTile(
              title: const Text('Reopen the view I used last'),
              subtitle: const Text('Instead of starting on the one above each time'),
              value: store.panelRemember,
              onChanged: (v) => store
                ..panelRemember = v
                ..panelSettingsChanged(),
            ),
            ListTile(
              title: const Text('When I unfold the phone, open'),
              subtitle: DropdownButton<UnfoldOpens>(
                isExpanded: true,
                value: store.unfoldOpens,
                items: [for (final v in UnfoldOpens.values) DropdownMenuItem(value: v, child: Text(v.label))],
                onChanged: (v) {
                  if (v == null) return;
                  store
                    ..unfoldOpens = v
                    ..panelSettingsChanged();
                },
              ),
            ),
            heading('Views to offer'),
            for (final v in PanelView.values)
              CheckboxListTile(
                title: Text(v.label),
                subtitle: v == PanelView.matrix
                    ? const Text('Takes half the screen, so the four boxes fit')
                    : v == PanelView.events && !Native.supported
                        ? const Text('Phones and tablets only')
                        : null,
                value: !store.panelHidden.contains(v),
                onChanged: v == store.panelStart
                    ? null
                    : (on) {
                        on == true ? store.panelHidden.remove(v) : store.panelHidden.add(v);
                        store.panelSettingsChanged();
                      },
              ),
            heading('Statistics view shows'),
            for (final p in PanelStat.values)
              CheckboxListTile(
                title: Text(p.label),
                value: store.panelStats.contains(p),
                onChanged: (on) {
                  on == true ? store.panelStats.add(p) : store.panelStats.remove(p);
                  store.panelSettingsChanged();
                },
              ),
            const SizedBox(height: 24),
          ]);
        },
      ),
    );
  }
}
