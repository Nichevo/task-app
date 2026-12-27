import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../day_plan.dart';
import '../models.dart';
import '../screens/task_page.dart';
import '../store.dart';
import 'day_plan_add.dart';
import 'plan_time_sheet.dart';

/// What the Day plan and the week planner (item 130) do to a planned time: move and stretch it with
/// what comes after it, and tick it, each with Undo and the questions some of them ask first.
class PlanActions {
  PlanActions(this.store, this._context, {this.onUndoable});

  final AppStore store;

  /// Where questions and notes open from.
  final BuildContext Function() _context;

  /// Also told of each change that can be undone, for Ctrl Z.
  final void Function(String said, VoidCallback undo)? onUndoable;

  AppData get data => store.data;

  /// Says what changed, with Undo.
  void changed(String text, VoidCallback undo) {
    ScaffoldMessenger.of(_context())
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text), action: SnackBarAction(label: 'Undo', onPressed: undo)));
    onUndoable?.call(text, undo);
  }

  /// Settings' "When a bar moves": all of [moves], none of them, or what the answer to [title]
  /// says; null when it is closed without one.
  Future<List<PlanMove>?> _ask(List<PlanMove> moves, String title, String text) async {
    if (moves.isEmpty || data.ganttPush == GanttPush.never) return const [];
    if (data.ganttPush == GanttPush.always) return moves;
    final yes = await showDialog<bool>(
      context: _context(),
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Leave them')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Move them')),
        ],
      ),
    );
    if (yes == null) return null;
    return yes ? moves : const [];
  }

  /// What comes after [b], moved later if [b] now runs into it.
  Future<List<PlanMove>?> _pushFor(PlanBlock b, DateTime start, int minutes) async {
    if (b.shared || !start.add(Duration(minutes: minutes)).isAfter(b.end) && DateUtils.isSameDay(start, b.start)) return const [];
    final moves = pushAfter(data, b, start, minutes);
    final n = moves.map((m) => m.slot).toSet().length;
    return _ask(moves, 'Move what comes after?',
        '"${b.title}" now runs into $n planned time${n == 1 ? '' : 's'} after it. Move ${n == 1 ? 'it' : 'them'} later, keeping the gaps?');
  }

  /// A band that leaves room is moving: what's planned inside it, to move with it.
  Future<List<PlanMove>?> _bandFor(PlanBlock b, DateTime start) async {
    final moves = insideBand(data, b, start);
    final n = moves.length;
    return _ask(moves, 'Move what\'s inside it too?',
        '$n planned time${n == 1 ? ' is' : 's are'} inside "${b.title}". Move ${n == 1 ? 'it' : 'them'} with it?');
  }

  Future<void> shift(PlanBlock b, int minutes) => moveTo(b, b.start.add(Duration(minutes: minutes)));

  /// Moves [b] to [start], on its own day or another one.
  Future<void> moveTo(PlanBlock b, DateTime start) async {
    final context = _context();
    final before = b.start;
    if (start == before) return;
    final push = b.shared ? await _bandFor(b, start) : await _pushFor(b, start, b.slot.minutes);
    if (push == null || !context.mounted) return;
    final inside = [for (final st in b.inside) (st, st.start)];
    store.updateSlot(b.task, b.slot, start: start);
    // A task's steps planned inside it move with it.
    for (final (st, at) in inside) {
      store.updateSlot(st.task, st.slot, start: start.add(at.difference(before)));
    }
    store.applyPlanMoves(push);
    final where = DateUtils.isSameDay(start, before)
        ? 'now starts ${DateFormat('HH:mm').format(start)}'
        : 'moved to ${DateFormat('EEE d MMM, HH:mm').format(start)}';
    changed(
      '"${b.title}" $where'
      '${push.isEmpty ? '' : b.shared ? ', with ${_moved(push).replaceFirst(' other', ' thing')} inside it' : ', and ${_moved(push)} moved later'}',
      () {
        store.applyPlanMoves(push, back: true);
        for (final (st, at) in inside) {
          store.updateSlot(st.task, st.slot, start: at);
        }
        store.updateSlot(b.task, b.slot, start: before);
      },
    );
  }

  /// Makes [b] longer (or shorter) by [minutes].
  Future<void> stretch(PlanBlock b, int minutes) async {
    final context = _context();
    final to = max(data.dayPlan.snap, b.slot.minutes + minutes);
    final push = await _pushFor(b, b.start, to);
    if (push == null || !context.mounted) return;
    final was = b.slot.minutes;
    store.updateSlot(b.task, b.slot, minutes: to);
    store.applyPlanMoves(push);
    changed(
      '"${b.title}" now ends ${DateFormat('HH:mm').format(b.start.add(Duration(minutes: to)))}'
      '${push.isEmpty ? '' : ', and ${_moved(push)} moved later'}',
      () {
        store.applyPlanMoves(push, back: true);
        store.updateSlot(b.task, b.slot, minutes: was);
      },
    );
  }

  String _moved(List<PlanMove> moves) {
    final n = moves.map((m) => m.slot).toSet().length;
    return '$n other${n == 1 ? '' : 's'}';
  }

  /// Adds a new task or step at [start], or plans one already in the app then.
  Future<void> addAt(DateTime start) async {
    final context = _context();
    final added = await showAddAtSheet(context, store, start, onExisting: (at) async {
      final p = await pickPlanItem(context, data, title: 'Plan at ${DateFormat('HH:mm').format(at)}', at: at);
      if (p == null || !context.mounted) return;
      await showPlanTimeSheet(context, store, p.task, step: p.step, start: at, day: DateUtils.dateOnly(at));
    });
    if (added == null || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(added.step == null
            ? 'Added "${added.title}" at ${DateFormat('HH:mm').format(added.start)}'
            : 'Added step "${added.title}" to "${added.task.title}" at ${DateFormat('HH:mm').format(added.start)}'),
        action: SnackBarAction(
          label: 'Open',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TaskPage(store: store, task: added.task))),
        ),
      ));
  }

  /// Takes [b]'s time off the plan.
  void remove(PlanBlock b) {
    store.removeSlot(b.task, b.slot);
    changed('Removed "${b.title}" from ${DateFormat('HH:mm').format(b.start)}', () => store.restoreSlot(b.task, b.slot));
  }

  /// Plans [b]'s task's steps that have no time inside [b]'s own time, back to back.
  void stepsInside(PlanBlock b) {
    final added = store.planStepsInOrder(b.task, b.start, within: b.slot.minutes);
    if (added.isEmpty) return;
    changed(
      'Planned ${added.length} step${added.length == 1 ? '' : 's'} inside "${b.title}"',
      () => store.removeSlots(b.task, added),
    );
  }

  Future<void> toggle(PlanBlock b) async {
    final context = _context();
    final t = b.task;
    final messenger = ScaffoldMessenger.of(context);
    if (b.done) {
      if (b.step == null && t.closedAt != null) store.restore(t);
      store.untickSlot(t, b.slot);
      return;
    }
    int? index;
    Task? spawned;
    final r = store.tickSlot(t, b.slot, onComplete: (i, next) {
      index = i;
      spawned = next;
    });
    messenger.clearSnackBars();
    switch (r) {
      case SlotTick.step:
        break;
      case SlotTick.lastStep:
        if (!context.mounted) return;
        final yes = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('All steps ticked'),
            content: Text('Tick off "${t.title}" too?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not yet')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Tick it off')),
            ],
          ),
        );
        if (yes == true && t.closedAt == null) {
          final i = data.active.indexOf(t);
          final next = store.complete(t);
          messenger.showSnackBar(SnackBar(
            content: Text('Ticked off "${t.title}"'),
            action: SnackBarAction(label: 'Undo', onPressed: () => store.uncomplete(t, i, next)),
          ));
        }
      case SlotTick.worked:
        messenger.showSnackBar(SnackBar(
          content: Text(b.slot.part && !t.slots.any((x) => x.stepId == b.slot.stepId && x.doneAt == null)
              ? 'Counted as worked on today. This was part of it, so it stays open.'
              : 'Counted as worked on today. More time is planned for it later.'),
          action: SnackBarAction(label: 'Undo', onPressed: () => store.untickSlot(t, b.slot)),
        ));
      case SlotTick.done:
        messenger.showSnackBar(SnackBar(
          content: Text('Ticked off "${t.title}"'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              if (index != null) store.uncomplete(t, index!, spawned);
              store.untickSlot(t, b.slot);
            },
          ),
        ));
    }
  }

  /// 1.12.8: makes a planned task a step of another one, keeping its time on the Day plan.
  Future<void> makeStep(PlanBlock b) async {
    final context = _context();
    final parent = await pickOwner(context, data, title: 'Make "${b.task.title}" a step of', at: b.start, exclude: b.task);
    if (parent == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final (_, undo) = store.makeStep(b.task, parent);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text('"${b.task.title}" is now a step of "${parent.title}", still at ${DateFormat('HH:mm').format(b.start)}'),
        action: SnackBarAction(label: 'Undo', onPressed: undo),
      ));
  }
}
