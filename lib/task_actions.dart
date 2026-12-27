import 'dart:ui' show VoidCallback;

import 'day_plan.dart' show describeLength;
import 'models.dart';
import 'store.dart';
import 'tags.dart';

/// Item 124: what was done to one task or several, and how to undo it.
class Deed {
  const Deed(this.said, this.undo);

  /// For the note at the bottom, such as: Due Monday 11 January: "Order ink".
  final String said;
  final VoidCallback undo;
}

/// Item 124: the changes the right-click menu and the keyboard make, to one task or to several at
/// once. Each gives back null when there was nothing to change.
class TaskActions {
  const TaskActions(this.store);

  final AppStore store;

  AppData get data => store.data;

  /// The task as it is now: a sync may have replaced it since.
  Task _live(Task t) => data.task(t.id) ?? t;

  static String named(List<Task> tasks) => tasks.length == 1 ? '"${tasks.single.title}"' : '${tasks.length} tasks';

  /// Ticks off every task that isn't waiting for another one. Several at once don't ask how long
  /// each took.
  Deed? tickOff(List<Task> tasks) {
    final now = DateTime.now();
    final done = <(Task, int, Task?)>[];
    for (final t in tasks) {
      final index = data.active.indexOf(t);
      if (index < 0 || data.isLocked(t)) continue;
      done.add((t, index, store.complete(t, at: tasks.length > 1 ? now : null)));
    }
    if (done.isEmpty) return null;
    final left = tasks.length - done.length;
    return Deed(
      'Archived ${named([for (final (t, _, _) in done) t])}${left > 0 ? '. $left still waiting for another task' : ''}',
      () {
        for (final (t, index, next) in done.reversed) {
          store.uncomplete(_live(t), index, next == null ? null : _live(next));
        }
      },
    );
  }

  Deed? delete(List<Task> tasks) {
    final gone = <(Task, int)>[];
    for (final t in tasks) {
      final index = data.active.indexOf(t);
      if (index < 0) continue;
      store.delete(t);
      gone.add((t, index));
    }
    if (gone.isEmpty) return null;
    return Deed('Deleted ${named([for (final (t, _) in gone) t])}', () {
      for (final (t, index) in gone.reversed) {
        store.undelete(t, index);
      }
    });
  }

  /// Puts the due date on [day], keeping each task's own time (17:00 when it had none); null takes
  /// the date away.
  Deed? due(List<Task> tasks, DateTime? day, String said) {
    final old = [for (final t in tasks) (t, t.dueAt, t.startAt, t.timing)];
    for (final t in tasks) {
      final was = t.dueAt;
      store.setDue(t, day == null ? null : DateTime(day.year, day.month, day.day, was?.hour ?? 17, was?.minute ?? 0));
    }
    return Deed('$said: ${named(tasks)}', () {
      for (final (task, due, start, timing) in old) {
        final t = _live(task);
        t
          ..dueAt = due
          ..startAt = start
          ..timing = timing;
        store.changed(task: t);
      }
    });
  }

  Deed? category(List<Task> tasks, String? id) {
    final old = [for (final t in tasks) if (t.categoryId != id) (t, t.categoryId, t.kanban)];
    if (old.isEmpty) return null;
    for (final (t, _, _) in old) {
      store.setCategory(t, id);
    }
    return Deed('Moved ${named([for (final (t, _, _) in old) t])} to ${data.category(id)?.name ?? 'No category'}', () {
      for (final (task, was, onBoard) in old) {
        final t = _live(task)..categoryId = was;
        // The new category may have put it on the board.
        if (t.kanban && !onBoard) store.setOnBoard(t, false);
        store.changed(task: t);
      }
    });
  }

