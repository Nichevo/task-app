# Window Dock feed (Windows)

Task Blocks on Windows can give Window Dock, a separate program that keeps windows at the side of
the screen, a short list of key tasks, and views for the card it opens beside the app's button.
This is only for the Windows app (items 123 and 125, versions 1.14.5 and 1.15.1).

## The file

`%LOCALAPPDATA%\WindowDock\feeds\taskblocks.json`, UTF-8 (made-up tasks):

```json
{
  "app": "Task Blocks",
  "pid": 12345,
  "open": "C:\\path\\to\\task_blocks.exe",
  "openTask": "taskblocks://open?id={id}",
  "doneTask": "taskblocks://done?id={id}",
  "tasks": [
    {"id": "t-101", "title": "Send the club newsletter", "due": "2026-03-02T17:00", "note": "Next: find the photos (2/5)"},
    {"id": "t-102", "title": "Ring the plumber", "due": "2026-03-04T15:00", "star": true, "note": "Home"},
    {"id": "t-103", "title": "Choose a paint colour", "star": true}
  ],
  "more": 14,
  "views": [
    {
      "id": "today",
      "name": "Left today",
      "rows": [
        {"label": "Done", "value": "3 of 8", "share": 0.375},
        {"label": "Work left", "value": "2 h 40 min"},
        {"label": "Time left until 17:00", "value": "4 h 30 min", "level": "ok"},
        {"label": "Overdue", "value": "2", "level": "bad"}
      ]
    }
  ]
}
```

- `pid` and `open`: the running process and its exe.
- `tasks`: at most 10 (3 to 10 in Settings, 7 to start with), in the order to show them.
- `due`: the earlier of the due date and the deadline, local time without a zone; left out when
  there is none. The dock works out late, today and tomorrow itself.
- `star`: only for starred tasks. `note`: at most about 40 letters, the next open step with the
  step count, or the category (with the count when it has steps); left out when empty.
- `more`: the other open tasks (not habits, not snoozed, not hidden by the focus mode).

It is written to `taskblocks.json.tmp` and renamed over the old file, under a second after a
change, as a snooze ends, and every 20 seconds. Nothing is written when `%LOCALAPPDATA%\WindowDock`
doesn't exist; the `feeds` folder is made when it is missing. Switched off in Settings, the list
(`openTask`, `doneTask`, `tasks` and `more`) or a view is left out; with everything off the file is
deleted. When Task Blocks closes, the views go and the list stays.

## Which tasks

Key tasks: late ones (longest overdue first), then due today (by time), then starred (by due
date, then the app's own order). Fewer than 5 are filled up to 5 from "What should I do now?".
Habits, snoozed tasks, tasks locked behind another task, waiting on someone or in the Blocked
column are left out, and so is what the focus mode hides, unless it still breaks through.

Or a smart list, picked in Settings, by due date then the app's own order. The same tasks are left
out, except that a smart list of tasks waiting on someone does show those.

## Views

Each view has an `id` that never changes, a `name` of at most 24 letters and 1 to 14 `rows`: a
`label` (at most 40), and if there is one a `value` (at most 20), a `level` that colours it ("ok",
"warn" or "bad") and a `share` from 0 to 1 for a bar. The dock also knows `graph`, `picture` and
`part`, which Task Blocks doesn't use.

- `now`, Now and next: what is on now on the Day plan or as a work meeting, the focus timer, the
  next two things, and the free time left in working hours. With nothing more today, the first
  thing tomorrow. The phone's calendar isn't in it, as Windows doesn't get those events.
- `today`, Left today: tasks ticked today out of those and the ones left (due by tonight, or with a
  time planned today). The work left is the rest of their planned times, or their estimate when
  they have none; the time left leaves out meetings and driving.
- `projects`, Projects on track: up to 8 tasks with steps, late ones first, then ones behind their
  due date, as on the board.

All leave out habits, snoozed tasks and what the focus mode hides. To add a view, write a function
and add it to `dockViews` in `lib/dock_views.dart`.

## Clicks from the dock

- `task_blocks.exe "taskblocks://open?id=<id>"`: the window comes to the front (also when
  minimised or hidden) and shows the task.
- `task_blocks.exe "taskblocks://done?id=<id>"`: the task is ticked as in the app (repeats,
  "Comes after", sync), without the window coming up or asking anything. An unknown or finished
  id is ignored. With Task Blocks not running, it starts minimised.
- `task_blocks.exe` alone: the window comes to the front.

Only one copy runs: a second start hands its arguments to the running copy and ends
(`windows/runner/single_instance.cpp`). A debug build uses a different name, so it can run beside
an installed one.

## Keeping up with other devices

While the list or a view is on, Dropbox is checked every 5 minutes, also with the window minimised or
hidden: only the file's `rev` is asked for, and the tasks are synced when it changed.
