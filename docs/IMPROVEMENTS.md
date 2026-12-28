# Improvement plan

Running list of changes from the owner's feedback. Status: ☐ planned · ◐ in progress · ☑ done

## 1. Use the unfolded Samsung Fold screen sensibly ☑ (PR #1, merged 2026-10-28)

**Feedback:** On the Fold's inner screen the single full-width list wastes space.

**Approach (chosen 2026-10-27; PR #1):** when the screen is wide (unfolded Fold, tablet, or a
wide Windows window) switch to two side-by-side panes:

- **Left:** the task list, exactly as now (colour blocks, drag to reorder, tick off).
- **Right:** the task you tapped, opened for editing in place (name, notes, created, due date),
  so there's no jumping to a separate page. With nothing selected, the right pane shows the archive.

Folded (cover screen) looks as it does today; "Edit / set due date" opens the task full screen,
and back/✕ returns to the list. Folding or unfolding keeps the open task. Two panes kick in at
600 dp wide, so the Fold's inner screen gets them in portrait and landscape.

![Unfolded layout](screenshots/fold.png)

Alternatives considered: a two-column grid of blocks (breaks the "blocks stretch across the
screen" design), or simply larger text/blocks (doesn't use the extra space for anything useful).

## 2. Updates install over the previous version ☑ (PR #1, merged 2026-10-28)

Every CI build used a throwaway debug key, so Android refused to update the installed app.
Release builds are now signed with one permanent key held in the repo's Actions secrets
(`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`), and each build gets a rising build
number. Without the secrets CI still builds, with a warning. A one-time uninstall is needed
when moving to the new key.

## 3. Safer Dropbox sync ☑ (PR #1, merged 2026-10-28)

Previously the newest whole file won, so edits made on two devices between syncs could be
lost. Now each task carries its own "last changed" time and the two copies are merged task
by task; deletions are remembered for 90 days so they don't come back; list order comes from
whichever device last reordered; settings from whichever last changed them.

## 4. Due date reminders ☑ (PR #1, merged 2026-10-28)

Android shows a notification when an open task reaches its due time (may be a few minutes
late, as Android batches alarms to save battery). Reminders are rebuilt after every change and
sync, so a due date set on the PC reminds you on the phone.

## 5. Swipe gestures ☑ (PR #1, merged 2026-10-28)

Swipe a block right to tick it off, left to delete it. Both show an Undo.

## 6. Colour by due date ☑ (PR #1, merged 2026-10-28)

Settings toggle (on by default): a task with a due date goes green → red between when it was
created and when it's due, instead of at the colour-speed setting.

## 7. Archive search and clean-up ☑ (PR #1, merged 2026-10-28)

Search box in the archive (matches name and notes). Settings → "Delete archived tasks after":
Never (default), 1, 3, 6 or 12 months.

---

# Round 2 ☑ (PR #2, merged 2026-10-28)

## 8. Categories ☑ (PR #2, merged 2026-10-28)

- Each task can be given a category (e.g. Home, Work, Shopping). Categories are created and renamed in Settings.
- **Grouped view** (turned on in Settings): a category heading, then that category's tasks, then the next heading,
  and so on. When it's off, the list looks as it does today.
- Tasks with no category sit in their own group at the top (or bottom).
- Headings are plain bold text (no per-category colours) and can be collapsed to hide their tasks.
- The CSV export gets a Category column.

## 9. Drag between categories ☑ (PR #2, merged 2026-10-28)

- In grouped view, dragging a task under a different heading moves it into that category as well as
  changing its order. Headings can also be dragged to reorder the categories.

## 10. Repeating tasks ☑ (PR #2, merged 2026-10-28)

- In the task, choose a repeat: daily, weekly (pick days), monthly, yearly, or every N days.
- *Proposed:* when a repeating task is ticked off, it goes to the archive as normal and a fresh copy appears
  with the next due date (and its colour starts green again).
- Both modes, chosen per task: **fixed schedule** (next due date counts from the previous due date) or
  **after completion** (counts from when it was ticked off, e.g. "water plants 7 days after last time").

## 11. Text details ☑ (PR #2, merged 2026-10-28)

- Keep the current Notes box. When a task has notes, the thin block shows a short one-line preview
  under the name (blocks without notes stay as thin as now).

## 12. Linked tasks (one after another) ☑ (PR #2, merged 2026-10-28)

- In a task, choose "Comes after…" another task. The later task stays hidden (or shown greyed with a 🔒)
  until the earlier one is ticked off, then appears and starts green.
- Shown greyed out with a 🔒 (so its details can still be edited); it becomes a normal task, starting
  green, when the earlier one is ticked off.

## 13. Focus filter on the main screen ☑ (PR #2, merged 2026-10-28)

- Settings option: show only tasks with no due date or due in the next 30 days (overdue always show);
  tasks due later are tucked away behind a "Later (n)" link.

## 14. Quick dates while typing ☑ (PR #2, merged 2026-10-28)

Typing "Call bank tomorrow 5pm", "Fri", "next week" or "25 Dec" in the add box sets the due date and
strips the words from the name (shown as a hint before you press +).

## 15. Earlier reminders ☑ (PR #2, merged 2026-10-28)

Per task (with a default in Settings): remind at the due time and optionally 1 hour / 1 day / 1 week before.

## 16. Priority star ☑ (PR #2, merged 2026-10-28)

Star a task to keep it at the top of its category/list regardless of colour.

## 17. Snooze ☑ (PR #2, merged 2026-10-28)

Hide a task until a chosen date ("Snooze until…"); it reappears then. Snoozed tasks are listed behind a
"Snoozed (n)" link.

## 18. Home screen widget (Android) ☑ (PR #2, merged 2026-10-28)

The app offers several widgets in Android's widget picker; add any of them, as many times as you like:

- **Task list:** scrolling coloured blocks in list order, with tick boxes (archive without opening the app)
  and a + button that opens straight to typing.
- **Compact:** count of open / overdue tasks and the next 3 due.
- **Quick add:** a single + icon.

When placing a list or compact widget you choose what it shows (all tasks, due soon, or one category),
so e.g. a "Work" widget and a "Home" widget can sit side by side.

## 19. CSV import ☑ (PR #2, merged 2026-10-28)

Import tasks from a CSV in the same format as the export (adds them; doesn't replace the list).

---

# Round 3 ☑ (PR #3, merged 2026-10-28)

## 20. Statistics page ☑ (PR #3, merged 2026-10-28)

A **Statistics** page (from the ⋮ menu) to see how things are going:

- **Done per week**: a bar chart of tasks ticked off over the last 12 weeks, with this week highlighted.
- **On time**: the share of tasks with a due date that were ticked off before it.
- **Typical time to finish**: the median time from adding a task to ticking it off.
- **Open now**: open and overdue counts, and how the open count has moved over the last 30 days.
- **By category**: done and open per category.
- **Streak**: days in a row with at least one task ticked off.
- A period picker: last 7 days, 30 days, 12 months, all time.

Archive clean-up deletes old tasks, so the app keeps a small daily tally (done, on time, by category) that
survives clean-up and syncs through Dropbox. Stats count from when tasks were first archived, so history from
before this update comes from the archive as it is now.

## 21. Tasks from calendar events ☑ (PR #3, merged 2026-10-28)

Look at upcoming calendar events and offer to make tasks from them:

- An **Upcoming events** page (next 14 days) lists events from the calendars you pick; each has **+ Task**,
  which creates a task named after the event, due at its start time (or a set time before, e.g. a day before
  for "prepare for…"). Events already turned into tasks show a tick.
- Nothing pops up unless you choose to. Settings → **Event suggestions**: Off (only when you open the page,
  the default), Once a day, or Once a week. When on, a single dismissible "3 events coming up" line shows at
  the top of the list; events you dismiss or turn into tasks aren't suggested again.
- **Phone only** (agreed 2026-10-28): reads the phone's calendars (Google, Samsung, Outlook accounts added to
  the phone) with permission; nothing leaves the phone. Tasks made from events sync to Windows through Dropbox.

## 22. Calendar view of tasks ☑ (PR #3, merged 2026-10-28)

A month grid (switch from the list with a calendar icon):

- Each day shows coloured dots for tasks due that day (same green→red colours), overdue days marked.
- Tap a day to see its tasks below the grid; tap one to open it. Drag a task onto another day to move its due date.
- Repeating tasks show their future dates faded.
- Undated tasks aren't shown (they stay in the list).
- On the unfolded Fold: month on the left, the chosen day's tasks on the right. A week view as a second option.

## 23. Reusable subtasks (checklists) ☑ (PR #3, merged 2026-10-28)

- Any task can have a **checklist** of steps. Thin blocks show progress like "2/5".
- Tick steps in the expanded block or the task page; reorder by dragging.
- **Reusable**: save a checklist as a **template** (e.g. "Packing for a trip", "Monthly bills") and add it to
  any task in one tap. Templates are managed in Settings.
- Repeating tasks start each repeat with the steps unticked.
- Ticking the last step offers to tick off the whole task.
- Steps have no dates (agreed 2026-10-28). When a step needs one, **Make into task** turns it into a full task
  (which can then have a due date, notes, category and so on). The step stays in the checklist with a link icon,
  opens that task when tapped, and ticks itself when that task is ticked off.
- CSV export lists steps in a column.

## 24. Widget additions (Android) ☑ (PR #3, merged 2026-10-28)

All of these were asked for (2026-10-28).

New widgets, chosen in Android's widget picker like the existing three:

1. **Today:** overdue tasks, tasks due today, and today's calendar events (uses item 21's calendar access).
2. **Focus:** one large block for the top starred task (or the next due), with a tick button.
3. **Checklist:** the steps of one chosen task (item 23), tickable from the home screen.
4. **Stats:** done this week and the current streak (item 20).
5. **Mini month:** a small month calendar with dots on days with tasks due (item 22); tap a day to open it.

Changes to the existing widgets:

6. **More filters:** starred only, overdue only, and a category combined with "due soon".
7. **Look per widget:** light, dark or see-through background; normal or compact rows. Chosen when placing,
   changeable later (long-press → reconfigure).
8. **Snooze button** on each list widget row next to the tick box (snooze until tomorrow 8am; change it in the app).
9. **Quick add into a category:** the quick add widget can be tied to a category (e.g. "Shopping +"), and offers
   voice entry as well as typing.
10. **Fresher colours:** widget colours update more often than every 30 minutes, within Android's battery limits.

## 25. Automatic category for new tasks ☑ (PR #3, merged 2026-10-28)

When a task is added without a category, the app suggests one. It all happens on the device, so there are no
accounts, costs or internet needed:

- **Learns from you:** it looks at the words in tasks you've already put in each category (e.g. "milk",
  "bread" → Shopping) and picks the best match. Every time you move a task to another category, it learns from that.
- **Your own rules:** Settings → Categories → each category can list keywords that always win
  (e.g. "invoice, client, meeting" → Work).
- **Type it:** "#work" or "#shopping" in the task text sets the category directly (and is removed from the title).
- **Where it was added:** a task added from a category's widget, or under a heading in the grouped view, goes into that category.
- The suggestion shows as a chip beside the date chip while you type; tap ✕ to drop it or tap it to choose another.
- Settings → **Auto category:** Off, Suggest (default, shows the chip), or Apply automatically.

## 26. More ways to add tasks ☑ (PR #3, merged 2026-10-28)

These five were picked (2026-10-28):

1. **Share to Task Blocks** (Android): appears in the share sheet of any app. Shared text becomes the title
   (first line) and notes; a shared link goes into the notes. Opens a small add box with the date and category chips.
2. **Paste a list** (both): pasting several lines into the add box offers "Add 6 tasks?", one per line,
   each with its own quick date and category. Bullet marks and numbering are removed.
3. **"Hey Google, add a task…"** (Android): voice entry through Google Assistant, so it works without opening the app.
4. **Photo of a list** (Android): take or pick a photo of a handwritten list or whiteboard. On-device text
   recognition reads it (nothing uploaded), then shows the lines with ticks to choose which become tasks.
5. **Dropbox inbox** (both): any line written to /inbox.txt in the app's Dropbox folder becomes a task on the
   next sync, then the file is cleared. Works with email-to-Dropbox, IFTTT, Zapier and similar services.

Not wanted: missed calls, Windows shortcut key. Notification suggestions: see item 28 (placeholder only).

## 27. Overdue notifications ☑ (PR #3, merged 2026-10-28)

Today the phone gives one reminder at the due time (and an optional earlier one). New option,
Settings → **Overdue reminders**:

- **Off** (as now).
- **Daily summary** at a time you choose (e.g. 8am): "3 tasks overdue: Pay council tax, …". Tap to open the list.
- **Keep nudging**: a reminder for each overdue task every 1, 3 or 6 hours (your choice) until it's done or snoozed.
- **Quiet hours** (e.g. 10pm–7am) when no overdue reminders are sent.
- All task reminders gain **Done** and **Snooze** buttons (1 hour, this evening, tomorrow) so you can deal with
  them from the notification without opening the app.

## 28. Notification suggestions: settings placeholder only ☑ (PR #3, merged 2026-10-28)

To be considered later (2026-10-28). Round 3 adds only the **settings, greyed out and marked
"Coming later"**, with no notification access and no listener code:

- Settings → **Suggestions from notifications**: an on/off switch (disabled).
- **Apps to watch**: a list (disabled).
- **Look for**: dates and times, and words like "appointment, due, deliver, renew, pay" (disabled, editable list shown).
- **Where suggestions go**: the same Suggestions list as calendar events.

If it's built later: Android "Notification access", only from the chosen apps, suggestions only (never added on
their own), everything stays on the phone.

## 29. Clean-up and speed review ☑ (PR #3, merged 2026-10-28)

A final review was asked for before round 3 was built. Done in the same PR:

- **Saving is debounced**: typing in a task used to rewrite the whole file, reschedule every reminder
  and redraw the widgets on every key. Now the screen updates at once and the rest happens 0.4 s
  after you stop typing (and straight away when the app goes to the background).
- **Safer saves**: the file is written to a temporary name and renamed, so a crash mid-write can't
  corrupt the list.
- **Lighter redraws**: the add box is its own widget, so typing no longer rebuilds the whole list.
- **Fewer syncs**: coming back to the app syncs at most once every 30 s.
- **Widgets** parse the shared data once per redraw instead of once per row.
- **CI** now runs `flutter analyze` as well as the tests, and caches the Flutter SDK.
- Removed template leftovers (unused cupertino_icons, TODO comments in Gradle); app version 1.3.0.

# Round 4 ☑

Feedback on round 3 (2026-10-28). Items 31 and 32 are bugs; items from 30 on are the feature list,
to be agreed before building.

## 30. Where tasks came from, in Statistics ☑ (PR #10, merged 2026-11-01)

**Feedback:** "Would be good to show where a task was created from in statistics."

Each task remembers how it was added: typed in the app, home screen widget, voice (widget microphone or
"Hey Google"), shared from another app, pasted list, photo of a list, Dropbox inbox file, calendar event,
CSV import, a repeat of an earlier task, or a checklist step made into a task. Statistics gets a
**By source** section: added and done per source for the chosen period, and the share that got done.
The daily tally that survives archive clean-up records the source too, and it syncs through Dropbox.
Tasks from before this update show as "Unknown".

Built: a **By source** table (added in the period, the share of those now done, and ticked off in the period).
No separate tally was needed: completion records now keep the source, and tasks deleted by the archive
clean-up are counted from those records.

## 31. Reminder and category text squashed in the right-hand pane ☑ (PR #4, merged 2026-10-29)

**Feedback:** on the unfolded screen the task pane shows the reminder text vertically, one letter per line.

The "Remind me" and "Category" drop-downs sat at the right edge of their rows; in the narrower right pane
they were squeezed until the text wrapped letter by letter. They now sit under the row's title and take the
full width, with long names cut with "…" instead of wrapping.

## 32. Widget blank for a while after folding ☑ (PR #4, merged 2026-10-29)

**Feedback:** after folding the phone the widget disappears, then comes back after a while.

When the launcher resizes a widget (folding changes the grid) it asks the app to redraw; the widgets did
nothing on that request, so the list stayed empty until the next scheduled refresh (up to 15 minutes).
Each widget now redraws itself straight away when its size changes. If this still leaves a gap of a few
seconds, that is the phone restarting the app's widget service and can't be avoided.

## 33. Place-based reminders ☑ (PR #11, merged 2026-11-01; needs a real-phone check)

**Feedback (2026-10-29):** "GPS based notification: arrived home on the day of the task, push a notification."

Android geofencing (phone only). **Places** in Settings, saved from the current location with a name and
radius (default 150 m); coordinates stay on the phone, only the name travels with a task. A task gets an
optional "Remind me when I arrive at / leave …"; with a due date it fires on arrival that day and while
overdue, without one on the next arrival. A general opt-in: "When I arrive at a place, show that day's
tasks" as one notification. Needs location "Allow all the time" and the app set to unrestricted battery on
Samsung (one-time setup card). Accuracy about 100 to 200 m, alerts can be a few minutes late.

Built: Settings → **Places** (Android): "Save where I am" with a name; tap a place to rename it, change the
radius (100 m to 1 km) or delete it. Renaming a place moves its tasks to the new name. The task page has
**Place reminder**: "When I arrive at …" or "When I leave …". The setup card shows until location is "Allow all
the time" and the battery is unrestricted. Android's geofencing watches the places (re-registered after a
reboot or update); on a crossing, `PlaceReceiver.kt` reads the saved `tasks.json` and notifies, at most once a
day per task (once in all for tasks without a date), skipping snoozed tasks. The opt-in summary lists what is
due today or overdue, once per place per day.

## 34. Label an email to make a task ☑ (folded into item 54, version 1.7.1)

**Feedback (2026-10-29):** "Could Google emails on my phone turn into tasks?"

Today: select text in Gmail, Share, Task Blocks. To build: Task Blocks signs in to Google once (OAuth, like
Dropbox); on each sync it picks up emails carrying a chosen label (default "Task") or star, makes a task from
the subject with sender and date in the notes and a link that opens the email in Gmail, then swaps the label
to "Tasked". Phone and Windows. The owner creates a Google Cloud OAuth client (steps to be written); Google shows a
one-time "unverified app" screen. Source "Email" in statistics (item 30).

## 35. Skip a repeating task ☑ (PR #9, merged 2026-11-01)

**Feedback (2026-10-30):** one tap to move a repeating task to its next date without marking it complete.

A "Skip" button in the expanded block, on the task page and on the reminder notification of a repeating
task. Moves the due date to the next occurrence (from today for "after done" repeats), unticks the
checklist, keeps the same task, and records the skip for item 36. Snooze is unchanged.

Built: the Android reminder of a repeating task shows Done, Skip, 1 hour (Android shows three buttons); on the
iPad, Done, Skip, 1 hour, Tomorrow. Skips sync and each task in a repeating series now carries the series id.

## 36. Repeats and timing in Statistics ☑ (PR #10, merged 2026-11-01)

**Feedback (2026-10-30):** how often repeating tasks get done or not, and how early or late tasks are done.

- **Repeating tasks**: one row per series with done, skipped and missed counts (missed = a whole cycle passed
  without a tick) and the share done, for the chosen period.
