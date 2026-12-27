import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../auto_plan.dart';
import '../day_plan.dart';
import '../gantt.dart' show addDays;
import '../holidays.dart';
import '../models.dart';
import '../store.dart';
import '../week_plan.dart';
import '../widgets/head_button.dart';
import '../widgets/mouse_drag.dart';
import '../widgets/plan_actions.dart';
import '../widgets/plan_time_sheet.dart';
import '../widgets/task_colors.dart';
import '../widgets/task_menu.dart';
import '../work_meetings.dart' show workCalendarId;
import 'focus_page.dart' show startFocusOn;
import 'task_page.dart';
import 'work_import_page.dart' show workBlue, workMeetingSheet;

/// Item 130: the week planner, on a computer. Seven days side by side with the hours down the left,
/// and beside them the tasks that still need a time, to drag onto a day. Planned times move by
/// dragging and get longer by dragging their bottom edge.
class WeekPlanPage extends StatefulWidget {
  const WeekPlanPage({super.key, required this.store, required this.onDay, this.onUndoable, this.autoPlan = false});

  final AppStore store;

  /// Opens a day on the Day plan.
  final void Function(DateTime day) onDay;

  /// Told of each change that can be undone, for Ctrl Z.
  final void Function(String said, VoidCallback undo)? onUndoable;

  /// Run Plan my week on opening.
  final bool autoPlan;

  @override
  State<WeekPlanPage> createState() => _WeekPlanPageState();
}

class _WeekPlanPageState extends State<WeekPlanPage> {
  static const _axis = 48.0;
  static const _headHeight = 54.0;
  static const _ink = Color(0xDD000000);
  static const _inkSoft = Color(0xAA000000);

  AppStore get store => widget.store;
  AppData get data => store.data;
  DayPlanSettings get s => data.dayPlan;
  late final _plan = PlanActions(store, () => context, onUndoable: widget.onUndoable);

  late DateTime _monday = mondayOf(DateTime.now());

  /// The category the "To plan" list shows ('' = none), or null for all of them.
  String? _category;
  final _find = TextEditingController();

  /// The tasks whose steps are open in the list.
  final _openSteps = <String>{};

  final _down = ScrollController();
  final _across = ScrollController();
  final _grid = GlobalKey();
  final _window = GlobalKey();

  /// Where what is being dragged would go: the day (0 to 6) and the time there.
  final _hint = ValueNotifier<(int, WeekDrop)?>(null);

  /// The planned time being stretched, and its length now.
  final _stretch = ValueNotifier<(TimeSlot, double)?>(null);

  /// Where the thing being dragged was taken hold of.
  Offset _held = Offset.zero;

  /// Moves the red line for the time now along.
  late final Timer _clock;

