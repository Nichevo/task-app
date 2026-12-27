import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'auto_plan.dart' show isBlockedStage, nextStep, rankPicks;
import 'dock_views.dart';
import 'models.dart';
import 'modes.dart' show modeNow;
import 'smart_lists.dart';
import 'store.dart';

/// Item 123: a short list of key tasks for Window Dock, a separate Windows program that keeps
/// windows at the side of the screen. Task Blocks writes the list to
/// `%LOCALAPPDATA%\WindowDock\feeds\taskblocks.json`; the dock draws it and runs
/// `task_blocks.exe "taskblocks://open?id=…"` or `"taskblocks://done?id=…"` when a task is
/// clicked or ticked. Item 125 adds views for the card the dock opens beside the app's button
/// (dock_views.dart). Windows only; the file's form is in docs/WINDOW_DOCK.md.

/// The most tasks the dock can be given, and the fewest the setting allows.
const dockMaxLimit = 10;
const dockMinLimit = 3;
const dockMaxDefault = 7;

/// The key tasks list is filled up to this many from "What should I do now?".
const dockFillTo = 5;

/// About how many letters fit on the dock's second line.
const dockNoteLength = 40;

/// Tasks the dock never shows: habits, snoozed ones, ones locked behind another task,
/// waiting on someone or in the Blocked column, and what the focus mode hides (unless "Still needs
/// you" lets it through). [waiting]: keep ones waiting on someone, for a smart list of just those.
bool dockSkips(AppData data, Task t, DateTime now, {bool waiting = false}) =>
    t.habit ||
    t.isSnoozed(now) ||
    data.isLocked(t) ||
    (!waiting && (t.waitingOn?.trim().isNotEmpty ?? false)) ||
    (t.kanban && isBlockedStage(data, t.stageId)) ||
    !modeNow.shows(data, t, now);

/// The tasks to show, in order: from the smart list [listId], or the key tasks when it is null or
/// no longer exists.
List<Task> dockTasks(AppData data, DateTime now, {String? listId, int max = dockMaxDefault}) {
  max = max.clamp(dockMinLimit, dockMaxLimit);
  final own = {for (var i = 0; i < data.active.length; i++) data.active[i].id: i};
  int byOwn(Task a, Task b) => own[a.id]!.compareTo(own[b.id]!);
  // Dated first, earliest first; then undated in the app's own order.
  int byDue(Task a, Task b) {
    final x = a.dueBy, y = b.dueBy;
    if (x != null && y != null && x != y) return x.compareTo(y);
    if ((x == null) != (y == null)) return x == null ? 1 : -1;
    return byOwn(a, b);
  }

  final list = data.smartList(listId);
  if (list != null) {
    final picked = [
      for (final t in data.active)
        if (!dockSkips(data, t, now, waiting: list.waiting == true) && passesSmartList(t, list, data, now)) t
    ]..sort(byDue);
    return picked.take(max).toList();
  }

  final pool = [for (final t in data.active) if (!dockSkips(data, t, now)) t];
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  final late = [for (final t in pool) if (t.dueBy?.isBefore(now) ?? false) t]..sort(byDue);
  final today = [
    for (final t in pool)
      if (t.dueBy case final d? when !d.isBefore(now) && d.isBefore(tomorrow)) t
  ]..sort(byDue);
  final taken = {...late, ...today};
  final starred = [for (final t in pool) if (t.starred && !taken.contains(t)) t]..sort(byDue);
  final out = [...late, ...today, ...starred].take(max).toList();
  final fill = math.min(dockFillTo, max);
  if (out.length < fill) {
    for (final p in rankPicks(data, now, hidden: (t) => !modeNow.shows(data, t, now))) {
      if (out.length >= fill) break;
      if (!out.contains(p.task)) out.add(p.task);
    }
  }
  return out;
}

