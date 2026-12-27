import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../estimates.dart';
import '../focus_timer.dart';
import '../models.dart';
import '../stats.dart';
import '../store.dart';
import '../task_list.dart' show describeMinutes;
import 'stats_page.dart' show describeSpan, modeStatsBody, modeStatsNote;

/// Item 129: the cards of the Statistics page on a wide screen, in this order. "Choose cards" takes
/// them out ([AppStore.statsHidden]).
enum StatCard {
  addedDone('Added and done'),
  open('Open tasks'),
  weeks('Done per week'),
  category('By category'),
  timing('Early or late'),
  estimates('How good are your estimates?'),
  stages('Time in each board stage'),
  waiting('Longest in their stage'),
  focus('Focus timer'),
  repeats('Repeating tasks'),
  sources('Where tasks came from'),
  oldest('Oldest open tasks'),
  modes('Focus modes');

  const StatCard(this.label);
  final String label;
}

/// The colours of the charts: checked for colour blindness and contrast on the cards, light and dark.
class _Ink {
  const _Ink(this.done, this.added, this.open, this.pale, this.late, this.plain);

  static _Ink of(BuildContext context) => Theme.of(context).brightness == Brightness.light
      ? const _Ink(Color(0xFF008573), Color(0xFFC77A1F), Color(0xFF2F5C9E), Color(0xFFB9DCD5), Color(0xFFA34A00), Color(0xFF456179))
      : const _Ink(Color(0xFF1E9E88), Color(0xFFC98326), Color(0xFF6FA0E0), Color(0xFF2B544D), Color(0xFFDB8443), Color(0xFF86A5C0));

  final Color done, added, open;

  /// Still to do, beside [done].
  final Color pale;
  final Color late;

  /// For bars that stand for neither good nor bad.
  final Color plain;
}

/// Item 129: the Statistics page on a wide screen: tiles across the top, then the charts and tables
/// as cards in columns.
class StatsBoard extends StatefulWidget {
  const StatsBoard({
    super.key,
    required this.store,
    required this.days,
    required this.category,
    required this.onCategory,
    required this.onOpen,
  });

  /// The page is laid out like this from here; under it as one column.
  static const from = 900.0;

  final AppStore store;

  /// How many days back to count; null = all time.
  final int? days;

  /// Only this category: an id, '' = no category, null = all.
  final String? category;
  final ValueChanged<String?> onCategory;
  final void Function(Task t) onOpen;

  @override
  State<StatsBoard> createState() => _StatsBoardState();
}

class _StatsBoardState extends State<StatsBoard> {
  /// Tables showing all their rows.
  final _whole = <StatCard>{};

  AppStore get store => widget.store;
  AppData get data => store.data;

