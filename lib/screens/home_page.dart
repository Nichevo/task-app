import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../csv_export.dart';
import '../ml_export.dart';
import '../csv_import.dart';
import '../day_plan.dart' show TrayItem, describeLength;
import '../input_parse.dart';
import '../focus_timer.dart';
import '../models.dart';
import '../modes.dart';
import '../changelog.dart';
import '../native.dart';
import '../photo_import.dart';
import '../store.dart';
import '../task_list.dart';
import '../widgets/simple_cards.dart';
import '../widgets/what_now_sheet.dart';
import 'template_page.dart';
import 'weekly_review_page.dart';
import 'wrap_up_page.dart';
import '../widgets/plan_time_sheet.dart';
import '../widgets/add_dialogs.dart';
import '../widgets/mode_chip.dart';
import '../widgets/task_block.dart';
import '../widgets/task_colors.dart';
import 'about_page.dart';
import 'archive_page.dart';
import 'backups_page.dart';
import 'calendar_page.dart';
import 'events_page.dart';
import 'kanban_page.dart';
import '../habits.dart';
import 'achievements_page.dart';
import 'habits_page.dart';
import 'focus_page.dart';
import 'gantt_page.dart';
import 'matrix_page.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'side_panel.dart';
import 'starred_page.dart';
import 'stats_page.dart';
import 'task_page.dart';
import '../widgets/tag_widgets.dart';
import '../tags.dart';
import '../smart_lists.dart';
import '../widgets/smart_list_drawer.dart';
import 'smart_list_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store});

  final AppStore store;

  @override
  State<HomePage> createState() => HomePageState();
}

/// A row in the main list: a category heading or a task.
sealed class _Row {}

class _Header extends _Row {
  _Header(this.key, this.name, this.count, this.collapsed);

  /// Category id, or '' for "No category".
  final String key;
  final String name;
  final int count;
  final bool collapsed;
}

class _TaskRow extends _Row {
  _TaskRow(this.task);
  final Task task;
}

class HomePageState extends State<HomePage> {
  final _addBar = GlobalKey<_AddBarState>();
  final _expanded = <String>{};

  /// The task open for editing: beside the list on wide screens, in place of it on narrow ones.
  String? _selectedId;

  /// Whether snoozed tasks are shown anyway.
  bool _showSnoozed = false;

  /// The search box in the top bar, while open.
  bool _searching = false;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  /// Upcoming calendar events worth offering, when the app checks on its own.
  int _eventCount = 0;

  /// Item 55: starred emails not yet tasks, for the optional line at the top.
  int _starredCount = 0;
  DateTime? _starredCheckedAt;
  bool _starredHidden = false;

  /// The "please update this device" note (item 62) was put away until the app restarts.
  bool _updateNoteHidden = false;

  late final Timer _tick;
  late final AppLifecycleListener _lifecycle;

  AppStore get store => widget.store;
  AppData get data => store.data;