/// The dock's second line: the next open step with the count ("Next: find the photos (2/5)"),
/// or the category with the count ("Club, 2/5 done"), or just the category. Null when there is
/// nothing to say.
String? dockNote(AppData data, Task t) {
  final cat = data.category(t.categoryId)?.name.trim() ?? '';
  if (t.steps.isNotEmpty) {
    final done = t.steps.where((s) => s.done).length;
    final count = '$done/${t.steps.length}';
    final next = nextStep(t, data);
    if (next != null && next.title.trim().isNotEmpty) {
      const head = 'Next: ';
      final tail = ' ($count)';
      return '$head${dockClip(next.title, dockNoteLength - head.length - tail.length)}$tail';
    }
    final tail = '$count done';
    return cat.isEmpty ? tail : '${dockClip(cat, dockNoteLength - tail.length - 2)}, $tail';
  }
  return cat.isEmpty ? null : dockClip(cat, dockNoteLength);
}

/// Local time without a zone, to the minute: 2026-03-02T17:00.
String dockDue(DateTime d) => DateFormat("yyyy-MM-dd'T'HH:mm").format(d.toLocal());

Map<String, dynamic> dockTaskJson(AppData data, Task t) {
  final due = t.dueBy;
  final note = dockNote(data, t);
  return {
    'id': t.id,
    'title': t.title.replaceAll(RegExp(r'\s+'), ' ').trim(),
    if (due != null) 'due': dockDue(due),
    if (t.starred) 'star': true,
    'note': ?note,
  };
}

/// Everything in taskblocks.json: the list, unless [tasks] is off, and [views].
Map<String, dynamic> dockFeed(AppData data, DateTime now,
    {required int pid,
    required String exe,
    bool tasks = true,
    String? listId,
    int max = dockMaxDefault,
    Iterable<DockView> views = const []}) {
  final shown = dockTasks(data, now, listId: listId, max: max);
  final ids = {for (final t in shown) t.id};
  final more = data.active.where((t) => !ids.contains(t.id) && dockOpen(data, t, now)).length;
  return {
    'app': 'Task Blocks',
    'pid': pid,
    'open': exe,
    if (tasks) ...{
      'openTask': 'taskblocks://open?id={id}',
      'doneTask': 'taskblocks://done?id={id}',
      'tasks': [for (final t in shown) dockTaskJson(data, t)],
      'more': more,
    },
    if (views.isNotEmpty) 'views': [for (final v in views) v.toJson(data, now)],
  };
}

/// Keeps taskblocks.json up to date while the app runs, and on Windows looks in Dropbox every
/// five minutes so changes made on the phone reach the dock.
class WindowDock {
  WindowDock(this.store, {Directory? folder, int? processId, String? exe})
      : folder = folder ?? defaultFolder(),
        processId = processId ?? pid,
        exe = exe ?? Platform.resolvedExecutable;

  /// For tests: show the Settings part on other platforms too.
  @visibleForTesting
  static bool? debugSupported;

  static bool get supported => debugSupported ?? (!kIsWeb && Platform.isWindows);

  /// `%LOCALAPPDATA%\WindowDock`; null when there is no such variable.
  static Directory? defaultFolder() {
    final local = Platform.environment['LOCALAPPDATA'];
    return local == null || local.isEmpty ? null : Directory('$local${Platform.pathSeparator}WindowDock');
  }

  final AppStore store;

  /// The dock's own folder. Nothing is written unless it exists (the dock is installed).
  final Directory? folder;
  final int processId;
  final String exe;

  File? get file => folder == null ? null : File('${folder!.path}/feeds/taskblocks.json');

  Timer? _soon;
  Timer? _steady;
  Timer? _snoozeEnd;
  Timer? _poll;
  String? _last;
  Future<void> _writing = Future.value();
  bool _started = false;
  bool _closing = false;

  /// The views switched on in Settings.
  List<DockView> get views => [for (final v in dockViews) if (!store.dockViewsOff.contains(v.id)) v];

  /// Whether the dock is given anything at all.
  bool get on => store.dockOn || views.isNotEmpty;

