import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../desktop.dart';
import '../models.dart';
import '../screens/focus_page.dart' show startFocusOn;
import '../screens/kanban_page.dart' show moveWithRule;
import '../screens/settings_page.dart' show askText;
import '../store.dart';
import '../tags.dart';
import '../task_actions.dart';
import 'make_step.dart';
import 'plan_time_sheet.dart';
import 'tag_widgets.dart';

/// Item 124: what the right-click menu and the keyboard can do to a task, or to several at once,
/// with the questions some of them ask first.
class TaskCommands {
  TaskCommands({
    required this.store,
    required this.context,
    required this.onOpen,
    required this.onDone,
    required this.onGone,
    required this.onUndoable,
  });

  final AppStore store;

  /// Where dialogs and pages open from.
  final BuildContext Function() context;
  final void Function(Task t) onOpen;

  /// Something was changed: say so, with Undo.
  final void Function(Deed deed) onDone;

  /// These tasks left the list (ticked off, deleted or made into a step).
  final void Function(List<Task> tasks) onGone;

  /// Something was changed that already said so itself: only keep how to undo it.
  final void Function(String said, VoidCallback undo) onUndoable;

  AppData get data => store.data;
  late final actions = TaskActions(store);

  void _did(Deed? deed) {
    if (deed != null) onDone(deed);
  }