  static final _day = DateFormat('d MMM');

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final s = Stats(data, now, category: widget.category);
    // Whole days, so that the tiles and the charts count the same tasks.
    final from = widget.days == null ? null : s.firstDay(widget.days!);
    final buckets = s.addedVsDone(from);
    final cards = [
      for (final c in StatCard.values)
        if (!store.statsHidden.contains(c.name)) ?_card(c, s, from, buckets),
    ];
    return LayoutBuilder(builder: (context, box) {
      final columns = box.maxWidth >= 1750 ? 4 : box.maxWidth >= 1080 ? 3 : 2;
      return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
        _tiles(s, from, buckets, box.maxWidth),
        const SizedBox(height: 12),
        ..._rows(cards, columns),
        Text(
          'Counts come from a record of every task ticked off, so they survive the archive clean-up. '
          'Habits are left out of the open tasks, as they are never finished.',
          style: _small,
        ),
      ]);
    });
  }

  TextStyle get _small => TextStyle(fontSize: 12.5, letterSpacing: 0, color: Theme.of(context).colorScheme.onSurfaceVariant);

  // --- The tiles ---

  Widget _tiles(Stats s, DateTime? from, List<Bucket> buckets, double width) {
    final days = widget.days;
    final done = s.doneSince(from).length, onTime = s.onTimeShare(from), median = s.medianTimeToFinish(from);
    final span = switch (days) { 365 => '12 months', _ => '$days days' };
    // Against the first point of the line of open tasks.
    final change = buckets.isEmpty ? 0 : s.openCount - buckets.first.open;
    final then = days == 365 ? '$span ago' : 'on ${buckets.isEmpty ? '' : _name(buckets.first)}';
    final late = s.mostOverdue;
    final tiles = [
      ('Done', '$done', days == null ? 'all time' : '${s.doneBefore(days)} in the $span before', false),
      ('On time', onTime == null ? '–' : '${(onTime * 100).round()}%', 'of tasks with a due date', false),
      ('Typical time to finish', median == null ? '–' : describeSpan(median), 'from adding to ticking off', false),
      ('Streak', '${s.streak} day${s.streak == 1 ? '' : 's'}', 'best ever: ${s.bestStreak}', false),
      (
        'Open now',
        '${s.openCount}',
        days == null
            ? 'not yet done'
            : change == 0
                ? 'the same as $then'
                : '${change.abs()} ${change > 0 ? 'more' : 'fewer'} than $then',
        false
      ),
      (
        'Overdue',
        '${s.overdueCount}',
        late == null ? 'nothing late' : 'the oldest by ${describeSpan(s.now.difference(late.dueAt!))}',
        late != null
      ),
    ];
    final perRow = width >= 1060 ? 6 : 3;
    return Column(children: [
      for (var i = 0; i < tiles.length; i += perRow)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
          child: _Even([for (final (label, value, note, bad) in tiles.skip(i).take(perRow)) (1, _tile(label, value, note, bad))]),
        ),
    ]);
  }

  Widget _tile(String label, String value, String note, bool bad) => _Box(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: _small),
          Text(value,
              maxLines: 1,
              style: TextStyle(
                  fontSize: 25, height: 1.3, fontWeight: FontWeight.w600, color: bad ? Theme.of(context).colorScheme.error : null)),
          Text(note, style: _small),
        ]),
      );

  // --- The cards ---

  /// Puts the cards in rows, each row as high as its highest card.
  List<Widget> _rows(List<(int, Widget)> cards, int columns) {
    final rows = <List<(int, Widget)>>[];
    var room = 0;
    for (final (span, card) in cards) {
      final wide = min(span, columns);
      if (wide > room) {
        if (rows.isNotEmpty && room > 0) rows.last.add((room, const SizedBox()));
        rows.add([]);
        room = columns;
      }
      rows.last.add((wide, card));
      room -= wide;
    }
    if (rows.isNotEmpty && room > 0) rows.last.add((room, const SizedBox()));
    return [for (final r in rows) Padding(padding: const EdgeInsets.only(bottom: 12), child: _Even(r))];
  }

  /// A card and how many columns it takes; null when there is nothing to show in it yet.
  (int, Widget)? _card(StatCard c, Stats s, DateTime? from, List<Bucket> buckets) {
    final ink = _Ink.of(context);
    (int, Widget) card(List<Widget> body, {String? title, String? note, int span = 1}) => (
          span,
          _Box(
            key: ValueKey('stat-${c.name}'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title ?? c.label, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
              if (note != null) Text(note, style: _small),
              const SizedBox(height: 8),
              ...body,
            ]),
          )
        );

    switch (c) {
      case StatCard.addedDone:
        final unit = buckets.isEmpty ? 'day' : buckets.first.unit.name;
        final added = s.added.where((a) => from == null || !a.createdAt.isBefore(from)).length, done = s.doneSince(from).length;
        return card(span: 2, title: 'Added and done each $unit', note: '$added added, $done done', [
          _legend([(ink.added, 'Added'), (ink.done, 'Done')]),
          const SizedBox(height: 8),
          _pairs(buckets, ink),
        ]);

      case StatCard.open:
        if (buckets.isEmpty) return null;
        return card(note: 'At the end of each ${buckets.first.unit.name}', [_line(buckets, ink)]);

      case StatCard.weeks:
        final weeks = s.donePerWeek();
        return card(note: 'This week so far on the right', [
          _columns([for (final (d, n) in weeks) (_day.format(d), n, 'Week of ${_day.format(d)}: $n done')], ink.done, lastStrong: true),
        ]);

      case StatCard.category:
        if (widget.category != null) return null;
        final rows = [for (final r in _categories(s, from)) if (r.$3 + r.$4 > 0) r];
        if (rows.isEmpty) return null;
        final most = rows.fold(1, (n, r) => max(n, r.$3 + r.$4));
        return card(note: 'Click one to see only its numbers', [
          _legend([(ink.done, 'Done'), (ink.pale, 'Open')]),
          const SizedBox(height: 8),
          for (final (id, name, done, open) in _some(c, rows))
            InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => widget.onCategory(id),
              child: Tooltip(
                message: '$name: $done done, $open open',
                child: _barRow(name, 96, '$done / $open', 52, [
                  if (done > 0) (done, ink.done),
                  if (open > 0) (open, ink.pale),
                  if (most > done + open) (most - done - open, null),
                ]),
              ),
            ),
          ..._more(c, rows.length),
        ]);

      case StatCard.timing:
        final t = s.timing(from);
        final m = t.medianLateMinutes;
        if (m == null) return card([Text('No tasks with a due date ticked off in this time.', style: _small)]);
        final most = t.buckets.reduce(max);
        return card(note: 'Tasks with a due date', [
          for (final (i, n) in t.buckets.indexed)
            _barRow(Timing.labels[i], 122, '$n', 30, [
              if (n > 0) (n, i < 3 ? ink.done : ink.late),
              if (most > n) (most - n, null),
            ]),
          const SizedBox(height: 6),
          Text(m.abs() < 60
              ? 'Usually right on time.'
              : 'Usually about ${describeSpan(Duration(minutes: m.abs()))} ${m < 0 ? 'early' : 'late'}.'),
        ]);

      case StatCard.estimates:
        if (!data.helperOn(Helper.learnEstimates)) return null;
        final e = estimateStats(data, s.now, of: widget.category == null ? null : s.inCategory);
        if (e.count == 0) {
          return card([
            Text('Give tasks a length and tick them off. After about $enoughToLearn this shows how far off you usually are.',
                style: _small),
          ]);
        }
        final most = e.byCategory.fold(0.0, (n, r) => max(n, r.$2));
        return card(note: '${_count(e.count, 'task')} in the last 60 days', [
          Text.rich(TextSpan(children: [
            TextSpan(
                text: '${e.ratio!.toStringAsFixed(1)} times',
                style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w600)),
            const TextSpan(text: ' as long as you guess'),
          ])),
          const SizedBox(height: 6),
          if (widget.category == null)
            for (final (id, r, n) in e.byCategory.take(5))
              Tooltip(
                message: _count(n, 'task'),
                child: _barRow(data.category(id)?.name ?? 'No category', 98, r.toStringAsFixed(1), 30, [
                  (max(1, (r * 100).round()), ink.plain),
                  if (most > r) (((most - r) * 100).round() + 1, null),
                ]),
              ),
          if (e.misses.firstOrNull case final m?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Furthest off: ${m.title}, guessed ${describeMinutes(m.est)}, took ${describeMinutes(m.act)}.', style: _small),
            ),
          const SizedBox(height: 4),
          Tooltip(
            message: 'Plan my day and What now stretch your guesses by how far off you usually are',
            child: Row(children: [
              const Expanded(child: Text('Allow for it when planning')),
              Switch(
                value: data.allowForEstimates,
                onChanged: (v) {
                  data.allowForEstimates = v;
                  store.changed(settings: true);
                },
              ),
            ]),
          ),
        ]);

      case StatCard.stages:
        final k = s.kanban(from);
        if (k == null) return null;
        List<Widget> bars(List<StageRow> rows) {
          final most = rows.fold(1, (n, r) => max(n, r.median ?? 0));
          return [
            for (final r in rows)
              if (r.median case final m?)
                Tooltip(
                  message: '${r.stage.name}: ${_count(r.count, 'time')}, ${describeSpan(Duration(minutes: r.average!.round()))} on average',
                  child: _barRow(r.stage.name, 88, describeSpan(Duration(minutes: m)), 62, [
                    (max(1, m), ink.plain),
                    if (most > m) (most - m, null),
                  ]),
                ),
          ];
        }

        final tasks = bars(k.stages);
        String rate(double n) => n.toStringAsFixed(n < 10 ? 1 : 0);
        return card(note: 'Typical time before moving on', [
          if (tasks.isEmpty) Text('Nothing has moved on in this time.', style: _small),
          ...tasks,
          const SizedBox(height: 6),
          Text('${rate(k.movesPerWeek)} moves a week, ${_count(k.backwards, 'task')} moved back.', style: _small),
          if (k.steps case final steps?) ...[
            const SizedBox(height: 10),
            const Text('Steps on the board', style: TextStyle(fontWeight: FontWeight.w600)),
            ...bars(steps),
            const SizedBox(height: 6),
            Text('${rate(k.stepMovesPerWeek)} step moves a week.', style: _small),
          ],
        ]);

      case StatCard.waiting:
        final rows = s.kanban(from)?.longest ?? const [];
        if (rows.isEmpty) return null;
        return card(note: 'Open tasks on the board', [
          for (final (t, stage, d) in rows) _taskRow(t, '${stage.name}, ${describeSpan(d)}'),
        ]);

      case StatCard.focus:
        return _focus(s, from, ink, card);

      case StatCard.repeats:
        final rows = s.repeats(from);
        if (rows.isEmpty) return null;
        return card([
          _table(['Task', 'Done', 'Missed', 'Kept up'], const [5, 2, 2, 2], [
            for (final r in _some(c, rows))
              (
                [r.name ?? '', '${r.done}', '${r.missed}', '${(r.share * 100).round()}%'],
                r.skipped == 0 ? null : '${r.name}: also skipped ${_count(r.skipped, 'time')}'
              ),
          ]),
          ..._more(c, rows.length),
        ]);

      case StatCard.sources:
        final rows = s.bySource(from);
        if (rows.isEmpty) return null;
        return card([
          _table(['Source', 'Added', 'Now done'], const [5, 2, 3], [
            for (final r in _some(c, rows))
              (
                [TaskSource.label(r.source), '${r.added}', r.share == null ? '–' : '${(r.share! * 100).round()}%'],
                '${TaskSource.label(r.source)}: ${r.done} ticked off in this time'
              ),
          ]),
          ..._more(c, rows.length),
        ]);

      case StatCard.oldest:
        final rows = s.oldest(6);
        if (rows.isEmpty) return null;
        return card(note: 'Since they were added', [
          for (final t in rows) _taskRow(t, describeSpan(s.now.difference(t.createdAt))),
        ]);

      case StatCard.modes:
        if (widget.category != null) return null;
        final body = modeStatsBody(context, data, from);
        return body.isEmpty ? null : card(note: modeStatsNote, body);
    }
  }

  (int, Widget)? _focus(Stats s, DateTime? from, _Ink ink, (int, Widget) Function(List<Widget> body, {String? note}) card) {
    final tasks = [for (final t in data.allTasks) if (s.inCategory(t.categoryId)) t];
    final byDay = focusByDay(tasks);
    if (byDay.isEmpty) return null;
    final fromKey = from == null ? '' : dayKey(from);
    final spent = [
      for (final t in tasks)
        (t, t.focus.entries.where((e) => e.key.compareTo(fromKey) >= 0).fold(0, (n, e) => n + e.value)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final total = spent.fold(0, (n, e) => n + e.$2);
    return card(note: 'Minutes a day, last 14 days', [
      _columns([
        for (var i = 13; i >= 0; i--)
          if (DateTime(s.today.year, s.today.month, s.today.day - i) case final d)
            (_day.format(d), byDay[dayKey(d)] ?? 0, '${DateFormat('EEE d MMM').format(d)}: ${focusText(byDay[dayKey(d)] ?? 0)}'),
      ], ink.open),
      const SizedBox(height: 8),
      Text('${focusText(total)} ${from == null ? 'in all' : 'in this time'}${total == 0 ? '.' : ', most on:'}', style: _small),
      for (final (t, m) in spent.take(3))
        if (m > 0) _taskRow(t, focusText(m)),
    ]);
  }

  /// Done and open for each category, with its id.
  List<(String, String, int, int)> _categories(Stats s, DateTime? from) {
    final ids = [for (final c in data.categories) c.id, ''];
    return [for (final (i, (name, done, open)) in s.byCategory(from).indexed) (ids[i], name, done, open)];
  }

  static String _count(int n, String one) => '$n $one${n == 1 ? '' : 's'}';

  // --- What the cards are made of ---

  static const _few = 6;

  List<T> _some<T>(StatCard c, List<T> rows) => _whole.contains(c) ? rows : rows.take(_few).toList();

  List<Widget> _more(StatCard c, int all) => [
        if (all > _few)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: TextButton(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
              onPressed: () => setState(() => _whole.contains(c) ? _whole.remove(c) : _whole.add(c)),
              child: Text(_whole.contains(c) ? 'Show fewer' : 'Show all $all'),
            ),
          ),
      ];

  Widget _legend(List<(Color, String)> of) => Wrap(spacing: 16, children: [
        for (final (color, text) in of)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 11, height: 11, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 6),
            Text(text, style: const TextStyle(fontSize: 12.5)),
          ]),
      ]);

  /// A name, a bar in parts (each with its share of the width; no colour = empty) and a value.
  Widget _barRow(String name, double nameWidth, String value, double valueWidth, List<(int, Color?)> parts) {
    final last = parts.lastIndexWhere((p) => p.$2 != null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: nameWidth, child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 13,
            child: Row(children: [
              for (final (i, (share, color)) in parts.indexed)
                Expanded(
                  flex: share,
                  child: color == null
                      ? const SizedBox()
                      : Container(
                          margin: EdgeInsets.only(right: i < last ? 2 : 0),
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: i == last ? const BorderRadius.horizontal(right: Radius.circular(4)) : null,
                          ),
                        ),
                ),
            ]),
          ),
        ),
        SizedBox(width: valueWidth, child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontSize: 13))),
      ]),
    );
  }

  /// The line under a chart and, under it, about six of the [labels].
  Widget _under(List<String> labels) {
    final step = max(1, (labels.length / 6).ceil());
    return Container(
      padding: const EdgeInsets.only(top: 3),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))),
      child: Row(children: [
        for (var i = 0; i < labels.length; i += step)
          Expanded(
            flex: min(step, labels.length - i),
            // The last one may have too little room.
            child: Text(labels.length - i < step * 0.7 ? '' : labels[i], maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: _small.copyWith(fontSize: 11.5)),
          ),
      ]),
    );
  }

  static String _name(Bucket b, {bool long = false}) => switch (b.unit) {
        BucketUnit.day => (long ? DateFormat('EEE d MMM') : _day).format(b.start),
        BucketUnit.week => '${long ? 'Week of ' : ''}${_day.format(b.start)}',
        BucketUnit.month => DateFormat(long ? 'MMMM yyyy' : 'MMM yy').format(b.start),
      };

  static const _high = 118.0;

  Widget _pairs(List<Bucket> buckets, _Ink ink) {
    final most = buckets.fold(1, (n, b) => max(n, max(b.added, b.done)));
    Widget bar(int n, Color color) => Flexible(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 10),
            height: n / most * (_high - 4),
            decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.vertical(top: Radius.circular(3))),
          ),
        );
    return Column(children: [
      SizedBox(
        height: _high,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final b in buckets)
            Expanded(
              child: Tooltip(
                message: '${_name(b, long: true)}: ${b.added} added, ${b.done} done',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    bar(b.added, ink.added),
                    const SizedBox(width: 2),
                    bar(b.done, ink.done),
                  ]),
                ),
              ),
            ),
        ]),
      ),
      _under([for (final b in buckets) _name(b)]),
    ]);
  }

  /// The open tasks as a line, with the first and last number under it.
  Widget _line(List<Bucket> buckets, _Ink ink) {
    final scheme = Theme.of(context).colorScheme;
    Widget end(String label, int n) => Text.rich(TextSpan(
        style: const TextStyle(fontSize: 12.5),
        children: [TextSpan(text: '$label: '), TextSpan(text: '$n', style: const TextStyle(fontWeight: FontWeight.w600))]));
    return Column(children: [
      SizedBox(
        height: 140,
        child: Stack(children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _LinePainter([for (final b in buckets) b.open], ink.open, scheme.outlineVariant, scheme.surfaceContainerLowest),
            ),
          ),
          // What the mouse is over.
          Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final b in buckets)
              Expanded(child: Tooltip(message: '${_name(b, long: true)}: ${b.open} open', child: const SizedBox.expand())),
          ]),
        ]),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: end(_name(buckets.first), buckets.first.open)),
        end('Today', buckets.last.open),
      ]),
    ]);
  }

  /// Bars with their number on top: (label, number, what the mouse shows).
  Widget _columns(List<(String, int, String)> of, Color color, {bool lastStrong = false}) {
    final most = of.fold(1, (n, x) => max(n, x.$2));
    return Column(children: [
      SizedBox(
        height: 114,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, (_, n, tip)) in of.indexed)
            Expanded(
              child: Tooltip(
                message: tip,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (n > 0) FittedBox(fit: BoxFit.scaleDown, child: Text('$n', style: const TextStyle(fontSize: 11.5))),
                    Container(
                      constraints: const BoxConstraints(maxWidth: 24),
                      height: n / most * 94,
                      decoration: BoxDecoration(
                        color: lastStrong && i < of.length - 1 ? color.withValues(alpha: 0.55) : color,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      ),
      _under([for (final (label, _, _) in of) label]),
    ]);
  }

  Widget _table(List<String> head, List<int> widths, List<(List<String>, String?)> rows) {
    final scheme = Theme.of(context).colorScheme;
    Widget line(List<String> cells, TextStyle style, Color? under) => Container(
          padding: const EdgeInsets.symmetric(vertical: 5),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: under ?? Colors.transparent))),
          child: Row(children: [
            for (final (i, x) in cells.indexed)
              Expanded(
                flex: widths[i],
                child: Text(x, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: i == 0 ? null : TextAlign.right, style: style),
              ),
          ]),
        );
    return Column(children: [
      line(head, _small.copyWith(fontWeight: FontWeight.w600), scheme.outlineVariant),
      for (final (i, (cells, tip)) in rows.indexed)
        if (line(cells, const TextStyle(fontSize: 13), i == rows.length - 1 ? null : scheme.surfaceContainerHigh) case final row)
          tip == null ? row : Tooltip(message: tip, child: row),
    ]);
  }

  /// A task with a value beside it; a click opens the task.
  Widget _taskRow(Task t, String value) => InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => widget.onOpen(t),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(child: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
            const SizedBox(width: 10),
            Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}