  @override
  void initState() {
    super.initState();
    // Re-colour the blocks as they age, and bring back snoozed tasks.
    // Only while the app is on screen: in the background there is nothing to redraw.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive) {
        // Item 102: the schedule may have moved on to another mode.
        if (!store.refreshMode()) setState(() {});
        // Item 102: places and calendar events that switch modes (it waits 5 minutes between looks).
        store.checkAutoModes();
      }
    });
    _lifecycle = AppLifecycleListener(onResume: () {
      store.refreshMode();
      store.tickFocus();
      store.checkAutoModes(force: true);
      setState(() {}); // Colours and snoozes may have moved on while it was hidden.
      store.syncIfStale();
      _checkStarred();
      if (store.dropbox == null) store.checkEmailTasks();
    });
    store.addListener(_checkEvents);
    store.addListener(_showAutoNote);
    _checkEvents();
    store.checkAutoModes();
    _checkStarred();
    // With Dropbox, each sync checks Gmail too (item 54).
    if (store.dropbox == null) store.checkEmailTasks();
  }

  @override
  void dispose() {
    _tick.cancel();
    _lifecycle.dispose();
    _search.dispose();
    _searchFocus.dispose();
    store.removeListener(_checkEvents);
    store.removeListener(_showAutoNote);
    super.dispose();
  }

  /// Item 102: "Switched to Travel: Flight to Rome", with Undo, after a place or event did it.
  void _showAutoNote() {
    final note = store.autoNote;
    if (note == null || !mounted) return;
    store.takeAutoNote();
    final was = modeNow.mode?.id;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(note),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (modeNow.mode?.id == was) store.answerAutoUndo();
          },
        ),
      ));
  }

  bool _checkingEvents = false;
  DateTime? _eventsCheckedAt;
  String? _eventsKey;

  /// Once a day or week (as chosen in Settings) looks for events to offer as tasks.
  Future<void> _checkEvents() async {
    if (_checkingEvents || !Native.supported || data.eventSuggest == EventSuggest.off) return;
    final last = store.eventPromptAt;
    final period = Duration(days: data.eventSuggest == EventSuggest.daily ? 1 : 7);
    if (last != null && DateTime.now().difference(last) < period) return;
    // M5: this runs on every change (each key typed), so only ask the calendar again after half an
    // hour, or when the setting or the dismissed events changed.
    final key = '${data.eventSuggest.name}/${data.dismissedEvents.length}/${data.eventCalendars.length}/${data.eventDays}';
    final at = _eventsCheckedAt;
    if (at != null && key == _eventsKey && DateTime.now().difference(at) < const Duration(minutes: 30)) return;
    _eventsCheckedAt = DateTime.now();
    _eventsKey = key;
    _checkingEvents = true;
    try {
      final n = (await upcomingEvents(data)).length;
      if (mounted && n != _eventCount) setState(() => _eventCount = n);
    } catch (_) {
      // No access yet; the Upcoming events page explains how to allow it.
    } finally {
      _checkingEvents = false;
    }
  }

  /// When the setting is on, counts starred emails not yet used (at most every 10 minutes).
  Future<void> _checkStarred() async {
    if (!data.starredLine || store.google == null || _starredHidden) return;
    final last = _starredCheckedAt;
    if (last != null && DateTime.now().difference(last) < const Duration(minutes: 10)) return;
    _starredCheckedAt = DateTime.now();
    try {
      final n = await store.starredWaiting() ?? 0;
      if (mounted && n != _starredCount) setState(() => _starredCount = n);
    } catch (_) {
      // Offline or signed out; the Starred emails page shows why.
    }
  }

  void _dismissEvents() {
    store.eventPromptAt = DateTime.now();
    store.saveDeviceSettings();
    setState(() => _eventCount = 0);
  }

  /// After an update (not a fresh install), shows once what changed in this version.
  Future<void> maybeShowWhatsNew() async {
    final current = releases.first.version;
    if (store.seenVersion == current) return;
    final show = store.hadData;
    store.seenVersion = current;
    await store.saveDeviceSettings();
    if (show && mounted) await showWhatsNew(context, releases.first);
  }

  /// Opens a task (e.g. from the home screen widget or a reminder), on top of whatever page is open.
  void openTask(String id) {
    if (data.task(id) == null) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    _select(id);
  }

  /// Puts the cursor in the add box (e.g. from the quick-add widget), with [text] filled in
  /// and [categoryId] already chosen.
  void focusAdd({String? text, String? categoryId, String? source}) {
    _select(null);
    // Item 114: the simple view has no add box, so adding (a widget, a share) leaves it.
    if (store.simpleView) {
      store.setSimpleView(false);
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => _addBar.currentState?.focus(text: text, categoryId: categoryId, source: source));
      return;
    }
    _addBar.currentState?.focus(text: text, categoryId: categoryId, source: source);
  }

  void openCalendar(DateTime? day) => _open(context, CalendarPage(store: store, initialDay: day));

  /// Item 101: the Day plan (the Calendar's Day mode).
  void openDayPlan([DateTime? day, bool autoPlan = false]) =>
      _open(context, CalendarPage(store: store, mode: 'day', initialDay: day, autoPlan: autoPlan));

  /// Item 114 F: pick a template, then name it and give its date.
  Future<void> openNewFromTemplate() async {
    final data = store.data;
    final choice = await showDialog<Object>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('New from template'),
        children: [
          for (final t in data.templates)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, t),
              child: Text('${t.name} (${t.steps.length} step${t.steps.length == 1 ? '' : 's'})'),
            ),
          if (data.templates.isEmpty)
            const Padding(padding: EdgeInsets.fromLTRB(24, 8, 24, 8), child: Text('No templates yet.')),
          const Divider(),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'starters'), child: const Text('Add the supply-chain starter templates')),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'starters') {
      final n = store.addStarterTemplates();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(n == 0 ? 'The starter templates are already there' : 'Added $n starter template${n == 1 ? '' : 's'}')));
      if (n > 0) return openNewFromTemplate();
      return;
    }
    final t = await newFromTemplate(context, store, choice as ChecklistTemplate);
    if (t != null && mounted) openTask(t.id);
  }

  /// Item 114 E: the weekly review screen (its notification, or the ⋮ menu).
  void openWeeklyReview() => _open(
      context,
      WeeklyReviewPage(
        store: store,
        onOpenTask: (t) => openTask(t.id),
        onPlanDay: (d) {
          Navigator.of(context).pop();
          openDayPlan(d, true);
        },
      ));

  /// Item 114 C: "What should I do now?" (top bar button and its widget).
  void openWhatNow() => showWhatNow(
        context,
        store,
        onFocus: (t, step) => openFocusTimer(op: 'start', taskId: t.id, stepId: step?.id),
        onOpen: (t) => openTask(t.id),
      );

  /// Item 114 B: the Wrap up screen (from its notification or the ⋮ menu).
  void openWrapUp() => _open(
      context,
      WrapUpPage(
        store: store,
        onOpenDay: (d) {
          Navigator.of(context).pop();
          openDayPlan(d);
        },
      ));

  void openStats() => _open(context, StatsPage(store: store));

  /// Item 102: the mode picker, from the Focus mode widget or quick settings tile.
  void openModeSheet() => showModeSheet(context, store);

  /// Item 102, part 4: the focus timer screen, after [op] (pause, resume, add, stop, skip, or
  /// start with [taskId] and [stepId]) from a widget or notification.
  void openFocusTimer({String? op, String? taskId, String? stepId}) {
    final t = store.data.task(taskId);
    switch (op) {
      case 'start' when t != null:
        store.startFocus(t, stepId: stepId);
      case 'pause':
        store.pauseFocus();
      case 'resume':
        store.resumeFocus();
      case 'add':
        store.addFocusTime();
      case 'skip':
        store.skipBreak();
      case 'stop':
        store.stopFocus();
        return;
      case 'pick':
        pickFocusTask(context, store);
        return;
    }
    // Not twice on top of each other.
    Navigator.of(context).popUntil((r) => r.isFirst);
    openFocus(context, store);
  }

  void openBoard({String? stageId}) => _open(context, KanbanPage(store: store, initialStage: stageId));

  /// The archive: in the right-hand pane on wide screens, its own page otherwise.
  void openArchive() {
    if (MediaQuery.sizeOf(context).width < _twoPaneWidth) return _open(context, ArchivePage(store: store));
    store.showPanel(PanelView.archive);
    _select(null);
  }

  void openGantt({String? categoryId}) =>
      _open(context, GanttPage(store: store, initialCategory: categoryId == null || categoryId.isEmpty ? null : categoryId));

  void openAchievements() => _open(context, AchievementsPage(store: store));

  void openHabits() => _open(context, HabitsPage(store: store));

  void openMatrix({MatrixBox? box}) => _open(context, MatrixPage(store: store, initialBox: box));

  /// Text shared from another app: one task, or several when it is a list.
  Future<void> addShared(SharedText shared) async {
    final source = shared.voice ? TaskSource.voice : TaskSource.share;
    final lines = splitLines(shared.text);
    if (lines.length > 1 && !lines.every((l) => l.startsWith('http'))) {
      await showAddManyDialog(context, store, lines, source: source);
      return;
    }
    final subject = shared.subject?.trim() ?? '';
    final first = lines.firstOrNull ?? '';
    final isLink = first.startsWith('http');
    final title = subject.isNotEmpty ? subject : (isLink ? 'Look at link' : first);
    final notes = subject.isNotEmpty || isLink ? shared.text.trim() : '';
    await showAddTaskDialog(context, store, title: title, notes: notes, source: source);
  }

  void _complete(Task t) {
    final index = data.active.indexOf(t);
    final spawned = store.complete(t);
    _snack(
        spawned == null
            ? 'Archived "${t.title}"'
            : spawned.dueAt == t.dueAt
                // Item 117: ticked well before it was due, the date stays.
                ? 'Done early. "${t.title}" is still next due ${dateTimeFmt.format(spawned.dueAt!)}'
                : 'Archived "${t.title}". Next one due ${dateTimeFmt.format(spawned.dueAt!)}',
        () => store.uncomplete(t, index, spawned));
  }

  void _skip(Task t) {
    final undo = store.skip(t);
    _snack('Skipped "${t.title}". Next due ${dateTimeFmt.format(t.dueAt!)}', undo);
  }

  void _delete(Task t) {
    final index = data.active.indexOf(t);
    store.delete(t);
    _snack('Deleted "${t.title}"', () => store.undelete(t, index));
  }

  void _snack(String text, VoidCallback undo) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text), action: SnackBarAction(label: 'Undo', onPressed: undo)));
  }

  void _open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  /// Wide enough (unfolded Fold, tablet, wide window) to show two panes.
  static const _twoPaneWidth = 600.0;

  void _select(String? id) => setState(() => _selectedId = id);

  String get _query => _searching ? _search.text.trim() : '';

  /// The chip in use; All when the chip row is switched off.
  QuickFilter get _filter => data.showQuickFilters ? store.quickFilter : QuickFilter.all;

  /// Drag to reorder works in any sort (Settings, When you drag a task, says whether a drop
  /// keeps the sort or switches to hand-made order), but not while a
  /// search hides most of the list.
  bool get _canDrag => _query.isEmpty;

  /// The open tasks to show, in the chosen order. A search looks through every open task
  /// (snoozed ones too), whatever chip is picked.
  List<Task> _visibleTasks(DateTime now, {CatShow show = CatShow.show}) {
    final q = _query;
    if (q.isNotEmpty && show != CatShow.show) return const [];
    final shown = q.isNotEmpty
        ? data.active.where((t) => matchesSearch(t, q, data))
        : data.active.where((t) =>
            !t.habit &&
            (_showSnoozed || !t.isSnoozed(now)) &&
            modeNow.showOf(data, t) == show &&
            passesFilter(t, _filter, now) &&
            passesTagFilter(t, store.liveTagFilter) &&
            _inList(t, now) &&
            !(data.kanbanHideFromList && t.kanban));
    return sortTasks(shown.toList(), data, now);
  }

  /// Item 114 (11): whether [t] is on the smart list picked in the ☰ menu (true when none is).
  bool _inList(Task t, DateTime now) {
    final l = store.activeSmartList;
    return l == null || passesSmartList(t, l, data, now);
  }

  /// Item 102: tasks the mode hides that still need attention, with why.
  List<(Task, String)> _breaking(DateTime now) {
    if (!modeNow.filtering || _query.isNotEmpty) return const [];
    final out = <(Task, String)>[];
    for (final t in sortTasks(data.active.where((t) => !t.habit && !t.isSnoozed(now)).toList(), data, now)) {
      if (modeNow.showOf(data, t) != CatShow.hide) continue;
      final why = modeNow.breakThrough(data, t, now);
      if (why != null) out.add((t, why));
    }
    return out;
  }

  /// Item 102: the "Still needs you" strip shows all of its tasks.
  bool _allBreaking = false;

  /// Item 102: the Quiet heading at the bottom is open.
  bool _quietOpen = false;

  static const _quietKey = '\u0000quiet';

  void _closeSearch() => setState(() {
        _searching = false;
        _search.clear();
      });

  List<_Row> _rows(DateTime now) => [..._shownRows(now), ..._quietRows(now)];

  /// Item 102: Quiet categories' tasks, folded under one heading at the bottom.
  List<_Row> _quietRows(DateTime now) {
    if (!modeNow.filtering) return const [];
    final quiet = _visibleTasks(now, show: CatShow.quiet);
    if (quiet.isEmpty) return const [];
    final names = {for (final t in quiet) data.category(t.categoryId)?.name ?? 'No category'};
    return [
      _Header(_quietKey, 'Quiet: ${names.join(', ')}', quiet.length, !_quietOpen),
      if (_quietOpen) ...quiet.map(_TaskRow.new),
    ];
  }

  List<_Row> _shownRows(DateTime now) {
    final tasks = _visibleTasks(now);
    if (!data.groupByCategory) return [for (final t in tasks) _TaskRow(t)];
    final known = {for (final c in data.categories) c.id};
    String keyOf(Task t) => known.contains(t.categoryId) ? t.categoryId! : '';
    final rows = <_Row>[];
    for (final (key, name) in [('', 'No category'), for (final c in data.categories) (c.id, c.name)]) {
      final inGroup = tasks.where((t) => keyOf(t) == key).toList();
      // Item 102: a category the mode doesn't show gets no heading.
      if (inGroup.isEmpty && modeNow.filtering && modeNow.mode!.showFor(data, key.isEmpty ? null : key) != CatShow.show) continue;
      final collapsed = data.collapsed.contains(key);
      rows.add(_Header(key, name, inGroup.length, collapsed));
      if (!collapsed) rows.addAll(inGroup.map(_TaskRow.new));
    }
    return rows;
  }

  void _onReorder(List<_Row> rows, int oldIndex, int newIndex) {
    final moved = rows[oldIndex];
    if (moved is! _TaskRow) return;
    final next = [...rows]..removeAt(oldIndex);
    next.insert(newIndex, moved);
    String? category = moved.task.categoryId;
    if (data.groupByCategory) {
      final above = next.take(newIndex).whereType<_Header>().lastOrNull ?? next.whereType<_Header>().first;
      if (above.key != _quietKey) category = above.key.isEmpty ? null : above.key;
    }
    final wasSort = data.sort;
    final before = [...data.active];
    final oldCategory = moved.task.categoryId;
    if (wasSort != ListSort.manual && _keepsSort(category != oldCategory)) {
      // Keep the sort: the drop only changes the category, and the list re-sorts.
      if (category == oldCategory) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(
              content: Text('Sorted by ${sortLabels[wasSort]!.toLowerCase()}, so it stays where the sort puts it. '
                  'To move it by hand, change Settings, When you drag a task.')));
        setState(() {});
        return;
      }
      moved.task
        ..categoryId = category
        ..touch();
      store.changed(task: moved.task);
      final name = data.categories.where((c) => c.id == category).firstOrNull?.name ?? 'No category';
      _snack('Moved to $name. Still sorted by ${sortLabels[wasSort]!.toLowerCase()}.', () {
        moved.task
          ..categoryId = oldCategory
          ..touch();
        store.changed(task: moved.task);
      });
      return;
    }
    // Dragging in a sorted list keeps the order on screen as the hand-made order, with the move.
    if (wasSort != ListSort.manual) data.sort = ListSort.manual;
    store.reorderVisible([for (final r in next.whereType<_TaskRow>()) r.task], moved: moved.task, categoryId: category);
    if (wasSort != ListSort.manual) {
      store.changed(settings: true);
      _snack('Now in hand-made order (was ${sortLabels[wasSort]!.toLowerCase()}). Change it in Settings, Sort by.', () {
        final still = data.active.toSet();
        final restored = [...before.where(still.contains), ...data.active.where((t) => !before.contains(t))];
        data.active
          ..clear()
          ..addAll(restored);
        data.sort = wasSort;
        final recat = moved.task.categoryId != oldCategory;
        if (recat) moved.task.categoryId = oldCategory;
        store.changed(order: true, settings: true, task: recat ? moved.task : null);
      });
    } else if (_snapsBack(next, moved)) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(
            content: Text('Starred tasks stay at the top. Turn off "Starred at the top" in Settings to move them freely.')));
    }
  }

  /// Whether a drop in a sorted list keeps the sort (Settings, When you drag a task).
  bool _keepsSort(bool newCategory) => switch (data.dragInSort) {
        DragInSort.keepSort => true,
        DragInSort.handMade => false,
        DragInSort.auto => newCategory,
      };

  /// Whether "Starred at the top" will put [moved] back above or below where it was dropped.
  bool _snapsBack(List<_Row> next, _TaskRow moved) {
    if (!data.starredTop) return false;
    final at = next.indexOf(moved);
    // A category header next to it counts as no neighbour: sorting stays inside each group.
    Task? neighbour(int step) => switch (next.elementAtOrNull(at + step)) {
          _TaskRow r => r.task,
          _ => null,
        };

    final above = neighbour(-1), below = neighbour(1);
    return moved.task.starred ? (above != null && !above.starred) : (below != null && below.starred);
  }

  Future<void> _pasteList() async {
    final text = (await Clipboard.getData('text/plain'))?.text ?? '';
    final lines = splitLines(text);
    if (!mounted) return;
    if (lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nothing to paste. Copy a list first.')));
      return;
    }
    await showAddManyDialog(context, store, lines);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        // Forget a selection whose task was deleted (e.g. on another device).
        final open = data.task(_selectedId);
        if (open == null) _selectedId = null;
        return LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= _twoPaneWidth;
          _unfolded(wide);
          // Item 101 (1.11.2): with the Day plan in the side panel, tasks drag onto it.
          _planDrag = wide &&
              open == null &&
              store.panelView == PanelView.dayPlan &&
              store.shownPanelViews.contains(PanelView.dayPlan);
          final f0 = store.panelFraction ?? 0.4;
          final closed = wide && open == null && store.panelClosed && _dragPanel == null;
          final paneWidth = !wide
              ? box.maxWidth
              : closed
                  ? box.maxWidth - _PaneDivider.width
                  : box.maxWidth * (1 - (open == null && store.panelView == PanelView.matrix && f0 < 0.5 ? 0.5 : f0));
          final list = _listScaffold(context, wide, paneWidth);
          if (!wide) {
            return PopScope(
              canPop: open == null,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) _select(null);
              },
              child: open == null
                  ? list
                  : TaskPage(key: ValueKey(open.id), store: store, task: open, onClose: () => _select(null)),
            );
          }
          // Item 59: the matrix needs room for its 2 by 2 grid, so it gets at least half the screen.
          final half = open == null && store.panelView == PanelView.matrix;
          // Item 81: the divider can be dragged to make the right-hand pane wider or narrower.
          final f = store.panelFraction ?? 0.4;
          final set = half && f < 0.5 ? 0.5 : f;
          // 1.12.4: dragging the divider most of the way right shuts the pane; dragging the edge
          // handle back (or tapping it) opens it again.
          final panel = closed ? 0.0 : (_dragPanel ?? set).clamp(0.0, AppStore.panelMaxFraction);
          return Row(children: [
            SizedBox(
              width: closed ? box.maxWidth - _PaneDivider.width : box.maxWidth * (1 - panel) - _PaneDivider.width / 2,
              child: list,
            ),
            _PaneDivider(
              closed: closed,
              onDrag: (dx) => setState(() => _dragPanel = max(0.0, (_dragPanel ?? (closed ? 0.0 : set)) - dx / box.maxWidth)),
              onEnd: () {
                final raw = _dragPanel ?? set;
                setState(() => _dragPanel = null);
                if (open == null && raw < _closeBelow) {
                  store.setPanelClosed(true);
                } else {
                  store.panelClosed = false;
                  store.setPanelFraction(raw, save: true);
                }
              },
              onReset: () => closed ? store.setPanelClosed(false) : store.setPanelFraction(null, save: true),
            ),
            Expanded(
              child: closed
                  ? const SizedBox.shrink()
                  : open == null
                  ? SidePanel(store: store, onOpen: (t) => _select(t.id))
                  : TaskPage(key: ValueKey(open.id), store: store, task: open, onClose: () => _select(null)),
            ),
          ]);
        });
      },
    );
  }

  bool? _wasWide;

  /// The right-hand pane's share of the width while its divider is being dragged (it can go
  /// below the smallest size, to shut it).
  double? _dragPanel;

  /// Let go with the pane narrower than this and it shuts.
  static const _closeBelow = 0.15;

  /// The side panel shows the Day plan: pressing and holding a task drags it onto a time there
  /// (the handle on the right still reorders the list).
  bool _planDrag = false;

  /// Item 59: on going from narrow to wide (unfolding the Fold), open what Settings asks for.
  void _unfolded(bool wide) {
    final was = _wasWide;
    _wasWide = wide;
    if (was != false || !wide || store.unfoldOpens == UnfoldOpens.panel) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      _open(context, store.unfoldOpens == UnfoldOpens.board ? KanbanPage(store: store) : MatrixPage(store: store));
    });
  }

  Widget _listScaffold(BuildContext context, bool wide, double width) {
    final now = DateTime.now();
    final rows = _rows(now);
    final searching = _query.isNotEmpty;
    final snoozedCount = searching ? 0 : data.active.where((t) => !t.habit && t.isSnoozed(now)).length;
    final tagFilter = store.liveTagFilter;
    final hiddenCount = searching || (_filter == QuickFilter.all && tagFilter.isEmpty)
        ? 0
        : data.active
            .where((t) =>
                !t.habit &&
                !t.isSnoozed(now) &&
                _inList(t, now) &&
                !(passesFilter(t, _filter, now) && passesTagFilter(t, tagFilter)) &&
                !(data.kanbanHideFromList && t.kanban))
            .length;
    final showSearchIcon = store.topIconShown(TopIcon.search);
    // Item 114: the simple card view button, unless Settings → Smart helpers turned it off.
    final simpleOn = data.helperOn(Helper.simpleView);
    final simple = simpleOn && store.simpleView && !_searching;
    // Item 114 C: the "What should I do now?" button.
    final nowOn = data.helperOn(Helper.whatNow);
    // Item 102: in a mode, its tools decide the icons; in Everything, Settings does. Icons that
    // don't fit beside the title move into the ⋮ menu.
    bool want(String icon, ModeTool tool) =>
        modeNow.mode != null && !modeNow.peek ? modeNow.mode!.toolOn(tool) : store.topIconShown(icon);
    final candidates = <(String, ModeTool)>[
      if (data.boardTasks.isNotEmpty && want(TopIcon.board, ModeTool.board)) (TopIcon.board, ModeTool.board),
      if (data.matrixTasks.isNotEmpty && want(TopIcon.matrix, ModeTool.matrix)) (TopIcon.matrix, ModeTool.matrix),
      if (data.ganttTasks.isNotEmpty && want(TopIcon.gantt, ModeTool.gantt)) (TopIcon.gantt, ModeTool.gantt),
      if (want(TopIcon.calendar, ModeTool.calendar)) (TopIcon.calendar, ModeTool.calendar),
      if (want(TopIcon.dayPlan, ModeTool.dayPlan)) (TopIcon.dayPlan, ModeTool.dayPlan),
    ];
    // Room: the pane's width less the title (about 160 for the mode chip), the menu and search.
    final room = ((width - 16 - 160 - 48 - (showSearchIcon ? 48 : 0) - (simpleOn ? 48 : 0) - (nowOn ? 48 : 0)) / 48).floor().clamp(0, candidates.length);
    final icons = {for (final c in candidates.take(room)) c.$1};
    final showBoardIcon = icons.contains(TopIcon.board);
    final showMatrixIcon = icons.contains(TopIcon.matrix);
    final showGanttIcon = icons.contains(TopIcon.gantt);
    bool tool(ModeTool t) => modeNow.toolOn(t);
    final shownTasks = [for (final r in rows) if (r is _TaskRow) r.task];
    final estimate = describeEstimates(shownTasks);
    final breaking = _breaking(now);
    final resting = modeNow.filtering && !searching
        ? data.active.where((t) => !t.habit && modeNow.showOf(data, t) == CatShow.hide).length - breaking.length
        : 0;
    final listsOn = data.helperOn(Helper.smartLists);
    return Scaffold(
      drawer: listsOn && !_searching
          ? SmartListDrawer(
              store: store,
              onOpenBoard: openBoard,
              onOpenMatrix: openMatrix,
              onOpenDayPlan: openDayPlan,
              onOpenGantt: openGantt,
            )
          : null,
      appBar: AppBar(
        leading: _searching
            ? IconButton(tooltip: 'Close search', icon: const Icon(Icons.arrow_back), onPressed: _closeSearch)
            : null,
        title: _searching
            ? TextField(
                controller: _search,
                focusNode: _searchFocus,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Search tasks, notes and steps', border: InputBorder.none),
                onChanged: (_) => setState(() {}),
              )
            : ModeTitle(store: store),
        actions: [
          if (nowOn && !_searching)
            IconButton(tooltip: 'What should I do now?', icon: const Icon(Icons.my_location_outlined), onPressed: openWhatNow),
          if (simpleOn && !_searching)
            IconButton(
              tooltip: simple ? 'Back to the full list' : 'Simple view',
              isSelected: simple,
              icon: const Icon(Icons.view_agenda_outlined),
              selectedIcon: const Icon(Icons.view_list),
              onPressed: () => store.setSimpleView(!store.simpleView),
            ),
          if (_searching)
            IconButton(
              tooltip: 'Search everything (steps, emails, archive)',
              icon: const Icon(Icons.manage_search),
              onPressed: () => _open(context, SearchPage(store: store, initialQuery: _search.text.trim())),
            ),
          if (_searching)
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.clear),
              onPressed: () => setState(_search.clear),
            )
          else if (showSearchIcon)
            IconButton(
              tooltip: 'Search',
              icon: const Icon(Icons.search),
              onPressed: () => setState(() => _searching = true),
            ),
          // Item 74: Search, Kanban, Matrix, Calendar; the views only once a task is on them.
          if (showBoardIcon)
            IconButton(tooltip: 'Kanban board', icon: const Icon(Icons.view_kanban_outlined), onPressed: openBoard),
          if (showMatrixIcon)
            IconButton(tooltip: 'Matrix', icon: const Icon(Icons.grid_view), onPressed: openMatrix),
          if (showGanttIcon)
            IconButton(tooltip: 'Gantt chart', icon: const Icon(Icons.view_timeline_outlined), onPressed: openGantt),
          if (icons.contains(TopIcon.calendar))
            IconButton(
              tooltip: 'Calendar',
              icon: const Icon(Icons.calendar_month_outlined),
              onPressed: () => openCalendar(null),
            ),
          if (icons.contains(TopIcon.dayPlan))
            IconButton(tooltip: 'Day plan', icon: const Icon(Icons.view_day_outlined), onPressed: openDayPlan),
          PopupMenuButton<String>(
            onSelected: (v) => switch (v) {
              'group' => store.toggleGroupByCategory(),
              'archive' => openArchive(),
              'calendar' => openCalendar(null),
              'dayplan' => openDayPlan(),
              'wrap' => openWrapUp(),
              'review' => openWeeklyReview(),
              'template' => openNewFromTemplate(),
              'stats' => openStats(),
              'achievements' => openAchievements(),
              'habits' => openHabits(),
              'board' => openBoard(),
              'matrix' => _open(context, MatrixPage(store: store)),
              'gantt' => openGantt(),
              'search' => _open(context, SearchPage(store: store)),
              'events' => _open(context, EventsPage(store: store)),
              'starred' => _open(context, StarredPage(store: store)),
              'mode' => showModeSheet(context, store),
              'focus' => focusNow == null ? pickFocusTask(context, store) : openFocus(context, store),
              'paste' => _pasteList(),
              'photo' => importPhoto(context, store),
              'csv' => exportCsv(context, store),
              'ml' => exportMl(context, store),
              'import' => importCsv(context, store),
              'sync' => store.sync(),
              'settings' => _open(context, SettingsPage(store: store)),
              _ => null,
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: 'group',
                  child: Text(data.groupByCategory ? 'Show as one list' : 'Group by category')),
              PopupMenuItem(
                value: 'archive',
                child: Text(data.archived.isEmpty ? 'Archive' : 'Archive (${data.archived.length})'),
              ),
              if (tool(ModeTool.stats)) const PopupMenuItem(value: 'stats', child: Text('Statistics')),
              if (tool(ModeTool.achievements)) const PopupMenuItem(value: 'achievements', child: Text('Achievements')),
              if (tool(ModeTool.habits)) const PopupMenuItem(value: 'habits', child: Text('Habits')),
              if (!showBoardIcon && tool(ModeTool.board)) const PopupMenuItem(value: 'board', child: Text('Kanban board')),
              if (!showMatrixIcon && tool(ModeTool.matrix)) const PopupMenuItem(value: 'matrix', child: Text('Matrix')),
              if (!showGanttIcon && tool(ModeTool.gantt)) const PopupMenuItem(value: 'gantt', child: Text('Gantt chart')),
              if (!icons.contains(TopIcon.calendar) && tool(ModeTool.calendar))
                const PopupMenuItem(value: 'calendar', child: Text('Calendar')),
              if (!icons.contains(TopIcon.dayPlan) && tool(ModeTool.dayPlan))
                const PopupMenuItem(value: 'dayplan', child: Text('Day plan')),
              if (data.helperOn(Helper.wrapUp)) const PopupMenuItem(value: 'wrap', child: Text('Wrap up the day')),
              if (data.helperOn(Helper.weeklyReview)) const PopupMenuItem(value: 'review', child: Text('Weekly review')),
              if (data.helperOn(Helper.projectTemplates)) const PopupMenuItem(value: 'template', child: Text('New from template…')),
              const PopupMenuItem(value: 'search', child: Text('Search everything')),
              if (Native.supported && tool(ModeTool.events)) const PopupMenuItem(value: 'events', child: Text('Upcoming events')),
              if (tool(ModeTool.starred)) const PopupMenuItem(value: 'starred', child: Text('Starred emails')),
              const PopupMenuItem(value: 'mode', child: Text('Change mode')),
              const PopupMenuItem(value: 'focus', child: Text('Focus timer')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'paste', child: Text('Paste a list')),
              if (Native.supported) const PopupMenuItem(value: 'photo', child: Text('Photo of a list')),
              const PopupMenuItem(value: 'import', child: Text('Import from CSV')),
              const PopupMenuItem(value: 'csv', child: Text('Export to CSV')),
              const PopupMenuItem(value: 'ml', child: Text('Export for analysis')),
              const PopupMenuDivider(),
              if (store.dropbox != null)
                const PopupMenuItem(value: 'sync', child: Text('Sync with Dropbox now')),
              const PopupMenuItem(value: 'settings', child: Text('Settings')),
            ],
          ),
        ],
      ),
      body: Column(children: [
        if (data.newerAppElsewhere && !_updateNoteHidden)
          MaterialBanner(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            leading: const Icon(Icons.system_update_outlined),
            content: Text('Another device has a newer Task Blocks (${data.newestApp}). Please update this one. '
                'Everything keeps working, and nothing the newer version added is lost.'),
            actions: [TextButton(onPressed: () => setState(() => _updateNoteHidden = true), child: const Text('OK'))],
          ),
        // H2: a saved file couldn't be read at start-up; say what was done about it.
        if (store.loadProblem case final problem?)
          MaterialBanner(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            leading: const Icon(Icons.warning_amber_outlined),
            content: Text(problem),
            actions: [
              TextButton(
                onPressed: () {
                  store.dismissLoadProblem();
                  _open(context, BackupsPage(store: store));
                },
                child: const Text('Backups'),
              ),
              TextButton(onPressed: store.dismissLoadProblem, child: const Text('OK')),
            ],
          ),
        if (store.restoreOffer case final b?)
          MaterialBanner(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            leading: const Icon(Icons.settings_backup_restore),
            content: Text('Dropbox has settings saved from your ${b.device} '
                'on ${DateFormat('d MMM').format(b.savedAt.toLocal())}: ${b.describe()}. Restore them here?'),
            actions: [
              TextButton(onPressed: store.dismissRestoreOffer, child: const Text('Not now')),
              TextButton(onPressed: () => store.restoreDeviceSettings(b), child: const Text('Restore')),
            ],
          ),
        if (_starredCount > 0 && data.starredLine && !_starredHidden)
          MaterialBanner(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            leading: const Icon(Icons.star_outline),
            content: Text('$_starredCount starred email${_starredCount == 1 ? '' : 's'} not yet tasks'),
            actions: [
              TextButton(onPressed: () => setState(() => _starredHidden = true), child: const Text('Not now')),
              TextButton(
                onPressed: () {
                  setState(() => _starredHidden = true);
                  _open(context, StarredPage(store: store));
                },
                child: const Text('Have a look'),
              ),
            ],
          ),
        if (store.pendingAuto case final a? when data.mode(a.mode) != null)
          MaterialBanner(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            leading: Icon(modeIcon(data.mode(a.mode)!.icon), color: Color(data.mode(a.mode)!.colour)),
            content: Text('${a.reason}. Switch to ${data.mode(a.mode)!.name}?'),
            actions: [
              TextButton(onPressed: () => store.answerAutoMode(false), child: const Text('Not now')),
              TextButton(onPressed: () => store.answerAutoMode(true), child: const Text('Switch')),
            ],
          ),
        if (_eventCount > 0)
          MaterialBanner(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            leading: const Icon(Icons.event_available_outlined),
            content: Text('$_eventCount event${_eventCount == 1 ? '' : 's'} coming up could be tasks'),
            actions: [
              TextButton(onPressed: _dismissEvents, child: const Text('Not now')),
              TextButton(
                onPressed: () {
                  _dismissEvents();
                  _open(context, EventsPage(store: store));
                },
                child: const Text('Have a look'),
              ),
            ],
          ),
        if ((data.showQuickFilters || store.liveTagFilter.isNotEmpty || store.tagKeysInUse.isNotEmpty || listsOn) && !_searching)
          _filterChips(),
        if (data.habits.isNotEmpty && !_searching && !simple && modeNow.toolOn(ModeTool.habits)) _habitsLine(now),
        if (breaking.isNotEmpty && !simple) _stillNeedsYou(breaking, now),
        if (estimate != null && !simple)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('${shownTasks.length} task${shownTasks.length == 1 ? '' : 's'} shown, about $estimate',
                  style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
            ),
          ),
        if (simple)
          Expanded(
            child: SimpleCards(
              data: data,
              entries: [
                for (final r in rows)
                  switch (r) {
                    _Header h => SimpleHeading(h.name),
                    _TaskRow t => SimpleTask(t.task),
                  },
              ],
            ),
          )
        else
        Expanded(
          child: rows.isEmpty && hiddenCount == 0 && snoozedCount == 0 && resting <= 0 && !modeNow.peek
              ? Center(child: Text(searching ? 'No open task matches "$_query".' : 'No tasks. Type one below.'))
              : ReorderableListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  buildDefaultDragHandles: false,
                  itemCount: rows.length,
                  onReorderItem: (o, n) => _onReorder(rows, o, n),
                  footer: _footer(hiddenCount, snoozedCount, resting),
                  itemBuilder: (context, i) => switch (rows[i]) {
                    _Header h => _header(h),
                    _TaskRow r => _taskRow(r.task, i, now),
                  },
                ),
        ),
        if (!simple) _AddBar(key: _addBar, store: store),
      ]),
    );
  }

  Widget _header(_Header h) => Padding(
        key: ValueKey('h:${h.key}'),
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 0),
        child: InkWell(
          onTap: () => h.key == _quietKey ? setState(() => _quietOpen = !_quietOpen) : store.toggleCollapsed(h.key),
          child: Row(children: [
            Icon(h.collapsed ? Icons.chevron_right : Icons.expand_more, size: 22),
            const SizedBox(width: 4),
            Expanded(
              child: Text(h.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            if (h.collapsed || h.count > 0)
              Text('${h.count}', style: TextStyle(color: Theme.of(context).hintColor)),
            if (h.key != _quietKey)
            IconButton(
              tooltip: 'Add a task to ${h.name}',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add, size: 20),
              onPressed: () => focusAdd(categoryId: h.key.isEmpty ? null : h.key),
            ),
          ]),
        ),
      );

  /// Item 78: the one line habits take in the list; it opens the Habits page.
  Widget _habitsLine(DateTime now) {
    final (done, due) = habitsToday(data, now);
    final all = due > 0 && done == due;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
      child: Material(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: openHabits,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Icon(all ? Icons.check_circle : Icons.repeat_on_outlined, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(due == 0 ? 'Habits: none due today' : 'Habits today: $done of $due',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              const Icon(Icons.chevron_right),
            ]),
          ),
        ),
      ),
    );
  }

  /// All / Today / Next 7 days / ... above the list.
  Widget _filterChips() => SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          children: [
            // Item 114 (11): the smart list in use, and saving the chips as a new one.
            SmartListChip(store: store),
            // Item 107.
            TagFilterChip(store: store),
            if (data.showQuickFilters)
            for (final f in QuickFilter.values)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(f.label),
                  selected: store.quickFilter == f,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => store.setQuickFilter(f),
                ),
              ),
            if (data.helperOn(Helper.smartLists) &&
                store.activeSmartList == null &&
                (_filter != QuickFilter.all || store.liveTagFilter.isNotEmpty))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  avatar: const Icon(Icons.playlist_add, size: 18),
                  label: const Text('Save as list'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => editSmartList(context, store, smartListFromChips(store, _filter)),
                ),
              ),
          ],
        ),
      );

  Widget _taskRow(Task t, int i, DateTime now) {
    final waitingFor = data.isLocked(t) ? data.task(t.afterTaskId)?.title : null;
    final drag = _canDrag;
    final block = _block(t, i, now, waitingFor, drag);
    if (_planDrag) return KeyedSubtree(key: ValueKey(t.id), child: _toPlan(t, block, now));
    return drag
        ? ReorderableDelayedDragStartListener(key: ValueKey(t.id), index: i, child: block)
        : KeyedSubtree(key: ValueKey(t.id), child: block);
  }

  /// Item 101 (1.11.2): a task that can be dragged onto the Day plan in the side panel.
  Widget _toPlan(Task t, Widget block, DateTime now) {
    final item = TrayItem(t, 'From the list');
    final minutes = item.minutes(data);
    return LongPressDraggable<TrayItem>(
      data: item,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          width: 240,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: ageColor(t, data.hoursToRed, byDue: data.colourByDue, now: now).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(12),
            boxShadow: const [BoxShadow(blurRadius: 8, color: Color(0x44000000))],
          ),
          child: Text('${t.title} · ${describeLength(minutes)}',
              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: block),
      child: block,
    );
  }

  Widget _block(Task t, int i, DateTime now, String? waitingFor, bool drag) {
    return Dismissible(
        key: ValueKey('swipe-${t.id}'),
        direction: waitingFor == null ? DismissDirection.horizontal : DismissDirection.endToStart,
        background: const _SwipeBackground(
            color: Color(0xFF2E7D32), icon: Icons.check, alignment: Alignment.centerLeft),
        secondaryBackground: const _SwipeBackground(
            color: Color(0xFFC62828), icon: Icons.delete, alignment: Alignment.centerRight),
        onDismissed: (dir) => dir == DismissDirection.startToEnd ? _complete(t) : _delete(t),
        child: TaskBlock(
          task: t,
          color: waitingFor != null
              ? lockedColor
              : ageColor(t, data.hoursToRed, byDue: data.colourByDue, now: now),
          lockedBy: waitingFor,
          categoryName: data.category(t.categoryId)?.name,
          selected: _selectedId == t.id,
          expanded: _expanded.contains(t.id),
          onTap: () => setState(() => _expanded.contains(t.id) ? _expanded.remove(t.id) : _expanded.add(t.id)),
          onOpen: () => _select(t.id),
          onCheck: () => _complete(t),
          onStep: (s) => _toggleStep(t, s),
          onSkip: store.canSkip(t) ? () => _skip(t) : null,
          onWorked: () => store.toggleWorked(t),
          stageName: t.kanban ? (data.stage(t.stageId) ?? data.stages.firstOrNull)?.name : null,
          boxName: MatrixBox.byId(t.matrixBox) == null ? null : data.boxName(MatrixBox.byId(t.matrixBox)!),
          onBoard: t.kanban ? () => openBoard(stageId: t.stageId) : null,
          onPlan: () => showPlanTimeSheet(context, store, t),
          data: data,
          showCategory: !data.groupByCategory,
          trailing: drag
              ? ReorderableDragStartListener(
                  index: i,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(Icons.drag_handle, color: Color(0x99000000)),
                  ),
                )
              : null,
        ),
    );
  }

  void _toggleStep(Task t, TaskStep s) {
    if (store.toggleStep(t, s)) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
          content: Text('All steps of "${t.title}" done'),
          action: SnackBarAction(label: 'Tick off task', onPressed: () => _complete(t)),
        ));
    }
  }

  /// Item 102: hidden tasks that still need attention, above the list; five at most until opened.
  Widget _stillNeedsYou(List<(Task, String)> breaking, DateTime now) {
    final shown = _allBreaking ? breaking : breaking.take(5).toList();
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF3A2A1E) : const Color(0xFFFFF4EC),
        border: Border.all(color: dark ? const Color(0xFF6A4A33) : const Color(0xFFF1CFB4)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            child: Row(children: [
              Expanded(
                child: Text('Still needs you',
                    style: TextStyle(fontWeight: FontWeight.w600, color: dark ? const Color(0xFFFFC9A0) : const Color(0xFF8A3F12))),
              ),
              Text('from hidden categories', style: TextStyle(fontSize: 12, color: theme.hintColor)),
            ]),
          ),
          for (final (t, why) in shown)
            KeyedSubtree(
              key: ValueKey('b-${t.id}'),
              child: TaskBlock(
                task: t,
                color: ageColor(t, data.hoursToRed, byDue: data.colourByDue, now: now),
                tag: '${data.category(t.categoryId)?.name ?? 'No category'} · $why',
                categoryName: data.category(t.categoryId)?.name,
                selected: _selectedId == t.id,
                expanded: _expanded.contains(t.id),
                onTap: () => setState(() => _expanded.contains(t.id) ? _expanded.remove(t.id) : _expanded.add(t.id)),
                onOpen: () => _select(t.id),
                onCheck: data.isLocked(t) ? null : () => _complete(t),
                onStep: (s) => _toggleStep(t, s),
                onSkip: store.canSkip(t) ? () => _skip(t) : null,
                onWorked: () => store.toggleWorked(t),
                onPlan: () => showPlanTimeSheet(context, store, t),
                data: data,
              ),
            ),
          if (breaking.length > 5)
            TextButton(
              onPressed: () => setState(() => _allBreaking = !_allBreaking),
              child: Text(_allBreaking ? 'Show fewer' : 'and ${breaking.length - 5} more'),
            ),
        ]),
      ),
    );
  }

  Widget? _footer(int hiddenCount, int snoozedCount, [int resting = 0]) {
    final peeking = modeNow.peek && modeNow.mode != null;
    if (hiddenCount == 0 && snoozedCount == 0 && resting <= 0 && !peeking) return null;
    final restingCats = resting <= 0
        ? const <String>{}
        : {
            for (final t in data.active)
              if (!t.habit && modeNow.showOf(data, t) == CatShow.hide) data.category(t.categoryId)?.name ?? 'No category',
          };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Wrap(spacing: 8, children: [
        if (resting > 0)
          TextButton.icon(
            onPressed: () => store.setPeek(true),
            icon: const Icon(Icons.visibility_outlined),
            label: Text('$resting task${resting == 1 ? '' : 's'} in ${restingCats.join(', ')} resting. Peek'),
          ),
        if (peeking)
          TextButton.icon(
            onPressed: () => store.setPeek(false),
            icon: const Icon(Icons.visibility_off_outlined),
            label: Text('Showing everything. Back to ${modeNow.mode!.name}'),
          ),
        if (hiddenCount > 0)
          TextButton.icon(
            onPressed: () {
              store.setTagFilter(const []);
              store.setQuickFilter(QuickFilter.all);
            },
            icon: const Icon(Icons.filter_alt_off_outlined),
            label: Text(store.liveTagFilter.isEmpty
                ? '$hiddenCount more not in "${_filter.label}". Show all'
                : _filter == QuickFilter.all
                    ? '$hiddenCount more without the picked tags. Show all'
                    : '$hiddenCount more hidden by the filters. Show all'),
          ),
        if (snoozedCount > 0)
          TextButton.icon(
            onPressed: () => setState(() => _showSnoozed = !_showSnoozed),
            icon: Icon(_showSnoozed ? Icons.visibility_off : Icons.snooze),
            label: Text(_showSnoozed ? 'Hide snoozed' : 'Snoozed ($snoozedCount)'),
          ),
      ]),
    );
  }
}