  // As drawn last, for working out where something is dropped.
  List<DateTime> _days = const [];
  List<DayLayout> _layouts = const [];
  double _dayWidth = 100, _hour = 60;
  int _from = 0;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    if (widget.autoPlan) WidgetsBinding.instance.addPostFrameCallback((_) => _planWeek(0));
  }

  @override
  void dispose() {
    // Suggestions neither kept nor cancelled go when the page does, once other screens can rebuild.
    final s = store;
    if (_proposal case final left?) Future(() => s.takePlanned(left));
    _clock.cancel();
    _find.dispose();
    _down.dispose();
    _across.dispose();
    _hint.dispose();
    _stretch.dispose();
    super.dispose();
  }

  // --- Plan my week ---

  /// The times Plan my week just added, until kept or taken back.
  List<(Task, TimeSlot)>? _proposal;
  DateTime? _proposalMonday;
  int _attempt = 0;
  List<Pick> _tooLong = const [];

  void _dropProposal() {
    if (_proposal case final p?) store.takePlanned(p);
    _proposal = null;
  }

  void _planWeek(int attempt, {bool? daysOff}) {
    _dropProposal();
    final now = DateTime.now();
    final monday = attempt == 0 ? _monday : _proposalMonday ?? _monday;
    if (daysOff != null && daysOff != data.planDaysOff) {
      data.planDaysOff = daysOff;
      store.changed(settings: true);
    }
    final days = daysToPlan(monday, daysOff: data.planDaysOff, now: now);
    if (days.isEmpty) return _say('Only days off are left in this week.', 'Plan them', () => _planWeek(0, daysOff: true));
    final added = <(Task, TimeSlot)>[];
    final long = <String, Pick>{};
    String key(Task t, String? step) => '${t.id}/${step ?? ''}';
    for (final d in days) {
      final tooLong = <Pick>[];
      // Each day is planned with the ones before it in place, so nothing is planned twice.
      added.addAll(store.planPicks(planDay(data, d, now: now, attempt: attempt, tooLong: tooLong)));
      for (final p in tooLong) {
        long[key(p.task, p.step?.id)] = p;
      }
    }
    final planned = {for (final (t, sl) in added) key(t, sl.stepId)};
    if (added.isEmpty) {
      setState(() {});
      return _say(weekTray(data, monday, now: now).isEmpty ? 'Every task has a time already.' : 'There is no room left for what is still to plan.');
    }
    setState(() {
      _proposal = added;
      _proposalMonday = monday;
      _attempt = attempt;
      _tooLong = [for (final MapEntry(:key, :value) in long.entries) if (!planned.contains(key)) value];
    });
  }

  void _say(String text, [String? action, VoidCallback? run]) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text), action: action == null ? null : SnackBarAction(label: action, onPressed: run!)));

  void _keep() {
    final kept = _proposal!;
    setState(() => _proposal = null);
    _plan.changed('Kept ${kept.length} planned time${kept.length == 1 ? '' : 's'}', () => store.takePlanned(kept));
  }

  void _clear() {
    setState(_dropProposal);
    final gone = clearableIn(data, _monday);
    if (gone.isEmpty) return;
    store.takePlanned(gone);
    _plan.changed('Took ${gone.length} planned time${gone.length == 1 ? '' : 's'} off the week', () => store.putBackPlanned(gone));
  }

  // --- Dragging ---

  Offset _anchor(Draggable<Object> d, BuildContext c, Offset at) {
    _held = (c.findRenderObject()! as RenderBox).globalToLocal(at);
    return Offset.zero;
  }

  /// What [what] would do when let go at [at] (its pointer), or null where it can't go.
  (int, WeekDrop)? _spot(Object what, Offset at) {
    final box = _grid.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || _layouts.length < 7) return null;
    final p = box.globalToLocal(at);
    final i = ((p.dx - _axis) / _dayWidth).floor();
    if (i < 0 || i > 6 || _days[i].isBefore(DateUtils.dateOnly(DateTime.now()))) return null;
    final start = _timeOn(i, _from + (p.dy - _held.dy) / _hour * 60);
    final l = _layouts[i];
    return (
      i,
      switch (what) {
        PlanBlock b => weekDrop(data, l, start, b.slot.minutes, moving: b.slot, shared: b.shared),
        WeekItem w => weekDrop(data, l, start, w.minutes, moving: w.missed),
        _ => WeekDrop(start, s.length),
      }
    );
  }

  /// Near an edge of the window, the hours scroll along.
  void _follow(Offset at) {
    final box = _window.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final p = box.globalToLocal(at);
    void nudge(ScrollController c, double at, double size) {
      if (!c.hasClients || c.position.maxScrollExtent == 0) return;
      final by = at < 36 ? -14.0 : at > size - 36 ? 14.0 : 0.0;
      if (by != 0) c.jumpTo((c.offset + by).clamp(0, c.position.maxScrollExtent));
    }

    nudge(_down, p.dy, box.size.height);
    nudge(_across, p.dx, box.size.width);
  }

  void _drop(Object what, Offset at) {
    final spot = _spot(what, at);
    _hint.value = null;
    if (spot == null) return;
    final drop = spot.$2;
    if (what is PlanBlock) {
      _plan.moveTo(what, drop.start);
      return;
    }
    if (what is! WeekItem) return;
    final when = DateFormat('EEE d MMM, HH:mm').format(drop.start);
    if (what.missed case final slot?) {
      final was = slot.start;
      store.updateSlot(what.task, slot, start: drop.start);
      return _plan.changed('Moved "${what.title}" to $when', () => store.updateSlot(what.task, slot, start: was));
    }
    final slot = store.planTime(what.task, drop.start, drop.minutes, step: what.step, part: drop.of != null);
    _plan.changed(
      'Planned "${what.title}" for $when'
      '${drop.of == null ? '' : '. ${describeLength(drop.of! - drop.minutes)} of it is still to plan'}',
      () => store.removeSlot(what.task, slot),
    );
  }

  /// [child] as it looks while it is dragged: lifted and a little tilted, with the time it would get
  /// above it.
  Widget _lifted(double width, double? height, Widget child) => Builder(
        builder: (_) => Transform.translate(
          offset: -_held,
          child: Stack(clipBehavior: Clip.none, children: [
            Transform.rotate(
              angle: -0.03,
              child: Material(
                elevation: 10,
                borderRadius: BorderRadius.circular(6),
                color: Colors.transparent,
                child: SizedBox(width: width, height: height, child: child),
              ),
            ),
            Positioned(left: 0, top: -34, child: ValueListenableBuilder(valueListenable: _hint, builder: (context, at, _) => _spotText(context, at?.$2))),
          ]),
        ),
      );

  /// "Thu, 09:45 to 11:45. 2 h of 5 h fits here".
  Widget _spotText(BuildContext context, WeekDrop? d) {
    if (d == null) return const SizedBox();
    final scheme = Theme.of(context).colorScheme;
    final hm = DateFormat('HH:mm');
    final what = d.into != null
        ? 'Runs into ${d.into}'
        : d.of != null
            ? '${describeLength(d.minutes)} of ${describeLength(d.of!)} fits here'
            : null;
    return Material(
      color: d.into == null ? scheme.primary : scheme.error,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 380),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Text(['${DateFormat('EEE').format(d.start)}, ${hm.format(d.start)} to ${hm.format(d.end)}', ?what].join('. '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 12, height: 1.3, fontWeight: FontWeight.w600, color: d.into == null ? scheme.onPrimary : scheme.onError)),
      ),
    );
  }

  // --- The page ---

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final now = DateTime.now();
          _days = [for (var i = 0; i < 7; i++) addDays(_monday, i)];
          _layouts = [for (final d in _days) layoutDay(data, d)];
          final load = [for (final d in _days) dayLoad(data, d)];
          final scheme = Theme.of(context).colorScheme;
          return LayoutBuilder(
            builder: (context, box) => Scaffold(
              appBar: _bar(context, box.maxWidth, load, now),
              body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: box.maxWidth < 1000 ? 190 : 224, child: _tray(context, now)),
                VerticalDivider(width: 1, color: scheme.outlineVariant.withValues(alpha: 0.7)),
                Expanded(child: _week(context, load, now)),
              ]),
              bottomNavigationBar: _proposal == null ? null : _proposalBar(context),
            ),
          );
        },
      );

  PreferredSizeWidget _bar(BuildContext context, double width, List<double> load, DateTime now) {
    final scheme = Theme.of(context).colorScheme;
    final filled = _layouts.fold(0, (a, l) => a + l.filledMinutes);
    final here = mondayOf(now) == _monday;
    final over = _days.last.isBefore(DateUtils.dateOnly(now));
    final compact = width < 900;
    return AppBar(
      titleSpacing: 6,
      title: Row(children: [
        IconButton(tooltip: 'Week before', icon: const Icon(Icons.chevron_left), onPressed: () => _go(-1)),
        Flexible(flex: 3, child: Text(weekTitle(_monday, now: now, short: compact), maxLines: 1, overflow: TextOverflow.ellipsis)),
        IconButton(tooltip: 'Week after', icon: const Icon(Icons.chevron_right), onPressed: () => _go(1)),
        if (!here)
          HeadButton(icon: Icons.today_outlined, label: 'This week', compact: compact, onPressed: (_) => _go(0)),
        const SizedBox(width: 6),
        Flexible(
          flex: 2,
          child: Text(
            [
              filled == 0 ? 'Nothing planned yet.' : '${describeLength(filled)} filled.',
              ?fullDays(_days, load),
            ].join(' '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ),
      ]),
      actions: [
        if (clearableIn(data, _monday, now: now).isNotEmpty)
          HeadButton(
              icon: Icons.event_busy_outlined,
              label: 'Clear the plan',
              tooltip: 'Take the planned times still to come off this week',
              compact: compact,
              onPressed: (_) => _clear()),
        if (data.helperOn(Helper.planMyDay))
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              icon: const Icon(Icons.auto_awesome, size: 18),
              label: const Text('Plan my week'),
              onPressed: over || _proposal != null ? null : () => _planWeek(0),
            ),
          ),
      ],
    );
  }

  void _go(int weeks) => setState(() => _monday = weeks == 0 ? mondayOf(DateTime.now()) : addDays(_monday, 7 * weeks));

  Widget _proposalBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = _proposal!;
    final days = {for (final (_, sl) in p) DateUtils.dateOnly(sl.start)}.length;
    final left = leftOver(data, p);
    final small = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    String more(int n) => n == 0 ? '' : ' and $n more';
    return Material(
      elevation: 6,
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(
                  '${p.length} planned over $days day${days == 1 ? '' : 's'}, ${describeLength(p.fold(0, (a, x) => a + x.$2.minutes))}'
                  '${_proposalMonday == _monday ? '' : ', for ${weekTitle(_proposalMonday!)}'}',
                  style: Theme.of(context).textTheme.titleMedium),
              Text('The new ones have a teal edge until you keep them. You can move them first.', style: small),
              if (left.isNotEmpty)
                Text('"${left.first.$1}" doesn\'t all fit: ${describeLength(left.first.$2)} is left for after this week${more(left.length - 1)}.',
                    style: small),
              if (_tooLong.isNotEmpty)
                Text(
                    '"${_tooLong.first.title}" (${describeLength(_tooLong.first.minutes)})${more(_tooLong.length - 1)} '
                    '${_tooLong.length == 1 ? 'is' : 'are'} longer than any free stretch, so not planned.',
                    style: small),
            ]),
          ),
          const SizedBox(width: 12),
          FilterChip(
            label: const Text('Days off too'),
            tooltip: 'Also plan Saturday, Sunday and public holidays',
            selected: data.planDaysOff,
            onSelected: (v) => _planWeek(max(1, _attempt), daysOff: v),
          ),
          const SizedBox(width: 8),
          TextButton(onPressed: () => setState(_dropProposal), child: const Text('Cancel')),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: () => _planWeek(_attempt + 1), child: const Text('Try again')),
          const SizedBox(width: 8),
          FilledButton(onPressed: _keep, child: const Text('Keep')),
        ]),
      ),
    );
  }

  // --- To plan ---

  Widget _tray(BuildContext context, DateTime now) {
    final scheme = Theme.of(context).colorScheme;
    final all = weekTray(data, _monday, now: now);
    String of(Task t) => data.category(t.categoryId)?.id ?? '';
    final here = {for (final i in all) of(i.task)};
    final chosen = here.contains(_category) ? _category : null;
    final words = _find.text.trim().toLowerCase();
    final shown = [
      for (final i in all)
        if ((chosen == null || of(i.task) == chosen) &&
            (words.isEmpty || i.title.toLowerCase().contains(words) || i.task.steps.any((x) => !x.done && x.title.toLowerCase().contains(words))))
          i,
    ];
    final hidden = [
      for (final c in data.categories)
        if (dayPlanMode == null && dayPlanHidden(data).contains(c.id)) c,
    ];
    Widget chip(String label, String? id) => ChoiceChip(
          label: Text(label),
          selected: chosen == id,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          labelStyle: const TextStyle(fontSize: 12.5),
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          onSelected: (_) => setState(() => _category = id),
        );
    final lines = <Widget>[
      for (final i in shown) ...[
        _card(i),
        if (_openSteps.contains(i.task.id) || words.isNotEmpty && !i.title.toLowerCase().contains(words))
          for (final st in weekTraySteps(data, i.task, now: now)) Padding(padding: const EdgeInsets.only(left: 14), child: _card(st)),
      ],
    ];
    return DragTarget<Object>(
      onWillAcceptWithDetails: (d) => d.data is PlanBlock,
      onAcceptWithDetails: (d) => _plan.remove(d.data as PlanBlock),
      builder: (context, over, _) => Container(
        color: over.isEmpty ? null : scheme.primaryContainer,
        padding: const EdgeInsets.fromLTRB(12, 10, 0, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(right: 12, bottom: 8),
            child: Row(children: [
              const Text('To plan', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(over.isNotEmpty ? 'Drop to take its time off' : '${shown.length} task${shown.length == 1 ? '' : 's'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
              ),
            ]),
          ),
          if (all.length > 12 || words.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 8),
              child: SizedBox(
                height: 34,
                child: TextField(
                  controller: _find,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Find a task',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: words.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear', icon: const Icon(Icons.close, size: 16), onPressed: () => setState(_find.clear)),
                    contentPadding: EdgeInsets.zero,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: scheme.outlineVariant)),
                    enabledBorder:
                        OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: scheme.outlineVariant)),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
          if (here.length > 1)
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 104),
                child: SingleChildScrollView(
                  child: Wrap(spacing: 6, runSpacing: 6, children: [
                    chip('All', null),
                    for (final c in data.categories)
                      if (here.contains(c.id)) chip(c.name, c.id),
                    if (here.contains('')) chip('No category', ''),
                  ]),
                ),
              ),
            ),
          Expanded(
            child: lines.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(0, 12, 12, 0),
                    child: Text(words.isEmpty ? 'Every open task has a time.' : 'No task to plan with those words.',
                        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(right: 12, bottom: 12),
                    itemCount: lines.length,
                    itemBuilder: (_, i) => lines[i],
                  ),
          ),
          if (hidden.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${hidden.map((c) => c.name).join(', ')}: hidden on the Day plan',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                TextButton(
                  onPressed: () {
                    for (final c in hidden) {
                      toggleDayPlanCategory(data, c.id);
                    }
                    store.dayPlanChanged();
                  },
                  child: const Text('Show'),
                ),
              ]),
            ),
        ]),
      ),
    );
  }

  Color _colour(Task t) => ageColor(t, data.hoursToRed, byDue: data.colourByDue);

  /// A task (or step) in the list: its name, when it is due and how long it takes.
  Widget _card(WeekItem i) {
    final steps = i.step == null ? i.task.steps.where((x) => !x.done).length : 0;
    Widget face({bool lifted = false}) => Container(
          decoration: BoxDecoration(color: _colour(i.task), borderRadius: BorderRadius.circular(6)),
          padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: _ink, fontSize: 12, height: 1.3),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(i.title,
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              Row(children: [
                Expanded(
                  child: Text(i.why, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: i.late ? FontWeight.w600 : null)),
                ),
                if (steps > 0 && !lifted) ...[
                  const SizedBox(width: 6),
                  Flexible(child: Tooltip(
                    message: _openSteps.contains(i.task.id) ? 'Hide its steps' : 'Show its steps, to plan them one by one',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () => setState(() => _openSteps.contains(i.task.id) ? _openSteps.remove(i.task.id) : _openSteps.add(i.task.id)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Flexible(child: Text('$steps step${steps == 1 ? '' : 's'}', maxLines: 1, softWrap: false)),
                        Icon(_openSteps.contains(i.task.id) ? Icons.expand_less : Icons.expand_more, size: 15, color: _inkSoft),
                        const SizedBox(width: 4),
                      ]),
                    ),
                  )),
                ],
                Text('${describeLength(i.minutes)}${i.more ? ' more' : ''}'),
              ]),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: TaskMenuArea(
        task: i.task,
        child: LayoutBuilder(
          builder: (context, box) => SlipDraggable<Object>(
            data: i,
            maxSimultaneousDrags: 1,
            dragAnchorStrategy: _anchor,
            feedback: _lifted(box.maxWidth, null, face(lifted: true)),
            childWhenDragging: Opacity(opacity: 0.35, child: face()),
            onDragEnd: (_) => _hint.value = null,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: GestureDetector(onTap: () => _open(i.task), child: face()),
            ),
          ),
        ),
      ),
    );
  }

  void _open(Task t) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TaskPage(store: store, task: t)));

  // --- The days ---

  /// The hours drawn: Settings' day, stretched to fit anything outside it.
  (int, int) _hours() {
    var a = s.dayStart ~/ 60 * 60, b = (s.dayEnd + 59) ~/ 60 * 60;
    for (final l in _layouts) {
      for (final x in <Placed>[...l.blocks, ...l.events]) {
        final from = x.start.hour * 60 + x.start.minute;
        a = min(a, from ~/ 60 * 60);
        b = max(b, min(24 * 60, (from + x.end.difference(x.start).inMinutes + 59) ~/ 60 * 60));
      }
    }
    return (a, b);
  }

  Widget _week(BuildContext context, List<double> load, DateTime now) {
    final scheme = Theme.of(context).colorScheme;
    final line = scheme.outlineVariant.withValues(alpha: 0.7);
    final (from, to) = _hours();
    _from = from;
    final notes = [
      for (final (i, d) in _days.indexed) [?Holidays.nameOf(d), for (final e in _layouts[i].allDay) e.title],
    ];
    final days = LayoutBuilder(builder: (context, box) {
      _dayWidth = max(112, (box.maxWidth - _axis) / 7);
      return Scrollbar(
        controller: _across,
        thumbVisibility: _axis + 7 * _dayWidth > box.maxWidth + 1,
        child: SingleChildScrollView(
          controller: _across,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: _axis + 7 * _dayWidth,
            child: Column(children: [
              SizedBox(
                height: _headHeight,
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const SizedBox(width: _axis),
                  for (final (i, d) in _days.indexed) SizedBox(width: _dayWidth, child: _head(context, d, _layouts[i], load[i], line, now)),
                ]),
              ),
              // Public holidays and what lasts all day.
              if (notes.any((n) => n.isNotEmpty))
                SizedBox(
                  height: 24,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const SizedBox(width: _axis),
                    for (final n in notes)
                      Container(
                        width: _dayWidth,
                        padding: const EdgeInsets.fromLTRB(9, 0, 4, 0),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(border: Border(left: BorderSide(color: line))),
                        child: n.isEmpty
                            ? null
                            : Tooltip(
                                message: n.join('\n'),
                                child: Text(n.length == 1 ? n.first : '${n.first} +${n.length - 1}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                              ),
                      ),
                  ]),
                ),
              Divider(height: 1, color: scheme.outlineVariant),
              Expanded(
                key: _window,
                child: LayoutBuilder(builder: (context, room) {
                  _hour = max(52, room.maxHeight / ((to - from) / 60));
                  return SingleChildScrollView(controller: _down, child: _hoursGrid(context, to, line, now));
                }),
              ),
            ]),
          ),
        ),
      );
    });
    return Column(children: [
      Expanded(child: days),
      Container(
        width: double.infinity,
        decoration: BoxDecoration(border: Border(top: BorderSide(color: line))),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 9),
        child: Text(
            'Drag a task onto a day. Drag its bottom edge to make it longer. '
            '${data.planSplit ? 'A long task takes the free time where you drop it, and the rest stays to plan. ' : ''}'
            'Right-click for more.',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
      ),
    ]);
  }

  Widget _head(BuildContext context, DateTime d, DayLayout l, double load, Color line, DateTime now) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final today = DateUtils.isSameDay(d, now);
    final filled = l.filledMinutes;
    return Tooltip(
      message: 'Open ${DateFormat('EEEE').format(d)} on the Day plan',
      waitDuration: const Duration(milliseconds: 700),
      child: Material(
        color: today ? scheme.secondaryContainer : Colors.transparent,
        child: InkWell(
          onTap: () => widget.onDay(d),
          child: Container(
            decoration: BoxDecoration(border: Border(left: BorderSide(color: line))),
            padding: const EdgeInsets.fromLTRB(9, 7, 9, 9),
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text('${d.day}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                const SizedBox(width: 6),
                Expanded(flex: 2, child: Text(DateFormat('EEE').format(d), maxLines: 1, style: const TextStyle(fontSize: 13))),
                if (filled > 0)
                  Expanded(
                    flex: 3,
                    child: Text(describeLength(filled),
                        maxLines: 1,
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 12, color: today ? scheme.onSecondaryContainer : scheme.onSurfaceVariant)),
                  ),
              ]),
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  minHeight: 5,
                  value: load.clamp(0, 1),
                  backgroundColor: scheme.outlineVariant.withValues(alpha: 0.5),
                  // Amber from nearly full, as the text at the top says.
                  color: load > 0.9 ? (dark ? const Color(0xFFE0A13C) : const Color(0xFF9A5B00)) : scheme.primary,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  double _top(DateTime at) => (at.hour * 60 + at.minute - _from) / 60 * _hour;

  /// [minutes] after midnight on day [i], by the clock (also on a day the clocks change).
  DateTime _timeOn(int i, num minutes) {
    final m = min(24 * 60 - s.snap, max(0, (minutes / s.snap).round() * s.snap));
    return _days[i].copyWith(hour: m ~/ 60, minute: m % 60);
  }

  Widget _hoursGrid(BuildContext context, int to, Color line, DateTime now) {
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant);
    final height = (to - _from) / 60 * _hour;
    final today = _days.indexWhere((d) => DateUtils.isSameDay(d, now));
    return DragTarget<Object>(
      onWillAcceptWithDetails: (d) => d.data is PlanBlock || d.data is WeekItem,
      onMove: (d) {
        _follow(d.offset);
        _hint.value = _spot(d.data, d.offset);
      },
      onLeave: (_) => _hint.value = null,
      onAcceptWithDetails: (d) => _drop(d.data, d.offset),
      builder: (context, _, _) => SizedBox(
        key: _grid,
        height: height,
        child: Stack(clipBehavior: Clip.hardEdge, children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                final i = ((d.localPosition.dx - _axis) / _dayWidth).floor();
                if (i < 0 || i > 6) return;
                // The start of the bit clicked in.
                _plan.addAt(_timeOn(i, _from + d.localPosition.dy / _hour * 60 - s.snap / 2));
              },
              child: CustomPaint(
                painter: _GridPainter(
                  axis: _axis,
                  dayWidth: _dayWidth,
                  hour: _hour,
                  from: _from,
                  to: to,
                  workStart: s.workStart,
                  workEnd: s.workEnd,
                  off: [for (final d in _days) dayOff(d)],
                  line: line,
                  shade: scheme.onSurface.withValues(alpha: 0.03),
                ),
              ),
            ),
          ),
          for (var h = _from ~/ 60 + 1; h * 60 < to; h++)
            Positioned(
              left: 0,
              width: _axis - 6,
              top: (h * 60 - _from) / 60 * _hour - 8,
              child: IgnorePointer(child: Text('${h.toString().padLeft(2, '0')}:00', maxLines: 1, softWrap: false, textAlign: TextAlign.right, style: small)),
            ),
          for (final (i, l) in _layouts.indexed) ...[
            // Blocks that leave room go under what is planned inside them.
            for (final b in l.blocks.where((b) => b.shared)) _placed(i, b),
            for (final e in l.events) _event(i, e),
            for (final b in l.blocks.where((b) => !b.shared)) ...[
              _placed(i, b),
              for (final x in b.inside) _placed(i, x, inset: 20),
            ],
          ],
          if (today >= 0)
            Positioned(
              left: _axis + today * _dayWidth,
              width: _dayWidth,
              top: _top(now) - 1,
              child: IgnorePointer(child: Container(height: 2, color: scheme.error)),
            ),
          Positioned.fill(child: IgnorePointer(child: ValueListenableBuilder(valueListenable: _hint, builder: (context, at, _) => _spotHint(context, at)))),
        ]),
      ),
    );
  }

  /// The dashed box where what is dragged would go.
  Widget _spotHint(BuildContext context, (int, WeekDrop)? at) {
    if (at == null) return const SizedBox();
    final scheme = Theme.of(context).colorScheme;
    final (i, d) = at;
    final colour = d.into == null ? scheme.primary : scheme.error;
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(
        left: _axis + i * _dayWidth + 3,
        width: _dayWidth - 6,
        top: _top(d.start),
        height: max(18.0, d.minutes / 60 * _hour),
        child: CustomPaint(painter: _Dashes(colour, colour.withValues(alpha: 0.12))),
      ),
    ]);
  }

  /// Where something sits in its day: beside what it clashes with, and to the right of the edge of
  /// a block that leaves room for it.
  (double, double) _span(int day, Placed p, double inset) {
    final from = 3 + inset + (p.inBand ? 14 : 0);
    final each = (_dayWidth - 3 - from) / p.columns;
    return (_axis + day * _dayWidth + from + p.column * each, each - (p.column < p.columns - 1 ? 2 : 0));
  }

  Widget _event(int day, EventBlock e) {
    final scheme = Theme.of(context).colorScheme;
    final (left, width) = _span(day, e, 0);
    final height = max(16.0, e.minutes / 60 * _hour - 2);
    final work = e.event.calendarId == workCalendarId;
    final base = work ? workBlue : scheme.onSurfaceVariant;
    final ink = Color.lerp(base, scheme.onSurface, 0.4)!;
    final times = '${DateFormat('HH:mm').format(e.start)} to ${DateFormat('HH:mm').format(e.end)}';
    return Positioned(
      left: left,
      width: width,
      top: _top(e.start) + 1,
      height: height,
      child: Tooltip(
        message: [e.event.title, times, if (e.event.location?.isNotEmpty ?? false) e.event.location!].join('\n'),
        waitDuration: const Duration(milliseconds: 600),
        child: GestureDetector(
          onTap: work ? () => workMeetingSheet(context, store, e.event.id) : null,
          child: _Face(
            title: e.event.title,
            times: times,
            height: height,
            ink: ink,
            decoration: BoxDecoration(
              color: Color.alphaBlend(base.withValues(alpha: 0.14), scheme.surface),
              border: Border.all(color: e.clash ? scheme.error : base.withValues(alpha: 0.35), width: e.clash ? 1.5 : 1),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ),
      ),
    );
  }

  Widget _placed(int day, PlanBlock b, {double inset = 0}) => ValueListenableBuilder(
        key: ValueKey(b.slot.id),
        valueListenable: _stretch,
        builder: (context, at, _) {
          final (left, width) = _span(day, b, inset);
          final longer = at != null && identical(at.$1, b.slot) ? _snapped(at.$2) : null;
          final height = max(16.0, (longer ?? b.slot.minutes) / 60 * _hour - 2);
          return Positioned(
            left: left,
            width: width,
            top: _top(b.start) + 1,
            height: height,
            child: _block(context, b, width, height, longer),
          );
        },
      );

  int _snapped(double minutes) => max(s.snap, (minutes / s.snap).round() * s.snap);

  Widget _block(BuildContext context, PlanBlock b, double width, double height, int? longer) {
    final scheme = Theme.of(context).colorScheme;
    if (b.hidden) {
      return DecoratedBox(
        decoration: BoxDecoration(color: scheme.onSurface.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(6)),
        child: height < 22 ? null : Center(child: Text('Hidden', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant))),
      );
    }
    final hm = DateFormat('HH:mm');
    final minutes = longer ?? b.slot.minutes;
    final times = '${hm.format(b.start)} to ${hm.format(b.start.add(Duration(minutes: minutes)))}';
    final colour = _colour(b.task);
    final suggested = _proposal?.any((x) => identical(x.$2, b.slot)) ?? false;
    final edge = b.clash
        ? Border.all(color: const Color(0xFFD32F2F), width: 2)
        : suggested
            ? Border.all(color: Theme.of(context).brightness == Brightness.dark ? scheme.primary : const Color(0xFF0B5D5D), width: 2)
            : null;
    final face = _Face(
      title: b.title,
      times: longer == null ? times : '$times, ${describeLength(minutes)}',
      // A step says what it is a step of.
      under: b.step != null && b.frame == null ? b.task.title : null,
      warn: b.tooEarly ? 'Too early' : null,
      height: height,
      showTimes: longer != null,
      side: b.inside.isNotEmpty,
      struck: b.done,
      ink: b.done ? scheme.onSurfaceVariant : (b.shared || b.inside.isNotEmpty) && scheme.brightness == Brightness.dark ? scheme.onSurface : _ink,
      edge: b.slot.meetingId != null
          ? workBlue
          : b.step != null && !b.done
              ? Color.lerp(colour, Colors.black, 0.35)
              : null,
      decoration: BoxDecoration(
        color: b.done
            ? scheme.surfaceContainerHigh
            : b.shared || b.inside.isNotEmpty
                ? Color.alphaBlend(colour.withValues(alpha: 0.35), scheme.surface)
                : colour,
        border: b.done
            ? Border.all(color: scheme.outlineVariant)
            : b.shared || b.inside.isNotEmpty
                ? Border.all(color: colour, width: 1.5)
                : null,
        borderRadius: BorderRadius.circular(6),
      ),
      front: edge == null ? null : BoxDecoration(border: edge, borderRadius: BorderRadius.circular(6)),
    );
    return _Hover(
      builder: (over) => Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            onSecondaryTapUp: (d) => TaskMenuHost.maybeOf(context)?.openLines(() => _lines(b), d.globalPosition),
            child: SlipDraggable<Object>(
              data: b,
              maxSimultaneousDrags: b.done ? 0 : 1,
              dragAnchorStrategy: _anchor,
              feedback: _lifted(width, height, face),
              childWhenDragging: Opacity(opacity: 0.35, child: face),
              onDragEnd: (_) => _hint.value = null,
              child: Tooltip(
                message: [
                  b.title,
                  if (b.step != null) 'Step of ${b.task.title}',
                  '$times, ${describeLength(minutes)}',
                  if (b.task.dueBy != null) 'Due ${DateFormat('EEE d MMM').format(b.task.dueBy!)}',
                  if (b.tooEarly) 'Starts before what it comes after is done',
                  if (b.shared) 'Leaves room for other tasks',
                ].join('\n'),
                waitDuration: const Duration(milliseconds: 600),
                child: MouseRegion(
                  cursor: b.done ? SystemMouseCursors.click : SystemMouseCursors.grab,
                  child: GestureDetector(onTap: () => _open(b.task), child: face),
                ),
              ),
            ),
          ),
        ),
        // The edge to stretch it by.
        if (!b.done)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: min(9, height / 3),
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeUpDown,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (_) => _stretch.value = (b.slot, b.slot.minutes.toDouble()),
                onVerticalDragUpdate: (d) => _stretch.value = (b.slot, _stretch.value!.$2 + d.delta.dy / _hour * 60),
                onVerticalDragEnd: (_) {
                  final to = _snapped(_stretch.value!.$2);
                  _stretch.value = null;
                  if (to != b.slot.minutes) _plan.stretch(b, to - b.slot.minutes);
                },
                onVerticalDragCancel: () => _stretch.value = null,
                child: over || longer != null
                    ? Center(
                        child: Container(
                            width: 26, height: 3, decoration: BoxDecoration(color: _inkSoft, borderRadius: BorderRadius.circular(2))),
                      )
                    : null,
              ),
            ),
          ),
        if (over && longer == null && height >= 22)
          Positioned(
            right: 2,
            top: height < 30 ? (height - 22) / 2 : 3,
            child: Tooltip(
              message: b.done ? 'Untick' : 'Tick off',
              child: InkResponse(
                radius: 13,
                onTap: () => _plan.toggle(b),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: b.done ? scheme.surfaceContainerHigh : colour, shape: BoxShape.circle),
                  child: Icon(b.done ? Icons.check_circle : Icons.check_circle_outline, size: 22, color: b.done ? scheme.primary : _ink),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  /// The right-click menu of a planned time.
  List<Widget> _lines(PlanBlock b) {
    final day = DateUtils.dateOnly(b.start);
    Widget line(IconData? icon, String label, VoidCallback run, {bool red = false}) =>
        MenuLine(icon: icon, label: label, red: red, onPressed: run);
    return [
      line(Icons.open_in_new, 'Open', () => _open(b.task)),
      line(b.done ? Icons.undo : Icons.check_box_outlined, b.done ? 'Untick' : 'Tick off', () => _plan.toggle(b)),
      if (!b.done) line(Icons.timer_outlined, 'Start focus timer', () => startFocusOn(context, store, b.task, stepId: b.step?.id)),
      menuDivider,
      line(Icons.schedule, 'Change the time', () => showPlanTimeSheet(context, store, b.task, slot: b.slot)),
      line(b.shared ? Icons.check : null, 'Leave room for other tasks', () => store.updateSlot(b.task, b.slot, shared: !b.shared)),
      if (b.step == null && !b.done && b.task.steps.any((x) => !x.done && b.task.slotsOf(x).every((sl) => sl.doneAt != null)))
        line(Icons.low_priority, 'Plan its steps inside this time', () => _plan.stepsInside(b)),
      if (b.step == null && !b.done && b.task.closedAt == null)
        line(Icons.subdirectory_arrow_right, 'Make into a step of…', () => _plan.makeStep(b)),
      if (b.slot.meetingId != null) line(Icons.link_off, 'Unlink from the work meeting', () => store.unlinkMeeting(b.task, b.slot)),
      line(Icons.view_day_outlined, 'Show ${DateFormat('EEEE').format(day)} on the Day plan', () => widget.onDay(day)),
      menuDivider,
      line(Icons.event_busy_outlined, 'Take this time off the plan', () => _plan.remove(b), red: true),
    ];
  }
}

/// The words of a block: its name, then its times when there is room.
class _Face extends StatelessWidget {
  const _Face({
    required this.title,
    required this.times,
    required this.height,
    required this.ink,
    required this.decoration,
    this.front,
    this.under,
    this.warn,
    this.edge,
    this.struck = false,
    this.side = false,
    this.showTimes = false,
  });

  final String title, times;
  final double height;
  final Color ink;
  final BoxDecoration decoration;
  final BoxDecoration? front;
  final String? under, warn;

  /// A stripe down the left: a step, or something linked to a work meeting.
  final Color? edge;
  final bool struck;

  /// Its steps are planned inside it, so its name goes up the left.
  final bool side;

  /// The times rather than the name when there is room for only one of them.
  final bool showTimes;

  static const _line = 15.6;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
        fontSize: 12,
        height: 1.3,
        color: ink,
        fontWeight: FontWeight.w600,
        decoration: struck ? TextDecoration.lineThrough : TextDecoration.none,
        decorationColor: ink);
    final light = style.copyWith(fontSize: 11.5, fontWeight: FontWeight.w400, decoration: TextDecoration.none);
    final lines = max(1, (height - 7) ~/ _line);
    final Widget words;
    if (side) {
      words = Align(
        alignment: Alignment.centerLeft,
        child: RotatedBox(
            quarterTurns: 3,
            child: SizedBox(width: height - 8, child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: style.copyWith(fontSize: 11)))),
      );
    } else if (lines == 1) {
      words = Align(
        alignment: Alignment.centerLeft,
        child: Text(showTimes ? times : title, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
      );
    } else {
      final extra = [if (lines >= 3 || showTimes) times, if (lines >= 4) ?under];
      words = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Flexible(
          child: Text(title, maxLines: max(1, lines - extra.length - (warn == null ? 0 : 1)), overflow: TextOverflow.ellipsis, style: style),
        ),
        if (warn != null) Text(warn!, maxLines: 1, style: light.copyWith(color: const Color(0xFFB71C1C), fontWeight: FontWeight.w700)),
        for (final x in extra) Text(x, maxLines: 1, overflow: TextOverflow.ellipsis, style: light),
      ]);
    }
    return Container(
      decoration: decoration,
      foregroundDecoration: front,
      clipBehavior: Clip.hardEdge,
      padding: EdgeInsets.fromLTRB(side ? 2 : edge == null ? 7 : 10, lines == 1 ? 0 : 3, side ? 0 : 4, 0),
      child: edge == null || side
          ? words
          : Stack(clipBehavior: Clip.none, children: [
              Positioned(left: -10, top: -3, bottom: 0, width: 4, child: ColoredBox(color: edge!)),
              Positioned.fill(child: words),
            ]),
    );
  }
}

