# Window Dock feed (Windows)

Task Blocks on Windows can give Window Dock, a separate program that keeps windows at the side of
the screen, a short list of key tasks. This is only for the Windows app (item 123, version 1.14.5).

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
  "more": 14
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
change, as a snooze ends, and once a minute. Nothing is written when `%LOCALAPPDATA%\WindowDock`
doesn't exist; the `feeds` folder is made when it is missing. Switching the list off in Settings
deletes the file. When Task Blocks closes the file stays.

## Which tasks

Key tasks: late ones (longest overdue first), then due today (by time), then starred (by due
date, then the app's own order). Fewer than 5 are filled up to 5 from "What should I do now?".
Habits, snoozed tasks, tasks locked behind another task, waiting on someone or in the Blocked
column are left out, and so is what the focus mode hides, unless it still breaks through.

Or a smart list, picked in Settings, by due date then the app's own order. The same tasks are left
out, except that a smart list of tasks waiting on someone does show those.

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

While the list is on, Dropbox is checked every 5 minutes, also with the window minimised or
hidden: only the file's `rev` is asked for, and the tasks are synced when it changed.