/// The box at the bottom for typing a new task. Its own widget so each keystroke only
/// redraws this bar, not the whole list. Shows chips for the date and category it reads
/// out of the words; tap ✕ on a chip to ignore that.
class _AddBar extends StatefulWidget {
  const _AddBar({super.key, required this.store});

  final AppStore store;

  @override
  State<_AddBar> createState() => _AddBarState();
}

class _AddBarState extends State<_AddBar> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  bool _ignoreDate = false;
  bool _ignoreCategory = false;

  /// A category chosen on purpose (heading +, widget, or the chip menu) beats a guess.
  String? _forcedCategory;
  bool _handlingPaste = false;

  /// How the text in the box got there, when not typed (the quick-add widget, voice).
  String? _source;

  AppData get data => widget.store.data;

  @override
  void initState() {
    super.initState();
    _input.addListener(_onChanged);
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (_input.text.isEmpty) {
      _ignoreDate = _ignoreCategory = false;
      // Cleared by hand: whatever is typed next is a new task, not the widget's.
      if (_source != TaskSource.widget) _source = null;
    }
    final lines = splitLines(_input.text);
    if (lines.length > 1 && !_handlingPaste) {
      // Several lines were pasted: offer them as separate tasks.
      _handlingPaste = true;
      _input.clear();
      showAddManyDialog(context, widget.store, lines).whenComplete(() => _handlingPaste = false);
      return;
    }
    setState(() {});
  }

  void focus({String? text, String? categoryId, String? source}) {
    _source = source;
    if (text != null && text.isNotEmpty) _input.text = text;
    if (categoryId != null) _forcedCategory = categoryId;
    _ignoreCategory = false;
    setState(() {});
    _focus.requestFocus();
  }

  /// Item 102: the category the mode puts new tasks in, when it names one that exists.
  String? get _modeCategory {
    final id = modeNow.mode?.newCategory;
    return id == null || id.isEmpty || data.category(id) == null ? null : id;
  }

  /// Item 107: "#words" whose tag chip was ✕'d, so they stay in the name.
  final Set<String> _keepTags = {};

  ParsedInput get _parsed =>
      parseInput(_input.text, data, DateTime.now(), classify: _forcedCategory == null, keepTags: _keepTags);

  void _add() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final p = _parsed;
    final category = _forcedCategory ?? (_ignoreCategory ? null : p.categoryId ?? _modeCategory);
    widget.store.addTask(_ignoreDate ? text : p.title,
        due: _ignoreDate ? null : p.due,
        categoryId: category,
        source: _source ?? TaskSource.typed,
        box: p.box,
        board: p.board,
        gantt: p.gantt,
        star: p.star,
        plan: _ignoreDate ? null : p.plan,
        tags: p.tags);
    _source = null;
    _keepTags.clear();
    _input.clear();
    _ignoreDate = _ignoreCategory = false;
    _forcedCategory = null;
    _focus.requestFocus();
  }

  Future<void> _pickCategory() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Category for this task'),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: const Text('None')),
          for (final cat in data.categories)
            SimpleDialogOption(onPressed: () => Navigator.pop(c, cat.id), child: Text(cat.name)),
        ],
      ),
    );
    if (picked == null) return;
    setState(() {
      _forcedCategory = picked.isEmpty ? null : picked;
      _ignoreCategory = picked.isEmpty;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _input.text.trim().isEmpty ? null : _parsed;
    final due = _ignoreDate ? null : p?.due;
    final plan = _ignoreDate ? null : p?.plan;
    final categoryId = _forcedCategory ?? (_ignoreCategory ? null : p?.categoryId ?? (p == null ? null : _modeCategory));
    final category = data.category(categoryId);
    final showCategoryChip = category != null &&
        (_forcedCategory != null || data.autoCategory != AutoCategory.off || categoryId == _modeCategory);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 4, 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (due != null ||
              showCategoryChip ||
              p?.box != null ||
              p?.board == true ||
              p?.star == true ||
              plan != null ||
              (p?.tags.isNotEmpty ?? false))
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(spacing: 6, children: [
                // Item 64: the "!" words that were picked up.
                if (p?.box case final b?)
                  Chip(
                      avatar: const Icon(Icons.grid_view, size: 18),
                      label: Text('Box: ${data.boxName(b)}'),
                      visualDensity: VisualDensity.compact),
                if (p?.board == true)
                  const Chip(
                      avatar: Icon(Icons.view_kanban_outlined, size: 18),
                      label: Text('On the board'),
                      visualDensity: VisualDensity.compact),
                if (p?.star == true)
                  const Chip(
                      avatar: Icon(Icons.star, size: 18), label: Text('Starred'), visualDensity: VisualDensity.compact),
                if (due != null)
                  InputChip(
                    avatar: const Icon(Icons.event, size: 18),
                    label: Text('Due ${dateTimeFmt.format(due)}'),
                    tooltip: 'Picked from what you typed. Tap ✕ to keep the words instead.',
                    onDeleted: () => setState(() => _ignoreDate = true),
                  ),
                // Item 101: "@14:00 45m" plans a time on the Day plan.
                if (plan != null)
                  InputChip(
                    avatar: const Icon(Icons.view_day_outlined, size: 18),
                    label: Text('Day plan ${DateFormat('EEE HH:mm').format(plan.at)}, '
                        '${describeLength(plan.minutes ?? data.dayPlan.length)}'),
                    tooltip: 'Picked from what you typed. Tap ✕ to keep the words instead.',
                    onDeleted: () => setState(() => _ignoreDate = true),
                  ),
                // Item 107: "#words" that became tags.
                for (final x in p?.tags ?? const <String>[])
                  InputChip(
                    avatar: const Icon(Icons.tag, size: 18),
                    label: Text(x),
                    tooltip: 'A tag from the #word you typed. Tap ✕ to keep the word instead.',
                    onDeleted: () => setState(() => _keepTags.add(x.toLowerCase())),
                    visualDensity: VisualDensity.compact,
                  ),
                if (showCategoryChip)
                  InputChip(
                    avatar: Icon(
                        _forcedCategory != null
                            ? Icons.label
                            : p?.source == CategorySource.learned
                                ? Icons.auto_awesome
                                : Icons.label_outline,
                        size: 18),
                    label: Text(category.name),
                    tooltip: switch (p?.source) {
                      _ when _forcedCategory != null => 'Category for this task. Tap to change.',
                      CategorySource.learned => 'Guessed from similar tasks. Tap to change, ✕ to drop.',
                      CategorySource.keyword => 'Matched a keyword in Settings. Tap to change, ✕ to drop.',
                      _ => 'From the #tag you typed. Tap to change, ✕ to drop.',
                    },
                    onPressed: _pickCategory,
                    onDeleted: () => setState(() {
                      _forcedCategory = null;
                      _ignoreCategory = true;
                    }),
                  ),
              ]),
            ),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _input,
                focusNode: _focus,
                textCapitalization: TextCapitalization.sentences,
                // Not a strict single-line field, so a pasted list keeps its line breaks
                // (and is offered as several tasks); Enter still adds the task.
                minLines: 1,
                maxLines: 3,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  hintText: 'Add a task… (e.g. "Call bank tomorrow 5pm #home")',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _add(),
              ),
            ),
            IconButton.filled(onPressed: _add, icon: const Icon(Icons.add)),
          ]),
        ]),
      ),
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({required this.color, required this.icon, required this.alignment});

  final Color color;
  final IconData icon;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: alignment,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        child: Icon(icon, color: Colors.white),
      );
}