  void start() {
    _started = true;
    store.addListener(_onChange);
    // Every 20 seconds even when nothing changed: the views count down the minutes, and the dock
    // can tell the app is running.
    _steady = Timer.periodic(const Duration(seconds: 20), (_) => write(force: true));
    // Timers keep going while the window is minimised or hidden by the dock.
    _poll = Timer.periodic(const Duration(minutes: 5), (_) {
      if (on && file != null) unawaited(store.pollDropbox());
    });
    unawaited(write(force: true));
  }

  void stop() {
    store.removeListener(_onChange);
    for (final t in [_soon, _steady, _snoozeEnd, _poll]) {
      t?.cancel();
    }
  }

  /// The app is closing: the views go, as they'd soon be wrong, and the list stays.
  Future<void> close() async {
    if (!_started || _closing) return;
    stop();
    _closing = true;
    await (_writing = _writing.then((_) => _write(true)).catchError(_failed));
  }

  static void _failed(Object e) => debugPrint('Window Dock: $e');

  void _onChange() {
    _soon ??= Timer(const Duration(milliseconds: 700), () {
      _soon = null;
      unawaited(write());
    });
  }

  /// Writes the file when what it holds changed (or always with [force]); removes it when
  /// everything is switched off. Never throws: a problem here must not disturb the app.
  Future<void> write({bool force = false}) =>
      _closing ? _writing : _writing = _writing.then((_) => _write(force)).catchError(_failed);

  Future<void> _write(bool force) async {
    final f = file;
    if (f == null || !await folder!.exists()) return;
    final show = _closing ? const <DockView>[] : views;
    if (!store.dockOn && show.isEmpty) {
      _last = null;
      if (await f.exists()) await f.delete();
      return;
    }
    final now = DateTime.now();
    if (!_closing) _armSnoozeEnd(now);
    final text = const JsonEncoder.withIndent('  ').convert(
        dockFeed(store.data, now,
            pid: processId, exe: exe, tasks: store.dockOn, listId: store.dockList, max: store.dockMax, views: show));
    if (!force && text == _last) return;
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(f.path);
    _last = text;
  }

  /// A snoozed task comes back on the list as its snooze ends, not up to 20 seconds later.
  void _armSnoozeEnd(DateTime now) {
    DateTime? next;
    for (final t in store.data.active) {
      final u = t.snoozedUntil;
      if (u != null && u.isAfter(now) && (next == null || u.isBefore(next))) next = u;
    }
    _snoozeEnd?.cancel();
    _snoozeEnd = null;
    if (next == null) return;
    final wait = next.difference(now) + const Duration(milliseconds: 300);
    if (wait > const Duration(days: 1)) return; // Armed again at a later write.
    _snoozeEnd = Timer(wait, () => unawaited(write()));
  }
}

/// Item 123: addresses handed over by a second start of the app (Windows). The runner keeps only
/// one copy running: a second `task_blocks.exe "taskblocks://…"` passes its address to this one
/// and ends (windows/runner/main.cpp).
class WindowsLinks {
  static const _channel = MethodChannel('app.taskblocks/windows');

  /// Item 131: the window was closed, and the app stays running by the clock.
  VoidCallback? onHidden;

  final _links = StreamController<Uri>.broadcast();
  Stream<Uri> get links => _links.stream;

  /// Starts listening, then tells the runner it may send what it kept back.
  void start() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'link' && call.arguments is String) {
        final u = linkFrom([call.arguments as String]);
        if (u != null) _links.add(u);
      }
      if (call.method == 'hidden') onHidden?.call();
      return null;
    });
    _channel.invokeMethod<void>('ready').catchError((Object e) => debugPrint('Windows links: $e'));
  }

  /// The first taskblocks: address among the command line [args], if any.
  static Uri? linkFrom(List<String> args) {
    for (final a in args) {
      final u = Uri.tryParse(a.trim());
      if (u != null && u.scheme == 'taskblocks') return u;
    }
    return null;
  }
}