/// Boxes beside each other, each so many parts wide, all as high as the highest.
class _Even extends StatelessWidget {
  const _Even(this.boxes);

  final List<(int, Widget)> boxes;
  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final parts = boxes.fold(0, (n, b) => n + b.$1);
        final one = (box.maxWidth - _gap * (parts - 1)) / parts;
        return IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, (span, child)) in boxes.indexed) ...[
              if (i > 0) const SizedBox(width: _gap),
              SizedBox(width: one * span + _gap * (span - 1), child: child),
            ],
          ]),
        );
      });
}

class _Box extends StatelessWidget {
  const _Box({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 14)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.values, this.color, this.base, this.ground);

  final List<int> values;
  final Color color, base, ground;

  @override
  void paint(Canvas canvas, Size size) {
    final low = max(0, values.reduce(min) - 2), high = values.reduce(max) + 2;
    // Each point in the middle of its part of the width, where its words are.
    final step = size.width / values.length;
    Offset at(int i) => Offset(step * (i + 0.5), size.height * (1 - (values[i] - low) / (high - low)));
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), Paint()..color = base);
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas
      ..drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..strokeJoin = StrokeJoin.round)
      ..drawCircle(at(values.length - 1), 6.5, Paint()..color = ground)
      ..drawCircle(at(values.length - 1), 4.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.values.toString() != values.toString() || old.color != color;
}