  void tickOff(List<Task> tasks) {
    final deed = actions.tickOff(tasks);
    if (deed == null) {
      final first = data.task(tasks.firstOrNull?.afterIds.where((id) => data.active.any((a) => a.id == id)).firstOrNull);
      if (first != null) {
        ScaffoldMessenger.of(context())
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text('Still waiting for "${first.title}"')));
      }
      return;
    }
    onGone(tasks);
    onDone(deed);
  }

  void delete(List<Task> tasks) {
    final deed = actions.delete(tasks);
    if (deed == null) return;
    onGone(tasks);
    onDone(deed);
  }

  void due(List<Task> tasks, String label, DateTime? day) => _did(actions.due(tasks, day, day == null ? label : 'Due ${label.toLowerCase()}'));

  Future<void> pickDue(List<Task> tasks) async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context(),
      helpText: tasks.length == 1 ? 'Due date for "${tasks.single.title}"' : 'Due date for ${tasks.length} tasks',
      initialDate: tasks.first.dueAt ?? now.add(const Duration(days: 1)),
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 10),
    );
    if (day != null) _did(actions.due(tasks, day, 'Due ${DateFormat('EEE d MMM').format(day)}'));
  }

  Future<void> pickDeadline(List<Task> tasks) async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context(),
      helpText: tasks.length == 1 ? 'Deadline for "${tasks.single.title}"' : 'Deadline for ${tasks.length} tasks',
      initialDate: tasks.first.deadline ?? tasks.first.dueAt ?? now.add(const Duration(days: 1)),
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 10),
    );
    if (day != null) _did(actions.deadline(tasks, day, 'Deadline ${DateFormat('EEE d MMM').format(day)}'));
  }

  void rename(Task t, String title) => _did(actions.rename(t, title));
  void length(List<Task> tasks, int? minutes) => _did(actions.length(tasks, minutes));
  void waitingOn(List<Task> tasks, String? who) => _did(actions.waitingOn(tasks, who));
  void noTags(List<Task> tasks) => _did(actions.noTags(tasks));
  void noDeadline(List<Task> tasks) => _did(actions.deadline(tasks, null, 'No deadline'));
  void category(List<Task> tasks, String? id) => _did(actions.category(tasks, id));
  void star(List<Task> tasks) => _did(actions.star(tasks));
  void worked(List<Task> tasks) => _did(actions.worked(tasks));
  void tag(List<Task> tasks, String tag) => _did(actions.tag(tasks, tag));
  void box(List<Task> tasks, MatrixBox? b) => _did(actions.box(tasks, b));

  Future<void> newTag(List<Task> tasks) async {
    if (tasks.length == 1) return showTaskTagsSheet(context(), store, tasks.single);
    final typed = await askText(context(), 'Tag for ${tasks.length} tasks');
    final tag = typed == null ? null : tagSpelling(data, typed);
    if (tag != null) _did(actions.tag(tasks, tag));
  }

  /// Into the last stage, Settings (Kanban board) says whether it is ticked off too.
  Future<void> stage(List<Task> tasks, KanbanStage? to) async {
    if (to == null || to.id != data.stages.lastOrNull?.id) return _did(actions.stage(tasks, to));
    if (tasks.length == 1) {
      final undo = await moveWithRule(context(), store, tasks.single, to, MoveHow.menu);
      if (undo == null) return;
      if (tasks.single.closedAt != null) onGone(tasks);
      return onUndoable('Moved ${TaskActions.named(tasks)} to ${to.name}', undo);
    }
    if (data.kanbanDone == KanbanDone.always) return tickOff(tasks);
    _did(actions.stage(tasks, to));
  }

  void plan(Task t) => showPlanTimeSheet(context(), store, t);
  void focus(Task t) => startFocusOn(context(), store, t);

  Future<void> makeStep(Task t) async {
    final undo = await askMakeStep(context(), store, t);
    if (undo == null) return;
    onGone([t]);
    onUndoable('Made "${t.title}" into a step', undo);
  }

  /// The right-click menu for [tasks]. With [byKey] the first line is ready for the arrow keys.
  List<Widget> menu(List<Task> tasks, {bool byKey = false}) {
    if (tasks.isEmpty) return const [];
    final one = tasks.length == 1 ? tasks.single : null;
    final now = DateTime.now();
    final locked = tasks.every(data.isLocked);
    bool all(bool Function(Task t) test) => tasks.every(test);

    Widget item(IconData? icon, String label, VoidCallback? run, {String hint = '', bool red = false, bool first = false}) =>
        MenuLine(icon: icon, label: label, hint: hint, red: red, autofocus: byKey && first, onPressed: run);

    return [
      if (one == null)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          child: Text('${tasks.length} tasks', style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      if (one != null) item(Icons.open_in_new, 'Open', () => onOpen(one), hint: 'Enter', first: true),
      item(Icons.check_box_outlined, 'Tick off', locked ? null : () => tickOff(tasks), hint: 'Space', first: one == null),
      item(Icons.event_available_outlined,
          all((t) => t.workedOn(now)) ? 'Not worked on it today' : 'Worked on it today', () => worked(tasks),
          hint: 'W'),
      if (one != null) item(Icons.timer_outlined, 'Start focus timer', () => focus(one), hint: 'F'),
      menuDivider,
      MenuMore(Icons.event_outlined, 'Due', dueLines(tasks)),
      if (one != null) item(Icons.view_day_outlined, 'Plan a time', () => plan(one), hint: 'P'),
      MenuMore(Icons.folder_outlined, 'Category', categoryLines(tasks)),
      MenuMore(Icons.tag, 'Tags', tagLines(tasks)),
      if (data.stages.isNotEmpty) MenuMore(Icons.view_kanban_outlined, 'Board stage', stageLines(tasks)),
      MenuMore(Icons.grid_view, 'Matrix box', boxLines(tasks)),
      menuDivider,
      item(all((t) => t.starred) ? Icons.star : Icons.star_border, all((t) => t.starred) ? 'Take the star off' : 'Star',
          () => star(tasks),
          hint: 'S'),
      if (one != null) item(Icons.subdirectory_arrow_right, 'Make into a step of…', () => makeStep(one)),
      item(Icons.delete_outline, 'Delete', () => delete(tasks), hint: 'Del', red: true),
    ];
  }

  /// Item 128: the choices for one thing, in the menu above and under a cell of the table. With
  /// [byKey] the one set now (or the first) is ready for the arrow keys.
  List<Widget> dueLines(List<Task> tasks, {bool byKey = false}) {
    final days = dueChoices(DateTime.now());
    bool on(DateTime day) => tasks.every((t) => t.dueAt != null && DateUtils.isSameDay(t.dueAt, day));
    return choiceLines(byKey: byKey, [
      for (final (label, day) in days) (label, on(day), () => due(tasks, label, day), hint: _shortDay(day)),
      null,
      ('Pick a date', false, () => pickDue(tasks), hint: 'D'),
      ('No date', tasks.every((t) => t.dueAt == null), () => due(tasks, 'No date', null), hint: ''),
    ]);
  }

  List<Widget> categoryLines(List<Task> tasks, {bool byKey = false}) => choiceLines(byKey: byKey, [
        ('No category', tasks.every((t) => data.category(t.categoryId) == null), () => category(tasks, null), hint: ''),
        for (final c in data.categories)
          (c.name, tasks.every((t) => t.categoryId == c.id), () => category(tasks, c.id), hint: ''),
      ]);

  /// With [stay] the menu stays open for more than one tag.
  List<Widget> tagLines(List<Task> tasks, {bool byKey = false, bool stay = false}) {
    final tags = tagsInUse(data);
    return [
      ...choiceLines(byKey: byKey && tags.isNotEmpty, stay: stay, [
        for (final x in tags.take(12))
          ('#${x.tag}', tasks.every((t) => hasTag(t, x.tag)), () => tag(tasks, x.tag), hint: ''),
      ]),
      if (tags.isNotEmpty) menuDivider,
      ...choiceLines(byKey: byKey && tags.isEmpty, [
        (tags.length > 12 ? 'More tags or a new one' : 'New tag', false, () => newTag(tasks), hint: ''),
      ]),
    ];
  }

  List<Widget> stageLines(List<Task> tasks, {bool byKey = false}) => choiceLines(byKey: byKey, [
        for (final s in data.stages)
          (s.name, tasks.every((t) => t.kanban && t.stageId == s.id), () => stage(tasks, s), hint: ''),
        null,
        ('Not on the board', tasks.every((t) => !t.kanban), () => stage(tasks, null), hint: ''),
      ]);

  List<Widget> boxLines(List<Task> tasks, {bool byKey = false}) => choiceLines(byKey: byKey, [
        for (final b in MatrixBox.values)
          (data.boxName(b), tasks.every((t) => t.matrixBox == b.id), () => box(tasks, b), hint: ''),
        null,
        ('Not on the matrix', tasks.every((t) => t.matrixBox == null), () => box(tasks, null), hint: ''),
      ]);

  List<Widget> deadlineLines(List<Task> tasks, {bool byKey = false}) => choiceLines(byKey: byKey, [
        ('Pick a date', false, () => pickDeadline(tasks), hint: ''),
        ('No deadline', tasks.every((t) => t.deadline == null), () => _did(actions.deadline(tasks, null, 'No deadline')), hint: ''),
      ]);

  static String _shortDay(DateTime d) => DateFormat('EEE d').format(d);
}