- **Early or late**: for tasks with a due date, the median amount before or after the due date, the split
  early / same day / late, and buckets (over a week early, 1 to 7 days early, same day, 1 to 7 days late,
  over a week late). Done records gain the signed amount and a series id; older records only count in the
  split.

Built: completion records keep the series, the signed minutes after the due time, and how many whole cycles
went by unticked (fixed schedules only: a tick or skip after a later repeat date counts the dates passed as
missed; an open overdue repeat counts its passed dates too). Shown as a **Repeating tasks** table and an
**Early or late** section with the typical lateness, the split and the five buckets by calendar day.

## 37. Weekday choice for every-N-weeks repeats ☑ (PR #5, merged 2026-10-30)

**Feedback (2026-10-30):** "If I select repeat as every 2 weeks it doesn't give a choice of the day of the week."

The day chips were only offered for "every 1 week". They now show for any number of weeks: the next date is a
later chosen day in the same week, else the first chosen day of the week N weeks on. Shown as "Every 2 weeks
on Mon, Thu".

## 38. Added-by-date and added-vs-done charts ☑ (PR #10, merged 2026-11-01)

**Feedback (2026-10-30):** a graph of tasks added by date, and added vs done with a line for total
outstanding, with the option to show by category.

Two charts on the Statistics page for the chosen period: **Added per day/week** (bars), and **Added vs done**
(paired bars) with a line for how many were open at the end of each day/week. A category chip row filters
both (All, or one category). The daily tally records added counts per category so the charts survive archive
clean-up; history before this update comes from the created dates of tasks still in the list or archive.

Built: one bar per day for periods up to a month, per week up to a year, per month beyond; the open line has
its own scale, labelled at its peak. Category chips: All, each category, No category.

## 39. Mac build ☑ (PR #6, merged 2026-10-30; text fix PR #7)

**Feedback (2026-10-30):** "Can I run the app on Mac?"

A macOS target and a third CI job that attaches **TaskBlocks-macos** (a zipped app) to every build. The Mac
gets everything Windows has: list, two-pane layout, categories, statistics, calendar view, checklists,
CSV, Dropbox sync, pasted lists. Phone-only features stay phone-only: widgets, reminders, calendar event
suggestions, photo text, share-to-app, voice, and the place reminders of item 33. The app is not signed with
an Apple developer certificate, so the first launch needs System Settings → Privacy & Security → "Open
Anyway" (or `xattr -cr "Task Blocks.app"` in Terminal).

**Follow-up (2026-10-31, PR #7):** text inside an expanded block came out garbled on the Mac (letters replaced
by broken pixels). That is Flutter's Impeller renderer on macOS mishandling glyphs inside an animated,
clipped region; the Mac app now draws with Skia (`FLTEnableImpeller` off), as the Windows build does.

---

# Sources, location and iPad (2026-11-01)

**Feedback (2026-11-01):** "Add a task source for each task added — if we pull from the calendar it could say
calendar, otherwise manual — which will allow me to later have other pushes to the app. Also plan how some
other tool could push to the app. A setting so the calendar look-ahead can be more than 7 days. Collect GPS
when we create or complete a task for later geofencing. And an iPad version."

## 47. Where each task came from ☑ (PR #8, merged 2026-11-01)

Every new task records its source: typed in the app, home screen widget, voice (widget microphone or "Hey
Google"), shared from another app, pasted list, photo of a list, Dropbox inbox, calendar, CSV import, a repeat
of an earlier task, or a checklist step. Shown on the task page under Created, and as a Source column in the
CSV export (read back on import). It is a plain name, so outside tools can push tasks with their own source
later (see item 48). Older tasks made from a calendar event count as Calendar; other older tasks are Unknown.
Item 30 (By source in Statistics) builds on this.

## 48. Plan: other tools pushing tasks in ☑ (A built in 1.7.1, B in 1.8.5; design in docs/PUSH_TASKS.md)

Recommended: a Dropbox `inbox/` folder that takes one small JSON file per task (title, due, notes, category,
source, the tool's own id to avoid duplicates), then an Android "add task" intent for Tasker-style apps, and a
small web endpoint only if a tool can only call webhooks. Open questions for the owner are at the end of the doc.

## 49. Calendar look-ahead setting ☑ (PR #8, merged 2026-11-01)

Settings → Calendar events → **Look ahead**: 1 week, 2 weeks (the old fixed value and the default), 1, 2, 3 or
6 months, or 1 year. Used by Upcoming events and the suggestion line at the top of the list. Syncs.

## 50. Record location when adding and ticking off ☑ (PR #8, merged 2026-11-01)

Settings → Location → **Record where tasks are added and done** (off until switched on; turning it on asks for
location access, "while using the app" only). Each task keeps the place and accuracy when it was added and
when it was ticked off; the task page shows a pin that opens it in Maps. Phone and iPad only. Ticks made on a
widget or notification while the app was closed get no location (the app would only know where you are
later). Synced with the tasks, ready for place-based reminders (item 33).

## 51. iPad version ☑ (PR #8, merged 2026-11-01; details in docs/IPAD.md)

An iOS target that runs on iPad (and iPhone) with the two-pane layout, reminders with Done/snooze buttons, and
location recording. CI attaches an unsigned **TaskBlocks-ios** build; installing it needs the owner's Apple ID
(free, re-sent every 7 days) or a paid developer account (a year, TestFlight). Widgets, calendar suggestions,
photo text, share and voice stay Android-only for now.

---

# Round 4, everyday list (planned 2026-10-30, built in round 4 PR 1)

Full round 4 plan: four PRs. PR 1 = items 35, 40, 41, 42, 43, 45. PR 2 = 30, 36, 38, 44. PR 3 = 33, 46.
PR 4 = 52 Kanban board. Item 34 moved to a later phase 5 (2026-11-01). Version 1.4.0.

## 40. About and What's new ☑ (PR #9, merged 2026-11-01)

Settings → **About Task Blocks**: version and build number, a changelog for every version (1.0 to 1.4), and a
link to the GitHub project. After an update (not a fresh install) a one-time **What's new** pop-up lists that
version's changes. The changelog lives in `lib/changelog.dart`; add the new version there with each bump.

## 41. Search the main list ☑ (PR #9, merged 2026-11-01)

A magnifying glass in the top bar opens a search box. Every word typed must appear in a task's name, notes or
checklist (any case). It looks through every open task, snoozed ones too, whatever quick filter is picked.

## 42. Sorting and quick filters ☑ (PR #9, merged 2026-11-01)

**Feedback (2026-10-31):** "A few more sorting options in settings. Sorting by due date with stars at the top
by default. Maybe a quick button at the top to just show due next 2 weeks etc."

- Settings → List → **Sort by**: hand-made order (drag), due date (no date last), colour age (reddest first),
  newest first, or category then due date. **Starred at the top** works with any sort. A fresh install sorts
  by due date with starred at the top; existing lists keep hand-made order until changed. Drag handles show in
  hand-made order only. Group by category still works and sorts inside each group. Synced.
- **Quick filter chips** above the list: All, Today, Next 7 days, Next 2 weeks, Next 30 days, Overdue,
  Starred, No date. Date chips show tasks due by the end of that day, overdue ones included, and leave out
  tasks with no date. Each device remembers its chip. A line under the list says how many tasks the chip
  hides, with a Show all button. Settings switch to hide the row. The old "only show the next 30 days"
  setting is replaced: a device that had it on starts on the Next 30 days chip.
- Widgets keep their own filters.

## 43. Tappable links in notes ☑ (PR #9, merged 2026-11-01)

Web links (http, https, www.), email addresses and phone numbers in notes are underlined in an expanded block
and open the browser, mail or phone app when tapped. On the task page they show as chips under the notes box.
Dates like 2026-11-01 are not taken for phone numbers.

## 44. Weekly review notification ☑ (PR #10, merged 2026-11-01)

Off by default; pick the day and time (default Sunday 6 pm). Last week's added and done counts, what is
overdue and what is due in the coming week. Tapping it opens the list on Next 7 days.

Built: Settings → Reminders → **Weekly review** (synced), phone and iPad. The numbers are worked out when the
reminder is scheduled, which happens whenever the app changes anything, so they are as of the last use.

## 45. Time estimates ☑ (PR #9, merged 2026-11-01)

Task page → **Time needed**: 15 min, 30 min, 1 h, 2 h, 4 h, 8 h, or Other (e.g. 45, 1.5h, 1h30). Shown on the
block ("1h30") and in its details; a line above the list gives the total for the tasks shown. Copied to the
next repeat. CSV gains an "Estimate (min)" column, read back on import.

## 46. Backups and restore ☑ (PR #11, merged 2026-11-01)

A daily backup of all tasks, the archive and settings, kept for 7 days. Settings → Backups lists them by
date and restores one after asking. Save a backup file or open one by hand, e.g. for a new device.

Built: Settings → **Backups**, all platforms. One file a day in the app's own folder (`backups/`), older than 7
days deleted. Restoring keeps the current data as a "before a restore" backup first, then replaces everything;
restored tasks count as just edited and tasks not in the backup count as deleted, so the restore wins on every
synced device. "Save a backup file" and "Open a backup file" use the same format.

## 52. Kanban board ☑ (PR #12, merged 2026-11-02)

**Request (2026-11-01):** a Kanban option, with each move between stages recorded (from, to, when, where).
Stages chosen: Backlog, Up next, In progress, Blocked, Done. Plan: Claude doc "Kanban board plan (item 52)".

Built:
- **Kanban board** in the main menu (and a board icon in the top bar once anything is on it). Wide screens
  (unfolded Fold, tablet, desktop) show the columns side by side: drag a card (press and hold on a touch screen),
  or on a touch screen swipe it right / left for the next / previous stage. Narrow screens show one column at a time with
  tabs and counts; each card has an arrow to the next stage, since a sideways swipe there changes column.
  Every card's ⋮ has Move to… (any stage, optional note), Open task, Tick off, Take off the board.
- The + on a column adds a task straight into that stage (source "Kanban board").
- Cards: name, star, category, due, checklist progress, estimate, "In progress for 3 days", and the same
  green-to-red colour as the main list. The board has its own search, quick filters and a category chip.
- Task page: **On the Kanban board** switch (off keeps the history; on again returns to the last stage),
  a Stage picker, and **Board history** (newest first: from → to, when, time in the previous stage, how,
  device, note, and a map button when a location was recorded).
- Main list: board tasks show a small stage label; the expanded block has **Add to board**. Settings,
  Kanban board can hide them from the main list instead. (The plan's swipe / long-press "Add to board" on
  the main list was left out: swipes there already tick off and delete, and long press drags.)
- Settings → **Kanban board**: rename, reorder, add and remove stages (removing one asks where its tasks
  go, recorded as a move), a colour and an optional limit per stage (heading turns amber above it), and
  what moving to the last stage does: ask, tick off, or keep open.
- Ticking off a board task from anywhere records a move to the last stage; restoring it from the archive
  records a move back. A repeating board task's next copy starts again in the first stage.
- Data: `Task.kanban`, `stageId`, `moves` (`StageMove`: from/to id and name as at the time, at, how, where,
  device, note); `AppData.stages`, `kanbanDone`, `kanbanHideFromList` (synced settings). Sync joins both
  devices' moves by id and takes the stage from the latest move. `DoneRecord` keeps minutes per stage.
- Statistics: Kanban card with average and typical time in each stage, moves a week, tasks moved
  backwards, and the tasks longest in their stage. CSV: Stage column, and a second file kanban_moves.csv
  (one row per move) when exporting.

---

# Round 5 (planned 2026-11-02)

Plan: Claude doc "Task Blocks round 5 plan". New: 53 Google sign-in, 54 tasks from emails sent by allowed
addresses (replaces 34), 55 starred emails page, 56 Kanban steps, 58 a calendar event as a step, 59 views for
the unfolded right-hand panel, 60 urgent / important matrix (Do, Decide, Delegate, Delete), 61 step details and
Split out, 62 older copies keep newer data, 63 export of the new fields, 64 quick-add words, 65 deep search,
66 neutral app ids, 67 categories that go on the board by default, 68 Kanban and Matrix widgets. Carried over:
48 (pushing tasks in). 28 (notification suggestions) and the iPad extras are left out this round. 56 was asked
for first (2026-11-02).

Build order (planned 2026-11-03): 1) 62 + iPad/Mac part of 66, 2) 53 + 55, 3) 48A + 54, 4) 60 + 64 + 65 + 67,
5) 61 + 58, 6) 59, 7) 68 + 48B + Android part of 66. 63 goes into each PR for the fields it adds.

## 56. Checklist steps on the Kanban board ☑ (PR #13, merged 2026-11-02)

**Request (2026-11-02):** "have the sub tasks show on the kanban and be moved separately to the main tasks but
maybe clearly in a stream so they are easily seen as linked to the task", without cluttering the board.

Built:
- Task page, under On the Kanban board: **Steps on the board too** (off by default). Turning it on puts each
  checklist step on the board: ticked steps in the last stage, the rest where they were before or in the first.
- Steps start **folded** into a chip on the task's card ("5 steps: 1 under way, 1 done"). Tap it to unfold that
  task; the top bar's **Show all steps** unfolds every task (remembered on the device).
- Step cards are smaller, tinted and edged in the task's colour, with "step 2 of 5" and how long they have
  been in their stage. On a wide screen they sit under their task's card when in the same column; in other
  columns a task's steps sit together at the top under "Task name · 2 steps here". On a narrow screen an
  unfolded task shows all its steps under it, with each step's stage.
- **Lanes** (wide screens, top bar): one row per task with steps on the board, the task and its steps across
  the stages; the other tasks share a row at the bottom. Remembered on the device.
- Steps move like tasks: drag, swipe on touch screens, the arrow on narrow screens, or tap, Move to… (with a
  note). Moving into the last stage ticks a step and moving out unticks it; ticking one in the checklist moves
  it to the last stage and unticking moves it back. When a step finishes the checklist the app offers to move
  the task on.
- Moving the task itself never moves its steps. Moving it to the last stage with steps still open asks: tick
  them all, leave them, or cancel. Taking the task off the board takes its steps off too (recorded); putting it
  back returns them to their stages.
- Skip and the next repeat start the steps again in the first stage. Removing a stage moves its steps with its
  tasks. A step made into its own task shows "Step of …" on that task's card.
- Data: `Task.stepsOnBoard`; `TaskStep.stageId` and `moves` (same `StageMove` records as tasks). Sync joins
  both devices' step moves by id, like task moves.
- Task page: each board step shows its stage in the checklist, and **Steps' board history** lists every step
  move. Statistics: a separate table of time in each stage for steps and step moves a week (task numbers are
  unchanged). kanban_moves.csv gains a Step column with a row per step move.

## 57. Drag to reorder works in any sort ☑ (version 1.6.1)

**Feedback (2026-11-02):** "Dragging tasks up and down seems to have stopped working on android."

