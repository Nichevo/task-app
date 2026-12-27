import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'modes.dart';

/// Item 124: a computer (Windows, Mac or Linux): it has a keyboard and a mouse, so it gets the
/// sidebar, the command box, the right-click menu and the keyboard shortcuts.
bool get isComputer => switch (defaultTargetPlatform) {
      TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
      _ => false,
    };

bool get _mac => defaultTargetPlatform == TargetPlatform.macOS;

/// Item 124: "Ctrl K" (or "Cmd K" on a Mac), as shown beside a command.
String keyHint(String key) => '${_mac ? 'Cmd' : 'Ctrl'} $key';

/// Item 124: whether Ctrl (Cmd on a Mac) is held.
bool get commandHeld =>
    _mac ? HardwareKeyboard.instance.isMetaPressed : HardwareKeyboard.instance.isControlPressed;

/// Item 124: the views in the sidebar, in order; Ctrl 1 to 9 switch between the first nine.
enum DeskView {
  tasks('Tasks', Icons.checklist, null),
  table('Table', Icons.table_rows_outlined, null), // Item 128.
  board('Board', Icons.view_kanban_outlined, ModeTool.board),
  matrix('Matrix', Icons.grid_view, ModeTool.matrix),
  gantt('Gantt chart', Icons.view_timeline_outlined, ModeTool.gantt),
  calendar('Calendar', Icons.calendar_month_outlined, ModeTool.calendar),
  dayPlan('Day plan', Icons.view_day_outlined, ModeTool.dayPlan),
  week('Week planner', Icons.view_week_outlined, ModeTool.dayPlan), // Item 130.
  stats('Statistics', Icons.bar_chart, ModeTool.stats),
  summary('Work summary', Icons.summarize_outlined, ModeTool.stats); // Item 133.

  const DeskView(this.label, this.icon, this.tool);

  final String label;
  final IconData icon;

  /// The focus mode tool it belongs to; a mode with that tool off leaves the view out.
  final ModeTool? tool;

  static DeskView? byName(Object? name) => values.where((v) => v.name == name).firstOrNull;

  /// The views the focus mode in use shows, top to bottom.
  static List<DeskView> get shown => [
        for (final v in values)
          if (v.tool == null || modeNow.toolOn(v.tool!)) v,
      ];
}

/// Item 124: every keyboard shortcut, for the list that F1 opens.
List<(String, List<(String, String)>)> keyboardShortcuts() => [
      (
        'Anywhere',
        [
          ('New task', keyHint('N')),
          ('Find or do anything', keyHint('K')),
          ('Search tasks and notes', keyHint('F')),
          ('Switch view, top to bottom', '${keyHint('1')} to ${min(9, DeskView.shown.length)}'),
          ('Show or hide the sidebar', keyHint('B')),
          ('Undo', keyHint('Z')),
          ('Show this list', 'F1'),
        ]
      ),
      (
        'On the selected task',
        [
          ('Move up and down the list', '↑ ↓'),
          ('Open', 'Enter'),
          ('Tick off', 'Space'),
          ('Set the due date', 'D'),
          ('Plan a time', 'P'),
          ('Worked on it today', 'W'),
          ('Start focus timer', 'F'),
          ('Star', 'S'),
          ('Delete, with Undo', 'Del'),
        ]
      ),
      (
        'In the table',
        [
          ('Move between the cells', '↑ ↓ ← →'),
          ('Change the cell', 'Enter'),
          ('Save it and go to the next row', 'Enter'),
          ('Save it and go to the next cell', 'Tab'),
          ('Empty the cell', 'Del'),
          ('Open the task', keyHint('Enter')),
          ('Select all rows', keyHint('A')),
          ('Copy the selected rows, for Excel', keyHint('C')),
        ]
      ),
      (
        'Selecting several',
        [
          ('Add one to the selection', '${_mac ? 'Cmd' : 'Ctrl'} click'),
          ('Select a run of tasks', 'Shift click'),
          ('Clear the selection', 'Esc'),
        ]
      ),
    ];
