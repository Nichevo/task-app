import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../desktop.dart';
import '../input_parse.dart';
import '../models.dart';
import '../store.dart';
import '../task_list.dart';
import 'task_block.dart' show dateTimeFmt;

/// Item 124: one line of the command box.
class Command {
  const Command(this.icon, this.name, this.run, {this.detail = '', this.hint = '', this.words = ''});

  final IconData icon;
  final String name;
  final VoidCallback run;

  /// In grey after the name.
  final String detail;

  /// The key that does the same.
  final String hint;

  /// Other words it is found by.
  final String words;
}

/// Item 124: the tasks and steps that match [query], best first: names that start with it, then
/// names with it in them, then steps, then notes, tags and the rest. With nothing typed, the
/// first of [first] (the list as it is now).
List<(Task, TaskStep?)> findTasks(AppData data, String query, {List<Task> first = const [], int most = 6}) {
  final terms = searchTerms(query);
  if (terms.isEmpty) return [for (final t in first.take(4)) (t, null)];
  final typed = foldText(query.trim());
  final found = <(int, int, Task, TaskStep?)>[];
  for (final (i, t) in data.active.indexed) {
    final name = foldText(t.title);
    final whole = terms.every(name.contains);
    if (whole) {
      found.add((name.startsWith(typed) ? 0 : 1, i, t, null));
    } else {
      final step = t.steps.where((s) => !s.done && terms.every(foldText(s.title).contains)).firstOrNull;
      if (step != null) {
        found.add((2, i, t, step));
      } else if (matchesSearch(t, query, data)) {
        found.add((3, i, t, null));
      }
    }
  }
  found.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  return [for (final (_, _, t, s) in found.take(most)) (t, s)];
}

/// Item 124: "Find a task, add one, or do something" (Ctrl K).
class CommandBox extends StatefulWidget {
  const CommandBox({
    super.key,
    required this.store,
    required this.first,
    required this.onOpen,
    required this.onAdd,
    required this.onSearch,
    required this.actions,
    required this.places,
  });

  final AppStore store;

  /// The task list as it is now, shown before anything is typed.
  final List<Task> first;
  final void Function(Task t) onOpen;
  final void Function(String text) onAdd;

  /// Opens the page that searches emails and the archive too.
  final void Function(String text) onSearch;

  /// "Do something", given the task that matches best (or the selected one).
  final List<Command> Function(Task? target) actions;
  final List<Command> places;

  @override
  State<CommandBox> createState() => _CommandBoxState();
}

class _CommandBoxState extends State<CommandBox> {
  final _input = TextEditingController();
  late final _focus = FocusNode(onKeyEvent: _key);
  final _scroll = ScrollController();
  int _at = 0;
  List<Command> _rows = const [];

  AppData get data => widget.store.data;

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _move(1);
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (e is! KeyDownEvent) break;
        commandHeld ? _add() : _run(_rows.elementAtOrNull(_at));
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _move(int by) {
    if (_rows.isEmpty) return;
    setState(() => _at = (_at + by) % _rows.length);
  }

