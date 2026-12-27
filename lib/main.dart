import 'dart:async';
import 'dart:io' show Directory, Process, ProcessSignal, exit, pid;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

import 'desktop.dart';
import 'home_widgets.dart';
import 'location.dart';
import 'models.dart' show Helper, MatrixBox, Task;
import 'widgets/actual_sheet.dart';
import 'native.dart';
import 'pc_reminders.dart';
import 'reminders.dart';
import 'secrets.dart';
import 'screens/home_page.dart';
import 'store.dart';
import 'task_list.dart';
import 'updates.dart';
import 'window_dock.dart';

/// [args]: on Windows, what the app was started with, such as "taskblocks://open?id=…" from
/// Window Dock (item 123).
void main([List<String> args = const []]) {
  WidgetsFlutterBinding.ensureInitialized();
  final reminders = Reminders();
  final widgets = HomeWidgets();
  final store = AppStore(reminders: reminders, widgets: widgets, location: LocationRecorder(), secrets: Secrets());
  reminders.onAction = store.applyPending;
  // Tapping the weekly review opens the list on the coming week.
  reminders.onOpenReview = () => store.setQuickFilter(QuickFilter.week);
  // Don't hold up loading the tasks behind the notification-permission prompt.
  final ready = Future.wait([reminders.init(), store.load()]).then((_) {
    reminders.dir = store.dirPath;
    reminders.schedule(store.data);
    if (reminders.startedFromReview && !store.data.helperOn(Helper.weeklyReview)) store.setQuickFilter(QuickFilter.week);
  });
  // Item 123: links from a second start of the app, and the Window Dock list.
  WindowsLinks? links;
  WindowDock? dock;
  if (WindowDock.supported) {
    links = WindowsLinks()..start();
    final d = dock = WindowDock(store);
    ready.then((_) => d.start());
  }
  // Item 131: reminders on the PC, while the app runs.
  PcReminders? pc;
  if (PcReminders.supported) {
    final p = pc = PcReminders(store, reminders);
    links?.onHidden = () => p.window.onHidden?.call();
    ready.then((_) {
      store.pc = p;
      unawaited(p.start());
    });
  }
  // Item 126: the Windows app looks for new versions on GitHub and updates from Settings.
  if (Updater.supported) {
    ready.then((_) {
      final dir = store.dirPath;
      if (dir == null) return;
      final u = Updater(dir: Directory(dir));
      u.save = () => store.saveForUpdate(u.newer?.version ?? 'update');
      u.close = () async {
        // Item 126 fix (1.19.1): tidy Window Dock's list and the PC reminders, then end the
        // process at once. Closing the usual way could crash in the Flutter engine while it shut
        // down, and Windows then kept the crashed process, and its files, for its error report;
        // the installer couldn't replace them. Everything is saved already.
        try {
          await Future.wait([?dock?.close(), ?pc?.close()]).timeout(const Duration(seconds: 3));
        } catch (_) {}
        Process.killPid(pid, ProcessSignal.sigkill);
        await Future<void>.delayed(const Duration(seconds: 2));
        exit(0);
      };
      store.updater = u;
      unawaited(u.start());
    });
  }
  runApp(TaskApp(
      store: store,
      widgets: widgets,
      reminders: reminders,
      ready: ready,
      startLink: WindowsLinks.linkFrom(args),
      links: links?.links,
      onExit: dock == null && pc == null ? null : () => Future.wait([?dock?.close(), ?pc?.close()])));
}

class TaskApp extends StatefulWidget {
  const TaskApp(
      {super.key, required this.store, this.widgets, this.reminders, this.ready, this.startLink, this.links, this.onExit});

  final AppStore store;
  final HomeWidgets? widgets;

  /// Tapping a task's reminder opens that task.
  final Reminders? reminders;

  /// Completes once the saved tasks are loaded; then "What's new" may show.
  final Future<void>? ready;

  /// Item 123 (Windows): the taskblocks: address the app was started with, and ones handed over
  /// later by a second start.
  final Uri? startLink;
  final Stream<Uri>? links;

  /// Item 125 (Windows): what to finish before the app closes.
  final Future<void> Function()? onExit;

  @override
  State<TaskApp> createState() => _TaskAppState();
}