  /// Puts [tag] on every task, or takes it off when they all have it.
  Deed? tag(List<Task> tasks, String tag) {
    final off = tasks.every((t) => hasTag(t, tag));
    final change = [for (final t in tasks) if (hasTag(t, tag) == off) t];
    for (final t in change) {
      off ? store.removeTag(t, tag) : store.addTag(t, tag);
    }
    if (change.isEmpty) return null;
    return Deed('${off ? 'Took #$tag off' : 'Tagged #$tag:'} ${named(change)}', () {
      for (final t in change) {
        off ? store.addTag(_live(t), tag) : store.removeTag(_live(t), tag);
      }
    });
  }

  /// Stars every task, or takes the star off when they all have one.
  Deed? star(List<Task> tasks) {
    final on = !tasks.every((t) => t.starred);
    final change = [for (final t in tasks) if (t.starred != on) t];
    void set(bool v) {
      for (final task in change) {
        final t = _live(task)..starred = v;
        store.changed(task: t);
      }
    }

    set(on);
    return Deed('${on ? 'Starred' : 'Took the star off'} ${named(change)}', () => set(!on));
  }

  /// Ticks today as a day worked on every task, or unticks it when they all have it.
  Deed? worked(List<Task> tasks) {
    final today = DateTime.now();
    final on = !tasks.every((t) => t.workedOn(today));
    final change = [for (final t in tasks) if (t.workedOn(today) != on) t];
    for (final t in change) {
      store.setWorked(t, today, on);
    }
    return Deed('${on ? 'Worked today on' : 'Not worked today on'} ${named(change)}', () {
      for (final t in change) {
        store.setWorked(_live(t), today, !on);
      }
    });
  }

  /// Moves every task to board stage [to], putting it on the board first; null takes it off.
  Deed? stage(List<Task> tasks, KanbanStage? to) {
    final old = [
      for (final t in tasks)
        if (to == null ? t.kanban : !t.kanban || t.stageId != to.id) (t, t.kanban, t.stageId),
    ];
    if (old.isEmpty) return null;
    for (final (t, _, _) in old) {
      to == null ? store.setOnBoard(t, false) : store.moveToStage(t, to, how: MoveHow.menu);
    }
    final names = named([for (final (t, _, _) in old) t]);
    return Deed(to == null ? 'Took $names off the board' : 'Moved $names to ${to.name}', () {
      for (final (task, onBoard, stageId) in old) {
        final t = _live(task);
        final stage = data.stage(stageId);
        if (!onBoard) {
          store.setOnBoard(t, false);
        } else if (!t.kanban) {
          store.setOnBoard(t, true, stage: stage);
        } else if (stage != null) {
          store.moveToStage(t, stage, how: MoveHow.menu);
        }
      }
    });
  }

  /// Item 128, for the cells of the table: a new name; the old one stays when [title] is empty.
  Deed? rename(Task task, String title) {
    final was = task.title, name = title.trim();
    if (name.isEmpty || name == was) return null;
    return _set([task], (t) => t.title, (t, v) => t.title = v, name, 'Renamed "$was" to "$name"');
  }

  /// How long it takes, in minutes; null when not known.
  Deed? length(List<Task> tasks, int? minutes) => _set(tasks, (t) => t.estimate, (t, v) => t.estimate = v, minutes,
      minutes == null ? 'Took the length off ${named(tasks)}' : '${describeLength(minutes)} for ${named(tasks)}');

  Deed? waitingOn(List<Task> tasks, String? who) {
    final name = who == null || who.trim().isEmpty ? null : who.trim();
    return _set(tasks, (t) => t.waitingOn, (t, v) => t.waitingOn = v, name,
        name == null ? 'Not waiting on anyone: ${named(tasks)}' : 'Waiting on $name: ${named(tasks)}');
  }

  Deed? noTags(List<Task> tasks) {
    final old = [for (final t in tasks) if (t.tags.isNotEmpty) (t, [...t.tags])];
    if (old.isEmpty) return null;
    void put(Task task, List<String> tags) {
      final t = _live(task);
      t.tags
        ..clear()
        ..addAll(tags);
      store.changed(task: t);
    }

    for (final (t, _) in old) {
      put(t, const []);
    }
    return Deed('Took the tags off ${named([for (final (t, _) in old) t])}', () {
      for (final (t, tags) in old) {
        put(t, tags);
      }
    });
  }

  /// Puts the deadline at the end of [day]; null takes it away.
  Deed? deadline(List<Task> tasks, DateTime? day, String said) {
    final old = [for (final t in tasks) (t, t.deadline, t.dueAt, t.startAt, t.timing)];
    if (day == null && old.every((x) => x.$2 == null)) return null;
    for (final t in tasks) {
      final was = t.deadline;
      store.setDeadline(
          t, day == null ? null : DateTime(day.year, day.month, day.day, was?.hour ?? 17, was?.minute ?? 0));
    }
    return Deed('$said: ${named(tasks)}', () {
      for (final (task, deadline, due, start, timing) in old) {
        final t = _live(task);
        t
          ..deadline = deadline
          ..dueAt = due
          ..startAt = start
          ..timing = timing;
        store.changed(task: t);
      }
    });
  }

  /// Sets one thing on every task that hasn't got it like that already.
  Deed? _set<T>(List<Task> tasks, T Function(Task t) get, void Function(Task t, T v) set, T value, String said) {
    final old = [for (final t in tasks) if (get(t) != value) (t, get(t))];
    if (old.isEmpty) return null;
    void put(Task task, T v) {
      final t = _live(task);
      set(t, v);
      store.changed(task: t);
    }

    for (final (t, _) in old) {
      put(t, value);
    }
    return Deed(said, () {
      for (final (t, was) in old) {
        put(t, was);
      }
    });
  }

  Deed? box(List<Task> tasks, MatrixBox? to) {
    final old = [for (final t in tasks) if (t.matrixBox != to?.id) (t, t.matrixBox)];
    if (old.isEmpty) return null;
    for (final (t, _) in old) {
      store.setBox(t, to);
    }
    final names = named([for (final (t, _) in old) t]);
    return Deed(to == null ? 'Took $names off the matrix' : 'Moved $names to ${data.boxName(to)}', () {
      for (final (t, was) in old) {
        store.setBox(_live(t), MatrixBox.byId(was));
      }
    });
  }
}

/// Item 124: the days offered under Due, from [now].
List<(String, DateTime)> dueChoices(DateTime now) {
  DateTime day(int ahead) => DateTime(now.year, now.month, now.day + ahead);
  return [
    ('Today', day(0)),
    ('Tomorrow', day(1)),
    if (now.weekday < DateTime.friday) ('This weekend', day(DateTime.saturday - now.weekday)),
    ('Next Monday', day(8 - now.weekday)),
    ('In two weeks', day(14)),
  ];
}