Cause: since item 42 (PR #9, 1.4.0) the drag handles only showed with Sort by set to hand-made order, and a
fresh install sorts by due date, so the list had no handles and long press did nothing.

Fixed:
- Drag handles and long press to drag show whatever the sort (not while searching). Dropping a task in a
  sorted list switches Sort by to hand-made order, keeping the order that was on screen plus the move, with
  Undo to put the old sort and order back.
- With "Starred at the top" on, dropping a task where the star rule will move it back shows a short note.

## 62. Older copies keep newer data ☑ (version 1.6.2)

Round 5 adds new things to the synced tasks.json. A device still on an older version used to drop any field it
didn't know when it saved, and that loss then synced to every device.

- Every task, step, category, stage, checklist template, board move, completion record and the file itself keep
  any fields they don't recognise and write them back unchanged. When two copies are merged, unknown top-level
  fields from both are kept (the newer copy wins on the same field); a task's come with whichever copy wins.
- The file records the newest app version that saved it (`newestApp`). A device older than that shows a note at
  the top of the list: "Another device has a newer Task Blocks (x.y.z). Please update this one."
- Before an older device uploads over a Dropbox file written by a newer version, it keeps a copy in the
  `/backups` folder of the app's Dropbox folder (five slots, one per day in turn).
- This has to reach every device before any round 5 field appears, so it ships first and on its own.

## 66. Neutral app ids ☑ (iPad and Mac in 1.6.2; Android code names in 1.8.5)

- iPad and Mac bundle id is now `app.taskblocks`. They install as a new app once: connect Dropbox again, let it
  sync, then delete the old copy (see docs/IPAD.md).
- Android keeps its application id, because changing it would install a second app instead of updating. The
  Android code package, the channel name and the widget class names move to a neutral name in the widgets PR
  (item 68), after which home screen widgets need adding again once.
- Done in 1.8.5: the Kotlin package, Gradle namespace, method channel (`app.taskblocks/native`), place
  reminder action and widget classes are all under `app.taskblocks`. Only the `applicationId` line in
  android/app/build.gradle.kts keeps the old id, so the update installs over the existing app.

## 53. Google sign-in ☑ (version 1.7.0; setup in docs/GOOGLE.md)

- Settings → Google: client ID and secret of the owner's own "Desktop app" OAuth client, Sign in / Sign out,
  the signed-in address. Phone, Windows and Mac; iPad later.
- Installed-app flow with PKCE and a one-off page on 127.0.0.1; scope `gmail.modify` (read, labels and stars;
  no send or delete). Refresh token and client details are device-only (device_settings.json), never synced.
- A refused refresh token ("invalid_grant") signs the device out and Settings offers Sign in again.

## 55. Starred emails page ☑ (version 1.7.0)

- Menu → Starred emails: starred Gmail emails, newest first, look-back 1 week / 1 month (default) / 3 months / all.
- Each: Make task (subject read for dates and #category; source "Starred email"), Attach to task (picker with
  search, starred and board tasks first), Hide (synced; "Show hidden emails" in the menu). Used ones show
  "Task: ..." or "Attached to: ...".
- Tasks keep `emails` (Gmail id, thread id, subject, From, date, a snippet of at most 300 characters). Task page
  Emails section with Open in Gmail and Remove; envelope on the block.
- After use: keep the star (default), remove it, or remove it and add the "Tasked" label.
- Optional line at the top of the list, "N starred emails not yet tasks" (off by default; checked on open and
  resume, at most every 10 minutes).

## 63. Export carries the new fields ◐ (emails in 1.7.0, matrix in 1.8.0; the rest with each feature)

- Tasks CSV gains Matrix box and Waiting on columns (1.8.0); import reads the box by its name here or its
  standard name.
- Tasks CSV gains an Emails column (count). `task_emails_<date>.csv`: one row per email kept on a task; importing
  it puts the emails back on their tasks (matched by name and created time), skipping ones already there.

## 48A. Dropbox inbox folder and sourceRef ☑ (version 1.7.1; design in docs/PUSH_TASKS.md)

- Each `.json` file in `Apps/<app>/inbox/` (one task or a list) becomes tasks on sync: title, notes, due (plain
  date = 9am), category (made if missing), starred, steps, source, ref, url. Files are checked whole first, so a
  bad entry adds nothing; added files are deleted, unreadable ones go to `inbox/failed/`.
- `Task.sourceRef` keeps the tool's id; a known `source` + `ref` is skipped, and two devices that both added it
  before syncing are merged to the first.
- Needs `files.metadata.read` on the Dropbox app; without it Settings says so and sync carries on.
- Settings → Dropbox describes the folder and copies an example file.

## 54. Tasks from emails, only from addresses you allow ☑ (version 1.7.1; replaces 34)

- Settings → Google → Email to tasks (off by default) and Allowed senders (exact addresses; `@domain` only when
  written so). Synced.
- Trigger (decided 2026-11-03): allowed sender **and** subject starting with "Task", or the Gmail label "Task".
  Gmail's SPF or DKIM must pass for the sender's domain (emails sent from the signed-in account count as
  checked).
- Task: subject without "Task", read for dates and #category; source Email; the email in its Emails section;
  `sourceRef` = Gmail id. Gmail label swaps to "Tasked".
- Checked on open, resume (without Dropbox) and every sync, at most every 2 minutes, last 14 days.
- Settings lists the emails ignored this week and why, with Allow this sender.

## 60. Urgent / important matrix ☑ (version 1.8.0)

- Opt in per task: task page → On the matrix, then a box. Boxes are Do, Decide, Delegate and Delete (renamable in
  Settings → Matrix). `Task.matrixBox` (JSON `box`), copied to the next repeat.
- Decide asks for a due date when there is none. Delegate asks who it is waiting on (`Task.waitingOn`, JSON
  `waiting`). Delete offers to just file it, tick it off or delete it.
- Menu → Matrix: a 2 by 2 grid with drag between boxes (long-press), a menu on each card, search, and the same
  category and date filters as the Kanban page, remembered on each device. Box counts follow the filter.
- Optional "Urgent?" hint (Settings → Matrix, off by default): a task in a not-urgent box due within the days
  set.
- The task block shows its box; the expanded block shows the box and Waiting on.

## 64. Quick-add ! words ☑ (version 1.8.0)

- `!do`, `!decide`, `!delegate`, `!delete` put a new task in that box, `!board` on the Kanban board, `!star` stars
  it. They work in the add box, Paste a list and emails to tasks. Unknown `!words` stay in the name.
- Settings → Quick-add words lists everything the add box reads (#category, dates, ! words). Each ! word can be
  renamed or switched off (`AppData.quickWords`; '' is off). Box words follow a renamed box unless set by hand.

## 65. Deep search ☑ (version 1.8.0)

- The list search now also looks in the category, Waiting on, place and the emails kept on a task, ignores accents,
  and keeps "quoted words" together.
- Menu → Search everything (or the icon while searching): results grouped as Tasks, Steps, Emails and Archive,
  with the matching words highlighted. Filters: category, open, done, starred, has a date, on the board, on the
  matrix. All on the device.

## 67. Categories that go on the board ☑ (version 1.8.0)

- Settings → Categories → a category → New tasks go on the board, with the stage to start in and Steps on the
  board too. Applies when a task is added in that category or moved into it; it never takes a task off.
- Turning it on offers to put the category's open tasks on the board now.

## 69. Device settings backup ☑ (version 1.8.1)

- Most settings already sync in tasks.json. The ones kept on each device (places, list and board view choices,
  location recording, the Google client ID and secret) are saved on each sync, when they changed, to
  `Apps/<app>/devices/<kind>.json` (android, iphone-or-ipad, mac, windows). Sign-ins are never copied.
- After connecting Dropbox, the first sync looks for this kind of device's file. If it holds something different,
  a line at the top of the list offers Restore or Not now; nothing is saved over it until answered.
- Settings → Dropbox → Restore settings from a device lists every device's file, newest first, so an iPad can
  take the Mac's Google client too. A Google client already on the device is never replaced.

## 71. Battery and speed review ☑ (version 1.8.2)

Review of the whole app (2026-11-03) for battery use, speed and general bugs. Fixed:

- Reminders: every save cancelled and re-set every notification (up to a few hundred system calls). Now skipped
  unless something a reminder depends on changed, and at least once a day.
- Widgets: every save redrew all eight widgets. Now only when the data they show changed.
- Email to tasks: each check (every sync, at most every 2 minutes) downloaded every matching email from the last
  14 days again, including ones already found not to be tasks, and listed the Gmail labels twice. These are now
  remembered while the app runs.
- The minute tick that re-colours the list kept running in the background; now only while on screen.
- Two saves at the same moment (a sync and an edit) shared one temporary file, so one could fail. Saves now
  take turns.

Looked at and fine: place reminders use Android geofencing (no constant GPS), location is only read when adding or
ticking off (a recent fix is reused), widget refresh is one 15-minute job only while a widget exists, reminders
use inexact alarms, and edits are batched (0.4 s save, 2 s upload). Each sync is still about four small Dropbox
calls; checking the file's revision first would save one download but needs the files.metadata.read permission,
so it is left for now.

## 61. Step dates, notes and Split out ☑ (version 1.8.3)

- Tap a step: give it a date and reminder, add a note. `TaskStep.dueAt` (`due`), `remindBefore` (`remind`),
  `note`. Dated steps show in the calendar on their day ("Step of <task>") and get their own reminder with the
  task's name (no Done or Snooze buttons, as those act on whole tasks). A repeat moves step dates along with the
  task's due date.
- **Split out into a task of its own**: the step leaves the checklist and becomes a task placed after its task.
  It takes the task's category, star, place, estimate, matrix box and Waiting on; the step's date and reminder,
  or the task's when the step has none; its own stage and board history when steps are on the board, otherwise
  the task's stage. Not the repeat, checklist or notes (the step's note becomes its notes). `Task.splitFrom`
  links back ("Split from" on the task page). A step already made into a linked task frees that task instead.
  Undo puts it back. "Make into a linked task" stays as it was.

## 58. Calendar event as a step ☑ (version 1.8.3)

- Upcoming events: the list icon adds the event as a step of an open task (with search): "Suit fitting (Sat 14
  Nov, 10:30)", dated at the event (all-day: 9am) so it is reminded and shows in the calendar, with the location
  as its note. `TaskStep.eventId` (`event`) stops it being offered again.
- Question 9 asked for a linked task to keep the date and reminder; with step dates (61) the step keeps them
  itself, without an extra task in the list.

## 70. Email to tasks while the app is open ☑ (version 1.8.3)

- Settings → Google → Email to tasks → Also check while the app is open: off (default), every 30 minutes, hour or
  2 hours. Device-only (saved with the device backup, item 69). Runs only while the app is on screen: a sync with
  Dropbox, otherwise just the Gmail check. Opening or coming back to the app already checks.
- A background check with the app closed was dropped: checking on opening is enough.

## 59. Right-hand panel views ☑ (version 1.8.4)

- On a wide screen with no task open, the right-hand side has a chip row: Agenda (default), Matrix, Board,
  Calendar, Events (phones and tablets), Statistics and Archive. Opening a task and closing it comes back to the
  chosen view.
- Agenda: Overdue, Today, Tomorrow, then each day up to a week, with dated steps ("Step of …"); tick boxes tick off
  the task or step. Snoozed tasks are left out.
- Matrix: the full matrix page at half the screen (the list and panel split 50/50), so the 2 by 2 grid fits on the
  Fold's ~700 dp inner screen. Board: a mini board, one row per stage with its count (red when over the limit),
  tapping unfolds its tasks; + puts a task in that stage. (The plan had dragging from the list; the list's long
  press already reorders, so + is used instead.) Statistics: the parts picked in Settings, stacked, plus All
  statistics.
- Settings → Right-hand panel (device-only, saved with the device backup): starts on, or reopen the last view;
  views to offer; Statistics view shows (this week, added and done in 7 days, by category, by source, time in each
  stage); When I unfold the phone, open (the list and panel, the whole board, the whole matrix).

## 68. Board and matrix widgets ☑ (version 1.8.5)