Future<void> exportCsv(BuildContext context, AppStore store) async {
  final messenger = ScaffoldMessenger.of(context);
  // BOM so Excel reads the file as UTF-8.
  final bytes = Uint8List.fromList(utf8.encode('﻿${buildCsv(store.data)}'));
  final name = 'tasks_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv';
  try {
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export tasks',
      fileName: name,
      bytes: bytes,
      mimeType: 'text/csv',
    );
    if (saved == null) return;
    messenger.showSnackBar(SnackBar(content: Text('Exported $name')));
    // Board history goes in a second file, one row per move.
    final moves = buildMovesCsv(store.data);
    if (moves == null) {
      await _exportEmails(store, messenger);
      return;
    }
    final movesName = 'kanban_moves_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv';
    final savedMoves = await FilePicker.saveFile(
      dialogTitle: 'Export Kanban board moves',
      fileName: movesName,
      bytes: Uint8List.fromList(utf8.encode('\uFEFF$moves')),
      mimeType: 'text/csv',
    );
    if (savedMoves != null) messenger.showSnackBar(SnackBar(content: Text('Exported $name and $movesName')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
  }
  await _exportEmails(store, messenger);
}

/// Item 121: one file with a row per task for data projects, after asking whether names go in.
Future<void> exportMl(BuildContext context, AppStore store) async {
  final messenger = ScaffoldMessenger.of(context);
  final titles = await showDialog<bool>(context: context, builder: (_) => MlExportDialog(data: store.data));
  if (titles == null) return;
  final name = 'task_data_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv';
  try {
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export for analysis',
      fileName: name,
      bytes: Uint8List.fromList(utf8.encode('\uFEFF${buildMlCsv(store.data, titles: titles)}')),
      mimeType: 'text/csv',
    );
    if (saved != null) messenger.showSnackBar(SnackBar(content: Text('Exported $name')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
  }
}

/// What the analysis export holds; gives back whether task names go in, or null when cancelled.
class MlExportDialog extends StatefulWidget {
  const MlExportDialog({super.key, required this.data});

  final AppData data;

  @override
  State<MlExportDialog> createState() => _MlExportDialogState();
}

class _MlExportDialogState extends State<MlExportDialog> {
  bool _titles = true;

  @override
  Widget build(BuildContext context) {
    final n = mlCounts(widget.data);
    return AlertDialog(
      title: const Text('Export for analysis'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('One CSV file with a row per task: estimate and real time, focus sessions and modes, dates, '
            'steps, board stages and whether it was on time. Ready for pandas, R or Excel.'),
        const SizedBox(height: 8),
        Text('${n.rows} task${n.rows == 1 ? '' : 's'}, ${n.finished} finished, '
            '${n.timed} with both an estimate and a real time.'),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Include task names'),
          subtitle: const Text('Notes, places, people and emails are never in it'),
          value: _titles,
          onChanged: (v) => setState(() => _titles = v ?? true),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, _titles), child: const Text('Export')),
      ],
    );
  }
}

