# Export for analysis

⋮ menu, **Export for analysis**: `task_data_<date>.csv`, one row per task, oldest first.

- Times are local, as `2026-12-23T17:00`. Lengths are in minutes. Yes/no is 1/0.
- An empty cell means it isn't known or doesn't apply, not zero.
- Finished tasks that were cleaned out of the archive are included, with fewer columns filled.
- Lists in one cell are separated by `;`.

```python
import pandas as pd

dates = ["created_at", "start_at", "due_at", "deadline_at", "closed_at",
         "first_planned_start", "first_planned_finish", "focus_first_at", "focus_last_at"]
df = pd.read_csv("task_data_2026-12-23.csv", parse_dates=dates)

# Finished tasks with both an estimate and a real time.
timed = df[(df.status == "done") & (df.estimate_min > 0) & (df.actual_min > 0)]
print(timed.groupby("category").actual_ratio.agg(["count", "median"]))
```

To predict how long a task takes, or whether it will be late, leave out the columns that are only
known afterwards: `closed_*`, `actual_*`, `error_min`, `recorded_min`, `focus_*`, `days_worked`,
`blocks_done`, `open_min`, `late_min`, `on_time`, `steps_done`, `stage` and `stage_min_*`.

| Column | Meaning |
|---|---|
| `task_id` | The app's id for the task |
| `title` | Its name (left out when "Include task names" is off) |
| `kind` | `task`, `habit` or `milestone` |
| `status` | `open` or `done` |
| `category`, `tags` | As in the app |
| `source` | How it was added (typed, calendar, email, repeat...) |
| `repeats`, `series_id` | The repeat rule; every round of the same repeating task has the same `series_id` |
| `created_at`, `closed_at` | When it was added and ticked off |
| `start_at` | Its start on the Gantt chart |
| `due_at` | Due date, or the planned finish when it has a deadline |
| `deadline_at` | Its deadline, when it has one of its own |
| `first_planned_start`, `first_planned_finish` | The first plan on the Gantt chart |
| `created_weekday`, `closed_weekday` | 1 = Monday to 7 = Sunday |
| `created_hour`, `closed_hour` | 0 to 23 |
| `estimate_min` | The estimate, as it was when it was ticked off |
| `actual_min` | How long it really took: the answer given, else the time recorded |
| `error_min`, `actual_ratio` | Real less estimated, and real over estimated |
| `recorded_min` | Focus timer or ticked Day plan blocks, whichever is more |
| `takes_days` | Its length on the Gantt chart, in days |
| `focus_min`, `focus_days` | Minutes on the focus timer, and on how many days |
| `focus_sessions` | Unbroken stretches on the timer, from version 1.14.3 on (empty when it was only used before that) |
| `focus_first_at`, `focus_last_at` | When the first and last of those started |
| `focus_modes` | Minutes in those per focus mode, the most first: `Work:75;Home:25` |
| `main_focus_mode` | The first of those |
| `closed_in_mode`, `outside_mode` | The focus mode it was ticked off in, and whether that mode hides its category |
| `days_worked` | Days it was worked on |
| `blocks_planned`, `blocks_done`, `blocks_min` | Day plan blocks: how many, how many ticked, and their minutes |
| `open_min` | From added to ticked off |
| `given_min` | From added to its deadline (or due date) |
| `late_min`, `on_time` | Against the deadline (or due date); negative is early |
| `missed_rounds` | For repeating tasks: rounds that went by unticked |
| `steps`, `steps_done` | Steps on its checklist |
| `comes_after` | How many tasks it waits for |
| `starred`, `matrix_box`, `on_gantt`, `on_board`, `stage` | As in the app |
| `waiting`, `has_place`, `emails` | Waiting on someone, tied to a place, how many emails are kept on it |
| `notes_length` | Characters in its notes |
| `stage_min_<name>` | Minutes in each board stage, one column per stage |