class _TaskAppState extends State<TaskApp> {
  final _home = GlobalKey<HomePageState>();
  StreamSubscription<Uri?>? _clicks;
  StreamSubscription<Uri>? _links;
  StreamSubscription<Task>? _actuals;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    final w = widget.widgets;
    if (w != null) {
      w.launchUri().then(_handleUri);
      _clicks = w.clicks.listen(_handleUri);
    }
    // Item 123: wait for the tasks to load, so the task can be found.
    final loaded = widget.ready ?? Future.value();
    if (widget.startLink case final u?) loaded.then((_) => _handleUri(u));
    _links = widget.links?.listen((u) => loaded.then((_) => _handleUri(u)));
    _lifecycle = AppLifecycleListener(
      // Pick up ticks made on a widget or a notification while the app was in the background.
      onResume: () {
        widget.store.applyPending();
        _takeShared();
      },
      // Save straight away rather than waiting for the usual short delay.
      onPause: widget.store.flush,
      onExitRequested: widget.onExit == null ? null : _exit,
    );
    _takeShared();
    // Item 114 B: how long a just-ticked task really took.
    _actuals = widget.store.actualAsks.listen((t) => _onHome((home) {
          if (home.mounted) askActualTime(home.context, widget.store, t);
        }));
    widget.reminders?.onOpenWrapUp = () => _onHome((home) => home.openWrapUp());
    // Item 114 E: the weekly review notification opens the review screen.
    widget.reminders?.onOpenReview = () {
      if (widget.store.data.helperOn(Helper.weeklyReview)) {
        _onHome((home) => home.openWeeklyReview());
      } else {
        widget.store.setQuickFilter(QuickFilter.week);
      }
    };
    widget.reminders?.onOpenBrief = () => _onHome((home) => home.openDayPlan());
    // Item 131: the other buttons on a PC's pop-ups.
    widget.reminders?.onPlanDay = () => _onHome((home) => home.openDayPlan(null, true));
    widget.reminders?.onOpenOverdue = () => _onHome((home) => home.openOverdue());
    widget.reminders?.onOpenSettings = () => _onHome((home) => home.openSettings());
    widget.reminders?.onOpenTask = (id) => _onHome((home) => home.openTask(id));
    // Item 102: the focus timer's notification, and "Start focus" on a Day plan reminder.
    widget.reminders?.onOpenFocus = () => _onHome((home) => home.openFocusTimer());
    widget.reminders?.onStartFocus = (id, step) => _onHome((home) => home.openFocusTimer(op: 'start', taskId: id, stepId: step));
    widget.ready?.then((_) => _onHome((home) {
          home.restoreView(); // Item 124.
          home.maybeShowWhatsNew();
          final r = widget.reminders;
          final on = r?.startedFocusOn;
          if (on != null) {
            home.openFocusTimer(op: 'start', taskId: on.$1, stepId: on.$2);
          } else if (r?.startedFromFocus ?? false) {
            home.openFocusTimer();
          }
          if (r?.startedFromWrapUp ?? false) home.openWrapUp();
          if ((r?.startedFromReview ?? false) && widget.store.data.helperOn(Helper.weeklyReview)) home.openWeeklyReview();
          if (r?.startedFromBrief ?? false) home.openDayPlan();
          final id = widget.reminders?.startedFromTask;
          if (id != null) home.openTask(id);
        }));
  }

  @override
  void dispose() {
    _clicks?.cancel();
    _links?.cancel();
    _actuals?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Item 125: saves what's pending and finishes [TaskApp.onExit], without ever keeping the app open.
  Future<AppExitResponse> _exit() async {
    try {
      await Future.wait([widget.store.flush(), widget.onExit!()]).timeout(const Duration(seconds: 2));
    } catch (e) {
      debugPrint('Closing: $e');
    }
    return AppExitResponse.exit;
  }

  Future<void> _takeShared() async {
    final shared = await Native.takeShared();
    if (shared == null) return;
    _onHome((home) => home.addShared(shared));
  }

  void _onHome(void Function(HomePageState home) f) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final home = _home.currentState;
      if (home != null) f(home);
    });
    // Item 123: a link can arrive while nothing on the screen is changing.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _handleUri(Uri? uri) {
    if (uri == null || uri.scheme != 'taskblocks') return;
    final q = uri.queryParameters;
    // Item 123: ticked on Window Dock; the window stays where it is and nothing is asked.
    if (uri.host == 'done') {
      if (q['id'] case final id?) widget.store.tickFromOutside(id);
      return;
    }
    _onHome((home) {
      switch (uri.host) {
        case 'add':
          home.focusAdd(text: q['text'], categoryId: q['cat'], source: q['src']);
        case 'open':
          if (q['id'] != null) home.openTask(q['id']!);
        case 'day':
          home.openCalendar(DateTime.tryParse(q['d'] ?? ''));
        case 'stats':
          home.openStats();
        case 'board':
          home.openBoard(stageId: q['stage']);
        case 'matrix':
          home.openMatrix(box: MatrixBox.byId(q['box']));
        case 'gantt':
          home.openGantt(categoryId: q['cat']);
        case 'achievements':
          home.openAchievements();
        case 'habits':
          home.openHabits();
        case 'now':
          home.openWhatNow(); // Item 114 C: the Do now widget.
        case 'dayplan':
          home.openDayPlan();
        case 'mode':
          home.openModeSheet(); // Item 102: the Focus mode widget and quick settings tile.
        case 'focus':
          home.openFocusTimer(op: q['op'], taskId: q['id'], stepId: q['step']); // Item 102: Focus timer widget.
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return MaterialApp(
      title: 'Task Blocks',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: HomePage(key: _home, store: store),
    );
  }

  static ThemeData _theme(Brightness brightness) => ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: brightness,
        useMaterial3: true,
        // Item 124: across a computer's window a note is a box in the middle, not a bar.
        snackBarTheme: isComputer ? const SnackBarThemeData(behavior: SnackBarBehavior.floating, width: 560) : null,
      );
}
