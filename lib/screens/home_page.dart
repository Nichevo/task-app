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
import '../widgets/mouse_drag.dart';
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
import 'summary_page.dart';
import 'table_page.dart';
import 'task_page.dart';
import 'week_plan_page.dart';
import '../widgets/tag_widgets.dart';
import '../tags.dart';
import '../smart_lists.dart';
import '../widgets/smart_list_drawer.dart';
import 'smart_list_page.dart';
import '../desktop.dart';
import '../widgets/command_box.dart';
import '../widgets/desk_sidebar.dart';
import '../widgets/task_menu.dart';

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

  /// Item 124, on a computer: the task the keyboard acts on (ringed), its place in the list, and
  /// the tasks picked with Ctrl or Shift and a click.
  String? _cursor;
  int _cursorAt = 0;
  final _picked = <String>{};

  /// Item 124: the category picked in the sidebar ('' = no category), or null for all.
  String? _category;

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
    _keys.dispose();
    _viewNow.dispose();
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
    _backToTasks();
    _select(id);
  }

  /// Puts the cursor in the add box (e.g. from the quick-add widget), with [text] filled in
  /// and [categoryId] already chosen.
  void focusAdd({String? text, String? categoryId, String? source}) {
    if (isComputer) _backToTasks();
    // Item 124: beside the list the open task can stay.
    if (!isComputer || !(_wasWide ?? false)) _select(null);
    // Item 114: the simple view has no add box, so adding (a widget, a share) leaves it.
    if (store.simpleView) {
      store.setSimpleView(false);
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => _addBar.currentState?.focus(text: text, categoryId: categoryId, source: source));
      return;
    }
    _addBar.currentState?.focus(text: text, categoryId: categoryId, source: source);
  }

  /// Item 128: the tasks as a table, on a computer.
  void openTable() => _openView(
      DeskView.table,
      ScaffoldMessenger(
        key: _tableNotes,
        child: TablePage(store: store, commands: _do, onAdd: _addIn, onPlan: _planTasks, onKey: _taskKey),
      ));

  /// The table keeps its notes above the bar for the selected rows.
  final _tableNotes = GlobalKey<ScaffoldMessengerState>();

  ScaffoldMessengerState get _notes {
    final table = _tableNotes.currentContext;
    return table != null && (ModalRoute.of(table)?.isCurrent ?? false)
        ? _tableNotes.currentState!
        : ScaffoldMessenger.of(context);
  }

  /// Suggests times today for these tasks on the Day plan; one alone gets a time picked by hand.
  void _planTasks(List<Task> tasks) => tasks.length == 1
      ? _do.plan(tasks.single)
      : _openView(
          DeskView.dayPlan,
          CalendarPage(store: store, mode: 'day', autoPlan: true, planOnly: {for (final t in tasks) t.id}));

  void openCalendar(DateTime? day) => _openView(DeskView.calendar, CalendarPage(store: store, initialDay: day));

  /// Item 101: the Day plan (the Calendar's Day mode).
  void openDayPlan([DateTime? day, bool autoPlan = false]) =>
      _openView(DeskView.dayPlan, CalendarPage(store: store, mode: 'day', initialDay: day, autoPlan: autoPlan));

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
          _nav.pop();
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
          _nav.pop();
          openDayPlan(d);
        },
      ));

  void openStats() => _openView(DeskView.stats, StatsPage(store: store));

  /// Item 133: the work summary, on a computer.
  void openSummary() => _openView(DeskView.summary, SummaryPage(store: store));

  /// Item 130: the week planner, on a computer.
  void openWeekPlan([bool autoPlan = false]) => _openView(
      DeskView.week,
      WeekPlanPage(store: store, onDay: openDayPlan, onUndoable: _undoable, autoPlan: autoPlan));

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
    _backToTasks();
    openFocus(_pageContext, store);
  }

  void openBoard({String? stageId}) => _openView(DeskView.board, KanbanPage(store: store, initialStage: stageId));

  /// The archive: in the right-hand pane on wide screens, its own page otherwise.
  void openArchive() {
    if (!(_wasWide ?? MediaQuery.sizeOf(context).width >= _twoPaneWidth)) return _open(context, ArchivePage(store: store));
    store.showPanel(PanelView.archive);
    // Item 124: it may be asked for from another view on a computer, or with the panel hidden.
    if (isComputer) {
      _backToTasks();
      store.setPanelClosed(false);
    }
    _select(null);
  }

  void openGantt({String? categoryId}) =>
      _openView(DeskView.gantt, GanttPage(store: store, initialCategory: categoryId == null || categoryId.isEmpty ? null : categoryId));

  void openAchievements() => _open(context, AchievementsPage(store: store));

  void openHabits() => _open(context, HabitsPage(store: store));

  void openMatrix({MatrixBox? box}) => _openView(DeskView.matrix, MatrixPage(store: store, initialBox: box));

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
    if (isComputer) _gone([t]);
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
    if (isComputer) _gone([t]);
    _snack('Deleted "${t.title}"', () => store.undelete(t, index));
  }

  void _snack(String text, VoidCallback undo) {
    _undoable(text, undo);
    _notes
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(text),
        // Item 124: on a computer it goes away by itself, as Ctrl Z still undoes.
        persist: isComputer ? false : null,
        duration: Duration(seconds: isComputer ? 7 : 4),
        action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              _undo = null;
              undo();
            }),
      ));
  }

  void _open(BuildContext context, Widget page) =>
      (_inner.currentState ?? Navigator.of(context)).push(MaterialPageRoute(builder: (_) => page));

  /// Wide enough (unfolded Fold, tablet, wide window) to show two panes.
  static const _twoPaneWidth = 600.0;

  void _select(String? id) => setState(() {
        _selectedId = id;
        if (isComputer && id != null) _moveCursorTo(id);
      });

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
            // Item 124: a category picked in the sidebar shows even when the mode has it Quiet.
            (_category != null ? show == CatShow.show : modeNow.showOf(data, t) == show) &&
            passesFilter(t, _filter, now) &&
            passesTagFilter(t, store.liveTagFilter) &&
            _inList(t, now) &&
            !(data.kanbanHideFromList && t.kanban));
    return sortTasks(shown.toList(), data, now);
  }

  /// Item 114 (11): whether [t] is on the smart list picked in the ☰ menu (true when none is),
  /// and in the category picked in the sidebar.
  bool _inList(Task t, DateTime now) {
    if (_category case final c?) {
      if (c.isEmpty ? data.category(t.categoryId) != null : t.categoryId != c) return false;
    }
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

  /// One category on its own needs no headings.
  bool get _grouped => data.groupByCategory && _category == null;

  List<_Row> _shownRows(DateTime now) {
    final tasks = _visibleTasks(now);
    if (!_grouped) return [for (final t in tasks) _TaskRow(t)];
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
    if (_grouped) {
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
  Widget build(BuildContext context) => isComputer ? _desk(context) : _tasksView(context);

  /// The task list with what is open beside it (or on its own on a narrow screen).
  Widget _tasksView(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        // Forget a selection whose task was deleted (e.g. on another device).
        final open = data.task(_selectedId);
        if (open == null) _selectedId = null;
        return LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= _twoPaneWidth;
          _unfolded(wide);
          _syncCursor();
          // Item 124: room for the list, the open task and the side panel together.
          _three = isComputer && box.maxWidth >= _threePaneWidth;
          if (_three && open != null) return _threePanes(context, box.maxWidth, open);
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
                  ? SidePanel(
                      key: isComputer ? _sideKey : null,
                      store: store, onOpen: (t) => _select(t.id), onHide: isComputer ? () => store.setPanelClosed(true) : null)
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

  /// The side panel shows the Day plan: pressing and holding a task (or just dragging it with a
  /// mouse) takes it to a time there (the handle on the right still reorders the list).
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

  // --- On a computer (item 124): the sidebar, three columns, the keyboard and the menu ---

  /// From this window width the sidebar shows, and from this width beside it the list, the open
  /// task and the side panel fit together, each at least [_leastPane] wide.
  static const _sidebarFrom = 900.0, _threePaneWidth = 1000.0, _leastPane = 300.0;

  /// The pages open beside the sidebar; the task list is the first.
  final _inner = GlobalKey<NavigatorState>();
  final _sideKey = GlobalKey();
  final _list = GlobalKey<ScaffoldState>();
  final _menuHost = GlobalKey<TaskMenuHostState>();
  late final _keys = FocusScopeNode(debugLabel: 'Task Blocks keys');
  final _viewNow = ValueNotifier(DeskView.tasks);
  late final _observer = _ViewObserver((v) {
    _viewNow.value = v;
    store.setDeskView(v.name);
  });

  /// The window is wide enough for the sidebar, and it is showing.
  bool _deskWide = false;
  bool get _sidebarOn => _deskWide && !store.sidebarHidden;

  /// There is room for three columns.
  bool _three = false;

  /// The shares of the width while a line between the three columns is dragged.
  double? _dragList, _dragSide;

  late final _do = TaskCommands(
    store: store,
    context: () => _pageContext,
    onOpen: (t) {
      if (_viewNow.value == DeskView.tasks) return openTask(t.id);
      _open(context, TaskPage(store: store, task: t));
    },
    onDone: (deed) => _snack(deed.said, deed.undo),
    onGone: _gone,
    onUndoable: _undoable,
  );

  NavigatorState get _nav => _inner.currentState ?? Navigator.of(context);
  BuildContext get _pageContext => _inner.currentContext ?? context;

  void _backToTasks() {
    Navigator.of(context).popUntil((r) => r.isFirst);
    _inner.currentState?.popUntil((r) => r.isFirst);
  }

  /// Opens one of the main views: beside the sidebar on a computer, in place of the view that was
  /// open; on top of the list elsewhere.
  void _openView(DeskView v, Widget page) {
    if (_inner.currentState == null) return _open(context, page);
    _backToTasks();
    _nav.push(_ViewRoute(v, page));
  }

  /// A click on a view in the sidebar, or Ctrl and its number.
  void _goTo(DeskView v) {
    if (v != DeskView.tasks && _viewNow.value == v) {
      _nav.popUntil((r) => r.settings.name == v.name || r.isFirst);
      return;
    }
    switch (v) {
      case DeskView.tasks:
        _showOnly();
      case DeskView.table:
        openTable();
      case DeskView.board:
        openBoard();
      case DeskView.matrix:
        openMatrix();
      case DeskView.gantt:
        openGantt();
      case DeskView.calendar:
        openCalendar(null);
      case DeskView.dayPlan:
        openDayPlan();
      case DeskView.week:
        openWeekPlan();
      case DeskView.stats:
        openStats();
      case DeskView.summary:
        openSummary();
    }
  }

  /// The task list with just a category ('' = no category) or a smart list, or everything.
  void _showOnly({String? category, SmartList? list}) {
    _backToTasks();
    setState(() {
      _category = category;
      _picked.clear();
    });
    if (store.activeSmartList?.id != list?.id) store.setSmartList(list?.id);
    if (list?.opens == 'board') openBoard();
    if (list?.opens == 'matrix') openMatrix();
  }

  /// Opens the view that was open when the app was closed (once the settings are loaded).
  void restoreView() {
    final v = DeskView.byName(store.deskView);
    if (!isComputer || !store.pcChoices.reopen) return;
    if (v == null || v == DeskView.tasks || !DeskView.shown.contains(v)) return;
    if (_selectedId == null && _viewNow.value == DeskView.tasks) _goTo(v);
  }

  /// Closes a menu or sheet of the page beside the sidebar. A click on that page does it by itself,
  /// but what the page opens does not reach over the sidebar.
  void _shutMenu() {
    final top = _observer.top;
    if (top is PopupRoute && top.barrierDismissible) _nav.maybePop();
  }

  Widget _desk(BuildContext context) => FocusScope(
        node: _keys,
        autofocus: true,
        onKeyEvent: _onKey,
        child: TaskMenuHost(
          key: _menuHost,
          commands: _do,
          child: ListenableBuilder(
            listenable: Listenable.merge([store, _viewNow]),
            builder: (context, pages) => LayoutBuilder(builder: (context, box) {
              _deskWide = box.maxWidth >= _sidebarFrom;
              final media = MediaQuery.of(context);
              final width = box.maxWidth - (_sidebarOn ? DeskSidebar.width + 1 : 0);
              return Row(children: [
                if (_sidebarOn) ...[
                  SizedBox(
                    width: DeskSidebar.width,
                    child: Listener(
                      onPointerDown: (_) => _shutMenu(),
                      child: DeskSidebar(
                        store: store,
                        view: _viewNow.value,
                        category: _category,
                        onView: _goTo,
                        onCategory: (id) => _showOnly(category: id),
                        onList: (l) => _showOnly(list: l),
                        onFind: openCommandBox,
                        onSettings: openSettings,
                        onHide: () => store.setSidebarHidden(true),
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                ],
                // The pages lay themselves out for the room they have, not for the whole window.
                Expanded(
                  child: MediaQuery(
                    data: media.copyWith(size: Size(width, media.size.height)),
                    // Notes at the bottom then show once, not in the list and the open task both.
                    child: Scaffold(resizeToAvoidBottomInset: false, body: pages),
                  ),
                ),
              ]);
            }),
            child: Navigator(
              key: _inner,
              observers: [_observer],
              pages: [
                MaterialPage<void>(
                  key: const ValueKey('tasks'),
                  name: DeskView.tasks.name,
                  child: Builder(builder: _tasksView),
                ),
              ],
              onDidRemovePage: (_) {},
            ),
          ),
        ),
      );

  /// Item 131: the task list with only what is overdue, from a pop-up on a PC.
  void openOverdue() {
    _backToTasks();
    store.setQuickFilter(QuickFilter.overdue);
  }

  void openSettings() {
    _backToTasks();
    _open(context, SettingsPage(store: store));
  }

  /// The list, the open task and the side panel side by side, with a line to drag between each.
  Widget _threePanes(BuildContext context, double width, Task open) {
    final closed = store.panelClosed && _dragSide == null;
    final least = _leastPane / width;
    final usual = _dragSide ??
        max(store.deskPanelShare ?? AppStore.deskPanelUsual, store.panelView == PanelView.matrix ? 0.38 : 0.0);
    final side = closed ? 0.0 : usual.clamp(_dragSide == null ? least : 0.0, 1 - 2 * least).toDouble();
    final room = 1 - least - (closed ? 0 : max(side, least));
    final share = (_dragList ?? store.deskListShare ?? AppStore.deskListUsual + (closed ? 0.1 : 0)).clamp(least, room).toDouble();
    final listWidth = width * share - _PaneDivider.width / 2;
    _planDrag = !closed && store.panelView == PanelView.dayPlan && store.shownPanelViews.contains(PanelView.dayPlan);
    return Row(children: [
      SizedBox(width: listWidth, child: _listScaffold(context, true, listWidth)),
      _PaneDivider(
        label: 'Drag to resize the task list',
        onDrag: (dx) => setState(() => _dragList = (_dragList ?? share) + dx / width),
        onEnd: () {
          final raw = _dragList ?? share;
          _dragList = null;
          store.setDeskShares(list: raw.clamp(least, room).toDouble(), panel: store.deskPanelShare);
        },
        onReset: () => store.setDeskShares(list: null, panel: store.deskPanelShare),
      ),
      Expanded(
        child: Column(children: [
          Container(
            height: 6,
            color: data.isLocked(open)
                ? lockedColor
                : ageColor(open, data.hoursToRed, byDue: data.colourByDue, now: DateTime.now()),
          ),
          Expanded(child: TaskPage(key: ValueKey(open.id), store: store, task: open, onClose: () => _select(null))),
        ]),
      ),
      _PaneDivider(
        closed: closed,
        onDrag: (dx) => setState(() => _dragSide = max(0.0, (_dragSide ?? side) - dx / width)),
        onEnd: () {
          final raw = _dragSide ?? side;
          setState(() => _dragSide = null);
          if (raw < _closeBelow) return store.setPanelClosed(true);
          store.panelClosed = false;
          store.setDeskShares(list: store.deskListShare, panel: max(raw, least));
        },
        onReset: () => closed
            ? store.setPanelClosed(false)
            : store.setDeskShares(list: store.deskListShare, panel: null),
      ),
      if (!closed)
        SizedBox(
          width: max(0, width * side - _PaneDivider.width / 2),
          child: SidePanel(
              key: _sideKey, store: store, onOpen: (t) => _select(t.id), onHide: () => store.setPanelClosed(true)),
        ),
    ]);
  }

  /// The tasks in the list from top to bottom, without the ones under folded headings.
  List<Task> _rowTasks() => [
        for (final r in _rows(DateTime.now()))
          if (r is _TaskRow) r.task,
      ];

  bool get _several => _picked.length > 1;

  /// What the keys and the menu act on: the tasks picked, or the one with the ring.
  List<Task> get _targets => [
        for (final t in _rowTasks())
          if (_several ? _picked.contains(t.id) : t.id == _cursor) t,
      ];

  void _moveCursorTo(String id) {
    final at = _rowTasks().indexWhere((t) => t.id == id);
    if (at < 0) return;
    _cursor = id;
    _cursorAt = at;
    if (!_picked.contains(id)) _picked.clear();
  }

  /// Keeps the ring on a task that is still in the list: the one now in its place when it has
  /// gone (ticked off, deleted, or hidden by a filter).
  void _syncCursor() {
    if (!isComputer || _cursor == null) return;
    if (_category case final c? when c.isNotEmpty && data.category(c) == null) _category = null;
    final rows = _rowTasks();
    _picked.retainAll({for (final t in rows) t.id});
    final at = rows.indexWhere((t) => t.id == _cursor);
    if (at >= 0) {
      _cursorAt = at;
    } else {
      _cursor = rows.isEmpty ? null : rows[_cursorAt.clamp(0, rows.length - 1)].id;
    }
  }

  /// These tasks have just left the list: when one was open, the next one opens in its place.
  void _gone(List<Task> tasks) {
    if (!tasks.any((t) => t.id == _selectedId)) return;
    setState(() {
      _syncCursor();
      _selectedId = _three && _viewNow.value == DeskView.tasks ? _cursor : null;
    });
  }

  /// A click on a task: with three columns it opens beside the list, otherwise it unfolds. With
  /// Ctrl it joins the tasks picked, with Shift so do all from the ringed one.
  void _click(Task t) {
    setState(() {
      final rows = _rowTasks();
      final from = rows.indexWhere((r) => r.id == _cursor), to = rows.indexWhere((r) => r.id == t.id);
      if (HardwareKeyboard.instance.isShiftPressed && from >= 0 && to >= 0) {
        _picked
          ..clear()
          ..addAll([for (final r in rows.sublist(min(from, to), max(from, to) + 1)) r.id]);
        return;
      }
      if (commandHeld) {
        if (_picked.isEmpty && _cursor != null) _picked.add(_cursor!);
        _picked.contains(t.id) ? _picked.remove(t.id) : _picked.add(t.id);
        final left = _picked.contains(t.id) ? t.id : _picked.firstOrNull;
        if (left != null) {
          _cursor = left;
          _cursorAt = rows.indexWhere((r) => r.id == left);
        }
        if (!_several) _picked.clear();
        return;
      }
      _picked.clear();
      _moveCursorTo(t.id);
      if (_three) {
        _selectedId = t.id;
      } else {
        _expanded.contains(t.id) ? _expanded.remove(t.id) : _expanded.add(t.id);
      }
    });
  }

  void _openMenu(Task t, Offset at) {
    // A right-click on one of the tasks picked is for all of them; on another, just for that one.
    if (!(_several && _picked.contains(t.id))) {
      setState(() {
        _picked.clear();
        _moveCursorTo(t.id);
      });
    }
    _menuHost.currentState?.open(_several ? _targets : [t], at);
  }

  void _step(int by) {
    final rows = _rowTasks();
    if (rows.isEmpty) return;
    final at = rows.indexWhere((t) => t.id == _cursor);
    final next = at < 0 ? (by > 0 ? 0 : rows.length - 1) : (at + by).clamp(0, rows.length - 1);
    setState(() {
      _picked.clear();
      _cursor = rows[next].id;
      _cursorAt = next;
      // The open task goes along.
      if (_three && _selectedId != null) _selectedId = _cursor;
    });
  }

  /// The last change made from the list, the menu or the keyboard, for Ctrl Z.
  (String, VoidCallback)? _undo;

  void _undoable(String said, VoidCallback undo) => _undo = (said, undo);

  void _undoLast() {
    final last = _undo;
    _undo = null;
    last?.$2();
    _notes
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(last == null ? 'Nothing to undo' : 'Undone: ${last.$1}')));
  }

  /// Whether a text box has the keyboard.
  static bool get _typing {
    final at = FocusManager.instance.primaryFocus?.context;
    return at != null && (at.widget is EditableText || at.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final once = e is KeyDownEvent;
    final keyboard = HardwareKeyboard.instance;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.f1) {
      if (once) openShortcuts();
      return KeyEventResult.handled;
    }
    // Ctrl with Alt is AltGr, which types letters on some keyboards.
    if (commandHeld) {
      if (keyboard.isAltPressed || keyboard.isShiftPressed || !once) return KeyEventResult.ignored;
      final digit = key.keyId - LogicalKeyboardKey.digit1.keyId;
      final VoidCallback? run = switch (key) {
        LogicalKeyboardKey.keyN => focusAdd,
        LogicalKeyboardKey.keyK => openCommandBox,
        LogicalKeyboardKey.keyF => _find,
        LogicalKeyboardKey.keyB => toggleSidebar,
        // In a text box Ctrl Z undoes the typing.
        LogicalKeyboardKey.keyZ when !_typing => _undoLast,
        _ when digit >= 0 && digit < DeskView.shown.length => () => _goTo(DeskView.shown[digit]),
        _ => null,
      };
      if (run == null) return KeyEventResult.ignored;
      _menuHost.currentState?.close();
      run();
      return KeyEventResult.handled;
    }
    if (keyboard.isAltPressed || keyboard.isShiftPressed || keyboard.isMetaPressed || keyboard.isControlPressed) {
      return KeyEventResult.ignored;
    }
    final menu = _menuHost.currentState;
    if (menu != null && menu.isOpen) {
      if (key == LogicalKeyboardKey.escape) {
        menu.close();
        return KeyEventResult.handled;
      }
      if (!once || _picksInMenu(key) || !_taskKey(key, menu.tasks)) return KeyEventResult.ignored;
      menu.close();
      return KeyEventResult.handled;
    }
    // A page, a sheet or a menu is open over the list.
    if (_nav.canPop()) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.escape) {
      if (_searchFocus.hasFocus) {
        _closeSearch();
      } else if (_typing) {
        FocusManager.instance.primaryFocus?.unfocus();
      } else if (_picked.isNotEmpty) {
        setState(_picked.clear);
      } else if (_searching) {
        _closeSearch();
      } else if (_selectedId != null) {
        _select(null);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    // Keys on their own are for the list, so not while typing or with a button picked by Tab.
    if (FocusManager.instance.primaryFocus is! FocusScopeNode || store.simpleView) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowUp) {
      _step(key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      return KeyEventResult.handled;
    }
    return once && _taskKey(key, _targets) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// Keys that work the menu itself while it is open.
  static bool _picksInMenu(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter || key == LogicalKeyboardKey.space;

  /// The keys that do something to [tasks]. False when [key] isn't one of them.
  bool _taskKey(LogicalKeyboardKey key, List<Task> tasks) {
    if (tasks.isEmpty) return false;
    final one = tasks.length == 1 ? tasks.single : null;
    switch (key) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter when one != null:
        _do.onOpen(one);
      case LogicalKeyboardKey.space:
        _do.tickOff(tasks);
      case LogicalKeyboardKey.keyD:
        _do.pickDue(tasks);
      case LogicalKeyboardKey.keyP when one != null:
        _do.plan(one);
      case LogicalKeyboardKey.keyW:
        _do.worked(tasks);
      case LogicalKeyboardKey.keyF when one != null:
        _do.focus(one);
      case LogicalKeyboardKey.keyS:
        _do.star(tasks);
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace:
        _do.delete(tasks);
      case LogicalKeyboardKey.contextMenu:
        final at = _ringContext;
        final box = at != null && at.mounted ? at.findRenderObject() as RenderBox? : null;
        if (box == null || !box.hasSize) return false;
        _menuHost.currentState?.open(tasks, box.localToGlobal(Offset(48, box.size.height)), byKey: true);
      default:
        return false;
    }
    return true;
  }

  /// The block with the ring, so the Menu key can open the menu beside it.
  BuildContext? _ringContext;

  /// Ctrl B: the sidebar, or the ☰ menu in a window too narrow for it.
  void toggleSidebar() {
    if (_deskWide) return store.setSidebarHidden(!store.sidebarHidden);
    final list = _list.currentState;
    if (list != null && list.hasDrawer && !_nav.canPop()) list.isDrawerOpen ? list.closeDrawer() : list.openDrawer();
  }

  /// Ctrl F: the search box over the list, or the page that searches everything from other views.
  void _find() {
    if (_nav.canPop()) {
      _open(context, SearchPage(store: store));
      return;
    }
    if (store.simpleView) store.setSimpleView(false);
    setState(() => _searching = true);
    _searchFocus.requestFocus();
  }

  Future<void> openShortcuts() => showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: const Color(0x550F1E1B),
        transitionDuration: const Duration(milliseconds: 120),
        pageBuilder: (_, _, _) => const ShortcutsSheet(),
      );

  /// Ctrl K: find a task, add one, or do something.
  Future<void> openCommandBox() => showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: const Color(0x6B0F1E1B),
        transitionDuration: const Duration(milliseconds: 100),
        pageBuilder: (_, _, _) => CommandBox(
          store: store,
          first: _targets.isEmpty ? _rowTasks() : {..._targets, ..._rowTasks()}.toList(),
          onOpen: (t) => openTask(t.id),
          onAdd: _addTyped,
          onSearch: (text) => _open(context, SearchPage(store: store, initialQuery: text)),
          actions: _boxActions,
          places: _boxPlaces(),
        ),
      );

  List<Command> _boxActions(Task? t) => [
        if (t != null && t.closedAt == null)
          Command(Icons.timer_outlined, 'Start the focus timer on ${t.title}', () => _do.focus(t), hint: 'F'),
        if (data.helperOn(Helper.planMyDay))
          Command(Icons.view_day_outlined, 'Plan my day', () => openDayPlan(null, true)),
        if (data.helperOn(Helper.planMyDay) && modeNow.toolOn(ModeTool.dayPlan))
          Command(Icons.view_week_outlined, 'Plan my week', () => openWeekPlan(true)),
        if (data.helperOn(Helper.projectTemplates))
          Command(Icons.add, 'New task from template', openNewFromTemplate),
        if (data.helperOn(Helper.wrapUp)) Command(Icons.nights_stay_outlined, 'Wrap up the day', openWrapUp),
        if (t != null && t.closedAt == null && !data.isLocked(t))
          Command(Icons.check_box_outlined, 'Tick off ${t.title}', () => _do.tickOff([t]), hint: 'Space'),
        if (data.helperOn(Helper.whatNow))
          Command(Icons.my_location_outlined, 'What should I do now?', openWhatNow, words: 'next suggest'),
        if (data.helperOn(Helper.weeklyReview)) Command(Icons.event_repeat, 'Weekly review', openWeeklyReview),
        for (final m in data.modes)
          if (m.id != modeNow.mode?.id)
            Command(modeIcon(m.icon), 'Switch to ${m.name} mode', () => _switchMode(m.id), words: 'focus change'),
        if (modeNow.mode != null)
          Command(modeIcon('all'), 'Switch to Everything', () => _switchMode(everythingId), words: 'focus mode change'),
        Command(Icons.content_paste, 'Paste a list', _pasteList, words: 'several tasks'),
        Command(data.groupByCategory ? Icons.list : Icons.folder_outlined,
            data.groupByCategory ? 'Show as one list' : 'Group by category', store.toggleGroupByCategory),
        Command(Icons.view_sidebar_outlined, store.sidebarHidden ? 'Show the sidebar' : 'Hide the sidebar', toggleSidebar,
            hint: keyHint('B')),
        Command(Icons.keyboard_outlined, 'Keyboard shortcuts', openShortcuts, hint: 'F1', words: 'keys help'),
        if (store.dropbox != null) Command(Icons.sync, 'Sync with Dropbox now', store.sync),
        Command(Icons.upload_file_outlined, 'Import from CSV', () => importCsv(context, store)),
        Command(Icons.download_outlined, 'Export to CSV', () => exportCsv(context, store)),
        Command(Icons.download_outlined, 'Export for analysis', () => exportMl(context, store), words: 'ml data csv'),
      ];

  List<Command> _boxPlaces() => [
        for (final (i, v) in DeskView.shown.indexed)
          Command(v.icon, v.label, () => _goTo(v),
              hint: i < 9 ? keyHint('${i + 1}') : '',
              words: v == DeskView.summary ? 'report update email word weekly status' : ''),
        if (modeNow.toolOn(ModeTool.habits)) Command(Icons.repeat_on_outlined, 'Habits', openHabits),
        if (modeNow.toolOn(ModeTool.achievements)) Command(Icons.emoji_events_outlined, 'Achievements', openAchievements),
        Command(Icons.archive_outlined, 'Archive', openArchive, words: 'done finished'),
        if (modeNow.toolOn(ModeTool.starred))
          Command(Icons.star_outline, 'Starred emails', () => _open(context, StarredPage(store: store)), words: 'gmail'),
        Command(Icons.timer_outlined, 'Focus timer', openFocusTimer, words: 'pomodoro'),
        Command(Icons.settings_outlined, 'Settings', openSettings, words: 'options preferences'),
        for (final c in data.categories)
          Command(Icons.folder_outlined, c.name, () => _showOnly(category: c.id), detail: 'Category'),
        if (data.helperOn(Helper.smartLists))
          for (final l in data.smartLists)
            Command(Icons.playlist_add_check, l.name, () => _showOnly(list: l), detail: 'My list'),
      ];

  void _switchMode(String id) =>
      store.chooseMode(id, until: nextScheduleChange(data.modeSchedule, DateTime.now()));

  /// Adds a task typed in the command box, reading dates, #categories and the rest as the add box does.
  void _addTyped(String text) => _addIn(text, _newCategory);

  /// [here] is the category it goes in when the words don't say.
  Task _addIn(String text, String? here) {
    final p = parseInput(text, data, DateTime.now(), classify: here == null);
    final t = store.addTask(p.title,
        due: p.due,
        categoryId: p.categoryId ?? here ?? modeCategory(data),
        box: p.box,
        board: p.board,
        gantt: p.gantt,
        star: p.star,
        plan: p.plan,
        tags: p.tags);
    setState(() => _moveCursorTo(t.id));
    _snack('Added "${t.title}"', () => store.delete(store.data.task(t.id) ?? t));
    return t;
  }

  /// The category picked in the sidebar, which new tasks go in.
  String? get _newCategory => (_category ?? '').isEmpty ? null : _category;

  /// The heading over the list beside the sidebar: what it shows, and how many.
  Widget _listTitle(DateTime now) {
    final list = store.activeSmartList;
    final name = _category != null
        ? data.category(_category)?.name ?? 'No category'
        : list != null
            ? '${list.emoji} ${list.name}'
            : modeNow.peek
                ? 'Tasks (peek)'
                : 'Tasks';
    final tasks = _visibleTasks(now);
    final late = tasks.where((t) => passesFilter(t, QuickFilter.overdue, now)).length;
    return Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
      Flexible(child: Text(name, overflow: TextOverflow.ellipsis, softWrap: false)),
      const SizedBox(width: 10),
      Flexible(
        child: Text('${tasks.length} open${late > 0 ? ', $late overdue' : ''}',
            overflow: TextOverflow.ellipsis,
            softWrap: false,
            style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ),
    ]);
  }

  /// Shown over the list while several tasks are picked.
  Widget _severalBar() => Container(
        margin: const EdgeInsets.fromLTRB(8, 4, 8, 0),
        padding: const EdgeInsets.only(left: 12),
        decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondaryContainer, borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          Expanded(child: Text('${_picked.length} tasks selected', overflow: TextOverflow.ellipsis)),
          Builder(
            builder: (c) => TextButton(
              onPressed: () => _menuHost.currentState
                  ?.open(_targets, (c.findRenderObject()! as RenderBox).localToGlobal(const Offset(0, 40))),
              child: const Text('Change them'),
            ),
          ),
          TextButton(onPressed: () => setState(_picked.clear), child: const Text('Clear')),
        ]),
      );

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
    // Item 124: beside the sidebar the views need no icons of their own.
    final desk = isComputer && _sidebarOn;
    final candidates = desk ? const <(String, ModeTool)>[] : <(String, ModeTool)>[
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
    bool tool(ModeTool t) => modeNow.toolOn(t) && !(desk && DeskView.values.any((v) => v.tool == t));
    final shownTasks = [for (final r in rows) if (r is _TaskRow) r.task];
    final estimate = describeEstimates(shownTasks);
    final breaking = _breaking(now);
    final resting = modeNow.filtering && !searching
        ? data.active.where((t) => !t.habit && modeNow.showOf(data, t) == CatShow.hide).length - breaking.length
        : 0;
    final listsOn = data.helperOn(Helper.smartLists);
    return Scaffold(
      key: _list,
      drawer: listsOn && !_searching && !_deskWide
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
            : isComputer && _deskWide && store.sidebarHidden
                ? IconButton(
                    tooltip: 'Show the sidebar (${keyHint('B')})',
                    icon: const Icon(Icons.menu),
                    onPressed: () => store.setSidebarHidden(false),
                  )
                : null,
        title: _searching
            ? TextField(
                controller: _search,
                focusNode: _searchFocus,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Search tasks, notes and steps', border: InputBorder.none),
                onChanged: (_) => setState(() {}),
              )
            : desk
                ? _listTitle(now)
                : ModeTitle(store: store),
        actions: [
          if (nowOn && !_searching)
            IconButton(tooltip: 'What should I do now?', icon: const Icon(Icons.my_location_outlined), onPressed: openWhatNow),
          if (simpleOn && !_searching && (!desk || simple))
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
              'matrix' => openMatrix(),
              'gantt' => openGantt(),
              'search' => _open(context, SearchPage(store: store)),
              'events' => _open(context, EventsPage(store: store)),
              'starred' => _open(context, StarredPage(store: store)),
              'mode' => showModeSheet(context, store),
              'simple' => store.setSimpleView(true),
              'keys' => openShortcuts(),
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
              if (desk && simpleOn && !simple) const PopupMenuItem(value: 'simple', child: Text('Simple view')),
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
              if (!desk) const PopupMenuItem(value: 'mode', child: Text('Change mode')),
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
              if (isComputer) const PopupMenuItem(value: 'keys', child: Text('Keyboard shortcuts (F1)')),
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
        if ((data.showQuickFilters || _category != null || store.liveTagFilter.isNotEmpty || store.tagKeysInUse.isNotEmpty || listsOn) && !_searching)
          _filterChips(),
        if (_several && !simple) _severalBar(),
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
        if (!simple) _AddBar(key: _addBar, store: store, category: _newCategory),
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
  Widget _filterChips() {
    final chips = _chips();
    // Item 124: a mouse can't swipe a row sideways, so on a computer the chips wrap instead.
    if (isComputer) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(padding: const EdgeInsets.fromLTRB(8, 4, 2, 4), child: Wrap(runSpacing: 6, children: chips)),
      );
    }
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        children: chips,
      ),
    );
  }

  /// Item 124: the chips a computer shows straight away; the rest are under More, so that they take
  /// a line or two of a narrow column rather than four.
  static const _firstChips = [QuickFilter.all, QuickFilter.today, QuickFilter.week, QuickFilter.overdue];

  Widget _moreChips() => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: PopupMenuButton<QuickFilter>(
          tooltip: 'More ways to filter the list',
          onSelected: store.setQuickFilter,
          itemBuilder: (_) => [
            for (final f in QuickFilter.values)
              if (!_firstChips.contains(f)) PopupMenuItem(value: f, height: 36, child: Text(f.label)),
          ],
          child: const Chip(
            label: Row(mainAxisSize: MainAxisSize.min, children: [Text('More'), Icon(Icons.arrow_drop_down, size: 18)]),
            visualDensity: VisualDensity.compact,
          ),
        ),
      );

  List<Widget> _chips() => [
            // Item 124: the category picked in the sidebar.
            if (_category case final c?)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InputChip(
                  label: Text(data.category(c)?.name ?? 'No category'),
                  selected: true,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Only this category',
                  onDeleted: () => setState(() => _category = null),
                ),
              ),
            // Item 114 (11): the smart list in use, and saving the chips as a new one.
            SmartListChip(store: store),
            // Item 107.
            TagFilterChip(store: store),
            if (data.showQuickFilters)
            for (final f in QuickFilter.values)
              if (!isComputer || _firstChips.contains(f) || store.quickFilter == f)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(f.label),
                  selected: store.quickFilter == f,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => store.setQuickFilter(f),
                ),
              ),
            if (data.showQuickFilters && isComputer) _moreChips(),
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
          ];

  Widget _taskRow(Task t, int i, DateTime now) {
    final waitingFor = data.isLocked(t) ? data.task(t.afterTaskId)?.title : null;
    final drag = _canDrag;
    final block = _block(t, i, now, waitingFor, drag);
    if (_planDrag) return KeyedSubtree(key: ValueKey(t.id), child: _toPlan(t, block, now));
    return drag
        ? HoldDragStart(key: ValueKey(t.id), index: i, child: block)
        : KeyedSubtree(key: ValueKey(t.id), child: block);
  }

  /// Item 101 (1.11.2): a task that can be dragged onto the Day plan in the side panel.
  Widget _toPlan(Task t, Widget block, DateTime now) {
    final item = TrayItem(t, 'From the list');
    final minutes = item.minutes(data);
    return HoldDraggable<TrayItem>(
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
    if (!isComputer) return _swipeBlock(t, i, now, waitingFor, drag);
    final ring = _cursor == t.id;
    return TaskMenuArea(
      task: t,
      onOpenMenu: (at) => _openMenu(t, at),
      child: InView(
        now: ring,
        child: Builder(builder: (context) {
          if (ring) _ringContext = context;
          return _swipeBlock(t, i, now, waitingFor, drag);
        }),
      ),
    );
  }

  Widget _swipeBlock(Task t, int i, DateTime now, String? waitingFor, bool drag) {
    return Dismissible(
        key: ValueKey('swipe-${t.id}'),
        // With a mouse, sideways is a drag to the Day plan, not a swipe that ticks off or deletes.
        direction: isComputer
            ? DismissDirection.none
            : waitingFor == null
                ? DismissDirection.horizontal
                : DismissDirection.endToStart,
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
          selected: !isComputer && _selectedId == t.id,
          ring: isComputer && (_several ? _picked.contains(t.id) : _cursor == t.id),
          expanded: _expanded.contains(t.id),
          onTap: () => isComputer
              ? _click(t)
              : setState(() => _expanded.contains(t.id) ? _expanded.remove(t.id) : _expanded.add(t.id)),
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
          showCategory: !_grouped,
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
            TaskMenuArea(
              key: ValueKey('b-${t.id}'),
              task: t,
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

/// Item 102: the category the focus mode puts new tasks in, when it names one that exists.
String? modeCategory(AppData data) {
  final id = modeNow.mode?.newCategory;
  return id == null || id.isEmpty || data.category(id) == null ? null : id;
}

/// Item 124: a main view opened beside the sidebar. It appears at once, without sliding in.
class _ViewRoute extends PageRouteBuilder<void> {
  _ViewRoute(DeskView view, Widget page)
      : super(
          settings: RouteSettings(name: view.name),
          pageBuilder: (_, _, _) => page,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        );
}

/// Item 124: tells the sidebar which view is open: the last one under whatever is on top of it.
class _ViewObserver extends NavigatorObserver {
  _ViewObserver(this.onView);

  final ValueChanged<DeskView> onView;
  final _open = <Route<dynamic>>[];
  DeskView _last = DeskView.tasks;

  Route<dynamic>? get top => _open.lastOrNull;

  void _tell() {
    final v = _open.reversed.map((r) => DeskView.byName(r.settings.name)).nonNulls.firstOrNull ?? DeskView.tasks;
    if (v == _last) return;
    _last = v;
    onView(v);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _open.add(route);
    _tell();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _open.remove(route);
    _tell();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => didPop(route, previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _open.remove(oldRoute);
    if (newRoute != null) _open.add(newRoute);
    _tell();
  }
}

/// The box at the bottom for typing a new task. Its own widget so each keystroke only
/// redraws this bar, not the whole list. Shows chips for the date and category it reads
/// out of the words; tap ✕ on a chip to ignore that.
class _AddBar extends StatefulWidget {
  const _AddBar({super.key, required this.store, this.category});

  final AppStore store;

  /// Item 124: the category picked in the sidebar, which new tasks go in.
  final String? category;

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

  /// Item 102: the category the mode puts new tasks in, or the one picked in the sidebar.
  String? get _modeCategory => widget.category ?? modeCategory(data);

  /// Item 107: "#words" whose tag chip was ✕'d, so they stay in the name.
  final Set<String> _keepTags = {};

  ParsedInput get _parsed =>
      parseInput(_input.text, data, DateTime.now(),
          classify: _forcedCategory == null && widget.category == null, keepTags: _keepTags);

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
                decoration: InputDecoration(
                  hintText: 'Add a task… (e.g. "Call bank tomorrow 5pm #home")',
                  hintMaxLines: isComputer ? 1 : null,
                  border: const OutlineInputBorder(),
                  isDense: true,
                  // Item 124: the key that puts the cursor here.
                  suffixIconConstraints: const BoxConstraints(),
                  suffixIcon: isComputer && _input.text.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(keyHint('N'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
                        )
                      : null,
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
  const _PaneDivider({required this.onDrag, required this.onEnd, required this.onReset, this.closed = false, this.label});

  /// What it says to a screen reader, when it isn't the line beside the side panel.
  final String? label;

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
        label: label ?? (closed ? 'Open the side panel' : 'Drag to resize the panes; drag to the right edge to hide the side panel'),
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