/// Emails kept on tasks go in a file of their own (item 63), and so do Day plan times (item 101).
Future<void> _exportEmails(AppStore store, ScaffoldMessengerState messenger) async {
  await _exportDayPlan(store, messenger);
  final emails = buildEmailsCsv(store.data);
  if (emails == null) return;
  final emailsName = 'task_emails_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv';
  try {
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export emails kept on tasks',
      fileName: emailsName,
      bytes: Uint8List.fromList(utf8.encode('\uFEFF$emails')),
      mimeType: 'text/csv',
    );
    if (saved != null) messenger.showSnackBar(SnackBar(content: Text('Exported $emailsName')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
  }
}

Future<void> _exportDayPlan(AppStore store, ScaffoldMessengerState messenger) async {
  final plan = buildDayPlanCsv(store.data);
  if (plan == null) return;
  final name = 'day_plan_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv';
  try {
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export Day plan times',
      fileName: name,
      bytes: Uint8List.fromList(utf8.encode('\uFEFF$plan')),
      mimeType: 'text/csv',
    );
    if (saved != null) messenger.showSnackBar(SnackBar(content: Text('Exported $name')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
  }
}

/// Item 81: the line between the two panes. Drag it sideways to resize them; double-tap to go
/// back to the usual widths.
class _PaneDivider extends StatelessWidget {
  const _PaneDivider({required this.onDrag, required this.onEnd, required this.onReset, this.closed = false});

  /// The pane is shut: this is the handle on the right edge (tap or drag left to open it).
  final bool closed;

  static const width = 16.0;

  final ValueChanged<double> onDrag;
  final VoidCallback onEnd;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: Semantics(
        label: closed ? 'Open the side panel' : 'Drag to resize the panes; drag to the right edge to hide the side panel',
        button: closed,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) => onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) => onEnd(),
          onDoubleTap: closed ? null : onReset,
          onTap: closed ? onReset : null,
          child: SizedBox(
            width: width,
            child: Stack(alignment: Alignment.center, children: [
              VerticalDivider(width: 1, color: scheme.outlineVariant),
              Container(
                width: 6,
                height: 40,
                decoration: BoxDecoration(color: scheme.outline, borderRadius: BorderRadius.circular(3)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