/// Builds [builder] again when the mouse comes over it or leaves.
class _Hover extends StatefulWidget {
  const _Hover({required this.builder});

  final Widget Function(bool over) builder;

  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  bool _over = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: widget.builder(_over),
      );
}

/// The lines between the hours and the days, with days off and the time outside working hours
/// lightly shaded, as on the Calendar.
class _GridPainter extends CustomPainter {
  const _GridPainter({
    required this.axis,
    required this.dayWidth,
    required this.hour,
    required this.from,
    required this.to,
    required this.workStart,
    required this.workEnd,
    required this.off,
    required this.line,
    required this.shade,
  });

  final double axis, dayWidth, hour;
  final int from, to, workStart, workEnd;
  final List<bool> off;
  final Color line, shade;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = shade;
    final stroke = Paint()
      ..color = line
      ..strokeWidth = 1;
    double y(int minutes) => ((minutes - from) / 60 * hour).clamp(0, size.height);
    for (final (i, o) in off.indexed) {
      final left = axis + i * dayWidth;
      if (o) {
        canvas.drawRect(Rect.fromLTWH(left, 0, dayWidth, size.height), fill);
      } else {
        canvas.drawRect(Rect.fromLTRB(left, 0, left + dayWidth, y(workStart)), fill);
        canvas.drawRect(Rect.fromLTRB(left, y(workEnd), left + dayWidth, size.height), fill);
      }
      canvas.drawLine(Offset(left + 0.5, 0), Offset(left + 0.5, size.height), stroke);
    }
    for (var m = from + 60; m < to; m += 60) {
      final at = y(m).roundToDouble() + 0.5;
      canvas.drawLine(Offset(axis, at), Offset(size.width, at), stroke);
    }
  }

  @override
  bool shouldRepaint(_GridPainter o) =>
      dayWidth != o.dayWidth || hour != o.hour || from != o.from || to != o.to || workStart != o.workStart ||
      workEnd != o.workEnd || line != o.line || shade != o.shade || off.join() != o.off.join();
}

/// A filled box with a dashed edge.
class _Dashes extends CustomPainter {
  const _Dashes(this.colour, this.fill);

  final Color colour, fill;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius((Offset.zero & size).deflate(1), const Radius.circular(6));
    canvas.drawRRect(box, Paint()..color = fill);
    final pen = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final m in (Path()..addRRect(box)).computeMetrics()) {
      for (var at = 0.0; at < m.length; at += 9) {
        canvas.drawPath(m.extractPath(at, min(at + 5, m.length)), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashes o) => colour != o.colour || fill != o.fill;
}