/// The look of the menus of tasks and of the buttons at the top of a view.
final taskMenuStyle = MenuStyle(
  padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
  shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))),
);

const menuDivider = Divider(height: 9, thickness: 1);

/// Lines to pick from, with a tick at what is set now; null is a line across. With [byKey] the one
/// set now (or the first) is ready for the arrow keys; with [stay] a pick leaves the menu open.
List<Widget> choiceLines(List<(String, bool, VoidCallback, {String hint})?> choices, {bool byKey = false, bool stay = false}) {
  final at = max(0, choices.indexWhere((c) => c != null && c.$2));
  return [
    for (final (i, c) in choices.indexed)
      if (c == null)
        menuDivider
      else
        MenuLine(
          icon: c.$2 ? Icons.check : null,
          label: c.$1,
          hint: c.hint,
          autofocus: byKey && i == at,
          stay: stay,
          onPressed: c.$3,
        ),
  ];
}

/// A line that opens more lines beside it.
class MenuMore extends StatelessWidget {
  const MenuMore(this.icon, this.label, this.children, {super.key});

  final IconData icon;
  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SubmenuButton(
        style: MenuLine.styleOf(context),
        menuStyle: taskMenuStyle,
        leadingIcon: Icon(icon, size: 18),
        menuChildren: children,
        child: Text(label),
      );
}

/// One line of the menu: an icon (or a tick for what is set now), the words and the key.
class MenuLine extends StatelessWidget {
  const MenuLine({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.hint = '',
    this.red = false,
    this.autofocus = false,
    this.stay = false,
  });

  final IconData? icon;
  final String label;
  final VoidCallback? onPressed;
  final String hint;
  final bool red;
  final bool autofocus;

  /// The menu stays open after a click.
  final bool stay;