  void _add() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    Navigator.pop(context);
    widget.onAdd(text);
  }

  void _run(Command? c) {
    if (c == null) return _add();
    Navigator.pop(context);
    c.run();
  }

  /// "due Fri 15 Jan, 17:00, Work": what the words typed will set on the new task.
  String _reads(String text) {
    final p = parseInput(text, data, DateTime.now());
    return [
      if (p.due != null) 'due ${dateTimeFmt.format(p.due!)}',
      ?data.category(p.categoryId)?.name,
      for (final x in p.tags) '#$x',
    ].join(', ');
  }

  String _taskDetail(Task t, TaskStep? s) {
    if (s != null) return 'Step in ${t.title}';
    final now = DateTime.now();
    final due = t.dueBy;
    return [
      ?data.category(t.categoryId)?.name,
      if (due != null)
        due.isBefore(now) ? 'overdue' : 'due ${DateFormat('EEE d MMM').format(due)}',
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = _input.text.trim();
    final terms = searchTerms(text);
    final tasks = findTasks(data, text, first: widget.first);
    List<Command> matching(List<Command> all, int most) => [
          for (final c in all)
            if (terms.every(foldText('${c.name} ${c.detail} ${c.words}').contains)) c,
        ].take(most).toList();
    final target = tasks.firstOrNull?.$1;
    final search = Command(Icons.manage_search, 'Search everything for "$text"', () => widget.onSearch(text),
        detail: 'emails and the archive too');
    final groups = <(String, List<Command>)>[
      (
        'Tasks',
        [
          for (final (t, s) in tasks)
            Command(s == null ? Icons.check_box_outline_blank : Icons.checklist, s?.title ?? t.title,
                () => widget.onOpen(t),
                detail: _taskDetail(t, s)),
        ]
      ),
      ('Do something', matching(widget.actions(target), text.isEmpty ? 4 : 6)),
      (
        'Go to',
        [
          ...matching(widget.places, text.isEmpty ? 4 : 6),
          if (text.isNotEmpty) search,
        ]
      ),
    ];
    _rows = [for (final (_, rows) in groups) ...rows];
    // "Search everything" alone isn't a match, so Enter adds the task then.
    final nothing = text.isNotEmpty && _rows.length == 1;
    if (nothing) _rows = const [];
    if (_at >= _rows.length) _at = 0;
    final hint = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);

    var n = 0;
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, (MediaQuery.sizeOf(context).height * 0.13).clamp(16, 116), 16, 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: Material(
            color: scheme.surfaceContainerLowest,
            elevation: 12,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                height: 58,
                child: Row(children: [
                  const SizedBox(width: 18),
                  Icon(Icons.search, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      focusNode: _focus,
                      autofocus: true,
                      style: const TextStyle(fontSize: 18),
                      decoration: const InputDecoration(
                          hintText: 'Find a task, add one, or do something', border: InputBorder.none),
                      onChanged: (_) => setState(() => _at = 0),
                    ),
                  ),
                  Text('Esc', style: hint),
                  const SizedBox(width: 18),
                ]),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView(controller: _scroll, shrinkWrap: true, padding: const EdgeInsets.all(8), children: [
                  if (text.isNotEmpty)
                    _line(
                      Icons.add,
                      TextSpan(children: [
                        const TextSpan(text: 'Add a task called '),
                        TextSpan(
                            text: parseInput(text, data, DateTime.now()).title,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                      ]),
                      _reads(text),
                      keyHint('Enter'),
                      false,
                      _add,
                    ),
                  for (final (name, rows) in nothing ? const <(String, List<Command>)>[] : groups)
                    if (rows.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                        child: Text(name, style: hint.copyWith(fontWeight: FontWeight.w600)),
                      ),
                      for (final c in rows)
                        _line(c.icon, TextSpan(text: c.name), c.detail, c.hint, n++ == _at, () => _run(c)),
                    ],
                  if (nothing)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                      child: Text('Nothing matches. Press Enter to add it as a task.',
                          style: TextStyle(color: scheme.onSurfaceVariant)),
                    ),
                  if (nothing) _line(search.icon, TextSpan(text: search.name), search.detail, '', false, () => _run(search)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _line(IconData icon, InlineSpan name, String detail, String hint, bool picked, VoidCallback run) {
    final scheme = Theme.of(context).colorScheme;
    return InView(
      now: picked,
      child: Material(
        color: picked ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          canRequestFocus: false,
          onTap: run,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: SizedBox(
              height: 42,
              child: Row(children: [
                Icon(icon, size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Row(children: [
                    Flexible(child: Text.rich(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (detail.isNotEmpty)
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10),
                          child: Text(detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                        ),
                      ),
                  ]),
                ),
                if (hint.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Text(hint, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Item 124: scrolls [child] into view when [now] becomes true (the line or task the arrow keys
/// are on).
class InView extends StatefulWidget {
  const InView({super.key, required this.now, required this.child});

  final bool now;
  final Widget child;

  @override
  State<InView> createState() => _InViewState();
}



class _InViewState extends State<InView> {
  @override
  void didUpdateWidget(InView old) {
    super.didUpdateWidget(old);
    if (widget.now && !old.now) _show();
  }

  void _show() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        for (final policy in const [
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ]) {
          Scrollable.ensureVisible(context, alignmentPolicy: policy);
        }
      });

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Item 124: every shortcut, down the right-hand side (F1).
class ShortcutsSheet extends StatelessWidget {
  const ShortcutsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: 430,
        child: Material(
          color: scheme.surfaceContainerLowest,
          elevation: 8,
          child: SafeArea(
            child: ListView(padding: const EdgeInsets.fromLTRB(24, 14, 24, 24), children: [
              Row(children: [
                Expanded(child: Text('Keyboard shortcuts', style: Theme.of(context).textTheme.titleLarge)),
                IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ]),
              for (final (name, keys) in keyboardShortcuts()) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 4),
                  child: Text(name,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant)),
                ),
                for (final (what, key) in keys)
                  Container(
                    constraints: const BoxConstraints(minHeight: 34),
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant))),
                    child: Row(children: [
                      Expanded(child: Text(what)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          border: Border.all(color: scheme.outlineVariant),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(key, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
                    ]),
                  ),
              ],
              const SizedBox(height: 16),
              Text('Right-click a task for everything you can do with it.', style: TextStyle(color: scheme.onSurfaceVariant)),
            ]),
          ),
        ),
      ),
    );
  }
}
