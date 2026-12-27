import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../day_plan.dart' show describeLength;
import '../desktop.dart';
import '../models.dart';
import '../modes.dart';
import '../smart_lists.dart';
import '../store.dart';
import '../task_list.dart';
import '../task_table.dart';
import '../widgets/smart_list_drawer.dart' show SmartListChip;
import '../widgets/tag_widgets.dart';
import '../widgets/task_block.dart' show dateTimeFmt;
import '../widgets/task_colors.dart';
import '../widgets/task_menu.dart';
import '../xlsx.dart';
import 'smart_list_page.dart' show editSmartList;

/// Item 128: the open tasks as a table, on a computer. A click on a heading sorts, a click on a
/// cell changes it, and the ticked rows change together with the bar at the bottom.
class TablePage extends StatefulWidget {
  const TablePage({
    super.key,
    required this.store,
    required this.commands,
    required this.onAdd,
    required this.onPlan,
    required this.onKey,
  });

  final AppStore store;
  final TaskCommands commands;

  /// Adds a task typed in the new row, in a category when the words don't say one.
  final Task Function(String text, String? categoryId) onAdd;
  final void Function(List<Task> tasks) onPlan;

  /// The keys that do something to tasks everywhere, such as S for a star. False for other keys.
  final bool Function(LogicalKeyboardKey key, List<Task> tasks) onKey;