Five Android home screen widgets, drawn from the mock-ups agreed in round 5:
- **Board summary** (4×1 or 4×2): a tile per stage with its count (tasks, and board steps after a dot),
  amber when over the stage's limit, with a note naming it. Tapping a tile opens the board on that stage
  (`taskblocks://board?stage=…`; on a phone the board opens on that stage's tab).
- **Board stage list** (4×3): the same tiles, then the cards in one stage, sorted by date. The arrows or a
  tile switch stage (kept per widget). The arrow on a card moves it to the next stage.
- **Now doing**: one board task, the one longest in a chosen stage (In progress by default) or one picked
  when placing it. Shows its stage and time there, category and date, up to three open steps to tick, then
  Next: <stage> and Done.
- **Board steps**: only steps on the board, grouped by stage from the furthest along (the last stage left
  out), each with its task's colour and name and an arrow to move it on.
- **Matrix** (4×3): the four boxes with their names, counts and top tasks (1 to 3 rows, by widget height),
  "+N more" opening the matrix on that box (`taskblocks://matrix?box=…`). A task opens its page.
- Board summary, stage list, board steps and matrix can show one category; all take the light, dark or
  see-through background.
- Moves made on a widget wait in the widgets' store like ticks (`widget_moves`) and show at once on the
  widgets. The app records them as board moves made by "Widget". Into the last stage a task is ticked off
  only when the board is set to always do that; a step is ticked.
- Snoozed board tasks are now sent to the widgets (marked), so the counts match the board. The list
  widgets still leave them out.

## 48B. Other Android apps add tasks ☑ (version 1.8.5; format in docs/PUSH_TASKS.md)

- Tasker, Automate, MacroDroid and the like send an intent with action `app.taskblocks.ADD_TASK` (or open
  `taskblocks://push?title=…`). The fields are the inbox file's: title, notes, due, category, starred,
  steps, source, ref, url, or a `json` extra holding a whole task or list.
- Nothing opens: a short "Added to Task Blocks" message shows (`quiet=true` turns it off, `open=true`
  opens the app). The task is added the next time the app opens or comes back to the front, read by the
  same code as the inbox folder (dates in the title, #category, category board defaults, no duplicates for
  the same source + ref). Source "Another Android app" (`intent`) unless one is given.
- Only "add", as agreed; no complete or update from outside yet.

## Round 6 plan (items 72-78)

Planned in November 2026: a Gantt chart and the things around it. Built in four PRs: 73 + 74 (1.8.6),
72 (1.9.0), 75 + 76 + 77 (1.9.1), 78 (1.9.2).

## 73. Task to step, and Split out without losing anything ☑ (version 1.8.6)

- Task page ⋮, "Make into a step of…": pick the parent from the task picker. The step takes the title,
  date, reminder, the first 200 characters of the notes and the event link, and keeps the whole task as
  JSON (`TaskStep.carried`). Older app versions keep it untouched (item 62).
- The task's own steps: asked every time (keep inside, add to the parent, or split out as tasks).
- Tasks that came after it now come after the parent; steps linked to it now link to the parent. The
  task gets a deletion mark so other devices drop it. Undo restores everything.
- The step row says "Was a task: Home, 3 steps inside, 1 email…"; its menu has "Show what it carries".
- Split out on a carrying step rebuilds the task with the same id and every field, plus the step's
  current title, date, reminder, tick time and board stage. The deletion mark is lifted.
- Plain Split out also keeps the event link and the tick time (new `TaskStep.doneAt`). "Make into a
  linked task" also copies the step's date, reminder and note.

## 74. Top bar: Search, Kanban, Matrix, Gantt, Calendar ☑ (version 1.8.6; Gantt icon added in 1.9.0)

- Kanban and Matrix icons show once a task is on them. Archive moved to the ⋮ menu (with its count) and
  to Settings, Archive; on wide screens it still opens in the right-hand pane.
- Settings, Top bar icons: switch any icon off on this device (saved with the device settings backup).
  Anything hidden stays in the ⋮ menu.

## 72. Gantt chart ☑ (version 1.9.0)

- Opt in per task ("On the Gantt chart", `!gantt`). Bars from start to expected end, due date as a flag,
  arrows for "comes after" (several allowed, optional wait days), red when a task starts before the one it
  waits on ends. Ask before pushing later tasks when one slips. Whole days; Day, Week and Month zoom;
  "Needs dates" tray; Timeline chip in the right-hand panel.
- New fields: start, Takes (days) with Count weekends (off by default), milestone, progress (from steps
  unless set), first planned dates. Moving a card to In progress fills an empty start. No start: the bar
  counts back from the due date.

## 75. Days worked ☑ (version 1.9.1)

- "Worked on it today" on an expanded task; a 7-dot week on the task page; ticks under Gantt bars; "3 days
  this week" on board cards with any. Days only, no hours. Ticking doesn't move a board card.
- "Worked today" widget (4×3): one category's open tasks, a circle per row to tick today.

## 76. Achievements page ☑ (version 1.9.1)

- Per category for a period (last week, Monday to Sunday, by default): tasks done, steps ticked, days
  worked, plan against actual per task, and tasks worked on but not finished.

## 77. Chart widgets and burn-down ☑ (version 1.9.1)

- "Added vs done" widget for one category (4×3). Burn-down on the Gantt page (ideal, actual, "at this
  pace" finish) and as a 4×3 widget for one category.

## 78. Habit tracker ☑ (version 1.9.2)

- A "Habit" switch: never ticked off, you tick the days. Goal every day, N times a week or chosen
  weekdays; optional reminder only if not ticked; pause. Habits page with week dots and streaks, a month
  view, one "Habits today: 2 of 5" line in the main list, the Worked today widget can show habits. One free
  missed day a week on every-day habits (switchable). "Make into a habit" keeps a repeating task's history.

## 79. iPad home screen widgets ☑ (test 1.9.4, widgets 1.9.5, buttons 1.9.6)

- The Android widgets on iPad, written in Swift (WidgetKit), reading the same `widget_data` the app
  already writes, through a shared app group. Ten widget kinds cover the 16 Android widgets; buttons
  (tick, snooze, step tick, next stage, worked today) use iPadOS 17 interactive widgets.
- Step 0 (version 1.9.4): a test widget, "Task Blocks test", that shows the open task count and the
  shared group it found. It proves the app group works when sideloaded with AltStore and a free Apple
  ID, which renames the group (`ALTAppGroups`, see `ios/Shared/AppGroup.swift`).
- Step 0 passed on the owner's iPad (AltStore free Apple ID): the group came back as
  `group.app.taskblocks.<team id>` and AltStore did not hit its 3-app limit.
- Step A (version 1.9.5): ten widget kinds in `ios/TaskBlocksWidget` (WidgetStore.swift reads the data,
  WidgetIntents.swift holds the Edit Widget choices, WidgetKinds.swift the views). Taps open the app
  through `taskblocks://…?homeWidget` links, the same routes the Android widgets use. The Today choice
  shows tasks only (Android also adds calendar events).
- Step B (version 1.9.6): buttons (iPadOS 17 interactive widgets, `WidgetActions.swift`): tick and
  snooze on Task list, Done on Focus, step ticks on Checklist and Now doing, next stage on board cards
  and steps, the circle on Worked today. They add to the same pending lists as the Android buttons
  (`widget_done`, `widget_snoozed`, `widget_steps`, `widget_moves`, `widget_worked`), which the app applies
  when it opens.
- The widget target is added to the Xcode project by `tool/ios_widget_target.rb`.

## 80. Edit all steps ☑ (version 1.9.7; preview when folded + narrow header fix 1.9.8)

- An "Edit all" button above a task's checklist (two or more steps) opens one screen with every step.
  Tap a field to change that step, or tick several to change them together: start, due, days of work,
  move dates ±N days, line up in order, stage (when steps are on the board), reminder, progress, and
  More (clear dates, tick, untick, remove). Drag to reorder, add a step, Undo per change.
- Unfolded (760 dp or wider): a table, with a small Gantt preview for Gantt tasks. Folded: cards with
  chips and a bottom bar. Start, days of work and progress show for Gantt tasks (or steps that already
  have them).
- "Line up in order" (`lib/step_bulk.dart`): start after another step, today, the task's start or a date;
  gap in working days; days for steps that have none; weekends switch (the task's own setting); due
  dates: fill in missing / set all / leave. Ticked steps are skipped. Preview warns when a step would end
  after the task is due.

## 81. Resizable right-hand pane ☑ (version 1.9.8)

- Unfolded, the divider between the list and the right-hand pane (task, panel views) has a grip and
  can be dragged: the pane takes 25-70% of the width. Saved per device with the panel settings;
  double-tap the divider for the default (40%, or half for the matrix, which never gets less than half).

## 82. App icon ☑ (version 1.9.9)

- An original icon replaces the default Flutter one: three task blocks ageing green → amber → red on
  the app's teal, the top block ticked. Chosen from four concepts.
- Android: adaptive icon (separate background and foreground layers, so any launcher shape works,
  including the Fold), round icon, and a one-colour layer for Android 13+ themed icons. The status-bar
  notification icon is now a one-colour version too (it was the full app icon, which shows as a blank square).
- iPad/iOS, macOS, Windows and web icons are all regenerated from the same artwork.
- To change it, edit the artwork in `tool/app_icon/make_icons.py` and run
  `python3 tool/app_icon/make_icons.py` (needs `pip install cairosvg pillow`).

## 83. Calendar widget and widget pictures ☑ (version 1.10.0)

- New Android **Calendar** widget, 4x3 like the task list: this month on the left (dots on days with
  tasks due, today ringed, tap a day to open the calendar on it), and on the right what's coming up:
  overdue, due in the next two weeks and today's calendar events, with tick boxes. Light, dark or
  see-through. The title opens the calendar, + adds a task.
- Every Android widget has a sample picture (`android:previewImage`) in the widget picker, drawn
  with made-up tasks by `tool/widget_previews/make_previews.py` (run `python3 tool/widget_previews/make_previews.py`
  after changing how a widget looks; needs `pip install pillow`).
- The statistics chart widget (added and done per day for 4 weeks, open-count line; item 77) already
  existed as "Added vs done"; its picker name is now "Stats chart: added vs done" so it is easier to find.

## 84. Focus the Gantt chart on what you're looking at ☑ (version 1.10.1)

The chart opened on today at Week zoom, so tasks far from today could be off screen.
- **Fit** button in the top bar: picks a day width so everything the filter shows fits the screen
  (Day/Week/Month go blank while fitted; picking one goes back to it, keeping the same middle day).
- Choosing a category in the filter zooms to its tasks; tapping a category heading does too.
- Long-press a task's name (or the target button beside it when unfolded) to zoom to that task and
  its steps.
- Task page: "Show on the Gantt chart" opens the chart zoomed on that task.
- Opening the chart: on today as before, unless nothing is near today; then it fits everything.

## 85. Link steps ☑ (version 1.10.2)

- **Steps come after steps** (same task): `TaskStep.afterIds` (JSON `after`). Set from the step
  menu on the task page ("Comes after another step…"), the arrow button / chip in Edit all steps,
  or "Chain in order" on ticked steps (each comes after the one above it). Loops can't be picked.
  When a step's dates change, `pushSteps` moves the ones after it later by just enough (next
  working day when the task skips weekends), start and due together, never earlier; off when
  Settings "When a task moves later" is Never (then the step shows red: "Starts before … ends").
  Gantt chart draws arrows between the steps of an opened-out task. More menu: "Clear what they
  come after".
- **Link a step to an existing task**: step menu "Link to an existing task…" / "Unlink", and the
  link button / chip in Edit all steps (open, link to a different task, unlink, or make a new
  linked task). Ticking the task off ticks the step; linking to an already ticked task ticks it.

## 87. Keep the sort when dragging ☑ (version 1.10.3)

Dragging a task in a sorted list always switched to hand-made order, but often the drag is only
to change the task's category.
- New setting `AppData.dragInSort` (Settings, List, "When you drag a task"; shown when the sort
  isn't hand-made): **Keep sort across categories** (default) — a drop into another category only
  changes the category and the list re-sorts; a drop within the same category switches to
  hand-made order as before. **Switch to hand-made** — the old behaviour for every drop.
  **Always keep sort** — drops never change the order; inside the same category the task stays
  where the sort puts it (a note says so).
- A keep-sort drop shows "Moved to <category>. Still sorted by …" with Undo (puts the category back).

## 88. Worked on today resets an undated task's colour ☑ (version 1.10.4)

Ticking a task as worked on today didn't change its colour, so an undated task you keep chipping
away at still went red.
- `Task.colourStart` now also takes the last worked tick when the task has no due date
  (`Task.lastWorked`): the exact moment from the new `workedAt` field (JSON `wAt`, set by
  `setWorked` when today is ticked, cleared when today is unticked), or the start of the latest
  ticked day when only the date is known (an earlier day, or a tick from a widget).
- Unticking today falls back to the previous ticked day, or creation.
- Tasks with a due date keep their colour as before. Widgets get the new start through the
  existing `start` value, so they follow without Kotlin or Swift changes.

## 89. Decide without a date ☑ (version 1.10.5)

Dragging a task into Decide on the Matrix (or picking Decide on its page) forced a due date:
cancelling the date picker cancelled the move. The picker's cancel button now reads "No date"
and puts the task in Decide without a due date (closing the picker any other way does the
same, since Flutter's date picker reports them alike).

## 90. Bring the iPad up to date ☑ (version 1.10.6)

The owner asked for all the recent updates and extra widgets on the iPad version. Everything
since the iPad widgets (items 80-89) is shared Dart code, so the iPad build already has it. What
was still missing on iPad:
- **Calendar widget** (Android item 83): kind `Calendar`, Large and Extra large. `MonthGrid` (now
  shared with Mini month) on the left; on the right overdue, the next two weeks and today's events
  (`Events.today`, EventKit, only once the app has calendar access), with tick buttons and short
  due labels (`W.shortDue`). Redraws hourly.
- **Lock Screen widgets**: new kind `Glance` (circular: open or overdue count; rectangular: counts
  and next two due; inline: next due), and Quick add also as a circular Lock Screen button.
- **Upcoming events and Photo of a list**: `Native.supported` now includes iOS. The iPad answers
  the same `app.taskblocks/native` calls in `ios/Runner/AppDelegate.swift` (`NativeChannel`):
  `calendarPermission`, `calendars`, `events` (EventKit) and `recognizeText` (Vision, accurate,
  top to bottom). Shared text stays Android-only.
- Still Android-only (asked separately): Gmail email tasks, Share to Task Blocks, voice add and
  place reminders.

## 91. The last Android-only features on iPad ☑ (version 1.10.7)

The owner chose to bring the remaining Android-only features to iPad after item 90.
- **Gmail email tasks**: `googleSupported` includes iOS. The loopback sign-in needs the app awake,
  so on iPad the page opens with `LaunchMode.inAppBrowserView` (Safari view, which Google allows)
  and `closeInAppWebView()` closes it after the answer.
- **Voice add and Share**: no Share extension, because with a free Apple ID each extension may take
  an AltStore app slot and the widget extension already uses one. Instead an App Intent in the app
  (`AddTaskIntent`, "Add to Task Blocks", iOS 16+) opens the app and leaves the text in
  `SharedInbox` (UserDefaults), which `Native.takeShared` reads as on Android. App Shortcuts give
  Siri phrases ("Add a task in Task Blocks", marked spoken = voice source); a Shortcuts "Show in
  Share Sheet" shortcut passing Shortcut Input gives Share (steps in docs/IPAD.md).
- **Place reminders**: `PlaceReminders.supported` includes iOS; `PlaceWatcher` in AppDelegate.swift
  answers `setPlaces` with CLLocationManager region monitoring (up to 20, radius at least 100 m),
  started at launch so iPadOS can wake the app for a crossing, and repeats PlaceReceiver.kt's rules
  reading tasks.json (folder re-found under the current app home after updates). No battery step
  on iPad (`PlaceReminders.needsBattery`).

## 92. Moving a task doesn't reshuffle the board ☑ (version 1.10.8)

Feedback: every move on the Kanban board re-sorted it, so the task (and the part of the board
being looked at) jumped away; moving one task left a stage at a time, it landed somewhere new each
time.

- Columns were sorted with the main list's sort (due date, age, ...), so a moved task landed
  wherever that sort put it. Now each column puts the task that came in last on top and keeps the
  others in their order (`boardColumnOrder`, by `stageSince`, ties in list order). The side panel's
  mini board uses the same order.
- Lanes (and the step groups at the top of a column) were ordered stage by stage, so moving a
  task moved its whole lane. They now follow the main list's order, which doesn't depend on stage.
- Settings, Kanban board, "Sort columns like the main list" (`AppData.boardSortLikeList`, off by
  default) brings back the old column sort.

## 93. Edit all steps for a task with one step ☑ (version 1.10.9)

Feedback: some tasks had no "Edit all steps" button on the task page.

- The button only appeared with two or more steps, so a task with a single step (for example a
  "Checklist 0/1") had only the Templates button. It now shows whenever the task has any step
  (still hidden for archived tasks). The Edit all steps screen already works with one step;
  "Chain in order" still asks for two or more ticked.

## 86. Burn-down for each task ☑ (version 1.10.10)

The burn-down (item 77) was only for all Gantt tasks in a category. Now each task has its own too.
- `taskBurnDown` (lib/gantt.dart): tasks with 2+ steps and a planned finish (the task's bar end:
  due date or start + Takes; else the steps' latest end), on the Gantt chart or not. Starts at the
  plan start, the task's or a step's start, or when the task was added. Steps count 1 each, or
  days of work: a step with a bar counts its own days, the rest share what is left of the task's.
  Ticked steps count from when they were ticked.
- Shown folded as "Burn-down" on the task page (under the checklist) and in Edit all steps
  (`TaskBurnDownTile`), with the Steps / Days of work switch.
- Gantt chart: zooming to one task (item 84) switches the bottom strip to that task, with an
  "All in category" chip; Fit, a category or a category heading switch it back.
- Widgets: the widget JSON's `burn` map also has `task:<id>` for each open task with one. Android
  burn-down widget config lists those tasks after the categories; iPad Chart widget has a
  "Task (burn-down)" setting. A tap opens the task.

## 94. Step start dates for every task ☑ (version 1.10.12)

Feedback: in Edit all steps, step start dates could only be edited on some tasks.

- The Starts, Days of work and Progress columns (cards: Start and Days chips), the Progress bulk
  action and the timeline preview only showed when the task was on the Gantt chart or a step
  already had one of those fields. They now always show. The bulk Start action already worked.
- The task page step menu's "Start, days of work and progress" was Gantt-only; it now shows for
  every task. The dialog says "timeline" instead of "chart" for tasks not on the Gantt chart.
- Reviewed the other conditions on the screen and kept them: Stage only when the task's steps are
  on the Kanban board (it means nothing otherwise); "Comes after" only with two or more steps;
  the phone card's Reminder chip only once a step has a due date (reminders count back from it;
  the wide table shows the cell greyed and says to set a due date first).

## 96. Kanban cards shaded for progress and time left ☑ (version 1.10.13)

Feedback: shade the board's cards to show progress and the time left to the due date. Mocked up
as four styles; the owner chose to have three of them as options, and asked for the
behind / on pace / ahead verdict on every task so it can be used to filter elsewhere.

- `lib/pace.dart`: `taskPace` and `stepPace` give the work done (`Task.progressShare`: set by
  hand, else the steps averaged, a step counting its own progress), the share of time gone from
  the start to the due date (`timeUsed`, over 1 when overdue), and the verdict. A task's time
  starts when its colour clock does (`colourStart`), or at its start day when it is on the Gantt
  chart (moving into In progress fills in `startAt`, which mustn't restart the clock). Measured by
  steps, half a step either way is on pace; by hand, ten percent. Overdue is always behind; no
  due date, or nothing to measure work by, gives no verdict. Ticked steps and habits have none.
- Settings, Kanban board, "Card shading" (`AppData.cardShading`: `fill`, `bars`, `pace` (default),
  `off`). Fill: the done share of the card in full colour and the rest a pale wash, plus a strip
  on the bottom edge for time left. Bars: labelled bars for steps and time. Pace: one bar with a
  tick for time gone and the verdict. Steps on the board follow the same style from their own
  progress and due date. Widgets in `lib/widgets/card_shading.dart`.
- "Behind" filter: `QuickFilter.behind` (main list, board and matrix chips) and
  `SearchFilter.behind`. The main list's block shows an hourglass badge when behind.

## 97. Review fixes ☑ (version 1.10.14)

A review of the whole app (November 2026) found 3 high, 7 medium and 9 low issues. Fixed here,
one commit per group:

- **Reminders.** H1: a snooze that ends after the due time reminds again then ("Snoozed task", same
  buttons); a snooze before the due time moves the due reminder to the snooze end; nudges start
  after it. `Reminders.plan` works out every reminder without the plugin, so it is tested. M2:
  tapping a task's reminder opens the task (also from a cold start, `startedFromTask`). L3: the
  daily overdue summary is set for each of the next 7 days, worked out per day, instead of one
  repeating notification with a fixed list. Task notification ids are 16 per task now.
- **Saving.** H2: a task that can't be read is kept as it was in `AppData.unreadable` and saved
  back; a tasks.json that can't be read at all is renamed `tasks-unreadable-<time>.json` and the
  newest readable backup is opened, with a banner (`AppStore.loadProblem`); the same for
  device_settings.json. M3: device settings are written one at a time through a temporary file.
  L4: widget and notification queues clear only what was read.
- **Sync.** H3: categories, board columns and checklist templates merge by id (`_mergeById`):
  the newer settings' items in their order, then any only the older copy has, unless deleted
  (their ids go in `deleted` like tasks). Collapsing a heading, Group by category, hiding an email
  and dismissing an event no longer bump `settingsUpdatedAt`. M7: tasks.json is uploaded only if
  Dropbox still has the revision that was read; otherwise the sync reads and merges again (up to
  5 times). M6: inbox.txt is emptied with a revision check before its lines are added; inbox
  folder files are deleted before they are added, and skipped when another device took them. L1:
  deletions are kept for a year instead of 90 days.
- **Screens and widgets.** M1: the task page looks its task up in the store on each change, so a
  newer copy from sync is shown and edited (title and notes follow unless being typed in). M4:
  snoozed tasks are sent to the widgets with `snoozedUntil`; Android and iPad widgets show them
  again once it passes. M5: the calendar check for event suggestions runs at most every 30
  minutes unless its settings change. L6: archived tasks' title and notes are read-only, with
  Move back to tasks on the task page. L7: deleting an email task hides that email from email
  tasks. L8: the reminders' change check no longer encodes every task.
- Not changed: L5 (the Google client secret in the Dropbox device backup) is what lets a new
  device restore Google sign-in (item 69), and this kind of client's secret isn't confidential.
  L9 (moving to `package:material_ui`): that package is a separate copy of the Material library,
  so mixing it with plugins and tests that still use `package:flutter/material.dart` needs its
  own careful PR; the old import still works.

## 98. Card shading from the board, and apart for steps ☑ (version 1.10.15)

Feedback: a control for the card shading on the Kanban page itself, and a different shading for
the task cards and the step cards.

- A shading button (gradient icon) in the board's top bar: a menu with Task cards and, when any
  task has steps on the board, Step cards, each with On pace, Two bars, Fills up and Off.
- `AppData.stepShading` (null = same as the task cards; `stepCardShading` resolves it), also in
  Settings, Kanban board, "Step card shading". The task one is now titled "Task card shading".


## 99. iPad check: snoozes and widgets ☑ (version 1.10.16)

Feedback: check the iPad has everything, then a bug check. Every feature since 1.10.7 reaches the
iPad (shared code, and the burn-down and snooze widget changes were already in Swift). Fixes:

- **Snooze from a reminder's button with the app closed** (both platforms): the button handler
  (`_recordAction`, also in the background) now schedules the snooze-end reminder itself
  (`Reminders.snoozeEnded`, same id as the planned one, so the app's next scheduling replaces it).
  Reminder payloads carry the task's title and whether it repeats for this.
- **iPad widgets, snooze timing:** `Snapshot.at(date)` works out snoozes for each timeline entry,
  and timelines add an entry at each snooze end (`W.redrawTimes`). Snooze on an iPad widget keeps
  the task (hidden until 8am, then back) and schedules a "Snoozed task" notification shaped like
  the plugin's, so its buttons and tap work. Android widget snooze is unchanged (the app reminds
  once it applies it).
- **iPad update moves the app folder:** a reminder button whose saved folder no longer exists
  asks `getApplicationSupportDirectory()` instead of losing the press.
- **Chart widget task picker** lists only tasks with a burn-down (`BurnTaskOptions`).
- docs/IPAD.md: Chart row mentions the per-task burn-down; widget snooze reminder.
- Not changed: on the iPad the Kanban board needs a press and hold to drag even with a trackpad.

## 100. Ring shading, and step cards that really fill up ☑ (version 1.10.17)

Feedback: "Fills up" filled task cards but on step cards it looked like a bar along the bottom,
and the ring (pie) style from the mock-up wasn't one of the choices.

- Step cards in Fills up now shade the whole card like a task card: the task's colour for the done
  share (`TaskStep.share`, ticked = full) and a pale tint for the rest, dark text, and the
  time-left strip on the bottom edge instead of a bar among the text. Before, the done share
  was only a slightly deeper wash and steps with no progress showed just the time bar.
- `CardShading.ring`: `RingGauge` (lib/widgets/card_shading.dart) by the menu button on task
  cards (38 px) and at the end of step cards (28 px, open steps with progress or a due date).
  Outer ring = time left, dashed when overdue; inner pie = work done. The verdict chip shows as
  in Fills up. Offered in the board's shading menu and both Settings dropdowns.



## 101. Day plan: a day as a timeline (part 1 of 3) ☑ (version 1.11.0)

Feedback: a detailed day view where tasks and steps show how much time they take, with the
tasks before and after them and any buffers; choose which tasks show; switch days; lengths in
minutes and hours, not days. Later: two tasks may share time on purpose (a long one with smaller
ones done while waiting), steps show as well as tasks, calendar events show and can be turned
off, categories filter both what goes on and what shows, no new top-bar icon by default, a Day
plan choice in the Fold side panel. Default gap after a block = the time step (owner's choice).

- `TimeSlot` (start, minutes, `stepId`, `gapAfter`, `shared`, `doneAt`) in `Task.slots`, synced
  with the task; `Task.dayPlan`; `TaskCategory.dayPlan`; `AppData.dayPlan` (`DayPlanSettings`:
  hours shown, working hours, time step 15, gap null = time step, default length, tray switches,
  hidden categories + strip, tasks/steps filter). Repeats copy their times moved like the due date.
- lib/day_plan.dart: `layoutDay` (steps inside their task's block, "leave room" bands, clashes in
  columns, gaps cut short by the next block, free time in working hours, totals), `dayLoad`,
  `trayFor`, `snapTime`. Tests in test/day_plan_test.dart.
- lib/screens/day_plan_page.dart: week strip with day load, summary chips, category chips,
  timeline (hour lines, free boxes, hatched gaps, blocks, frames, bands, hidden strips, now
  line), tray (bar on the phone, panel on wide screens), drop from the tray, press-and-hold
  move, bottom-edge stretch, block menu, ticking (`AppStore.tickSlot`: step, last step asks,
  later times = worked today, else ticked off with Undo).
- Calendar page Day mode (remembered per device, `AppStore.calendarMode`); ⋮ menu "Day plan";
  `TopIcon.dayPlan` off by default (`TopIcon.offByDefault`, stored as "on:dayPlan").
- Task page "On the Day plan" section and step menu "Plan a time on the Day plan"
  (lib/widgets/plan_time_sheet.dart); Settings, Day plan; category "Its tasks go on the Day
  plan"; day_plan CSV export.
- Next (1.11.1): phone calendar events in the timeline (needs event end times from the native
  code), before/after link lines, "Too early", pushing what comes after, plan steps back to back,
  start reminders, quick add. Then (1.11.2): Fold side panel Day plan, two days side by side on
  wide screens, Today's plan widget.

### 101, part 2: events, links, pushing, reminders, quick add ☑ (version 1.11.1)

- Native calendar events now carry an end time (Android `Instances.END`, iPad `endDate`;
  `CalendarEvent.end`, same as the start from older code).
- lib/day_plan.dart: `Placed` base for `PlanBlock` and `EventBlock`; `layoutDay(..., events:)`
  puts timed events in the clash columns, cuts gaps short at them and takes them out of free
  time; all-day events listed apart; `dayLoad(..., events:)`. `DayPlanSettings.showEvents`
  (default on) and `remindStart` (default on).
- Links: `PlanLink` for a task's first block after the last block that day of each task it comes
  after (`afterIds`), and for steps after steps (`TaskStep.afterIds`); `PlanBlock.tooEarly` when
  what it waits for has an open planned time ending after it starts (any day).
- `pushAfter(data, block, newStart, newMinutes)` → `PlanMove`s: a chain push that keeps each gap
  and stops at the first free stretch; bands, ticked blocks and earlier blocks stay, steps inside
  a task move with it, and a step inside its task only pushes the task's other steps.
  `AppStore.applyPlanMoves(back:)` for Undo. The page asks/always/never per `data.ganttPush`.
- `AppStore.planStepsInOrder(t, start, {each, gap, within})` (respects step links) and
  `removeSlots`; task page "Plan the steps back to back", block menu "Plan its steps inside this
  time".
- Reminders: `Reminders.slotReminderId` (below every step id), one per open planned time in the
  coming week; planned times are part of `scheduleKey`.
- Quick add: `takePlanTime` ("@14:00 45m", "@2pm 1.5h", "@9"), `ParsedInput.planAt`/`planMinutes`
  /`plan`, passed through `addTask(plan:)` and `_applyNew` (also the inbox, email and board +).
- Tests: test/day_plan_2_test.dart.

### 101, part 3: Fold side panel, two days, Today's plan widget ☑ (version 1.11.2)

- `PanelView.dayPlan` ("Day plan") shows `DayPlanPage(embedded: true)`: no top inset, a 48 high
  bar with the date, an "Open the Day plan" button, the tray along the bottom. `PanelView.timeline`
  is labelled "Gantt" (stored name unchanged).
- Two days side by side: `AppStore.dayPlanTwoDays` (device setting), offered at 900 wide and up;
  the tray stays a side panel from 1180 wide. `_timeline` now lays out one `_dayColumn` per day in
  one scroll view with the same hours; each column takes its own drops.
- Widget: `HomeWidgets.dayPlanRows` sends the coming week's open planned times as `plan` (id,
  slot, step, title, task, at, end, shared, later). Android `DayPlanWidget` (filter "plan",
  `WidgetData.planRows`, `TaskListService.planRow`, picker preview `widget_preview_day_plan`); iPad
  kind `DayPlan` (`planRows`, `DayPlanView`). Ticking: step, else worked today when `later`, else
  the task. Today's events (now with end times) are mixed in. `taskblocks://dayplan` opens it.
- Gaps from the plan doc, added in the same PR: list rows drag onto the panel's Day plan
  (`HomePage._planDrag`, `LongPressDraggable<TrayItem>`); `tooEarlyFor` in the Plan a time sheet;
  `insideBand` moves a "leave room" band's contents (asks per `ganttPush`); `DayPlanSettings.showTicked`
  ("ticked", saved only when off); tray category chips; `TrayItem.missed` with Move to today / Next
  free gap; widget free time `planFree` (Android `freeRows`, iPad free rows, trimmed by events).
- Tests: test/day_plan_3_test.dart, test/day_plan_4_test.dart.


## 102. Focus modes (part 1 of 4) ☑ (version 1.12.0)

Feedback: the app has a lot of tools; depending on the time of day or week it would be better to
turn some of it off: at work the work category and tools, at the weekend chores, when travelling
travel, with work hidden away. Urgent or coming-up things must not get lost. Later: working from
home makes mixed days; a pomodoro focus timer with a widget (4x3 is the owner's favourite size);
modes in the statistics; the top bar has no room for more icons.

- lib/modes.dart: `FocusMode` (name, colour, icon, `cats` Show/Quiet/Hide by category id with ''
  for none and `otherCats` for categories added later, `toolsOff` (`ModeTool`), `panel`, `filter`,
  `newCategory`, break-through rules `overdue`/`due` (`DueWithin`)/`starred`/`planned`/`red`),
  `ModeSlot` weekly schedule (`scheduledAt`, `nextScheduleChange`, `scheduleSegments`,
  `paintSchedule`), `ModeChoice` (a mode picked by hand until a time; empty mode = back to the
  schedule), `ModeLog` stretches and `minutesPerMode`/`modeStats`, `starterModes` (guessed from
  category names) and `starterSchedule` (Day plan working hours on weekdays, Weekend Fri 18:00 to
  Sun 20:00). `everythingId` = Everything, never stored.
- `modeNow` (one per app) holds the mode in force, `peek`, `until`, `byHand`; `showOf`,
  `breakThrough`, `shows`, `toolOn`. `AppData.inMode(t)`; `boardTasks`, `ganttTasks` and
  `matrixTasks` follow it (the Kanban statistics use every board task). Calendar, agenda, Day plan
  blocks (as Hidden strips) and its tray follow it too. Statistics and Achievements count everything.
- AppData: `modes` (merged by id), `modeSchedule` (from the newer settings), `modeChoice` (for
  every device; the newer `at` wins), `modeLog` (merged by id, a year kept). Device setting
  `modeChoice` for this device only. `DoneRecord.mode` and `.outside` (ticked off from a hidden
  category).
- `AppStore.refreshMode` (load, sync, each minute on screen, resume): hand choice (newer of device
  and shared, while it lasts), else the schedule, else Everything; a change resets Peek, applies the
  mode's filter chip and panel view, and logs. `_logMode` fills in the schedule's changes while the
  app was closed. `chooseMode`, `setPeek`, `addMode`, `modeChanged`, `deleteMode` (its schedule
  goes), `moveMode`, `setModeSchedule`, `addStarterModes`. No modes = nothing logged.
- Home list: `ModeTitle` (lib/widgets/mode_chip.dart) replaces "Tasks"; the switch sheet picks a
  mode and how long (schedule change, 1 hour, end of today, a date, until changed) and whether
  other devices follow. "Still needs you" strip (five, then "and N more"), a "Quiet: ..." heading
  at the bottom (closed until tapped), a "N tasks in ... resting. Peek" footer. New tasks typed in
  go to the mode's category when nothing else picks one.
- Top bar: in a mode its tools pick the icons (Settings' icon switches apply in Everything); icons
  that don't fit the pane's width (about 48 each beside a 160 wide title) go to the ⋮ menu, which
  also leaves out tools that are off and has "Change mode". The side panel leaves out views whose
  tool is off.
- lib/screens/modes_page.dart: Settings, Focus modes: list (drag to reorder), Everything, Weekly
  schedule, New mode; mode page (look, categories, tools, starting point, break-through rules;
  rename, copy, delete); schedule page (paint by dragging down a day in 15-minute steps with a mode
  or the Everything rubber; tap a stretch for exact times; copy Monday to the weekdays).
- Statistics: Focus modes section (share bar, time, done, per hour, facts).
- Tests: test/modes_test.dart.
- Next: 1.12.1 held reminders for hidden categories with a summary when the mode ends, habit
  pauses, switching by place (Office, Home on weekdays = Home office) and calendar event (Flight,
  Trip, WFH), Ask before switching, per-task Always show. 1.12.2 widgets follow the mode, a mode
  switch on a widget, Android quick settings tile. 1.12.3 focus timer (25/5, 15 after 4), 4x3 "Focus timer"
  widget (the existing Focus widget shows the top task) plus 2x2 and 4x2.

### 102, part 2 of 4 ☑ (version 1.12.1)

- Reminders: `Reminders.plan` holds back any reminder whose task the mode in force at that time
  hides and that doesn't break through then (`heldBy`; the mode at a future time is
  `forecastMode`: the current mode until `ModeNow.reach`, then the weekly schedule). One summary
  per mode stretch at its end ("Work is over: 3 reminders held", `heldSummaries`, ids from
  -900000000). `scheduleKey` includes the mode and its reach.
- Habits: `FocusMode.pauseHabits` (on by default). A habit in a hidden category is paused today
  (mode in force) and on past days whose noon fell in such a mode (`ModeNow.noonModes`, from the
  log by `noonModesFrom`); `pausedOn` asks `habitModePaused`, so no reminder, not due, no broken
  streak.
- Switching by itself: `FocusMode.places` (saved place names, device-only places), `placeWhen`
  (only while the schedule says that mode: Home office at Home while the schedule says Work) and
  `events` (whole words in a calendar event's title). `autoModeAt`: events first, then places,
  modes in list order. Order overall: hand choice > event > place > schedule > Everything.
  `AppStore.checkAutoModes` (start, resume, each minute on screen, at most every 5 minutes): the
  location (`placeAt`, no prompt) and events happening now from the chosen calendars.
  `AppData.modeAsk` "Ask before switching by place or calendar": a banner on the list
  (`pendingAuto`, `answerAutoMode`); otherwise a snackbar "Switched to Travel: Flight to Rome" with
  Undo (`answerAutoUndo`, that occasion no longer switches). The sheet says why ("Now: At Office").
  Starter modes: Work at a place named office/work, Home office at a place named home/house while
  the schedule says Work and for WFH events, Travel for flight/trip/holiday/vacation/travel events.
- `Task.alwaysShow` ("Always show in every mode", task page ⋮): shows in its category's place in
  every mode and is never held.
- The Day plan's "Start focus" button moves to part 4 with the timer.
- Tests: test/modes_test.dart (part 2 group).

### 102, part 3 of 4 ☑ (version 1.12.2)

- Widget data (`HomeWidgets.modeWidgetData`): `modes` (Everything as id 'all', then each mode's
  name, colour and its overdue/due/starred rules), `modeLine` ([start, end, mode id] from the
  start of today for 8 days: the mode in force until `ModeNow.reach`, then the schedule), and on
  each task `hide` (the modes that hide it, less Always show, planned today and gone red, which
  only the app can tell). Left out when there are no modes or `AppData.modeWidgets` is off
  (Settings, Focus modes, "Widgets follow the mode").
- Android: `WidgetMode` in WidgetData.kt picks the mode at draw time and `Snapshot` leaves out
  what it hides (overdue, due within and starred still get through), so every widget follows;
  `hiddenByMode` counts them. The 15-minute refresh job moves widgets on with the schedule.
  `ModeWidget` (2x1, "Focus mode") shows the mode, until when and how many are resting, and opens
  taskblocks://mode (the app's mode sheet). `ModeTileService`: quick settings tile, lit while a
  mode is on, subtitle "to 17:00"; tap opens the sheet.
- iPad: `WMode` and `Snapshot.everything` / `mode(at:)` in WidgetStore.swift; `Snapshot.at(date)`
  filters by the mode at that time and the timelines redraw when the mode changes. New kind
  "Mode" (small, and Lock Screen rectangular).
- Tests: test/modes_test.dart (part 3 group).

### 102, part 4 of 4 ☑ (version 1.12.3)

- lib/focus_timer.dart: `FocusTimer` (task, step, phase, round, length, end or left, runFrom,
  carry, waiting for Start) kept on this device (device settings 'focusTimer', global `focusNow`);
  `FocusSettings` (focus 25, short 5, long 15, every 4, Do not disturb) synced as
  `AppData.focusSettings`. Minutes land on `Task.focus` (day key to minutes, synced), split at
  midnight with leftover seconds carried; a focused day also counts in `worked`.
- AppStore: `startFocus`, `tickFocus` (round ends: break, long after every `every`th; break ends:
  next round waits for Start), `pauseFocus`, `resumeFocus`, `addFocusTime` (+5), `skipBreak`,
  `stopFocus`, `setFocusStep`. A timer whose task is ticked off or deleted stops.
- lib/screens/focus_page.dart: Focus screen (ring, buttons, task card with steps, held reminders
  and Do not disturb line), `pickFocusTask`, settings sheet; `FocusCountdown` chip beside the mode
  chip. Ways in: task page timer button, Day plan block "Start focus", ⋮ menu "Focus timer",
  reminder action "Start focus" (Day plan slots), taskblocks://focus?op=start|pause|resume|add|skip|stop|pick.
- Reminders: during a focus round, other tasks' reminders move to just after the round
  (`Reminders.heldForFocus`); an exact-alarm reminder when the round or break ends; Android
  ongoing chronometer notification. Android: `ACCESS_NOTIFICATION_POLICY` and Do not disturb via
  the native channel (`dndAllowed`, `askDnd`, `setDnd`), exact alarm permissions.
- Widgets: `focusTimer` and `focusLengths` in the widget data, `focusToday` per task. Android
  `FocusTimerWidget` (4x3 target, resizable; moves through phases itself, chronometer countdown,
  buttons open the app through taskblocks://focus). iPad "Focus timer" kind (small, medium,
  large) with `Text(timerInterval:)`.
- Statistics: Focus time (14 days, total, best day, top tasks).
- Not built: Day plan "actuals" drawn from focus minutes.
- Tests: test/focus_timer_test.dart.

## 103. Day plan tray, week arrows, hiding the side panel, Edit all steps upright, task locations and driving ☑ (version 1.12.4)

- Tray: `DayPlanSettings.trayAll` (default on; Settings "Tray: all other open tasks" and a button
  on the opened tray) adds every other open task with no time to come and not waiting on
  another (`TrayItem.other`), soonest due first, then starred, then by title, after what's for
  the day. Header: "To plan for Sun 15 (3) · 12 more open".
- Steps in the tray: a task opens to its open steps with no time that day (`trayStepsOf`); each
  is a tray item of its own and drags onto the timeline.
- Week arrows and swipe: `weekStartFrom` (Monday of that week, or today if it falls in it).
- Home, unfolded: dragging the pane divider below 15% of the width shuts the side panel
  (`AppStore.panelClosed`, device setting); a handle on the right edge opens it (tap or drag). An
  open task still shows beside the list.
- Edit all steps: the table shows only when the width fits its columns plus 240 px for names
  (`_tableWidth`); otherwise cards.
- Task location (`Task.where`, `TaskWhere` name + optional pin, synced; copied when a step
  becomes a task): task page "Location" (lib/widgets/task_where.dart: address search via
  OpenStreetMap Nominatim in lib/geocode.dart, saved places, where I am now, name only; Open in
  Maps). Separate from the place reminder.
- Driving: `Task.driveBefore`/`driveAfter` (null = suggested, 0 = none). `driveFor` in
  day_plan.dart: the set value, else for a pinned task the distance from the previous pinned
  block that day or from Home (`homePlace`, a saved place called Home; `savedPlaces` global set by
  AppStore), and after the last pinned block the drive home; `estimateDriveMinutes` (x1.3 road,
  40 km/h, 5-minute steps, under 300 m none). `DayLayout.drives` (`DriveSpan`) drawn before and
  after blocks, busy for free time, counted in `dayLoad`. Task page "Driving time" and tapping a
  driving block open `editDrive`.
- Tests: test/day_plan_tray_test.dart, task_where_test.dart, panel_test, steps_edit_test.

### 104: opened task card (version 1.12.5) ☑

- The owner chose mock-up option C (time bar and chips, with a row of buttons along the bottom),
  plus location, length and repeats. `TaskBlock._details` is now `_Details` (stateful: "+N more"
  chips, ticked steps, "N more steps"). `TimeBar`, `cardChips`, `shortWhen`, `daysFrom` in
  lib/widgets/task_block.dart. New `TaskBlock` params: `data` (drive time, default reminder),
  `showCategory` (false when grouped by category), `onPlan` (Plan a time sheet). `onBoard` now
  opens the board and shows only for tasks on it; adding to the board stays on the task page.
- Tests: test/open_card_test.dart.

### 105: Day plan, moving vs stretching a block (version 1.12.6) ☑

- The owner often moved a block when meaning to resize it. The stretch handle along the bottom
  edge is now taller (`stretchHandleHeight`: about a third of the block, 16-28 px; any block 22 px or
  taller that isn't ticked) and visible (`_StretchHandle`: shaded strip with a two-line grip).
  On short blocks it stops short of the tick box.
- Press and hold inside the handle now stretches too (the long-press start position decides), so
  holding near the bottom never moves the block.
- Bug found on the way: the day is laid out afresh each frame, so `identical(_moving, b)` never
  matched and the block never followed the finger (it only jumped on release). Now matched by
  slot (`_isDragged`), and the block's widgets keep the same shape while lifted (Material +
  foreground DecoratedBox always present) so the gesture isn't dropped mid-drag.
- Feedback: heavy haptic + outline for move, light haptic + thick bottom edge for stretch, a
  selection tick per snap step, and a label on top of the day with the new times
  (`_dragLabel`).
- Tests: test/day_plan_drag_test.dart.

### 106: link a step to another step, smarter link picker (version 1.12.7) ☑

- The owner couldn't link a step to another step (only to a whole task). `TaskStep.linkStepId`
  (JSON `linkStep`) links a step to any other step, in the same task or another. Ticking that
  step ticks this one (`AppStore._tickLinkedSteps`, run from `_stepTicked`, so every way of
  ticking counts, and chains of links follow). Unticking leaves it ticked, like a linked task.
  A step has a task link or a step link, not both (`linkStepToStep`, `linkStep`, `unlinkStep`).
- The link picker (`pickLinkTarget`, order from `linkChoices` in lib/widgets/step_links.dart)
  lists other steps of the same task first, then tasks in the same category with their open
  steps, then everything else; search matches task and step names. A step of the same task
  asks "ticks this step" or "this step comes after it".
- Labels: "Step: Pay builder (House)"; "Open task" opens the task holding the linked step.
- Not done: "comes after" across tasks (Gantt push) still only works within one task.
- Tests: test/step_to_step_test.dart.

### 107: tags on tasks, filter by tag (version 1.12.8) ☑

- The owner asked for tags like meeting, brainstorming or coding on tasks, and to filter by them.
  `Task.tags` (JSON `tags`, a list of strings without the "#") holds any number; they are
  compared without case and a new tag takes the spelling already in use (lib/tags.dart:
  `cleanTag`, `tagKey`, `tagSpelling`, `tagsInUse`, `passesTagFilter`).
- Adding: the Tags row on the task page (`TaskTagsTile`, sheet to type a new tag or tick ones in
  use) and "#words" in the add box: `parseInput` picks a category whose name matches exactly,
  else a tag already in use, else a category the word starts, else makes a new tag. Several
  #words give several tags; numbers ("#1") stay in the name. A tag chip appears above the add
  box; ✕ keeps the word in the name. Paste, inbox (also a `tags` list in JSON files), board +,
  email and CSV import (Tags column) all take tags.
- Filter: `AppStore.tagFilter` (device-only, saved in device settings and their backup), shared
  by the main list, Kanban board and Matrix through `TagFilterChip` at the start of each filter
  row. Any picked tag matches (OR); "No tag" picks untagged tasks. Tags no task has any more are
  ignored (`liveTagFilter`). Search ignores the filter, like the date chips.
- Shown on cards (first tag + count beside the name; every tag as a chip when opened), in search
  text, copied by repeats and step-to-task. Settings > Tags (`TagsPage`) renames (merging into an
  existing tag) and deletes across open and archived tasks.
- Same Flutter screens on iPad; no widget changes. Not done: tags on steps, tags in focus modes,
  tag filter on the Day plan, Gantt and Calendar.
- Tests: test/tags_test.dart.

### 109: editing from the Day plan, lengths in hours (version 1.12.10) ☑

The owner asked to click from the Day plan into a task to edit it, to click on the day to add a
task or step and link it easily to its owner, and for the Day plan to open with only the focus
mode's categories selected (tags are a separate item).

- A tap on a block opens the task page (`_openTask`); the old tap menu (`_blockMenu`) moved to a
  ⋮ on each block (`_more`: beside the tick on short blocks, under it from 72 px, under the tick
  in a frame or band from 90 px) and to a right click. The stretch grip stops short of both.
- A tap on an empty time (`_addAt`, a GestureDetector round each day column; blocks and events
  win their own taps) opens `showAddAtSheet` in lib/widgets/day_plan_add.dart at the time step
  tapped: New task (category defaults to the mode's category for new tasks), Step of a task, or
  One I have (search, then the Plan a time sheet). Time and length can be changed on the sheet.
- Owners (`ownerChoices`): tasks planned around that time on that day (closest first), then
  others the Day plan shows (starred, then soonest due), then the rest; habits left out. The top
  five are chips; "Other task…" opens `pickOwner` with search.
- Block ⋮ "Make it a step of…" uses `makeStep`, which now keeps the task's planned times as the
  new step's (and its own steps' times when they join the parent). Split out (carried task) moves
  the step's times back to the task.
- Focus mode chips: `dayPlanHidden` = the mode's Quiet and Hide categories
  (`modeHiddenCategories`) while a mode is on, or the chips as changed since the Day plan opened
  (`modeChipTweaks`, not saved; cleared in `initState`). Everything still uses the saved
  `hiddenCategories`. A leading chip names the mode and resets it. `planHides`: in a mode a task
  whose chip is off still shows when it breaks through, but not for "Planned today".
- Tests: test/day_plan_edit_test.dart.
- Added the same day (owner): a task's Gantt length ("Takes") in hours as well as days.
  `Task.takesMinutes` / `TaskStep.takesMinutes` (JSON `takesMin`) keep the hours; `takesDays` is
  then `daysForMinutes` (hours / the Day plan's working day, rounded up), so the chart is
  unchanged. `takesHours` only trusts the hours while the days still match (a drag on the chart or
  the day buttons clear them). `askTakes` (lib/widgets/takes_dialog.dart: Days / Hours, or "6h")
  on the task page and the step plan dialog; labels by `describeTakes`. A Day plan time defaults
  to the hours when they fit in a working day (`planLength`; an estimate still comes first).
  Tests: test/takes_hours_test.dart.


### 108: Pomodoro timer widget buttons and focus mode widget options (version 1.12.11) ☑

The owner asked for a Pomodoro timer widget and for widget options tied to focus. The Focus
timer widget (item 102, part 4) already existed, but every button opened the app.

- A. Timer buttons without the app. Android: `FocusOpReceiver` / `FocusOps` (FocusOps.kt);
  iPad: `FocusOpAction` / `FocusOps` (WidgetActions.swift). The widget moves its own copy of the
  timer on (`focus_local`, same shape as the app's `focusTimer`) and notes each press in
  `widget_focus`. The app replays the presses at the times they were made
  (`AppStore.applyFocusOp`, from `applyPending`), then clears `focus_local`
  (`HomeWidgets.clearWidgetCopies`). Until then the widget sets the round's end reminder (the
  app's own one, id -950000001, is cancelled; on Android an AlarmManager alarm posts it and
  chains to the next phase), the ongoing countdown notification (Android, id -950000002) and Do
  not disturb (when on, `focusDnd` in the widget data).
- B. A focus mode per widget: follow (default), everything ("all"), or one mode id. Android:
  `modepin_<id>` asked last in `WidgetConfigActivity` for widgets that list tasks
  (`Snapshot.forWidget`); the Focus timer widget is now reconfigurable (configuration optional).
  iPad: "Focus mode" parameter (`ModeEntity`, `ModeChoosing`) on the intents, applied in
  `SnapProvider.load`; the Focus timer kind now has an intent too. The widget data now always
  carries the modes when there are any (`modeWidgets` says whether to follow them).
- C. Mode buttons: the Android Focus mode widget, two rows or taller, shows up to five (the last
  is "More…" with more modes); the iPad gets a medium size with a button grid. A pick goes to
  `widget_mode` and shows at once via `widget_mode_local`; the app applies it like the mode
  sheet's "until the schedule changes" (`AppStore.applyModePick`).
- D. `FocusMode.timer` (JSON `timer`, a FocusSettings without dnd): the mode's own round
  lengths, used through `focusLengthsNow(data)`; edited in the focus settings sheet under
  "Round lengths for". Widgets get each mode's `timer` and use the mode in force's.
- Known limits: while the app is open in the background, a press on the widget reaches it only
  when it comes back to the front. Held reminders (other tasks wait till the break) follow the
  app's last view of the timer until it opens.
- Tests: test/focus_widgets_test.dart.

### 110: second whole-app review fixes (version 1.12.12) ☑

A review of 1.12.11 for bugs and wasted work (report only, then the owner asked for the fixes).

- Focus timer widget presses: the app moved the timer on to "now" (on start, on resume, or as a
  round ended in the background) before replaying the widget's presses, so a pause made before
  the round ended was applied to the break and the whole round counted. `tickFocus` now keeps a
  short journal of the timer moving on by itself (`_autoTicks`: the timer before and the minutes
  it saved); `applyFocusOps` rewinds past the first press (`_rewindFocus`) and replays the presses
  at their times. Anything pressed in the app clears the journal.
- Tag filter: `liveTagFilter` ran `tagsInUse` (every open and ticked-off task) once per task the
  list checked. It and the new `tagKeysInUse` are now worked out once per change (keyed on the
  data and its `updatedAt`); `cleanTag` reuses its RegExps.
- Mode history: `modeLog` is synced but the mode is per device (hand choice on this device,
  place, event), so each sync closed the other device's open stretch and opened a new one. Each
  entry now has a `dev` (`AppStore.deviceKey`, device settings, made on first start); `_logMode`
  only closes its own, and `modeStats` / `noonModesFrom` count this device's entries plus older
  ones without a device (`modeLogMine`).
- `moveStepToStage` into the last stage now ticks steps linked to the step (item 106).
- "Plan a time" sheet: the first free time now takes the phone's calendar events into account
  (loaded after the sheet opens; the suggestion moves only if you haven't changed it).
- Modes by event: `checkAutoModes` reads the calendar at most every 30 minutes (and on resume)
  and picks the events happening now from that.
- Not changed: free time on the Day plan still ignores tasks hidden by the mode or chips when
  the hidden strip is off (that is how the setting is meant to work); the place check still takes
  a location fix every 5 minutes while the app is open.
- Tests: test/review_fixes_2_test.dart.
### 111: work meetings from a photo of Outlook (version 1.12.13)

The owner's work calendar is Outlook on a locked-down work PC (no app, no publishing, no Outlook
website on personal devices). Chosen after a brainstorm: photograph the calendar in Work week
view with the phone and read it on the device.

- Reading: `Native.readScreen` (Android `MainActivity.readScreen`, ML Kit words with boxes; iPad
  `NativeChannel.readScreen`, Vision words via `boundingBox(for:)`) turns the photo upright,
  saves it again and returns each word with its box. `readWorkWeek` (lib/work_meetings.dart)
  finds the heading row (most weekday names, tolerant of a crooked photo, which it levels), the
  day numbers and any month/year above (future weeks), the hour labels down the left (12 or 24
  hour, a misread label dropped by a least squares fit), the columns (headings at the left of
  their column or centred), then groups the words in each column into meetings. Start comes
  from the title's place; end from the meeting's coloured box in the photo's pixels (walked
  down from just left of the title), else the next meeting or half an hour, marked "check".
  A time written in the box wins. "Canceled:" meetings are skipped; text in the strip under the
  headings becomes an all-day note.
- Saving: `AppData.workMeetings` + `workUpdatedAt` (JSON `work`), merged whole, newest wins. A
  new photo replaces the meetings on its days within the hours it shows (`coveredBy`), so a
  second photo of the evening leaves the morning. Check screen (`WorkImportPage`): new, moved,
  gone, week arrows, edit, untick.
- Showing: work meetings join the Day plan's events (`eventsOn`) in blue whatever "Show
  calendar events" says, count as busy (free time, clashes, widget free rows), feed modes that
  switch by calendar event, and go to the Today's plan widget (`work` in the widget data).
- Linking: a planned time's `meetingId` (TimeSlot extra `meeting`). "Link to a task…" or "Make a
  task from it" on a meeting's sheet; the linked task's block replaces the meeting's on the Day
  plan; a moved meeting moves it, a gone one takes its planned time away.
- Settings, Day plan: import again or remove all.
- Not done: tentative (striped) meetings are not told apart.
- Tests: test/work_meetings_test.dart (a drawn fake Outlook week).
- Fix (1.12.14): on Android, ML Kit called with `Tasks.await` from a plain background thread
  failed inside the library (a null field read), so every import said "Could not read the
  photo". The photo is still turned upright off the main thread, but is now read from the saved
  file on the main thread with listeners, as the "photo of a list" import does.
- Fix 2 (1.12.15): the main-thread change did not help (same null field error). Since the error
  came back through ML Kit's failure listener, `process` itself failed on our re-saved 3200 px
  copy. Now the picked photo itself (2000 px, as "photo of a list") is given to ML Kit with
  `fromFilePath`; the upright copy is only for the colours. Word boxes fall back to splitting
  the line if elements fail, errors say which stage failed, and ML Kit's text classes are kept
  from the shrinker (android/app/proguard-rules.pro).

### 112: tags on steps (version 1.12.16)

The owner asked for subtasks (steps) to have tags too, like the task tags from item 107.

- `TaskStep.tags` (JSON `tags` on the step, a list of strings without the "#"); same spelling
  and case rules as task tags. `store.addStepTag` / `removeStepTag`; Settings > Tags counts,
  renames and deletes them on steps too (`tagsInUse`, `tagSpelling`, `tagKeysInUse` look at
  steps).
- Adding: "Add a tag" / "Change its tags" in a step's menu on the task page (`showStepTagsSheet`,
  the task tag sheet for one or more steps); "#words" typed into a new step (task page add box,
  "Edit all steps" > Add a step, Day plan + step) become its tags (`takeStepTags`; numbers like
  "#2" stay in the name; other ways of adding steps, such as templates and calendar events, are
  left as they are). "Edit all steps": a "+ tag" line under each row (wide) or a Tag chip
  (cards), and a Tags action for the ticked steps (one Undo). Tags show as chips under the step
  on the task page and as "#tag" on board step cards.
- Filtering: `passesTagFilter` lets a task through when an open step has a picked tag.
  `stepPassesTagFilter` counts a step as having its own tags plus its task's ("No tag" = neither
  has any); used for Kanban step cards and the Day plan "To plan" tray, which now has the shared
  `TagFilterChip` beside its category chips. Search text includes step tags.
- Carried along: repeats copy step tags; "Make into a linked task" gives the new task the task's
  and the step's tags; "Make into a step of…" gives the step the task's tags, and splitting it
  out again restores the step's tags.
- Tests: test/step_tags_test.dart.
- Fix 3 (1.12.17): the app would not open after 1.12.15. The likely cause is the shrinker
  settings 1.12.15 added (`proguard-android-optimize.txt` plus android/app/proguard-rules.pro),
  which can strip what plugins look up at start. Both removed, so the Android build settings are
  back to those of 1.12.14, which opened fine. The 1.12.15 reading change stays.
- Fix 4 (1.12.18): still the same error on the phone with 1.12.17, so not threading or the
  photo. The obfuscated class names in it (y92, tc2...) change from build to build, so they
  come from our own R8 pass renaming ML Kit internals (its protobuf-style fields are read by
  name). Release builds now have `isMinifyEnabled = false` and `isShrinkResources = false`
  (no keep rules or optimize config, which is what stopped 1.12.15 opening).
- Fix 5 (1.12.19), from the first real photo (Fold camera, Outlook Work week, 1.12.18 reading
  now works): every timed meeting came out 23:55 to 00:00, WFH became 16:35 to 19:55 and the
  taskbar (clock, date, ENG) was read as meetings. The hour fit had settled on an hour about one
  line tall. Now:
  - Hour labels accept O for 0 and I/l for 1; when two or more labels say AM/PM (or have a
    colon), lone numbers are dropped (keyboard keys under the monitor).
  - `_hourFit` is a consensus fit: the line most labels agree with (within a fifth of an hour),
    and an hour must be at least 2.2 label heights tall. Then least squares on those labels.
  - Anything from the taskbar date row (d/m/yyyy) up a line and a half down is dropped, and
    nothing more than 3 hours past the last label read.
  - All-day strip: a block whose top is half a line above the first label (and within three
    lines of the headings).
  - Meeting length: `_leftBar` finds Outlook's dark (often hatched) bar left of the text and
    `_barEnd` follows it by brightness, drifting with the tilt; the bar's top is the start.
    Without a bar, a box the same colour half an hour above its text is too pale to measure:
    the next meeting or half an hour, marked to check.
  - Android reads the upright copy (work_screen.jpg) with ML Kit, so the words' places and the
    colours come from the same picture.
  - "Copy what was read" on the check screen copies the words and their boxes as JSON.
  - Tested on the owner's photo through a desktop OCR (not committed: it has colleagues' names);
    tests in test/work_meetings_test.dart.

### 113: squashed Kanban card text, steps linked to work meetings, steps in Day plan search (version 1.12.20)

The owner's screenshot (unfolded Fold, Kanban board, On pace shading) showed a big task card's
"5 of 9 steps" squeezed to one letter a line beside the "Behind by 2 steps" chip, which then
sat on top of it.

- Kanban task card, On pace: the count and the pace chip are now in a `Wrap`, so on a narrow
  card or with a large text size the chip drops under the count instead of squeezing it.
- Step cards, On pace: the chip sits beside the bar when the card is 170 points or wider, under
  it otherwise. `PaceChip` text is one line ("…" if it must).
- `LabelledBar` (Two bars, step bars): the label and the figure never wrap and are capped to a
  share of the width, so the row can't run past the card.
- Work meetings: "Link to a task or step…" picks a task or a step (search finds steps); picking
  a task that has open steps asks whether to link the whole task or one of its steps.
  `store.linkMeeting(t, m, step:)` plans the step into the meeting, and it moves with the
  meeting like a task does. The meeting's "Unlink" names the step.
- Day plan: a block linked to a work meeting has "Unlink from the work meeting" in its ⋮ menu
  (takes the planned time off; the meeting stays and can be linked again).
- Day plan "One I have" (tap a time) and "Plan a time for" now search steps as well as tasks
  (`pickPlanItem`, `matchingSteps`): matching open steps are listed under the tasks, each with
  its task, and plan just that step.
- Tests: test/card_pace_test.dart (big text on a Fold-sized board, every shading),
  test/work_meetings_test.dart (step linked, moves, unlinked), test/day_plan_edit_test.dart.

## 114. Smart helpers (next-level batch)

Picked by the owner on 2026-11-19 from the "next level" ideas: Plan my day, What should I do now
(button and widget), estimate vs actual, weekly review screen, AI step breakdown (Claude or a
local Ollama), morning brief, project templates and smarter repeats, wrap up the day, saved smart
lists, a security tidy-up, critical path and Gantt timing, and a simple card view. Every one has
its own switch under Settings → Smart helpers (`AppData.helpers`, `Helper` names; a missing
name means its default). Built as updates A to G; mock-ups in the project files
(task-app/next-level/).

### 114 A: security tidy-up, Smart helpers settings, simple view (version 1.13.0)

- Simple view (`lib/widgets/simple_cards.dart`): a top bar button on the task list swaps the
  list for big plain cards (name, due date or "Overdue · was due …", category, steps done) with
  the open steps as smaller cards under each task. No drag, tick, swipe or add box; tapping does
  nothing. Follows the list's sort, grouping, filters, tags and focus mode. Two columns from
  640 points wide (open Fold, iPad). On or off per device (`simpleView` in
  device_settings.json); adding from a widget or a share leaves it.
- Settings → Smart helpers at the top, with the Simple view switch (hides the button).
- Review item A-067: Dropbox and Google refresh tokens and the Google client secret are kept
  in the system secure store (`lib/secrets.dart`, flutter_secure_storage: Android Keystore,
  Keychain, Windows Credential Manager). On first start they are moved out of
  device_settings.json; where the secure store can't be used they stay in the file as before.
  The Dropbox device settings backup no longer carries the Google client secret. Android
  `allowBackup` is off (Keystore keys can't be restored, and Dropbox is the backup).
- Review item A-068: the build workflow has `permissions: contents: read`, actions pinned to
  commit hashes, and checkout without kept credentials.
- Review item A-069: packages brought up to date within their version ranges
  (`flutter pub upgrade`).
- Review item A-066 (the signing key copy in the project files) is left as it is for now, at
  the owner's request.
- Test fix: test/day_plan_3_test.dart used Monday 16 November 2026, which has now passed (its
  planned times became missed and moved to the tray); it now uses a Monday a week ahead.
- Tests: test/smart_helpers_a_test.dart.

### 114 B: estimate vs actual, morning brief, wrap up (version 1.13.1)

- Estimates (`lib/estimates.dart`): a task's estimate is its "How long" or a length in hours
  under Takes (`estimateOf`). On ticking off, the recorded time (focus timer minutes or ticked
  Day plan blocks, whichever is more) is saved as `Task.actual`, and the done record keeps
  `est` and `act`. With the Learn from my estimates helper on, a sheet asks how long it really
  took (`askActualTime`, through `AppStore.actualAsks` so any tick in the app can ask): every
  time by default, as the owner wants as much data as possible; Settings can make it "only if
  nothing was timed" or "never". Ticks from notifications and widgets never ask.
- Statistics: "How good are your estimates?" (last 60 days): the overall ratio, by category,
  the three biggest misses and "Allow for it when planning". `estimateFactor` is what Plan my
  day and What now (update C) will use: the category's ratio from 5 tasks, else the overall
  one from 10, kept between 0.5 and 3.
- Morning brief and wrap up (`lib/daily_helpers.dart`, `Reminders.dailyHelpers`): one
  notification each a day for the next week, worked out when the reminders are set (again on
  every change and each day). Default 7:30 and 17:30 on weekdays; with a focus mode schedule
  and "Follow my focus mode schedule" (on by default) only on days with a scheduled mode, the
  wrap up when the day's last scheduled mode ends if that is later. Options in
  `AppData.helperPrefs` (`HelperPrefs` extension).
- Wrap up screen (`WrapUpPage`, from its notification or the ⋮ menu): today's done count and
  focus time, each task due by today or planned today and unticked, with Tomorrow, Pick day,
  Worked on it (ticks today as worked and carries it to tomorrow), Done and Drop (all undoable),
  and tomorrow's meetings, plans and due tasks with a button to its Day plan.
  `AppStore.rollTask` moves the due date (keeping the time) and that day's planned times.
- Tests: test/smart_helpers_b_test.dart.

### 114 C: Plan my day and What should I do now (version 1.13.2)

- Ranking (`lib/auto_plan.dart`, `rankPicks`): overdue, due today, due within a week, the Do
  box, starred, In progress, then age. Habits, snoozed, locked and delegated-and-waiting tasks
  are left out. A task with steps is offered as its next open step that isn't waiting on
  another (`nextStep`). Lengths are the plan length times `estimateFactor`, snapped.
- Plan my day (`planDay`, the ✨ button on the Day plan): fills the day's free stretches (from
  now on when it is today, without lunch) best first, each in the first stretch it fits, up to
  85% of the free time by default. Already planned tasks and steps are skipped. The result is
  shown with a teal border and Keep / Try again / Cancel; Try again shakes the order among
  picks of similar weight. Options in `PlanPrefs` (time left free, lunch start and length).
- What now (`whatNow`, `showWhatNow`): what is planned now comes first; otherwise picks that
  fit before the next block, work meeting or phone event get a lift, quick wins when time is
  short, and a matching saved place (from a fresh location fix, `AppStore.placeHere`) a large
  lift while a different place counts against. The focus mode hides what it hides.
- Do now widget (Android, `DoNowWidget.kt`): the top picks from `widgetJson` `doNow`, with
  Focus, Open and Next (cycles the picks per widget). Deep link taskblocks://now opens the
  sheet. iPad widget not built yet.
- Tests: test/smart_helpers_c_test.dart.

### 114 D: critical path and Gantt timing (version 1.13.3)

- Engine (`lib/critical_path.dart`): `criticalPath` over tasks (`taskItems`) or one task's steps
  (`stepItems`): a forward pass from where the bars are (or, with `from`, as early as the links
  allow), a backward pass from the finish or a due date (`anchor`), spare working days per item
  and the tightest chain marked critical. Weekends follow the task's setting; task waits (lag)
  count.
- Timing (`Task.timing`, `TaskStep.timing`, json `timing`): asap, alap, fixed, finishBy.
  `applyStepTimings` / `applyTaskTimings` run with the existing push (`keepStepOrder`,
  `ganttChanged`, `moveOnGantt`, `resizeOnGantt`). Null keeps the old rule (own dates, pushed
  later only), so existing tasks don't move. New tasks and steps get the Settings default
  (as soon as possible). A start set by hand (drag, the task page, the step dialog, ±1 day)
  turns as soon / as late as possible into fixed, so it stays put.
- Gantt page: the Critical path button (critical bars in red-orange, spare time hatched after
  each bar, a summary card with the finish against the due date); tapping a bar opens
  `showTimingSheet` (the four timings, −1/+1 day, shorter/longer, open). With the helper off,
  tapping a bar opens the task as before.
- `PlanBackPage`: latest (or earliest) start of every open step from a finish date, with
  "Start no later than", and `AppStore.setStepDates` to set them all.
- Not built: best/likely/worst ranges and finish-date odds (optional, offered for later).
- Tests: test/smart_helpers_d_test.dart; gantt_test and step_links_test turn the helper off
  where they test the old push-later-only rule.

### 114 E: weekly review screen (version 1.13.4)

- Piles (`lib/weekly_review.dart`): `lastWeek` (done, added, focus minutes, a few done titles),
  `slipped` (open, due before today), `ageing` (no due date, ageing colour 2/3 of the way to
  red or more, not snoozed), `stalled` (open steps, no step ticked for 14 days, task older than
  that), `nextWeek` (from Monday when reviewing Friday to Sunday, else tomorrow; per day what
  is due and its estimates, work meetings, free time from the Day plan layout; empty weekend
  days left out). Habits are left out.
- `WeeklyReviewPage`: one pile per page with a progress bar, empty piles skipped, each task
  greyed with what happened once handled (undo in a snackbar). Actions: next working day, next
  week (Monday), pick date (`AppStore.rollTask` keeps the time and moves that day's planned
  times), delegate (Delegate box + waiting on), keep (marks it worked on today, so the colour
  resets), drop, done; stalled tasks open. The last page sums up the review and, with Plan my
  day on, opens next Monday's Day plan and runs it (`DayPlanPage.autoPlan`).
- The weekly review notification opens the screen when the Weekly review screen helper is on
  (otherwise the list on the coming week, as before). Also in the ⋮ menu.
- Tests: test/smart_helpers_e_test.dart.

### 114 F: project templates and smarter repeats (version 1.13.5)

- Templates (`ChecklistTemplate.items`, `TemplateStep`: days, minutes, offset in days from the
  task's date, after = earlier steps by place; plus category, tags and `dateLabel`). `steps`
  (titles) is still written, so older versions read a plain checklist. `stepSpecs` falls back
  to plain titles if the two lists ever disagree; `updateTemplate` keeps timing by title.
- `AppStore.newFromTemplate` (due at 17:00 on the date, category, tags, dated and linked steps,
  on the Gantt chart; timed steps are fixed to their date), `applyTemplate` on a task with a
  due date does the same, `templateFromTask` saves lengths, links and offsets from the due
  date. `TemplatePage` edits it; `newFromTemplate` (sheet) asks for the name and date.
- Starter templates (`lib/templates.dart`): demand forecast, safety stock and reorder points,
  late supplier delivery prediction, quick analysis request; each step after the one before.
- Repeats (`Repeat`): `nth` + `nthWeekday` (1 to 4 or -1 = last), `lastWorkday`,
  `skipWeekends` (only the returned date moves; the schedule steps from the rule), `until`,
  `left` (times after this one; the next copy gets one less; `Task.nextRepeat` returns null
  at the end and no copy is made). Skip counts one off. The calendar and statistics stop
  projecting at the end. Public holidays are not known to the app, so only weekends move.
- Tests: test/smart_helpers_f_test.dart.

### 114 G: AI step breakdown with Claude or Ollama (version 1.13.6)

- `lib/ai_breakdown.dart`: `breakDown(data, task, claudeKey:)` asks for 3 to 10 steps
  (`title`, `minutes`, `after` = earlier places) using structured output (JSON schema) and
  `stepsFrom` turns the ticked ones into steps with `takesMinutes`/`takesDays` and links.
  - Claude: raw HTTP to `/v1/messages` (no official Dart SDK), the key from `Secrets.claudeKey`
    (secure storage, never in backups), low effort, a 2 minute time-out, the server-side
    fallback beta so a safety-check stop answers with another Claude model; `refusal` is
    still checked. Errors are mapped to plain words (no key, bad key, out of credit, busy).
  - Ollama: `POST <address>/api/chat` with `format` = the same schema, `stream: false`.
    Plain http on the home network is allowed: Android `network_security_config.xml`, iOS
    and macOS `NSAllowsLocalNetworking` + the local network usage text.
- Sent: the task's title, notes, category, due date and current step names, plus the optional
  "About me" line. Nothing else.
- `lib/widgets/ai_sheet.dart`: the sheet (spinner, error, tick boxes, Add N steps, Try again).
  `AppStore.addAiSteps` sets the default timing, puts them in the first board stage when the
  task's steps are on the board, and keeps the step order.
- Settings, Smart helpers: "AI step breakdown" (off by default), Claude or Ollama, the key,
  the Ollama address and model, About me.
- Tests: test/smart_helpers_g_test.dart (mock HTTP client).

### 114 (11): saved smart lists (version 1.13.7)

- `lib/smart_lists.dart`: `SmartList` (name, emoji, categories incl. '' = none, tags, matrix
  box, starred, `due` = `SmartDue`, `maxMinutes` by `planLength`, behind by `taskPace`, waiting
  true/false/either, place name, `opens` list/board/matrix), kept in
  `helperPrefs['smartLists']` so they sync. `passesSmartList`, `describeSmartList`,
  `starterSmartLists`.
- `AppStore.smartListId` (this device), `activeSmartList` (null when the helper is off or the
  list is gone), `setSmartList`, `saveSmartList`, `deleteSmartList`, `moveSmartList`,
  `addStarterSmartLists`.
- Home: a ☰ drawer (`lib/widgets/smart_list_drawer.dart`): All tasks, My lists with counts
  (tap, long-press to change, drag to reorder), New list, starters, and the views.
  `SmartListChip` above the list, board and matrix (✕ clears); "Save as list" chip when a date
  chip or tags are picked (`smartListFromChips`). Board and matrix follow the list too.
- `lib/screens/smart_list_page.dart`: make or change a list, with a live count and preview.
- Settings, Smart helpers: "My lists". Not built: a list widget and a focus mode opening on a
  list (from the mock-up).
- The "Tasks ▾" title now shortens instead of overflowing when the ☰ button takes room.
- Tests: test/smart_lists_test.dart.

### 115: week and month widgets with two clocks (version 1.13.8)

Picked from the 4x2 mock-ups (A, B, G, H, I, J; /mnt/project-files/task-app/widget-4x2/).

- `lib/week_widgets.dart`: `WeekWidgetPrefs` (clocksOn, clockHome, clockZone default
  Asia/Shanghai, clockCity default Jingzhou, weekShown next7/monday, weekNoWeekend) in
  `helperPrefs` so they sync; `weekWidgetData` (days, items: tasks, dated steps and work
  meetings, overdue on today; busy minutes per day; workday) shared as `week` in widget_data.
  The second clock shows only the time, as asked.
- Settings: "Week widgets and clocks" (`_weekWidgetSettings`, city picker `clockCities`).
- Android (`WeekWidgets.kt`): WeekMonthWidget (A), BusyMonthWidget (G), WeekBoardWidget (B),
  BusyBoardWidget (H), WeekLoadWidget (I), WeekDayWidget (J); clocks are TextClocks with the
  second set to the zone; month arrows, board week/month toggle and day pick via
  `WeekWidgetReceiver`; phone calendar events added and counted as busy; per-widget focus mode
  via `Snapshot.forWidget` and the config screen. Picker previews in drawable-nodpi.
- iPad (`WidgetKinds.swift`): the same six kinds (`WeekIntent` with a Focus mode choice,
  `WeekProvider` redrawing each minute for the clocks, `WeekOpAction` for the arrows, toggle and
  day pick, per widget kind), iPad calendar events via `Events.between`.
- Tests: test/week_widgets_test.dart.

### 115 fix: week widgets couldn't load on Android (version 1.13.9)

- The clock strip (`widget_clock_strip.xml`) used a plain `View` as a spacer, which home screen
  widgets can't draw, so all six showed "Can't load widget". It is now a `FrameLayout`.

### 116: December review fixes (version 1.13.10)

The third whole-app review (22 December 2026, at 1.13.9) found 22 bugs; all are fixed here.
The enhancements from the same review are not part of it.

Gantt chart and timing (`lib/gantt.dart`, `lib/critical_path.dart`, `lib/store.dart`)

1. Re-timing never moves a due date by itself, never plans before today and leaves a started bar
   alone (`_startOn`). A step pushed past its due date still takes it along, unless Gantt push is
   off (item 85). The two tests that failed from December on no longer depend on the date.
2. Linked steps shorter than a day share it up to the working day's length (`stepEarliestStart`,
   `stepLatestEnd`, `criticalPath(dayMinutes:)`); templates use `fitStepsBack`.
3. Plan back saves its dates as "as late as possible", so the next change keeps them.
4. Ticking (or unticking) a task or step re-times what comes after it (`_timingsAfterTick`).

Repeats (`Repeat`, `Task.nextRepeat` in `lib/models.dart`)

5. `Repeat.next` returns the date and the rule with `planned` (the day before it moved off a
   weekend) and `monthDay` (31 while it is due on 28 February). A due date changed by hand starts
   afresh.
6. The next copy keeps its steps' start, length, links and timing. `skip` moves them too and stops
   at the last round (`canSkip`).

Sync (`mergeData`)

7. `helpers` and `helperPrefs` merge key by key with `helperTimes`; smart lists merge one by one
   (`SmartList.at`, deletions in `deleted`).
8. The real time of the same tick: the answer given last wins (`DoneRecord.actAt`).

Plan my day, What should I do now (`lib/auto_plan.dart`, `lib/screens/day_plan_page.dart`)

9. Tasks waiting on someone and tasks or steps in the Blocked column are not suggested.
10. `planDay(tooLong:)` lists what no free stretch can hold; the Day plan says so.
11. `whatNow` in a meeting looks at the time after it (`NowAdvice.busyWith`, `busyUntil`).
12. Plan my day waits for the calendar events; suggestions not kept go when the page closes.
13. `estimateFactors` goes through the finished tasks once instead of once per task.

Widgets

14. The week widgets work out their days when they draw, from `shown` and `noWeekend`; the app
    shares three weeks of items.
15. Do now (Android) works out free time, meetings and what fits itself, from `min` and `score`, and
    leaves out what was ticked or is hidden. Next remembers the pick instead of a number.
16. Widgets show only the calendars chosen in Settings (`widget_calendars`), or all when none of
    them is on this device.

Other

17. AI steps: links stay right when a step without a title is left out; an answer cut off by its
    length says so.
18. Days are counted by calendar day, not by 24 hours, in dates, repeats, plans and widgets.

- Tests: test/review_dec_gantt_test.dart, test/review_dec_other_test.dart. Kotlin and Swift are
  compiled by GitHub Actions only.

### 117: ticking a repeating task off early (version 1.13.11)

Asked for: a monthly task ticked off weeks early jumped a whole month, but a weekly task ticked
the day before should still move on to next week.

- A tick more than half a round before the due date (`Repeat.isEarly`: fixed schedules of two
  days or more) belongs to the round before. Settings, List, "Ticking a repeating task off early"
  (`AppData.earlyTick`) says what happens then: Keep the date (default; the next one is due on the
  same day), Count from the tick (a round after the day it was done, `Repeat.fromTick`) or Always
  move on (as before).
- Ticked in the last half of the round it always moves on. Repeats counted from when done, and
  Skip, are unchanged. The tick still counts towards "after N times".
- The list's snackbar says "Done early … is still next due …" when the date stays.
- Tests: test/early_tick_test.dart.

### 118: public holidays (version 1.14.0)

Idea A from the December review.

- `lib/holidays.dart`: `nzHolidays(year, region)` by rule (Easter, days moved off a weekend, the
  Matariki dates set by law to 2052, each region's anniversary day) and `cnHolidays(year)`: the
  State Council's dates for 2026 and 2027 (`_cnAnnounced`; add each new year when it is announced,
  in November), then the usual days marked "expected" up to 2040. Weekends worked to make up for a
  Chinese holiday are not kept. Checked against date.nager.at and the Python `holidays` package.
- Settings, Public holidays: off, only show or days off per country (`HolidayPrefs`:
  `nzHolidayUse` default days off, `cnHolidayUse` default off, `nzRegion` default Auckland), synced
  with the other options in `helperPrefs`.
- `Holidays` holds the choice in force (`AppStore.data` and the setters put it there), as
  `Repeat` and the Gantt arithmetic don't have the settings.
- Days off: `isDayOff` in gantt.dart wherever weekends don't count; `Repeat` with skip weekends or
  the last working day. A weekly repeat moved off a holiday remembers its day (`planned`).
- Tests: test/holidays_test.dart; test/flutter_test_config.dart turns New Zealand's days off for
  the other tests, as many of them plan from today's date.

### 119: a deadline next to the planned finish (version 1.14.1)

Idea B from the December review.

- `Task.deadline` ('deadline' in the file), only ever set by hand. With one, `dueAt` is the planned
  finish; without one `dueAt` is both, as before (and still never moved, item 116).
- `Task.finalDue` (deadline, else due) is what a task is held to: lateness on the chart, slack,
  as late as possible, pace, on time in the statistics, repeats. `Task.dueBy` (whichever comes
  first) is what makes it urgent: filters, colours, suggestions, focus modes, widgets.
- gantt.dart: `movePlanTo` moves bar and planned finish in both directions, `finishWithBar` keeps
  the planned finish at the bar's end, `deadlineTrouble` says what is wrong. A planned finish
  picked by hand moves the bar there and fixes it (`AppStore._barToDue`).
- Repeats and Skip step on from the deadline; the planned finish keeps its distance, and a plan
  that ended late starts on time in the next round.
- Gantt chart: a flag on the deadline, "Set deadlines" for all tasks shown
  (`AppStore.deadlinesFromDue`). Reminder ids: task base + 9 and + 10.
- Tests: test/deadline_test.dart.

### 120: Plan my day splits long tasks and plans several steps (version 1.14.2)

Idea C from the December review. Planning a whole week at once is not built.

- `planDay`: a pick longer than any free stretch of the day is spread over several, each block at
  least `planMinBlock` (30 min) and no last bit shorter than that. One that needs more than the
  whole day and isn't due by then gets half of the time first, and at the end what is left over.
  `unfinished` says how much of what waits for another day.
- `leftToPlan`: the length less the parts planned from that day on and the time worked (ticked
  blocks or focus minutes, whichever is more). Something planned whole, by hand or not, is not
  suggested for another day as well.
- `TimeSlot.part` (in `extra`, so older versions keep it): more to do after this block. Ticking it,
  or a step's block with later ones, gives `SlotTick.worked` and leaves the task or step open.
- Steps: after a step is placed the next open one of its task joins the ranking (12 points lower
  each time), later that day and only when what it comes after is done or planned.
- Settings: `planSplit`, `planMinBlock`, `planManySteps` in `helperPrefs`.
- Tests: test/plan_split_test.dart.

### 121: export for analysis (version 1.14.3)

Idea D from the December review.

- ⋮ menu, "Export for analysis": `buildMlCsv` (`lib/ml_export.dart`), one row per task; the columns
  are described in docs/ML_EXPORT.md. Finished tasks gone from the archive come from `data.done`.
- `Task.focusLog` ('focusLog'): each unbroken stretch on the focus timer with its start, minutes and
  mode, written by `AppStore._creditFocus` from this version on.
- Names can be left out; notes, places, people and emails never go in.
- Tests: test/ml_export_test.dart.

### 122: a fuller Statistics view in the right-hand panel (version 1.14.4)

On the Windows app the panel's Statistics view was two short lists in a lot of empty space.

- `PanelStats` (`lib/screens/side_panel.dart`): headline tiles (6, 3 or 2 to a row, equal heights),
  then cards in two columns from 700 px wide, one column below that.
- New `PanelStat` cards: addedDone (now a 14-day added vs done chart), donePerWeek, openTrend,
  dueSoon, timing, oldest (taps open the task). By category has done/open bars.
- `PanelStat.version` / `panelStatsV`: saved picks from before get `PanelStat.addedInV2` once.
- Chart widgets in stats_page.dart made public (StatBars, PairChart, ChartKey, StatTile, describeSpan).
- Tests: test/panel_test.dart.

### 123: key tasks on Window Dock, one copy only on Windows (version 1.14.5)

The owner uses Window Dock, a separate Windows program that keeps windows at the side of the
screen, and wanted it to show a short list of key tasks with links back into Task Blocks.

- `lib/window_dock.dart`: `dockTasks` picks the list (late, longest overdue first; due today by
  time; starred by due date then own order; filled to 5 from `rankPicks`; never habits, snoozed,
  locked, waiting, Blocked column or hidden by the focus mode unless it breaks through), or a smart
  list. `WindowDock` writes `%LOCALAPPDATA%\WindowDock\feeds\taskblocks.json` (temp file, then
  rename) under a second after a change, at a snooze's end and once a minute, only when the dock's
  folder exists; switching it off deletes the file. The file's form is in docs/WINDOW_DOCK.md.
- `taskblocks://done?id=…` is new: `AppStore.tickFromOutside` ticks as the app does, without
  asking how long it took. `open` and a bare start bring the window to the front.
- `windows/runner/single_instance.cpp`: a named mutex (a different name in debug builds) keeps one
  copy; a second start sends its arguments to the first window with `WM_COPYDATA`, calls
  `AllowSetForegroundWindow` and ends. When the first is just closing, the second waits for it and
  starts as usual. The first passes them to Dart on the
  `app.taskblocks/windows` channel (kept until Dart says it is ready). A `done` start with nothing
  running opens minimised.
- Every 5 minutes while the switch is on, `AppStore.pollDropbox` asks Dropbox only for tasks.json's
  `rev` and syncs when it differs from the last one read or written (`DropboxClient.lastRev`).
- Settings, Window Dock (Windows only): the switch (on), Key tasks or a smart list, 3 to 10 (7).
  Device-only: `dockOn`, `dockList`, `dockMax` in device_settings.json.
- Tests: test/window_dock_test.dart.

### 124: a desktop home screen (version 1.15.0)

The first set from the Windows mock-ups. Everything here is for computers only (`isComputer`,
`lib/desktop.dart`); phones and tablets keep their layout however wide they are.

- `HomePageState._desk` (`lib/screens/home_page.dart`): `DeskSidebar` from a window of 900 px, then
  the task list, the open task and `SidePanel` when the rest is at least 1000 px wide, two of them
  below that. The widths (`deskListShare`, `deskPanelShare`), the hidden sidebar and the last view
  are kept per device.
- Views are pages of a nested `Navigator` (`_inner`), so they open beside the sidebar;
  `_ViewObserver` tells the sidebar which one is on top.
- `CommandBox` (`lib/widgets/command_box.dart`), Ctrl K: tasks first (`findTasks`: names before steps
  before notes), then things to do and places to go. Ctrl Enter always adds what was typed.
- `TaskActions` (`lib/task_actions.dart`) changes one or several tasks and gives a `Deed` with its
  undo; the keys, the right-click menu (`lib/widgets/task_menu.dart`) and the bar for several tasks
  all use it. Ctrl Z undoes the last one.
- `TaskMenuHost` wraps the whole window with one menu; `TaskMenuArea` marks what can be right-clicked.
  MenuAnchor has its own arrow and Esc keys, hence the second `Focus` inside it.
- On a computer notes at the bottom are 560 px wide and close by themselves, also with an Undo.
- Window place: `windows/runner/window_place.cpp`, in the registry (`HKCU\Software\TaskBlocks`).
  Saved after moving or resizing, on closing and when Windows shuts down. If the title bar would
  be off every screen the window is put in the middle; the first time it is 1440 x 860 or 90% of
  the screen.
- Tests: test/desktop_test.dart; the Windows job runs tool/window_place_check.ps1 on the built exe.

### 125: views for Window Dock (version 1.15.1)

When the owner points at an app's button on Window Dock, a card opens beside it. An app can offer
views made for that card in the `views` part of its feed file. Six were proposed with a mock-up;
the owner picked three.

- `lib/dock_views.dart`: `dockViews` is the one list, each view a function that gives its rows.
  `DockRow` and `DockView.toJson` keep to the dock's limits; a view that has nothing to show, or
  goes wrong, still gives a row, so the owner's choice on the dock doesn't jump.
- `nowAndNext`: from `layoutDay` (Day plan and work meetings, without phone events, which Windows
  doesn't get) and `focusNow`. `leftToday`: open tasks due by tonight (`dueBy`) or with an open time
  today; the time left runs to the end of working hours, after that to the end of the Day plan's
  day, less meetings and driving. `projectsOnTrack`: tasks with steps by `taskPace`.
- `WindowDock` writes every 20 seconds (was a minute). `WindowDock.close`, from
  `onExitRequested`, takes the views out and keeps the list; it also saves a change made just before
  closing. The app closes after 2 seconds at most, whatever happens.
- Settings, Window Dock: a switch for each view, all on (`dockViewsOff` in device_settings.json).
  The list and the views are separate: the file goes only when everything is off.
- Tests: test/dock_views_test.dart; tool/window_dock_check.ps1 checks the views on the built exe.

### 126: update the Windows app from Settings (version 1.15.2)

The owner asked for the Windows app to update easily. Built to the "updates from inside an app"
spec, after a mock-up of the box (OK'd 2026-12-26).

- **Releases:** the `release` job in `.github/workflows/build.yml` runs after `android` (the tests)
  and `windows` on every push to main. It takes the installer the Windows job built and publishes it
  as GitHub release `v<version>` (version from pubspec.yaml, so a merge that doesn't change it
  publishes nothing), with the pull request's title as the notes.
- **Installer:** `windows/installer/task_blocks.iss` (Inno Setup, built in the Windows job):
  current user only, `%LOCALAPPDATA%\Programs\Task Blocks`; the tasks in `%APPDATA%` are never
  touched. `/UPDATE` waits up to 60 seconds for the running copy to close (the single-instance mutex,
  then the exe free for writing) and installs nothing if it doesn't; `/RELAUNCH` opens the app again.
  Never change its AppId.
- **App:** `lib/updates.dart` (`Updater`, Windows only, `store.updater`). Looks 20 seconds after
  start and every 6 hours (half an hour after a failure; quiet when offline). Asks only
  `GET /repos/Nichevo/task-app/releases?per_page=50` and the installer; skips drafts, prereleases,
  odd tags and installers without a SHA-256 or from elsewhere. Install: asks again, downloads to
  `updates/*.part` while hashing, refuses a wrong SHA-256 (deleted), `store.saveForUpdate` (save,
  device settings, backup `tasks-<day>-before-<version>.json`; stops if it fails), starts the
  installer, closes the usual way. Its own file is `updates.json`; the `updates` folder is emptied
  on every start.
- **Screen:** `lib/widgets/update_box.dart`: the "This version" box at the top of Settings and the
  "New version" button above Settings in the sidebar. "What's new" still shows after an update.
- The repository is public, so no key is needed.
- **Tests:** test/updates_test.dart; `tool/update_check.ps1` on the Windows runner installs the app,
  offers the same installer as 9.9.9 from a stand-in on 127.0.0.1 (`TASKBLOCKS_UPDATE_URL`, only
  `http://127.0.0.1:<port>`; `TASKBLOCKS_UPDATE_TEST=install` stands in for the click) and checks
  that the app saves, closes, the installer runs, and the app opens again with the same tasks.
- The first version with this (1.15.2) has to be installed by hand, once on each PC. Without a code
  signing certificate, Windows SmartScreen may warn about the installer the first time.

#### Item 126 fix (version 1.18.1): an update that closed the app and installed nothing

On the owner's PC "Update and restart" closed the app, but the old version stayed and didn't open
again, and the box said nothing afterwards. Windows had refused the installer before with "An
Application Control policy has blocked this file" (error 4551, most likely Smart App Control, which
has no exception for one app). An Inno Setup installer is two programs: the one started, and a
`.tmp` one it unpacks and runs; the second can still be blocked when the first is allowed.

- The app passes `/LOG=<updates>\install.log` and `/OLDEXE=<its exe>`, and closes only once the
  log has started (the real installer runs). If the installer ends first, or no log comes within
  20 seconds, it is stopped and the box says Windows blocked it; nothing closes. Error 4551 when
  starting it gets the same words.
- Before closing it writes `updates/pending.json`. On the next start, if this isn't that version, the
  box says the update didn't go through and why (from the log), then the folder is emptied.
- The installer opens the old exe again when it ends without installing (`DeinitializeSetup`).
- The installer also removes the "Task Blocks" value under HKCU `...\CurrentVersion\Run` on
  uninstall (for reminders, 1.19.0), and its "Task Blocks is open" message mentions Quit by the clock.

#### Item 126 fix 2 (version 1.19.1): an update that left an app that wouldn't open

The update from 1.18.1 to 1.19.0 on the owner's PC: the old app crashed in flutter_windows.dll while
closing the usual way (`exitApplication`), and Windows kept the crashed process for its error report,
with its DLLs loaded, after the one-copy lock was gone. The installer's wait only looked at the lock
and at an exe in the default folder (not the one being updated), so it went ahead, stopped on a
locked DLL ("Access is denied", silent mode cancels), and rolled back. `[InstallDelete]` had removed
`{app}\data` before copying and the rollback didn't restore it, so the app quit at once.

- The app now ends its own process (`Process.killPid`) after saving and closing Window Dock's list
  and the PC reminders, instead of closing the usual way.
- The installer waits until the exe and every DLL in the folder it installs into (`/DIR`, else the
  earlier install's, else the default) can be opened for writing, up to 60 seconds.
- No `[InstallDelete]` any more. `tool/update_check.ps1` checks `data\flutter_assets` after an update.

#### Item 126 fix 3 (version 1.20.1): nothing of an update in Temp or with the tasks

App Control (Device Guard) on the owner's PC blocks programs in the Temp folder, where an Inno Setup
installer unpacks its helper, and in user folders; the app's own folder (D:\TaskBlocks-windows)
is allowed, and the owner wants everything kept there.

- The `updates` folder (download, `install.log`, `pending.json`, `tmp`) is now next to
  task_blocks.exe; only if that can't be written to is it with the data, as before. One left with
  the data by an older version is still read for a failed update and then removed.
- The installer starts with `TMP` and `TEMP` set to `updates\tmp`.
- Hand installs: each release also has `Install-TaskBlocks.cmd` (`windows/installer/`): beside
  the -setup.exe it runs it with `TMP`/`TEMP` in a `tmp` folder there (arguments are passed on);
  and `TaskBlocks_<version>_x64.zip` to unpack by hand. The Windows job tries the script.

### 127: more than one month on the computer calendar, with light lines (version 1.15.3)

The owner found the Windows calendar showed one small month in a big window and was hard to read.
Three mock-ups were shown; they picked A (months stacked, task names in the days).

- **Wide screens (700+ wide), month view:** `_months` in `lib/screens/calendar_page.dart` stacks
  months from the current one, sharing the height. The month count is a device setting
  (`AppStore.calendarMonths`: 1-3, or 0 = Fit window, as many as give each week row 58 px, at most
  3), chosen in the app bar (buttons from 1000 wide, a menu below that). The mouse wheel moves a month
  at a time; if the months don't fit they scroll instead. Tapping a day no longer moves the months.
- **Days:** when a day is 84+ wide it shows the task names (age colour bar, faded repeats, steps and
  ⚑ deadlines) as many as fit, then "+N more"; narrower days keep the dots. Names can be dragged to
  another day and right-clicked for the task menu.
- **Lines:** all month and week grids (phone too) have light lines between the days instead of
  rounded boxes; weekends and days of the next/last month are lightly shaded; today has an outline.
- Tests: `test/calendar_months_test.dart`.

### 128: a Table view on a computer (version 1.16.0)

The second set of Windows screens, picked by the owner from the mock-ups in this order: the table,
a full Statistics page, a week planner, reminders on Windows. This is the first.

- **Rows and columns:** `lib/task_table.dart` has the columns (`TableCol`), groups, sorting, the
  text of each cell and `TableLook`, which is how the table looks on this device (columns, widths,
  order, group, folded groups, filter), saved with the device settings. Open tasks only: habits,
  snoozed tasks and the ones the focus mode hides stay out, as in the list. Empty cells sort last
  both ways.
- **Changing cells:** `lib/screens/table_page.dart`. The first click on a name, a length or who it
  waits on puts the ring there, the next one types; the other cells open a list at once. Every
  change goes through `TaskActions`, so it has a note with Undo and Ctrl Z. The lists are the ones
  of the right-click menu (`dueLines`, `categoryLines` and so on in `lib/widgets/task_menu.dart`).
- **Keys:** arrows, Home, End, Page Up and Down move the ring; Enter or F2 changes the cell; Del
  empties it, but deletes the task on its name or when rows are ticked; Shift with the arrows,
  Ctrl A and the boxes tick rows; the letters of the list (D, S, W, P, F, Space) work too. Ctrl N,
  F and C are the table's own while it is open.
- **Filters** are a smart list inside the look, so "Save as a list" keeps the same rules. The tag
  filter and smart list in use elsewhere count here too. A length filter counts a task without a
  length as the Day plan does.
- **Plan** for several rows opens the Day plan with suggested times for only those (`planDay` with
  `only`); nothing is kept until Keep.
- **Excel:** `lib/xlsx.dart` writes the file itself (one sheet, bold frozen heading, filter
  buttons, dates as dates, lengths in minutes), so there is no new package.
- Tests: `test/table_test.dart`. The file was opened with openpyxl and LibreOffice, not with Excel.

### 129: the full Statistics page in columns (version 1.17.0)

The second of the Windows screens the owner picked. From 900 wide (a computer, or a tablet on its
side) the page is `StatsBoard` in `lib/screens/stats_board.dart`; under that it is the one column it
was.

- **Cards** (`StatCard`) sit in 2, 3 (from 1080) or 4 columns (from 1750), each row as high as its
  highest card. A card with nothing to show yet stays out. "Choose cards" keeps the ones taken out in
  `AppStore.statsHidden`, a device setting. Tables show six rows until "Show all".
- **One category:** `Stats` takes a `category` and then every number is only about its tasks. Skipped
  repeats don't store a category, so they go by their series. By category and Focus modes are left
  out while one is picked.
- **Periods** are whole days with today as the last one, so the tiles and the charts count the same
  tasks. New: `bestStreak`, `doneBefore`, `mostOverdue`, `oldest`.
- **Habits** no longer count in `added`, `addedVsDone` and `openTrend` (also on a phone and in the side
  panel), as the number of open tasks leaves them out too.
- **Colours** (`_Ink`) were checked for colour blindness and contrast, light and dark; red and amber
  are only for late.
- `lib/widgets/head_button.dart` has the buttons at the top of this page and the table.
- Tests: `test/stats_board_test.dart`.

### 130: the week planner (version 1.18.0)

The third of the Windows screens the owner picked, on a computer only (`DeskView.week`, after Day
plan; it goes with the Day plan tool of a focus mode). The page is `lib/screens/week_plan_page.dart`,
what goes where is plain logic in `lib/week_plan.dart`, and each day is laid out by the Day plan's
own `layoutDay`, so both show the same.

- **To plan** (`weekTray`): every open task without a time from today on, or with only part of it
  planned; the ones whose time went by come first, then by due date. What the Day plan leaves out
  (hidden categories, the focus mode) stays out here too. Dropping a missed one moves its old time.
- **Dropping** (`weekDrop`): something over two hours that doesn't fit is split when Settings allow
  it: the part that fits before the next thing or the end of working hours goes there (`TimeSlot.part`),
  and the rest stays in the list. Anything shorter goes whole and says what it runs into. Days that
  are over take nothing.
- **Moving and stretching** are `PlanActions` (`lib/widgets/plan_actions.dart`), taken out of the Day
  plan page so both ask the same questions ("When a bar moves"). `pushAfter` and `insideBand` now work
  across days.
- **Plan my week** runs `planDay` for each day from today on, one after the other, so nothing is
  planned twice. Days off only with "Days off too" (`planDaysOff`, synced). Suggestions go when the
  view is left without Keep.
- **Clear the plan** takes the times still to come (`clearableIn`): not what is ticked, over or linked
  to a work meeting.
- **Two fixes for Plan my day:** a task with a time of its own on another day is not planned again
  through its steps, and tasks it plans are marked as changed, or the older copy on another device
  could win the sync and the times were lost.
- The hours are Settings' day, at least 52 pixels each, and fill the window when there is room. Time
  outside working hours and days off are shaded as on the Calendar.
- Windows has only the synced work meetings, not the phone's calendar.
- **Menus that stayed open** (reported by the owner on 1.16.0): the right-click menu and the menus of
  the table did not close on a click outside. `TaskMenuHost` had its `MenuAnchor` around the whole
  page, and Flutter counts a click on what is in the anchor as one in the menu. The anchor is now an
  empty box beside the page. The click still does its work, as in other Windows programs, except that
  the button of the open menu only closes it. Menus and sheets that a page opens itself also close on
  a click in the sidebar, which they do not cover.
- Tests: `test/week_plan_test.dart`; the menus in `test/desktop_test.dart` and `test/table_test.dart`.

### 131: reminders on Windows, and running by the clock (version 1.19.0)

The fourth of the Windows screens the owner picked. Until now a PC showed no reminders at all.

- **What and when** comes from the same `Reminders.plan` and `dailyHelpers` as on the phone.
  `PcReminders` (`lib/pc_reminders.dart`, `store.pc`) waits for the next one with a timer of 30 seconds
  at most (a longer one would stand still while the PC sleeps) and works everything out again as it
  comes up. Nothing is left with Windows to show later: an app that isn't from the Store can't take
  that back again.
- **Just before showing** it looks at Dropbox (`pollDropbox`, ten seconds at most) and leaves out what
  was ticked, moved or snoozed. "Quiet when the phone is reminding me" waits five minutes first.
- **Held back** (focus round, focus mode): `plan(hold: false)`, and each reminder is asked about when
  its time comes (`_holds`). What is held shows once nothing holds it any more, if it still counts.
- **Several:** the last one per task or step; more than three at once are one notification. After
  the PC slept, what came up meanwhile shows then, the morning brief up to four hours late. When the
  app starts after the brief's time it shows once (`briefDay`).
- **Buttons:** Done ticks the task, the step, the planned time (`tickSlot`) or the habit's day. In 1
  hour snoozes a due task as on the phone, moves a planned time to an hour from now, and keeps the
  rest on this PC (`PcAgain`). A button does nothing once the task is ticked or has another date, so
  an old notification can't tick the next one of a repeating task.
- **Notifications** are Windows' own, through flutter_local_notifications. A click reaches the app only
  while it runs, so they are cleared when it starts and closes. The icon is `assets/notification.png`.
- **By the clock** (`windows/runner/background.cpp`, `lib/pc_window.dart`): WM_CLOSE hides the window
  while `KeepRunning` (registry, on by default) is on and the icon could be added. Quit in its menu,
  an update and Windows shutting down still end the app. "Start with Windows" is an entry under
  `CurrentVersion\Run` with `--hidden`.
- **Settings:** two cards under the update box (`lib/widgets/pc_settings.dart`), kept on this PC.
  "Tell me about new versions" from the mock-up is the box's own checkbox.
- Tests: `test/pc_reminders_test.dart`; `tool/background_check.ps1` on the Windows runner starts the
  real exe hidden, closes and reopens it, waits for a reminder and quits from the icon's menu.

### 132: drag with the mouse without holding (version 1.19.2)

Most drags came from the phone, where a finger has to hold first because it also scrolls and swipes.
With a mouse that felt stuck.

- `lib/widgets/mouse_drag.dart`: `HoldDraggable` and `HoldDragStart` take the place of Flutter's
  `LongPressDraggable` and `ReorderableDelayedDragStartListener`. A mouse starts the drag after
  5 pixels; any other pointer holds as before. `MouseDrag` adds the same to what follows the pointer
  itself: Day plan blocks and Gantt bars. It goes by the pointer, not by the platform, so a mouse on a
  tablet works too, and so does a touch screen on a PC.
- `SlipDraggable` is for what could be dragged at once already (board, week planner, month cells). A
  click there was lost when the mouse moved more than one pixel; now up to 5.
- **Swiping a task** in the list to tick it off or delete it is off on a computer: it would win from a
  sideways drag to the Day plan.
- The card that is dragged hangs close to the pointer on a computer, where a row can be much wider.
- Tests: `test/mouse_drag_test.dart`.

### 133: work summary to send or paste (version 1.20.0)

A tenth view in the sidebar, on computers only (Ctrl 1 to 9 were taken; Ctrl K finds it).

- `lib/work_summary.dart` has the rules, `lib/screens/summary_page.dart` the page and
  `lib/summary_export.dart` the text, HTML and Word forms. What is chosen (`SummaryLook`) is kept on the
  device.
- **Finished** comes from the record of what was ticked off, so it survives the archive clean-up. A
  repeating task is one line with how many times.
- **In progress** needs a sign of it: the board's In progress column, or a step, day, planned time or
  focus time in the period. Having some steps done once is not enough.
- **Late or at risk:** past its date, in the board's Blocked column, or Behind (the same verdict as on
  the cards). Such a task isn't in the other two lists.
- **Next week** runs from today to the end of next week. When something in it is still this week, the
  heading says Coming up. For last week it is This week, for a month Next month.
- **Time spent:** per day the focus timer or the ticked planned times, whichever is more. A task
  finished in the period counts the real time filled in, less what was spent before the period. Planned
  is its planned times in the period, or else the estimate of what was finished.
- **Categories** are all in until some are chosen. After that a new category stays out until it is
  ticked, because this gets sent to other people.
- **Wording by hand** is kept per period and line, for the last six periods, so this week's words are
  still there on Monday as last week's.
- **Copy** on Windows puts "HTML Format" and plain text on the clipboard (`windows/runner/clipboard.cpp`),
  because Flutter's own clipboard only takes plain text. Elsewhere it is plain text.
- **New email** is a `mailto:` address. Above 1,900 characters Windows and Outlook cut it off, so then the
  summary is copied and only the subject is filled in.
- The zip part of `lib/xlsx.dart` moved to `lib/office_file.dart`, shared with the Word file.
- Tests: `test/work_summary_test.dart`.