  static ButtonStyle styleOf(BuildContext context) => MenuItemButton.styleFrom(
        minimumSize: const Size(236, 34),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13.5),
        visualDensity: VisualDensity.standard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = styleOf(context);
    return MenuItemButton(
      autofocus: autofocus,
      closeOnActivate: !stay,
      style: red
          ? style.copyWith(
              foregroundColor: WidgetStatePropertyAll(scheme.error), iconColor: WidgetStatePropertyAll(scheme.error))
          : style,
      leadingIcon: SizedBox(width: 18, child: icon == null ? null : Icon(icon, size: 18)),
      trailingIcon: hint.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Text(hint, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}

/// Item 124: holds the right-click menu for everything inside [child]; [TaskMenuArea]s open it.
class TaskMenuHost extends StatefulWidget {
  const TaskMenuHost({super.key, required this.commands, required this.child});

  final TaskCommands commands;
  final Widget child;

  static TaskMenuHostState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_MenuScope>()?.host;

  @override
  State<TaskMenuHost> createState() => TaskMenuHostState();
}

class TaskMenuHostState extends State<TaskMenuHost> {
  final _menu = MenuController();
  List<String> _ids = const [];
  bool _byKey = false;

  /// Item 128: other lines to show than the ones for [tasks], and what to do once they close.
  List<Widget> Function()? _lines;
  VoidCallback? _onClose;

  /// Where the open menu is, and the place of the one that the click going on now has closed.
  Offset? _at, _shut;

  bool get isOpen => _menu.isOpen;

  /// The tasks the menu is for.
  List<Task> get tasks => [for (final id in _ids) ?widget.commands.data.active.where((t) => t.id == id).firstOrNull];

  void open(List<Task> tasks, Offset at, {bool byKey = false, VoidCallback? onClose}) {
    if (tasks.isEmpty) return;
    _open(at, onClose, () {
      _ids = [for (final t in tasks) t.id];
      _byKey = byKey;
      _lines = null;
    });
  }

  /// Opens a menu with other [lines], such as the choices for one cell of the table.
  void openLines(List<Widget> Function() lines, Offset at, {VoidCallback? onClose}) => _open(at, onClose, () {
        _ids = const [];
        _lines = lines;
      });

  void _open(Offset at, VoidCallback? onClose, VoidCallback set) {
    // A click on the button of the menu that was open only closes it.
    if (_shut == at) return;
    // First, as closing the one that is open runs its own.
    if (_menu.isOpen) _menu.close();
    _onClose = onClose;
    _at = at;
    setState(set);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _menu.open(position: (context.findRenderObject()! as RenderBox).globalToLocal(at));
    });
  }

  void close() => _menu.close();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        // The ticks in a menu that stays open.
        listenable: widget.commands.store,
        builder: (context, child) => Stack(fit: StackFit.passthrough, alignment: Alignment.topLeft, children: [
          child!,
          // Beside the page, not around it: a click on what is in the anchor counts as one in the
          // menu, and does not close it.
          Positioned(
            left: 0,
            top: 0,
            child: MenuAnchor(
              controller: _menu,
              style: taskMenuStyle,
              onClose: () {
                final then = _onClose;
                _onClose = null;
                then?.call();
              },
              menuChildren: _lines?.call() ?? widget.commands.menu(tasks, byKey: _byKey),
              child: const SizedBox.shrink(),
            ),
          ),
        ]),
        child: Listener(
          // Comes before the menu closes.
          onPointerDown: (e) => _shut = _menu.isOpen && e.buttons == kPrimaryButton ? _at : null,
          // Once the click has done its work.
          onPointerUp: (_) => scheduleMicrotask(() => _shut = null),
          onPointerCancel: (_) => _shut = null,
          child: _MenuScope(host: this, child: widget.child),
        ),
      );
}

class _MenuScope extends InheritedWidget {
  const _MenuScope({required this.host, required super.child});

  final TaskMenuHostState host;

  @override
  bool updateShouldNotify(_MenuScope old) => host != old.host;
}

/// Item 124: a task on any screen: a right-click on it opens the task menu. On a phone or tablet
/// it is just [child].
class TaskMenuArea extends StatelessWidget {
  const TaskMenuArea({super.key, required this.task, required this.child, this.onOpenMenu});

  final Task task;
  final Widget child;

  /// Used by the task list, where a right-click also selects.
  final void Function(Offset at)? onOpenMenu;

  @override
  Widget build(BuildContext context) {
    if (!isComputer || task.closedAt != null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (d) => onOpenMenu != null
          ? onOpenMenu!(d.globalPosition)
          : TaskMenuHost.maybeOf(context)?.open([task], d.globalPosition),
      child: child,
    );
  }
}