  @override
  State<TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<TablePage> {
  static const _rowHeight = 38.0, _tickWidth = 40.0;

  final _keys = FocusNode(debugLabel: 'Table');
  final _down = ScrollController(), _across = ScrollController();

  /// The cell with the ring, and where its row was, for when its task goes.
  String? _row;
  int _rowAt = 0;
  TableCol _col = TableCol.title;

  /// The rows ticked, and the last one clicked, from which Shift selects.
  final _picked = <String>{};
  String? _from;

  /// The cell being typed in.
  (String, TableCol)? _editing;
  final _edit = TextEditingController();
  final _editFocus = FocusNode();
  String? _editError;

  /// The new row at the bottom.
  bool _adding = false;
  final _newText = TextEditingController();
  final _newFocus = FocusNode();

  bool _searching = false;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  /// The column whose edge is being dragged, and how wide it is by now.
  (TableCol, double)? _sizing;

  /// What was laid out last, for the keys.
  List<Object> _lines = const [];
  List<Task> _tasks = const [];
  Map<TableCol, double> _widths = const {};

  AppStore get store => widget.store;
  AppData get data => store.data;
  TaskCommands get _do => widget.commands;
  TableLook get _look => store.tableLook;
  TaskMenuHostState? get _host => TaskMenuHost.maybeOf(context);

  @override
  void initState() {
    super.initState();
    _editFocus.addListener(() {
      // A click somewhere else saves what was typed.
      if (!_editFocus.hasFocus && _editing != null) _save(quietly: true);
    });
  }

  @override
  void dispose() {
    for (final x in [_keys, _editFocus, _newFocus, _searchFocus]) {
      x.dispose();
    }
    for (final x in [_edit, _newText, _search]) {
      x.dispose();
    }
    _down.dispose();
    _across.dispose();
    super.dispose();
  }

  // --- The rows and what is selected ---

  Task? _live(String? id) => id == null ? null : _tasks.where((t) => t.id == id).firstOrNull;

  List<Task> get _pickedTasks => [for (final t in _tasks) if (_picked.contains(t.id)) t];

  /// What the keys and the menu act on.
  List<Task> get _targets => _picked.isNotEmpty ? _pickedTasks : [?_live(_row)];

  void _layOut(DateTime now) {
    final groups = tableRows(data, _look, now,
        tags: store.liveTagFilter, list: store.activeSmartList, query: _searching ? _search.text.trim() : '');
    _tasks = [for (final g in groups) if (!_look.folded.contains(g.key) || g.name.isEmpty) ...g.tasks];
    _lines = [
      for (final g in groups) ...[
        if (g.name.isNotEmpty) g,
        if (g.name.isEmpty || !_look.folded.contains(g.key)) ...g.tasks,
      ],
    ];
    final ids = {for (final t in _tasks) t.id};
    _picked.retainAll(ids);
    if (!_look.cols.contains(_col)) _col = TableCol.title;
    if (_row != null && !ids.contains(_row)) {
      // The task has gone: the one now in its place gets the ring.
      _row = _tasks.isEmpty ? null : _tasks[_rowAt.clamp(0, _tasks.length - 1)].id;
    }
    if (_row != null) _rowAt = _tasks.indexWhere((t) => t.id == _row);
    if (_editing case (final id, final col)? when !ids.contains(id) || !_look.cols.contains(col)) _editing = null;
  }

  void _ring(String? id, [TableCol? col]) {
    setState(() {
      _row = id;
      if (col != null) _col = col;
    });
    _show();
  }

  /// Scrolls the cell with the ring into view.
  void _show() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final line = _lines.indexWhere((l) => l is Task && l.id == _row);
        if (line >= 0 && _down.hasClients) {
          final p = _down.position, top = line * _rowHeight;
          if (top < p.pixels) _down.jumpTo(top);
          if (top + _rowHeight > p.pixels + p.viewportDimension) _down.jumpTo(top + _rowHeight - p.viewportDimension);
        }
        if (_across.hasClients) {
          final p = _across.position;
          var left = _tickWidth;
          for (final c in _look.cols.takeWhile((c) => c != _col)) {
            left += _widths[c] ?? 0;
          }
          final right = left + (_widths[_col] ?? 0);
          if (_col == TableCol.title) left = 0;
          if (right > p.pixels + p.viewportDimension) _across.jumpTo(min(p.maxScrollExtent, right - p.viewportDimension));
          if (left < p.pixels) _across.jumpTo(left);
        }
      });

  /// The task [by] rows further, or null past the last or first one.
  Task? _beside(int by) {
    final at = _tasks.indexWhere((t) => t.id == _row);
    return at < 0 ? null : _tasks.elementAtOrNull(max(-1, at + by) == -1 ? _tasks.length : at + by);
  }

  void _step(int by) {
    if (_tasks.isEmpty) return;
    final at = _tasks.indexWhere((t) => t.id == _row);
    _ring(_tasks[at < 0 ? (by > 0 ? 0 : _tasks.length - 1) : (at + by).clamp(0, _tasks.length - 1)].id);
  }

  void _sidestep(int by) {
    final cols = _look.cols;
    _ring(_row ?? _tasks.firstOrNull?.id, cols[(cols.indexOf(_col) + by).clamp(0, cols.length - 1)]);
  }

  /// Ticks or unticks a row; with Shift every row from the last one clicked too.
  void _pick(Task t) => setState(() {
        final a = _tasks.indexWhere((x) => x.id == (_from ?? _row)), b = _tasks.indexWhere((x) => x.id == t.id);
        if (HardwareKeyboard.instance.isShiftPressed && a >= 0) {
          _picked.addAll([for (final x in _tasks.sublist(min(a, b), max(a, b) + 1)) x.id]);
        } else {
          _picked.contains(t.id) ? _picked.remove(t.id) : _picked.add(t.id);
          _from = t.id;
        }
        _row = t.id;
      });

  void _pickAll() => setState(() {
        final all = _picked.length == _tasks.length;
        _picked.clear();
        if (!all) _picked.addAll([for (final t in _tasks) t.id]);
      });

  // --- Changing a cell ---

  void _click(Task t, TableCol c, Offset below) {
    if (HardwareKeyboard.instance.isShiftPressed || commandHeld) {
      _keys.requestFocus();
      return _pick(t);
    }
    // The first click on words puts the ring there and the next one changes them, so a double
    // click does too. A list opens at once.
    final again = _row == t.id && _col == c;
    if (_editing == null) _keys.requestFocus();
    _ring(t.id, c);
    _from = t.id;
    if (c.picked || c == TableCol.star || (again && c.typed)) _change(t, c, below);
  }

  /// Opens the cell for a change: words are typed, the rest is picked from a list [below] it.
  void _change(Task t, TableCol c, Offset below) {
    final one = [t];
    List<Widget> lines() => switch (c) {
          TableCol.category => _do.categoryLines(one, byKey: true),
          TableCol.due => _do.dueLines(one, byKey: true),
          TableCol.stage => _do.stageLines(one, byKey: true),
          TableCol.tags => _do.tagLines(one, byKey: true, stay: true),
          TableCol.box => _do.boxLines(one, byKey: true),
          _ => _do.deadlineLines(one, byKey: true),
        };
    if (c.typed) return _type(t, c);
    if (c.picked) return _menu(lines, below);
    if (c == TableCol.star) return _do.star(one);
    if (c == TableCol.planned) return _do.plan(t);
    // The steps, notes and repeats are changed on the task's own page.
    if (c != TableCol.added) _do.onOpen(t);
  }

  void _menu(List<Widget> Function() lines, Offset at) => _host?.openLines(lines, at, onClose: _takeKeys);

  void _takeKeys() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editing == null && (ModalRoute.of(context)?.isCurrent ?? false)) _keys.requestFocus();
      });

  void _type(Task t, TableCol c) {
    _edit.text = switch (c) {
      TableCol.length => t.estimate == null ? '' : describeLength(t.estimate!),
      TableCol.waiting => t.waitingOn ?? '',
      _ => t.title,
    };
    _edit.selection = TextSelection(baseOffset: 0, extentOffset: _edit.text.length);
    setState(() {
      _editing = (t.id, c);
      _editError = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _editFocus.requestFocus());
  }

  /// Saves the cell being typed in. False when what was typed can't be read; with [quietly] the
  /// cell then just goes back to what it was.
  bool _save({bool quietly = false}) {
    final (id, col) = _editing!;
    final t = _live(id), text = _edit.text.trim();
    int? minutes;
    if (col == TableCol.length && text.isNotEmpty) {
      minutes = _minutes(text);
      if (minutes == null && !quietly) {
        setState(() => _editError = 'Type a length like 45m, 2h or 1h30');
        return false;
      }
    }
    setState(() => _editing = null);
    if (t == null) return true;
    switch (col) {
      case TableCol.title:
        _do.rename(t, text);
      case TableCol.waiting:
        _do.waitingOn([t], text);
      default:
        if (minutes != null || text.isEmpty) _do.length([t], minutes);
    }
    return true;
  }

  /// "1 h 30", as the cell shows it, as well as "1h30", "45m" and "2 h".
  static int? _minutes(String text) => parseEstimate(text.replaceAll(RegExp(r'hours?|hrs?', caseSensitive: false), 'h'));

  void _stopTyping() {
    setState(() => _editing = null);
    _keys.requestFocus();
  }

  /// Takes out what is in the cell. The name can't be, so there it is false.
  bool _empty(Task t, TableCol c) {
    final one = [t];
    switch (c) {
      case TableCol.category:
        _do.category(one, null);
      case TableCol.due:
        if (t.dueAt != null) _do.due(one, 'No date', null);
      case TableCol.stage:
        _do.stage(one, null);
      case TableCol.length:
        _do.length(one, null);
      case TableCol.tags:
        _do.noTags(one);
      case TableCol.box:
        _do.box(one, null);
      case TableCol.deadline:
        _do.noDeadline(one);
      case TableCol.waiting:
        _do.waitingOn(one, null);
      case TableCol.star:
        if (t.starred) _do.star(one);
      case TableCol.title:
        return false;
      default:
        break;
    }
    return true;
  }

  // --- The new row ---

  void _newRow() {
    setState(() => _adding = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_down.hasClients) _down.jumpTo(_down.position.maxScrollExtent);
      _newFocus.requestFocus();
    });
  }

  void _add() {
    final text = _newText.text.trim();
    if (text.isEmpty) return _stopAdding();
    // One category picked in the filter: the row belongs in the table that is showing.
    final only = _look.filter.categoryIds;
    final t = widget.onAdd(text, only.length == 1 && only.single.isNotEmpty ? only.single : null);
    _newText.clear();
    setState(() {
      _row = t.id;
      _col = TableCol.title;
    });
    _newRow();
  }

  void _stopAdding() {
    setState(() => _adding = false);
    _newText.clear();
    _keys.requestFocus();
  }

  // --- The keyboard ---

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || (_host?.isOpen ?? false)) return KeyEventResult.ignored;
    final once = e is KeyDownEvent;
    final key = e.logicalKey, keyboard = HardwareKeyboard.instance;
    final shift = keyboard.isShiftPressed;
    final enter = key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;
    final escape = key == LogicalKeyboardKey.escape, tab = key == LogicalKeyboardKey.tab;

    // While typing only the keys that end it are for the table, and none while the keyboard is
    // still putting a character together (Chinese, for example).
    for (final (focus, text, done, stop) in [
      (_editFocus, _edit, () => _saveAndGo(tab: tab, back: shift), _stopTyping),
      (_newFocus, _newText, _add, _stopAdding),
    ]) {
      if (!focus.hasFocus) continue;
      if (text.value.isComposingRangeValid && !text.value.composing.isCollapsed) return KeyEventResult.ignored;
      if (!enter && !escape && !(tab && focus == _editFocus)) return KeyEventResult.ignored;
      if (once) escape ? stop() : done();
      return KeyEventResult.handled;
    }

    if (commandHeld) {
      if (!once || keyboard.isAltPressed || shift) return KeyEventResult.ignored;
      final t = _live(_row);
      final VoidCallback? run = switch (key) {
        LogicalKeyboardKey.keyN => _newRow,
        LogicalKeyboardKey.keyF => _find,
        LogicalKeyboardKey.keyA when !_searchFocus.hasFocus => _pickAll,
        LogicalKeyboardKey.keyC when !_searchFocus.hasFocus && _targets.isNotEmpty => _copy,
        _ when enter && t != null => () => _do.onOpen(t),
        _ => null,
      };
      if (run == null) return KeyEventResult.ignored;
      run();
      return KeyEventResult.handled;
    }
    if (keyboard.isAltPressed || keyboard.isControlPressed || keyboard.isMetaPressed) return KeyEventResult.ignored;
    if (escape) {
      if (_searching) {
        _stopSearch();
      } else if (_picked.isNotEmpty) {
        setState(_picked.clear);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    // Keys on their own are for the cells, not for a button or box picked by Tab.
    if (!_keys.hasPrimaryFocus) return KeyEventResult.ignored;
    final by = switch (key) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.pageDown => 10,
      LogicalKeyboardKey.pageUp => -10,
      _ => 0,
    };
    if (by != 0) {
      if (shift && _row != null) setState(() => _picked.add(_row!));
      _step(by);
      if (shift && _row != null) setState(() => _picked.add(_row!));
      return KeyEventResult.handled;
    }
    if (shift) return KeyEventResult.ignored;
    switch (key) {
      case LogicalKeyboardKey.arrowRight:
        _sidestep(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        _sidestep(-1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.home:
        _sidestep(-TableCol.values.length);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.end:
        _sidestep(TableCol.values.length);
        return KeyEventResult.handled;
    }
    final t = _live(_row);
    if (!once || t == null) return KeyEventResult.ignored;
    if (enter || key == LogicalKeyboardKey.f2) {
      _change(t, _col, _below());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.contextMenu) {
      _host?.open(_targets, _below(), byKey: true, onClose: _takeKeys);
      return KeyEventResult.handled;
    }
    // Rows that are ticked go; with one cell only what is in it, as in a spreadsheet.
    if ((key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) && _picked.isEmpty && _empty(t, _col)) {
      return KeyEventResult.handled;
    }
    return widget.onKey(key, _targets) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// Enter saves and goes down, Tab to the next cell that can be typed in.
  void _saveAndGo({required bool tab, required bool back}) {
    // Worked out first: the change may sort the row somewhere else.
    final next = _beside(back ? -1 : 1)?.id;
    if (!_save()) return;
    _keys.requestFocus();
    tab ? _sidestep(back ? -1 : 1) : _ring(next ?? _row);
  }

  final _ringKey = GlobalKey();

  /// Just under the cell with the ring, for its menu.
  Offset _below() {
    final box = _ringKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return (context.findRenderObject()! as RenderBox).localToGlobal(const Offset(80, 120));
    return box.localToGlobal(Offset(0, box.size.height));
  }

  void _find() {
    setState(() => _searching = true);
    _searchFocus.requestFocus();
  }

  void _stopSearch() {
    setState(() => _searching = false);
    _search.clear();
    _keys.requestFocus();
  }

  // --- Out of the table ---

  /// The rows as lines with tabs between the cells, which Excel and Sheets take as cells.
  void _copy() {
    final now = DateTime.now(), cols = _look.cols, tasks = _targets;
    String line(Iterable<String> cells) => cells.map((c) => c.replaceAll(RegExp(r'[\t\r\n]+'), ' ')).join('\t');
    Clipboard.setData(ClipboardData(
        text: [
      if (tasks.length > 1) line(cols.map((c) => c.label)),
      for (final t in tasks) line(cols.map((c) => tableText(t, c, data, now))),
    ].join('\n')));
    _say(tasks.length == 1 ? 'Copied the row' : 'Copied ${tasks.length} rows');
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _export() async {
    final now = DateTime.now();
    final tasks = _picked.isEmpty ? _tasks : _pickedTasks;
    final table = tableExport(tasks, _look.cols, data, now);
    final name = 'task_table_${DateFormat('yyyy-MM-dd').format(now)}.xlsx';
    final Uint8List bytes = buildXlsx(sheet: 'Tasks', header: table.header, rows: table.rows, widths: table.widths);
    try {
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Export to Excel',
        fileName: name,
        bytes: bytes,
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      if (saved != null && mounted) _say('Exported ${tasks.length} task${tasks.length == 1 ? '' : 's'} to $name');
    } catch (e) {
      if (mounted) _say('Export failed: $e');
    }
  }

  // --- The filters ---

  void _setLook(TableLook look) => store.setTableLook(look);

  void _filterBy(void Function(SmartList f) change) {
    final f = _look.filter.copy();
    change(f);
    _setLook(_look.copyWith(filter: f));
  }

  bool get _filtered =>
      describeSmartList(_look.filter, data) != describeSmartList(TableLook.noFilter, data) || store.liveTagFilter.isNotEmpty;

  static void _flip<T>(Set<T> set, T x) => set.contains(x) ? set.remove(x) : set.add(x);

  /// Each thing to filter by: its icon and name, what it is set to (null = off), the choices, and
  /// how to take it off.
  List<(IconData, String, String?, List<Widget> Function(), void Function(SmartList f))> get _filters {
    final f = _look.filter;
    List<Widget> one<T>(List<(String, T)> choices, T? now, void Function(SmartList f, T? v) set) => choiceLines([
          for (final (label, v) in choices)
            (label, now == v, () => _filterBy((f) => set(f, now == v ? null : v)), hint: ''),
        ]);
    return [
      (
        Icons.folder_outlined,
        'Category',
        f.categoryIds.isEmpty
            ? null
            : [for (final c in f.categoryIds) c.isEmpty ? 'none' : data.category(c)?.name ?? '?'].join(' or '),
        () => choiceLines(stay: true, [
              for (final (id, name) in [for (final c in data.categories) (c.id, c.name), ('', 'No category')])
                (name, _look.filter.categoryIds.contains(id), () => _filterBy((f) => _flip(f.categoryIds, id)), hint: ''),
            ]),
        (f) => f.categoryIds.clear(),
      ),
      (
        Icons.event_outlined,
        'Due',
        SmartDue.byName(f.due)?.label.toLowerCase(),
        () => one([for (final d in SmartDue.values) (d.label, d.name)], f.due, (f, v) => f.due = v),
        (f) => f.due = null,
      ),
      (
        Icons.hourglass_empty,
        'Length',
        f.maxMinutes == null ? null : 'up to ${describeLength(f.maxMinutes!)}',
        () => one([for (final m in smartLengths) ('Up to ${describeLength(m)}', m)], f.maxMinutes, (f, v) => f.maxMinutes = v),
        (f) => f.maxMinutes = null,
      ),
      (
        Icons.grid_view,
        'Matrix box',
        switch (MatrixBox.byId(f.box)) { final b? => data.boxName(b), _ => null },
        () => one([for (final b in MatrixBox.values) (data.boxName(b), b.id)], f.box, (f, v) => f.box = v),
        (f) => f.box = null,
      ),
      (
        Icons.pause_circle_outline,
        'Waiting',
        f.waiting == null ? null : f.waiting! ? 'on someone' : 'on no one',
        () => one([('Waiting on someone', true), ('Not waiting', false)], f.waiting, (f, v) => f.waiting = v),
        (f) => f.waiting = null,
      ),
      (Icons.star_border, 'Starred', f.starred ? '' : null, () => const [], (f) => f.starred = false),
      (Icons.trending_down, 'Behind', f.behind ? '' : null, () => const [], (f) => f.behind = false),
    ];
  }

  /// The menu under + Filter.
  List<Widget> _filterLines() => [
        for (final (icon, name, now, choices, off) in _filters)
          if (name == 'Starred' || name == 'Behind')
            MenuLine(
              icon: now == null ? icon : Icons.check,
              label: name,
              onPressed: () => _filterBy((f) => now != null
                  ? off(f)
                  : name == 'Starred'
                      ? f.starred = true
                      : f.behind = true),
            )
          else
            MenuMore(icon, name, choices()),
        if (store.tagKeysInUse.isNotEmpty)
          MenuLine(icon: Icons.tag, label: 'Tags', onPressed: () => showTagFilterSheet(context, store)),
      ];

  void _saveAsList() {
    final l = _look.filter.toJson()..['id'] = SmartList.create('').id;
    editSmartList(context, store, SmartList.fromJson(l)..tags.addAll(store.liveTagFilter));
  }

  // --- What it looks like ---

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final now = DateTime.now();
          _layOut(now);
          return Focus(
            focusNode: _keys,
            autofocus: true,
            onKeyEvent: _onKey,
            child: LayoutBuilder(
              builder: (context, box) => Scaffold(
                appBar: _bar(context, box.maxWidth, now),
                body: Column(children: [
                  _filterRow(),
                  Expanded(child: _grid(context, now)),
                ]),
                bottomNavigationBar: _picked.isEmpty ? null : _pickedBar(context, box.maxWidth),
              ),
            ),
          );
        },
      );

  PreferredSizeWidget _bar(BuildContext context, double width, DateTime now) {
    final scheme = Theme.of(context).colorScheme;
    final shown = _lines.fold(0, (n, l) => n + (l is TableRows ? l.tasks.length : _look.group == TableGroup.nothing ? 1 : 0));
    final all = tableTasks(data, now).length;
    Widget tool(IconData icon, String label, String? tip, void Function(Offset below) run) => Builder(
          builder: (c) {
            void press() => run((c.findRenderObject()! as RenderBox).localToGlobal(Offset(0, c.size!.height)));
            return width < 760
                ? IconButton(tooltip: tip ?? label, icon: Icon(icon), onPressed: press)
                : Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: scheme.onSurface,
                        side: BorderSide(color: scheme.outlineVariant),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: Icon(icon, size: 18),
                      label: Text(label),
                      onPressed: press,
                    ),
                  );
          },
        );
    return AppBar(
      title: _searching
          ? TextField(
              controller: _search,
              focusNode: _searchFocus,
              decoration: const InputDecoration(hintText: 'Search the table', border: InputBorder.none),
              onChanged: (_) => setState(() {}),
            )
          : Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              const Text('Table'),
              const SizedBox(width: 10),
              Flexible(
                child: Text(shown == all ? '$all task${all == 1 ? '' : 's'}' : '$shown of $all tasks',
                    overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
              ),
            ]),
      actions: [
        _searching
            ? IconButton(tooltip: 'Close search', icon: const Icon(Icons.close), onPressed: _stopSearch)
            : IconButton(tooltip: 'Search the table (${keyHint('F')})', icon: const Icon(Icons.search), onPressed: _find),
        tool(Icons.view_column_outlined, 'Columns', null, (at) => _menu(_columnLines, at)),
        tool(Icons.segment, 'Group by ${_look.group.label}', null, (at) => _menu(_groupLines, at)),
        tool(Icons.file_download_outlined, 'Export to Excel',
            _picked.isEmpty ? null : 'Export the selected rows to Excel', (_) => _export()),
        const SizedBox(width: 6),
      ],
    );
  }

  List<Widget> _columnLines() => [
        ...choiceLines(stay: true, [
          for (final c in TableCol.values)
            if (c != TableCol.title)
              (c.label, _look.cols.contains(c), () {
                final cols = [..._look.cols];
                cols.contains(c) ? cols.remove(c) : cols.add(c);
                _setLook(_look.copyWith(cols: cols));
              }, hint: ''),
        ]),
        menuDivider,
        MenuLine(
          icon: Icons.restart_alt,
          label: 'Usual columns and widths',
          onPressed: () => _setLook(_look.copyWith(cols: TableCol.usual, widths: const {})),
        ),
      ];

  List<Widget> _groupLines() => choiceLines([
        for (final g in TableGroup.values)
          ('${g.label[0].toUpperCase()}${g.label.substring(1)}', _look.group == g,
              () => _setLook(_look.copyWith(group: g, folded: const {})), hint: ''),
      ]);

  Widget _filterRow() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 14, 8),
        child: Row(children: [
          Expanded(
            child: Wrap(runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SmartListChip(store: store),
              if (store.liveTagFilter.isNotEmpty) TagFilterChip(store: store),
              for (final (_, name, now, choices, off) in _filters)
                if (now != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Builder(
                      builder: (c) => InputChip(
                        label: Text(now.isEmpty ? name : '$name: $now'),
                        selected: true,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        onPressed: now.isEmpty
                            ? () {}
                            : () => _menu(choices, (c.findRenderObject()! as RenderBox).localToGlobal(Offset(0, c.size!.height))),
                        onDeleted: () => _filterBy(off),
                      ),
                    ),
                  ),
              Builder(
                builder: (c) => ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: const Text('Filter'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      _menu(_filterLines, (c.findRenderObject()! as RenderBox).localToGlobal(Offset(0, c.size!.height))),
                ),
              ),
            ]),
          ),
          if (_filtered && data.helperOn(Helper.smartLists))
            TextButton(onPressed: _saveAsList, child: const Text('Save as a list')),
        ]),
      );

  Widget _grid(BuildContext context, DateTime now) {
    final scheme = Theme.of(context).colorScheme;
    // As light as the lines of the calendar.
    final line = BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7));
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        border: Border.fromBorderSide(line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: LayoutBuilder(builder: (context, box) {
        // The names take the room that is left.
        double widthOf(TableCol c) => _sizing?.$1 == c ? _sizing!.$2 : _look.widthOf(c);
        final rest = _look.cols.skip(1).fold(_tickWidth, (w, c) => w + widthOf(c));
        _widths = {
          for (final c in _look.cols) c: c == TableCol.title ? max(widthOf(c), box.maxWidth - rest) : widthOf(c),
        };
        final width = rest + _widths[TableCol.title]!;
        // One scroll bar on the right for the rows and one along the bottom for the columns, both
        // always in view.
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: Scrollbar(
            controller: _down,
            notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
            child: Scrollbar(
              controller: _across,
              thumbVisibility: true,
              notificationPredicate: (n) => n.metrics.axis == Axis.horizontal && n.depth == 0,
              child: SingleChildScrollView(
                controller: _across,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  child: Column(children: [
                    _headings(scheme, line),
                    Expanded(
                      child: ListView.builder(
                        controller: _down,
                        itemExtent: _rowHeight,
                        itemCount: _lines.length + 1,
                        itemBuilder: (context, i) {
                          if (i == _lines.length) return _lastRow(scheme);
                          return switch (_lines[i]) {
                            final Task t => _taskRow(context, t, now, scheme, line),
                            final TableRows g => _groupRow(g, scheme, line),
                            _ => const SizedBox.shrink(),
                          };
                        },
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _headings(ColorScheme scheme, BorderSide line) => Material(
        color: scheme.surfaceContainerLow,
        child: Container(
          height: _rowHeight,
          decoration: BoxDecoration(border: Border(bottom: line)),
          child: Row(children: [
            SizedBox(
              width: _tickWidth,
              child: Checkbox(
                semanticLabel: 'Select all',
                tristate: true,
                value: _picked.isEmpty ? false : _picked.length == _tasks.length ? true : null,
                onChanged: _tasks.isEmpty ? null : (_) => _pickAll(),
              ),
            ),
            for (final c in _look.cols) _heading(c, scheme),
          ]),
        ),
      );

  Widget _heading(TableCol c, ColorScheme scheme) {
    final sorted = _look.sort == c;
    final label = Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: Text(c.label, overflow: TextOverflow.ellipsis, softWrap: false, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
      if (sorted)
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Icon(_look.up ? Icons.arrow_upward : Icons.arrow_downward, size: 15, color: scheme.primary),
        ),
    ]);
    // Up, then down, then as the task list is.
    void sort() => _setLook(!sorted
        ? _look.copyWith(sort: () => c, up: true)
        : _look.up
            ? _look.copyWith(up: false)
            : _look.copyWith(sort: () => null, up: true));
    final heading = InkWell(
      canRequestFocus: false,
      onTap: sort,
      child: Container(
        height: _rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerLeft,
        child: label,
      ),
    );
    return SizedBox(
      width: _widths[c],
      child: Stack(children: [
        Positioned.fill(
          child: c == TableCol.title
              ? heading
              : DragTarget<TableCol>(
                  onWillAcceptWithDetails: (d) => d.data != c,
                  onAcceptWithDetails: (d) => _moveCol(d.data, c),
                  builder: (context, over, _) => ColoredBox(
                    color: over.isEmpty ? Colors.transparent : scheme.secondaryContainer,
                    child: Draggable<TableCol>(
                      data: c,
                      axis: Axis.horizontal,
                      feedback: Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(padding: const EdgeInsets.all(10), child: label),
                      ),
                      child: heading,
                    ),
                  ),
                ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (d) => setState(() => _sizing =
                  (c, ((_sizing?.$2 ?? _widths[c]!) + d.delta.dx).clamp(TableCol.least, TableCol.most).toDouble())),
              onHorizontalDragEnd: (_) {
                final to = _sizing;
                _sizing = null;
                if (to != null) _setLook(_look.copyWith(widths: {..._look.widths, c: to.$2}));
              },
              onDoubleTap: () => _setLook(_look.copyWith(widths: {..._look.widths}..remove(c))),
              child: SizedBox(
                width: 9,
                // The last one has the edge of the table beside it.
                child: c == _look.cols.last
                    ? null
                    : Center(child: SizedBox(width: 1, height: 18, child: ColoredBox(color: scheme.outlineVariant))),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  /// Puts column [c] where [at] is.
  void _moveCol(TableCol c, TableCol at) {
    final cols = [..._look.cols], to = cols.indexOf(at);
    cols
      ..remove(c)
      ..insert(to, c);
    _setLook(_look.copyWith(cols: cols));
  }

  Widget _groupRow(TableRows g, ColorScheme scheme, BorderSide line) {
    final folded = _look.folded.contains(g.key);
    final minutes = g.tasks.fold(0, (n, t) => n + (tableLength(t, data) ?? 0));
    return Material(
      color: scheme.surfaceContainerLow,
      child: InkWell(
        canRequestFocus: false,
        onTap: () => _setLook(_look.copyWith(folded: {..._look.folded}.._flipped(g.key))),
        child: Container(
          decoration: BoxDecoration(border: Border(bottom: line)),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: [
            Icon(folded ? Icons.chevron_right : Icons.expand_more, size: 20),
            const SizedBox(width: 8),
            Text(g.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 10),
            Text('${g.tasks.length} task${g.tasks.length == 1 ? '' : 's'}${minutes == 0 ? '' : ', ${describeLength(minutes)}'}',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }

  Widget _taskRow(BuildContext context, Task t, DateTime now, ColorScheme scheme, BorderSide line) {
    final picked = _picked.contains(t.id);
    return TaskMenuArea(
      key: ValueKey(t.id),
      task: t,
      onOpenMenu: (at) {
        // For every ticked row when this is one of them, else for this one.
        if (!picked) setState(_picked.clear);
        _ring(t.id);
        _host?.open(_targets, at, onClose: _takeKeys);
      },
      child: _HoverRow(
        color: picked ? scheme.secondaryContainer.withValues(alpha: 0.6) : null,
        line: line,
        builder: (hover) => Row(children: [
          SizedBox(
            width: _tickWidth,
            child: ExcludeFocus(
              child: Checkbox(
                semanticLabel: 'Select ${t.title}',
                value: picked,
                onChanged: (_) {
                  _keys.requestFocus();
                  _pick(t);
                },
              ),
            ),
          ),
          for (final c in _look.cols) _cell(t, c, now, scheme, hover),
        ]),
      ),
    );
  }

  Widget _cell(Task t, TableCol c, DateTime now, ColorScheme scheme, bool hover) {
    final ring = _row == t.id && _col == c;
    final editing = _editing == (t.id, c);
    return Builder(
      key: ring ? _ringKey : null,
      builder: (context) => Semantics(
        button: c.picked,
        label: '${c.label}: ${tableText(t, c, data, now)}',
        excludeSemantics: !editing && c != TableCol.title,
        child: MouseRegion(
          cursor: c.typed && ring ? SystemMouseCursors.text : SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: editing
                ? null
                : () => _click(t, c, (context.findRenderObject()! as RenderBox).localToGlobal(const Offset(0, _rowHeight))),
            child: Container(
              width: _widths[c],
              height: _rowHeight,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                color: editing ? scheme.surface : null,
                border: Border.all(
                    width: 2,
                    color: !ring
                        ? Colors.transparent
                        : editing && _editError != null
                            ? scheme.error
                            : scheme.primary),
                borderRadius: BorderRadius.circular(5),
              ),
              child: editing ? _typeBox(c) : _content(t, c, now, scheme, ring || hover),
            ),
          ),
        ),
      ),
    );
  }

  Widget _typeBox(TableCol c) => Tooltip(
        message: _editError ?? '',
        child: TextField(
          controller: _edit,
          focusNode: _editFocus,
          style: TextStyle(fontSize: 13.5, fontWeight: c == TableCol.title ? FontWeight.w600 : null),
          decoration: InputDecoration.collapsed(hintText: c == TableCol.length ? '45m, 2h' : null),
          onChanged: (_) {
            if (_editError != null) setState(() => _editError = null);
          },
        ),
      );

  Widget _content(Task t, TableCol c, DateTime now, ColorScheme scheme, bool near) {
    final text = tableText(t, c, data, now);
    Widget words({Color? color, bool strong = false, String? tip}) {
      final w = Text(text,
          overflow: TextOverflow.ellipsis,
          softWrap: false,
          style: TextStyle(fontSize: 13.5, color: color, fontWeight: strong ? FontWeight.w600 : null));
      return tip == null ? w : Tooltip(message: tip, waitDuration: const Duration(milliseconds: 600), child: w);
    }

    final Widget body = switch (c) {
      TableCol.title => Row(children: [
          Container(
            width: 10,
            height: 22,
            decoration: BoxDecoration(
              color: data.isLocked(t) ? lockedColor : ageColor(t, data.hoursToRed, byDue: data.colourByDue, now: now),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(child: words(strong: true, tip: t.title)),
          if (data.isLocked(t))
            const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.lock_outline, size: 15)),
          if (t.starred && !_look.cols.contains(TableCol.star))
            Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.star, size: 15, color: scheme.tertiary)),
        ]),
      TableCol.due => words(
          color: t.dueAt != null && t.dueAt!.isBefore(now) ? scheme.error : null,
          tip: t.dueAt == null ? null : dateTimeFmt.format(t.dueAt!)),
      TableCol.deadline => words(
          color: t.deadline != null && t.deadline!.isBefore(now) ? scheme.error : null,
          tip: t.deadline == null ? null : dateTimeFmt.format(t.deadline!)),
      TableCol.added => words(color: scheme.onSurfaceVariant, tip: dateTimeFmt.format(t.createdAt)),
      TableCol.steps when t.steps.isNotEmpty => Row(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                minHeight: 6,
                value: t.steps.where((s) => s.done).length / t.steps.length,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(fontSize: 12.5)),
        ]),
      TableCol.star => Icon(t.starred ? Icons.star : Icons.star_border,
          size: 18, color: t.starred ? scheme.tertiary : scheme.outlineVariant),
      _ => words(),
    };
    if (!near) return body;
    if (c == TableCol.title) {
      return Row(children: [
        Expanded(child: body),
        ExcludeFocus(
          child: IconButton(
            tooltip: 'Open the task (${keyHint('Enter')})',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            iconSize: 17,
            icon: const Icon(Icons.open_in_new),
            onPressed: () => _do.onOpen(t),
          ),
        ),
      ]);
    }
    if (!c.picked) return body;
    return Row(children: [
      Expanded(child: body),
      Icon(Icons.expand_more, size: 17, color: scheme.onSurfaceVariant),
    ]);
  }

  /// The line under the last task: a button, or a box to type a new one.
  Widget _lastRow(ColorScheme scheme) => Align(
        alignment: Alignment.centerLeft,
        child: _adding
            ? Padding(
                padding: const EdgeInsets.only(left: _tickWidth + 10),
                child: SizedBox(
                  width: 520,
                  child: TextField(
                    controller: _newText,
                    focusNode: _newFocus,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    decoration: const InputDecoration.collapsed(hintText: 'New task, e.g. "Call the bank friday #chores"'),
                  ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.only(left: 4),
                child: TextButton.icon(
                  icon: const Icon(Icons.add, size: 18),
                  label: Text('New row  (${keyHint('N')})'),
                  onPressed: _newRow,
                ),
              ),
      );

  /// What to do with the ticked rows.
  Widget _pickedBar(BuildContext context, double width) {
    final scheme = Theme.of(context).colorScheme;
    final tasks = _pickedTasks;
    final minutes = tasks.fold(0, (n, t) => n + (tableLength(t, data) ?? 0));
    final locked = tasks.every(data.isLocked);
    final color = scheme.onInverseSurface;
    Widget tool(IconData icon, String label, void Function(Offset at)? run) => Builder(
          builder: (c) {
            // The menu opens above the bar when there is no room under it.
            final press = run == null ? null : () => run((c.findRenderObject()! as RenderBox).localToGlobal(Offset.zero));
            return width < 900
                ? IconButton(tooltip: label, color: color, iconSize: 20, icon: Icon(icon), onPressed: press)
                : TextButton.icon(
                    style: TextButton.styleFrom(
                        foregroundColor: color, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14)),
                    icon: Icon(icon, size: 18),
                    label: Text(label),
                    onPressed: press,
                  );
          },
        );
    void Function(Offset at) lines(List<Widget> Function(List<Task> tasks) of) => (at) => _menu(() => of(_pickedTasks), at);
    final canPlan = modeNow.toolOn(ModeTool.dayPlan) && (tasks.length == 1 || data.helperOn(Helper.planMyDay));
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
        decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Expanded(
            child: Text('${tasks.length} selected${minutes == 0 ? '' : ', ${describeLength(minutes)} of work'}',
                overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
          ),
          tool(Icons.event_outlined, 'Due', lines(_do.dueLines)),
          tool(Icons.folder_outlined, 'Category', lines(_do.categoryLines)),
          tool(Icons.tag, 'Tag', lines((tasks) => _do.tagLines(tasks, stay: true))),
          if (data.stages.isNotEmpty) tool(Icons.view_kanban_outlined, 'Stage', lines(_do.stageLines)),
          if (canPlan) tool(Icons.view_day_outlined, 'Plan', (_) => widget.onPlan(tasks)),
          tool(Icons.check, 'Tick off', locked ? null : (_) => _do.tickOff(tasks)),
          tool(Icons.delete_outline, 'Delete', (_) => _do.delete(tasks)),
          IconButton(
              tooltip: 'Clear the selection',
              color: color,
              iconSize: 20,
              icon: const Icon(Icons.close),
              onPressed: () => setState(_picked.clear)),
        ]),
      ),
    );
  }
}

extension on Set<String> {
  void _flipped(String x) => contains(x) ? remove(x) : add(x);
}

/// A row that is lighter under the mouse, and says so to what is in it.
class _HoverRow extends StatefulWidget {
  const _HoverRow({required this.color, required this.line, required this.builder});

  final Color? color;
  final BorderSide line;
  final Widget Function(bool hover) builder;

  @override
  State<_HoverRow> createState() => _HoverRowState();
}

class _HoverRowState extends State<_HoverRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: widget.color ?? (_hover ? Theme.of(context).colorScheme.surfaceContainerLow : null),
            border: Border(bottom: widget.line),
          ),
          child: widget.builder(_hover),
        ),
      );
}
