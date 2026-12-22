import AppIntents
import Charts
import SwiftUI
import WidgetKit

// Item 79: the iPad (and iPhone) home screen widgets. Eleven kinds cover the 17 Android widgets;
// similar ones are one kind with a "Show" choice in Edit Widget. Item 90 adds the Calendar widget
// and Lock Screen widgets (At a glance, Quick add).

// MARK: - Timeline

struct SnapEntry<I>: TimelineEntry {
  let date: Date
  let snap: Snapshot
  let config: I
}

/** Reads the shared data once and plans hourly redraws, so block colours keep ageing. */
struct SnapProvider<I: WidgetConfigurationIntent>: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> SnapEntry<I> {
    SnapEntry(date: Date(), snap: Snapshot(), config: I())
  }

  /** Item 108: the shared data with the widget's own focus mode choice, if it has one. */
  func load(_ configuration: I) -> Snapshot {
    let snap = Snapshot.load()
    guard let c = configuration as? ModeChoosing else { return snap }
    return snap.pinned(c.focusMode?.id)
  }

  func snapshot(for configuration: I, in context: Context) async -> SnapEntry<I> {
    SnapEntry(date: Date(), snap: load(configuration), config: configuration)
  }

  func timeline(for configuration: I, in context: Context) async -> Timeline<SnapEntry<I>> {
    let snap = load(configuration)
    let now = Date()
    let times = W.redrawTimes(snap, now: now, hours: 6)
    let entries = times.map { SnapEntry(date: $0, snap: snap.at($0), config: configuration) }
    return Timeline(entries: entries, policy: .atEnd)
  }
}

struct PlainEntry: TimelineEntry {
  let date: Date
  let snap: Snapshot
}

struct PlainProvider: TimelineProvider {
  /** Also redraw every hour (the Calendar widget's list and colours), not only at midnight. */
  var hourly = false

  func placeholder(in context: Context) -> PlainEntry { PlainEntry(date: Date(), snap: Snapshot()) }

  func getSnapshot(in context: Context, completion: @escaping (PlainEntry) -> Void) {
    completion(PlainEntry(date: Date(), snap: Snapshot.load()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<PlainEntry>) -> Void) {
    // Redraw just after midnight, so the month and today move on.
    let snap = Snapshot.load()
    let cal = Calendar.current
    let now = Date()
    let next = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now.addingTimeInterval(3600)
    if hourly {
      let entries = W.redrawTimes(snap, now: now, hours: 6).map { PlainEntry(date: $0, snap: snap.at($0)) }
      completion(Timeline(entries: entries, policy: .atEnd))
      return
    }
    // Also when a snooze ends before midnight, so that task shows again then.
    let times = [now] + snap.snoozeEnds(from: now, to: next)
    completion(Timeline(entries: times.map { PlainEntry(date: $0, snap: snap.at($0)) },
                        policy: .after(next.addingTimeInterval(60))))
  }
}

// MARK: - Shared pieces

extension View {
  func widgetCard() -> some View {
    self.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .containerBackground(.background, for: .widget)
  }
}

/** How many rows fit in each size. */
func rowCount(_ f: WidgetFamily) -> Int {
  switch f {
  case .systemSmall: return 3
  case .systemMedium: return 3
  case .systemLarge: return 8
  case .systemExtraLarge: return 8
  default: return 3
  }
}

struct Header: View {
  let title: String
  var detail: String = ""
  var url: URL? = nil
  var add: URL? = nil

  var body: some View {
    HStack(spacing: 6) {
      Group {
        if let url { Link(destination: url) { titleText } } else { titleText }
      }
      Spacer(minLength: 0)
      if let add {
        Link(destination: add) {
          Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(.tint)
        }
      }
    }
  }

  private var titleText: some View {
    HStack(spacing: 4) {
      Text(title).font(.headline).lineLimit(1)
      if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
    }
  }
}

/** A task as a coloured block, as in the app's list. */
struct Block: View {
  let snap: Snapshot
  let task: WTask
  let now: Date
  var compact = false
  /** The Calendar widget's narrow list: "16:00", "Fri", "11 Nov" (item 83). */
  var short = false

  var body: some View {
    Link(destination: W.open(task.id)) {
      HStack(spacing: 6) {
        Text((task.star ? "★ " : "") + task.title).font(compact ? .caption : .subheadline).lineLimit(1)
        Spacer(minLength: 4)
        if let due = task.due {
          Text(short ? W.shortDue(due, now: now) : W.dueLabel(due, now: now)).font(.caption2)
            .foregroundStyle(due < now ? Color.red : Color.black.opacity(0.6))
        }
      }
      .foregroundStyle(Color.black.opacity(0.85))
      .padding(.horizontal, 8)
      .padding(.vertical, compact ? 3 : 5)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(W.colour(snap, task, now: now), in: RoundedRectangle(cornerRadius: 6))
    }
  }
}

/** A block with a tick button before it, and on big widgets a snooze button after it. */
struct TaskRow: View {
  let snap: Snapshot
  let task: WTask
  let now: Date
  var compact = false
  var snooze = false
  var short = false

  var body: some View {
    HStack(spacing: 6) {
      if task.locked {
        Image(systemName: "lock").font(.caption).foregroundStyle(.secondary).frame(width: 20)
      } else {
        Button(intent: TickTaskAction(id: task.id)) {
          Image(systemName: "circle").font(.body).foregroundStyle(.secondary).frame(width: 20)
        }
        .buttonStyle(.plain)
      }
      Block(snap: snap, task: task, now: now, compact: compact, short: short)
      if snooze {
        Button(intent: SnoozeTaskAction(id: task.id)) {
          Image(systemName: "moon.zzz").font(.caption).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
      }
    }
  }
}

struct EmptyNote: View {
  let text: String
  var body: some View {
    Text(text).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
  }
}

let openAppFirst = "Open Task Blocks once so it can share your tasks."

/** "Work" or the base title with the category: "Kanban board · Work". */
func titled(_ base: String, _ snap: Snapshot, _ cat: String?) -> String {
  guard let cat else { return base }
  return "\(base) · \(snap.categoryName(cat) ?? "category")"
}

// MARK: - 1. Task list (Android: Task list, Today)

func listTasks(_ snap: Snapshot, show: ListShow, cat: String?, now: Date) -> [WTask] {
  let endOfToday = Calendar.current.startOfDay(for: now).addingTimeInterval(W.day)
  var out = snap.tasks.filter { t in
    if let cat, t.cat != cat { return false }
    switch show {
    case .all: return true
    case .soon: return t.due == nil || t.due! <= now.addingTimeInterval(30 * W.day)
    case .starred: return t.star
    case .overdue: return t.due.map { $0 < now } ?? false
    case .today: return t.due.map { $0 < endOfToday } ?? false
    }
  }
  if show == .today { out.sort { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) } }
  return out
}

struct TaskListView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<TaskListIntent>

  var body: some View {
    let snap = entry.snap
    let cat = entry.config.category?.id
    let show = entry.config.show
    let tasks = listTasks(snap, show: show, cat: cat, now: entry.date)
    let label: String = {
      switch show {
      case .all: return snap.categoryName(cat) ?? "Tasks"
      case .soon: return titled("Due soon", snap, cat)
      case .starred: return titled("Starred", snap, cat)
      case .overdue: return titled("Overdue", snap, cat)
      case .today: return titled("Today", snap, cat)
      }
    }()
    VStack(alignment: .leading, spacing: 4) {
      Header(title: label, detail: "\(tasks.count)", url: W.link("home"), add: W.link("add", ["cat": cat]))
      if !snap.hasData {
        EmptyNote(text: openAppFirst)
      } else if tasks.isEmpty {
        EmptyNote(text: "Nothing to do here")
      } else {
        ForEach(tasks.prefix(rowCount(family)), id: \.id) { t in
          TaskRow(
            snap: snap, task: t, now: entry.date, compact: family == .systemMedium,
            snooze: family == .systemLarge || family == .systemExtraLarge)
        }
        if tasks.count > rowCount(family) {
          Text("\(tasks.count - rowCount(family)) more").font(.caption2).foregroundStyle(.secondary)
        }
      }
    }
    .widgetCard()
  }
}

struct TaskListWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "TaskList", intent: TaskListIntent.self, provider: SnapProvider<TaskListIntent>()) {
      TaskListView(entry: $0)
    }
    .configurationDisplayName("Task list")
    .description("Coloured tasks, all or due soon, starred, overdue or today, for one category or all.")
    .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
  }
}

// MARK: - 2. Summary (Android: Compact, Stats)

struct SummaryView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<SummaryIntent>

  var body: some View {
    let snap = entry.snap
    let now = entry.date
    if entry.config.mode == .stats {
      VStack(alignment: .leading, spacing: 6) {
        Text("This week").font(.headline)
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text("\(snap.doneThisWeek)").font(.system(size: 36, weight: .bold))
          Text("done").foregroundStyle(.secondary)
        }
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text("\(snap.streak)").font(.title2.bold())
          Text("day streak").foregroundStyle(.secondary)
        }
      }
      .widgetCard()
      .widgetURL(W.link("stats"))
    } else {
      let cat = entry.config.category?.id
      let tasks = snap.tasks.filter { cat == nil || $0.cat == cat }
      let overdue = tasks.filter { ($0.due.map { $0 < now }) ?? false }.count
      let next = tasks.filter { $0.due != nil && !$0.locked }.sorted { $0.due! < $1.due! }.prefix(3)
      VStack(alignment: .leading, spacing: 4) {
        Text(snap.categoryName(cat) ?? "Tasks").font(.caption).foregroundStyle(.secondary)
        Text("\(tasks.count) open" + (overdue > 0 ? " · \(overdue) overdue" : "")).font(.headline)
        if !snap.hasData {
          EmptyNote(text: openAppFirst)
        } else if next.isEmpty {
          EmptyNote(text: "Nothing with a due date")
        }
        ForEach(Array(next), id: \.id) { t in
          Text(W.dueLabel(t.due!, now: now) + "  " + t.title).font(.caption).lineLimit(1)
            .foregroundStyle(t.due! < now ? Color.red : Color.primary)
        }
      }
      .widgetCard()
      .widgetURL(W.link("home"))
    }
  }
}

struct SummaryWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "Summary", intent: SummaryIntent.self, provider: SnapProvider<SummaryIntent>()) {
      SummaryView(entry: $0)
    }
    .configurationDisplayName("Summary")
    .description("Open and overdue counts with the next 3 due, or done this week and your streak.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

// MARK: - 3. Focus (Android: Focus, Now doing)

func topTask(_ tasks: [WTask]) -> WTask? {
  let open = tasks.filter { !$0.locked }
  return open.first { $0.star } ?? open.filter { $0.due != nil }.min { $0.due! < $1.due! } ?? open.first
}

func watchedStage(_ snap: Snapshot, _ id: String?) -> WStage? {
  snap.stage(id) ?? snap.stage("doing") ?? (snap.stages.isEmpty ? nil : snap.stages[snap.stages.count / 2])
}

struct FocusView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<FocusIntent>

  var body: some View {
    let snap = entry.snap
    let now = entry.date
    if entry.config.mode == .now {
      nowDoing(snap, now)
    } else {
      let cat = entry.config.category?.id
      if let t = topTask(snap.tasks.filter { cat == nil || $0.cat == cat }) {
        VStack(alignment: .leading, spacing: 6) {
          Text((t.star ? "★ " : "") + t.title).font(family == .systemSmall ? .headline : .title3.bold())
            .lineLimit(family == .systemSmall ? 4 : 3)
          if let due = t.due {
            Text(due < now ? "Overdue · " + W.dueLabel(due, now: now) : "Due " + W.dueLabel(due, now: now))
              .font(.caption)
          }
          Spacer(minLength: 0)
          if !t.locked {
            Button(intent: TickTaskAction(id: t.id)) {
              Label("Done", systemImage: "checkmark").font(.caption.bold())
            }
            .buttonStyle(.bordered)
            .tint(.black)
          }
        }
        .foregroundStyle(Color.black.opacity(0.85))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(W.colour(snap, t, now: now), for: .widget)
        .widgetURL(W.open(t.id))
      } else {
        Text(snap.hasData ? "All done" : openAppFirst).font(.headline).foregroundStyle(.secondary)
          .widgetCard().widgetURL(W.link("home"))
      }
    }
  }

  @ViewBuilder
  private func nowDoing(_ snap: Snapshot, _ now: Date) -> some View {
    let stage = watchedStage(snap, entry.config.stage?.id)
    let t = stage.flatMap { s in snap.boardTasks(s.id, cat: nil).min { ($0.since ?? .distantFuture) < ($1.since ?? .distantFuture) } }
    if let t {
      let open = t.steps.filter { !$0.done }
      let shown = family == .systemSmall ? 0 : family == .systemMedium ? 2 : 6
      VStack(alignment: .leading, spacing: 4) {
        Text(W.join(snap.stage(t.stage)?.name ?? "", t.since == nil ? "" : "for " + W.spell(t.since, now: now)))
          .font(.caption).foregroundStyle(.secondary)
        Text((t.star ? "★ " : "") + t.title).font(.headline).lineLimit(2)
        Text(W.join(snap.categoryName(t.cat) ?? "", W.dueText(t.due, now: now))).font(.caption2)
          .foregroundStyle(.secondary)
        ForEach(open.prefix(shown), id: \.id) { s in
          Button(intent: TickStepAction(task: t.id, step: s.id)) {
            Label(s.title, systemImage: "square").font(.caption).lineLimit(1)
          }
          .buttonStyle(.plain)
        }
        if open.count > shown && shown > 0 {
          Text("\(open.count - shown) more steps").font(.caption2).foregroundStyle(.secondary)
        } else if !t.steps.isEmpty && open.isEmpty {
          Text("All \(t.steps.count) steps ticked").font(.caption2).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        HStack(spacing: 6) {
          if let next = snap.nextStage(t.stage), family != .systemSmall {
            Button(intent: MoveAction(task: t.id, stage: next.id)) {
              Text("Next: \(next.name)").font(.caption2.bold()).lineLimit(1)
            }
            .buttonStyle(.bordered)
          }
          if !t.locked {
            Button(intent: TickTaskAction(id: t.id)) {
              Label("Done", systemImage: "checkmark").font(.caption2.bold())
            }
            .buttonStyle(.bordered)
          }
        }
      }
      .widgetCard()
      .widgetURL(W.open(t.id))
    } else {
      VStack(alignment: .leading, spacing: 4) {
        Text("Now doing").font(.headline)
        EmptyNote(text: !snap.hasData ? openAppFirst : stage.map { "Nothing in \($0.name)" } ?? "Nothing on the board")
      }
      .widgetCard()
      .widgetURL(W.link("board"))
    }
  }
}

struct FocusWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "Focus", intent: FocusIntent.self, provider: SnapProvider<FocusIntent>()) {
      FocusView(entry: $0)
    }
    .configurationDisplayName("Focus")
    .description("One big block for your top task, or the board task you're doing now with its steps.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

// MARK: - 4. Checklist (Android: Checklist, Board steps)

struct ChecklistView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<ChecklistIntent>

  var body: some View {
    let snap = entry.snap
    if entry.config.mode == .board {
      boardSteps(snap)
    } else {
      let t = snap.task(entry.config.task?.id) ?? snap.tasks.first { !$0.steps.isEmpty }
      VStack(alignment: .leading, spacing: 4) {
        if let t {
          Header(
            title: t.title, detail: t.steps.isEmpty ? "" : "\(t.steps.filter { $0.done }.count)/\(t.steps.count)",
            url: W.open(t.id))
          if t.steps.isEmpty { EmptyNote(text: "No steps") }
          ForEach(t.steps.prefix(rowCount(family) + 1), id: \.id) { s in
            let row = Label {
              Text(s.title).strikethrough(s.done).foregroundStyle(s.done ? Color.secondary : Color.primary)
            } icon: {
              Image(systemName: s.done ? "checkmark.square.fill" : "square")
            }
            .font(.subheadline).lineLimit(1)
            if s.done {
              Link(destination: W.open(t.id)) { row }
            } else {
              Button(intent: TickStepAction(task: t.id, step: s.id)) { row }.buttonStyle(.plain)
            }
          }
        } else {
          Header(title: "Checklist")
          EmptyNote(text: snap.hasData ? "Pick a task: press and hold, Edit Widget." : openAppFirst)
        }
      }
      .widgetCard()
    }
  }

  @ViewBuilder
  private func boardSteps(_ snap: Snapshot) -> some View {
    let cat = entry.config.category?.id
    // Furthest stage first; the last stage (done) is left out.
    let groups: [(WStage, [(WTask, WStep)])] = snap.stages.dropLast().reversed().compactMap { (s: WStage) -> (WStage, [(WTask, WStep)])? in
      let steps = snap.boardSteps(s.id, cat: cat).filter { !$0.1.done }
      return steps.isEmpty ? nil : (s, steps)
    }
    let open = groups.reduce(0) { $0 + $1.1.count }
    VStack(alignment: .leading, spacing: 3) {
      Header(title: titled("Steps on the board", snap, cat), detail: "\(open) open", url: W.link("board"))
      if groups.isEmpty {
        EmptyNote(text: snap.hasData ? "No steps on the board." : openAppFirst)
      }
      ForEach(Array(groups.prefix(4).enumerated()), id: \.offset) { _, g in
        Text(g.0.name).font(.caption.bold()).foregroundStyle(.secondary)
        ForEach(Array(g.1.prefix(family == .systemMedium ? 2 : 4).enumerated()), id: \.offset) { _, p in
          HStack(spacing: 4) {
            Link(destination: W.open(p.0.id)) {
              Text(W.join(p.1.title, p.0.title)).font(.caption).lineLimit(1)
            }
            Spacer(minLength: 2)
            if let next = snap.nextStage(g.0.id) {
              Button(intent: MoveAction(task: p.0.id, step: p.1.id, stage: next.id)) {
                Image(systemName: "arrow.right.circle").font(.caption)
              }
              .buttonStyle(.plain)
            }
          }
        }
      }
    }
    .widgetCard()
  }
}

struct ChecklistWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "Checklist", intent: ChecklistIntent.self, provider: SnapProvider<ChecklistIntent>()) {
      ChecklistView(entry: $0)
    }
    .configurationDisplayName("Checklist")
    .description("The steps of one task, or the steps on the board grouped by stage.")
    .supportedFamilies([.systemMedium, .systemLarge])
  }
}

// MARK: - 5. Mini month

struct MonthView: View {
  let entry: PlainEntry

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Link(destination: W.link("day")) {
        Text(entry.date.formatted(.dateTime.month(.wide).year())).font(.headline)
      }
      MonthGrid(snap: entry.snap, now: entry.date)
      Spacer(minLength: 0)
    }
    .widgetCard()
  }
}

/** This month's days, Monday first, with a dot on days with tasks due. Tap a day to open it. */
struct MonthGrid: View {
  let snap: Snapshot
  let now: Date
  var big = false

  var body: some View {
    let cal: Calendar = {
      var c = Calendar.current
      c.firstWeekday = 2
      return c
    }()
    let month = cal.dateInterval(of: .month, for: now)!
    let lead = (cal.component(.weekday, from: month.start) + 5) % 7
    let days = cal.range(of: .day, in: .month, for: now)?.count ?? 30
    let today = cal.component(.day, from: now)
    let cells: [Int?] = Array(repeating: nil, count: lead) + (1...days).map { Optional($0) }
    let rows = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
    VStack(alignment: .leading, spacing: big ? 6 : 2) {
      HStack(spacing: 0) {
        ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, d in
          Text(d).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
      }
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        HStack(spacing: 0) {
          ForEach(0..<7, id: \.self) { i in
            let d = i < row.count ? row[i] : nil
            dayCell(d, cal: cal, month: month.start, today: today)
          }
        }
      }
    }
  }

  @ViewBuilder
  private func dayCell(_ d: Int?, cal: Calendar, month: Date, today: Int) -> some View {
    if let d, let date = cal.date(byAdding: .day, value: d - 1, to: month) {
      let key = W.key(date)
      let due = snap.dueDays[key]
      Link(destination: W.link("day", ["d": key])) {
        VStack(spacing: 1) {
          Text("\(d)").font((big ? Font.subheadline : Font.caption2).weight(d == today ? .bold : .regular))
            .foregroundStyle(d == today ? W.blue : Color.primary)
          Circle().fill(due == nil ? Color.clear : due!.faded ? Color.secondary.opacity(0.5) : Color.accentColor)
            .frame(width: big ? 5 : 4, height: big ? 5 : 4)
        }
        .frame(maxWidth: .infinity)
      }
    } else {
      Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
    }
  }
}

struct MonthWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Month", provider: PlainProvider()) { MonthView(entry: $0) }
      .configurationDisplayName("Mini month")
      .description("This month with a dot on days with tasks due. Tap a day to open it.")
      .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

// MARK: - 6. Kanban board (Android: Board summary, Stage list)

struct StageTiles: View {
  let snap: Snapshot
  let cat: String?
  var selected: String? = nil

  var body: some View {
    HStack(spacing: 4) {
      ForEach(Array(snap.stages.enumerated()), id: \.element.id) { i, s in
        let n = snap.boardTasks(s.id, cat: cat).count
        let steps = snap.boardSteps(s.id, cat: cat).count
        let over = s.limit.map { n > $0 } ?? false
        Link(destination: W.link("board", ["stage": s.id])) {
          VStack(spacing: 0) {
            Text(steps > 0 ? "\(n)·\(steps)" : "\(n)").font(.title3.bold())
            Text(s.name).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
          }
          .foregroundStyle(over ? W.amber : s.id == selected ? W.blue : Color.black.opacity(0.85))
          .frame(maxWidth: .infinity)
          .padding(.vertical, 4)
          .background(W.tile(s, i), in: RoundedRectangle(cornerRadius: 8))
        }
      }
    }
  }
}

struct BoardView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<BoardIntent>

  var body: some View {
    let snap = entry.snap
    let cat = entry.config.category?.id
    let now = entry.date
    VStack(alignment: .leading, spacing: 6) {
      Header(title: titled("Kanban board", snap, cat), url: W.link("board"))
      if snap.stages.isEmpty {
        EmptyNote(text: snap.hasData ? "No stages" : openAppFirst)
      } else if entry.config.mode == .summary || family == .systemSmall {
        StageTiles(snap: snap, cat: cat)
        let over = snap.stages.filter { s in s.limit.map { snap.boardTasks(s.id, cat: cat).count > $0 } ?? false }
        if !over.isEmpty {
          Text(over.map { "\($0.name) is over its limit of \($0.limit!)" }.joined(separator: "; "))
            .font(.caption2).foregroundStyle(W.amber)
        }
      } else {
        let shown = snap.stage(entry.config.stage?.id) ?? snap.stage("doing") ?? snap.stages[0]
        let cards = snap.boardTasks(shown.id, cat: cat).sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
        StageTiles(snap: snap, cat: cat, selected: shown.id)
        Text("\(shown.name) · \(cards.count)").font(.subheadline.bold())
        if cards.isEmpty { EmptyNote(text: "Nothing here") }
        ForEach(cards.prefix(family == .systemMedium ? 1 : 6), id: \.id) { t in
          HStack(spacing: 4) {
          Link(destination: W.open(t.id)) {
            VStack(alignment: .leading, spacing: 1) {
              Text((t.star ? "★ " : "") + t.title).font(.caption).lineLimit(1)
              let steps = t.steps.isEmpty ? "" : "\(t.steps.filter { $0.done }.count)/\(t.steps.count) steps"
              let here = W.spell(t.since, now: now)
              Text(W.join(W.dueText(t.due, now: now), steps, here.isEmpty ? "" : "\(here) here", t.snoozed ? "snoozed" : ""))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
          }
          Spacer(minLength: 2)
          if let next = snap.nextStage(shown.id) {
            Button(intent: MoveAction(task: t.id, stage: next.id)) {
              Image(systemName: "arrow.right.circle").font(.body)
            }
            .buttonStyle(.plain)
          }
          }
        }
      }
    }
    .widgetCard()
  }
}

struct BoardWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "Board", intent: BoardIntent.self, provider: SnapProvider<BoardIntent>()) {
      BoardView(entry: $0)
    }
    .configurationDisplayName("Kanban board")
    .description("How many tasks are in each stage, or the cards in one stage.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

// MARK: - 7. Matrix

struct MatrixView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<CategoryIntent>

  static let order = ["do", "decide", "delegate", "delete"]
  static let names = ["do": "Do", "decide": "Decide", "delegate": "Delegate", "delete": "Delete"]
  static let tints: [String: Color] = [
    "do": Color(red: 0.99, green: 0.89, blue: 0.86), "decide": Color(red: 0.89, green: 0.93, blue: 0.98),
    "delegate": Color(red: 1.0, green: 0.95, blue: 0.80), "delete": Color(red: 0.93, green: 0.93, blue: 0.95),
  ]

  var body: some View {
    let snap = entry.snap
    let cat = entry.config.category?.id
    let per = family == .systemMedium ? 1 : 4
    VStack(alignment: .leading, spacing: 4) {
      Header(title: titled("Matrix", snap, cat), url: W.link("matrix"))
      Grid(horizontalSpacing: 4, verticalSpacing: 4) {
        ForEach(0..<2, id: \.self) { r in
          GridRow {
            ForEach(0..<2, id: \.self) { c in
              let box = MatrixView.order[r * 2 + c]
              let tasks = snap.tasks.filter { $0.box == box && (cat == nil || $0.cat == cat) }
              Link(destination: W.link("matrix", ["box": box])) {
                VStack(alignment: .leading, spacing: 1) {
                  Text("\(snap.boxes[box] ?? MatrixView.names[box]!) · \(tasks.count)").font(.caption.bold())
                  ForEach(tasks.prefix(per), id: \.id) { t in
                    Text(t.title).font(.caption2).lineLimit(1)
                  }
                  Spacer(minLength: 0)
                }
                .foregroundStyle(Color.black.opacity(0.85))
                .padding(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(MatrixView.tints[box]!, in: RoundedRectangle(cornerRadius: 8))
              }
            }
          }
        }
      }
    }
    .widgetCard()
  }
}

struct MatrixWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "Matrix", intent: CategoryIntent.self, provider: SnapProvider<CategoryIntent>()) {
      MatrixView(entry: $0)
    }
    .configurationDisplayName("Matrix")
    .description("The four boxes and the top tasks in each.")
    .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
  }
}

// MARK: - 8. Worked today

struct WorkedView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<WorkedIntent>

  var body: some View {
    let snap = entry.snap
    let habits = entry.config.mode == .habits
    let cat = entry.config.category?.id
    let list: [WTask] =
      habits
      ? snap.habits.sorted { ($0.locked ? 1 : 0) < ($1.locked ? 1 : 0) }
      : snap.tasks.filter { (cat == nil || $0.cat == cat) && !$0.locked }
    let today = W.key(entry.date)
    let week = W.week(entry.date)
    let n = list.filter { $0.worked.contains(today) }.count
    let of = habits ? list.filter { !$0.locked || $0.worked.contains(today) }.count : list.count
    VStack(alignment: .leading, spacing: 4) {
      Header(
        title: habits ? "Habits today" : titled("Worked today", snap, cat), detail: "\(n) of \(of)",
        url: W.link(habits ? "habits" : "achievements"))
      if list.isEmpty {
        EmptyNote(
          text: !snap.hasData
            ? openAppFirst : habits ? "No habits yet. Turn on \"Habit\" on a task in the app." : "No open tasks here.")
      }
      ForEach(list.prefix(rowCount(family)), id: \.id) { t in
        HStack(spacing: 6) {
          Button(intent: WorkedDayAction(id: t.id, day: today, on: !t.worked.contains(today))) {
            Image(systemName: t.worked.contains(today) ? "checkmark.circle.fill" : "circle")
              .foregroundStyle(t.worked.contains(today) ? Color.green : Color.secondary)
          }
          .buttonStyle(.plain)
          Link(destination: W.open(t.id)) {
          HStack(spacing: 6) {
            Text(t.title).font(.subheadline).lineLimit(1)
            Spacer(minLength: 4)
            Text(week.map { $0 > today ? "·" : t.worked.contains($0) ? "●" : "○" }.joined())
              .font(.caption2.monospaced()).foregroundStyle(.secondary)
            if habits && t.streak > 0 {
              Text("\(t.streak)").font(.caption2.bold()).foregroundStyle(.orange)
            }
          }
          }
        }
      }
    }
    .widgetCard()
  }
}

struct WorkedWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "Worked", intent: WorkedIntent.self, provider: SnapProvider<WorkedIntent>()) {
      WorkedView(entry: $0)
    }
    .configurationDisplayName("Worked today")
    .description("A category's open tasks, or your habits, with the days worked this week.")
    .supportedFamilies([.systemMedium, .systemLarge])
  }
}

// MARK: - 9. Charts (Android: Added vs done, Burn-down)

struct ChartView: View {
  let entry: SnapEntry<ChartIntent>

  var body: some View {
    let snap = entry.snap
    let cat = entry.config.category?.id
    let key = cat ?? ""
    if entry.config.mode == .burnDown, let task = entry.config.task {
      // Item 86: one task's own burn-down; a tap opens the task.
      burnDown(snap.burn["task:" + task.id], title: "Burn-down · \(task.title)",
               empty: "This task needs two or more steps and a date to finish by.")
        .widgetURL(W.open(task.id))
    } else if entry.config.mode == .burnDown {
      burnDown(snap.burn[key], title: titled("Burn-down", snap, cat))
        .widgetURL(W.link("gantt", ["cat": key]))
    } else {
      addedDone(snap.addedDone[key] ?? AddedDone(), title: titled("Added vs done", snap, cat))
        .widgetURL(W.link("stats"))
    }
  }

  private func addedDone(_ a: AddedDone, title: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Header(title: title)
      Chart {
        ForEach(Array(a.added.enumerated()), id: \.offset) { i, v in
          BarMark(x: .value("Day", i), y: .value("Count", v))
            .foregroundStyle(by: .value("Series", "Added"))
            .position(by: .value("Series", "Added"))
        }
        ForEach(Array(a.done.enumerated()), id: \.offset) { i, v in
          BarMark(x: .value("Day", i), y: .value("Count", v))
            .foregroundStyle(by: .value("Series", "Done"))
            .position(by: .value("Series", "Done"))
        }
      }
      .chartForegroundStyleScale(["Added": Color(red: 0.36, green: 0.55, blue: 0.94), "Done": Color(red: 0.26, green: 0.63, blue: 0.28)])
      .chartXAxis(.hidden)
      .chartLegend(.hidden)
      Text("Last 4 weeks: \(a.added.reduce(0, +)) added (blue), \(a.done.reduce(0, +)) done (green), \(a.open.last ?? 0) open now")
        .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
    }
    .widgetCard()
  }

  private func days(_ a: String, _ b: String) -> Int {
    guard let x = W.keyFormat.date(from: a), let y = W.keyFormat.date(from: b) else { return 0 }
    return Int((y.timeIntervalSince(x) / W.day).rounded())
  }

  @ViewBuilder
  private func burnDown(_ b: Burn?, title: String,
                        empty: String = "Nothing with dates on the Gantt chart here yet.") -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Header(title: title)
      if let b {
        let endIdx = days(b.from, b.end)
        let todayIdx = max(b.left.count - 1, 0)
        Chart {
          // The plan: from everything left on the first day to nothing at the end.
          LineMark(x: .value("Day", 0), y: .value("Left", b.total), series: .value("Line", "Plan"))
            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(.secondary)
          LineMark(x: .value("Day", endIdx), y: .value("Left", 0.0), series: .value("Line", "Plan"))
            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(.secondary)
          ForEach(Array(b.left.enumerated()), id: \.offset) { i, v in
            LineMark(x: .value("Day", i), y: .value("Left", v), series: .value("Line", "Actual"))
              .lineStyle(StrokeStyle(lineWidth: 2.5)).foregroundStyle(W.blue)
          }
          if let p = b.projected, let now = b.left.last, now > 0 {
            let pi = days(b.from, p)
            LineMark(x: .value("Day", todayIdx), y: .value("Left", now), series: .value("Line", "Pace"))
              .lineStyle(StrokeStyle(lineWidth: 2, dash: [2, 4])).foregroundStyle(pi > endIdx ? Color.red : Color.teal)
            LineMark(x: .value("Day", min(pi, max(endIdx, 7) * 2)), y: .value("Left", 0.0), series: .value("Line", "Pace"))
              .lineStyle(StrokeStyle(lineWidth: 2, dash: [2, 4])).foregroundStyle(pi > endIdx ? Color.red : Color.teal)
          }
          RuleMark(x: .value("Today", todayIdx)).foregroundStyle(W.blue.opacity(0.4))
        }
        .chartXAxis(.hidden)
        .chartLegend(.hidden)
        Text(b.summary).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
      } else {
        EmptyNote(text: empty)
      }
    }
    .widgetCard()
  }
}

struct ChartWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "Chart", intent: ChartIntent.self, provider: SnapProvider<ChartIntent>()) {
      ChartView(entry: $0)
    }
    .configurationDisplayName("Chart")
    .description("Added vs done for the last 4 weeks, or a burn-down for one category, all, or one task.")
    .supportedFamilies([.systemMedium, .systemLarge])
  }
}

// MARK: - 10. Quick add

struct QuickAddView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<CategoryIntent>

  var body: some View {
    let cat = entry.config.category?.id
    if family == .accessoryCircular {
      // Lock Screen (item 90).
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: "plus").font(.title.bold())
      }
      .containerBackground(for: .widget) {}
      .widgetURL(W.link("add", ["cat": cat]))
    } else {
    VStack(spacing: 6) {
      Image(systemName: "plus.circle.fill").font(.system(size: 44)).foregroundStyle(.tint)
      Text("Add a task").font(.headline)
      if let name = entry.snap.categoryName(cat) {
        Text(name).font(.caption).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .containerBackground(.background, for: .widget)
    .widgetURL(W.link("add", ["cat": cat]))
    }
  }
}

struct QuickAddWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "QuickAdd", intent: CategoryIntent.self, provider: SnapProvider<CategoryIntent>()) {
      QuickAddView(entry: $0)
    }
    .configurationDisplayName("Quick add")
    .description("Opens Task Blocks ready to type a new task. Also fits on the Lock Screen.")
    .supportedFamilies([.systemSmall, .accessoryCircular])
  }
}

// MARK: - 11. Calendar (Android: Calendar, item 83; iPad item 90)

/** A line in the Calendar widget's list: a task, or one of today's calendar events. */
struct CalItem: Identifiable {
  let id: String
  let title: String
  let due: Date
  var task: WTask? = nil
  var allDay = false
}

/** Overdue, the next two weeks and today's events, by date, as on Android. */
func upcoming(_ snap: Snapshot, now: Date) -> [CalItem] {
  let end = Calendar.current.startOfDay(for: now).addingTimeInterval(14 * W.day)
  var out: [CalItem] = snap.tasks.compactMap { t in
    guard let due = t.due, due < end else { return nil }
    return CalItem(id: t.id, title: t.title, due: due, task: t)
  }
  out += Events.today(now).map { CalItem(id: "ev:" + $0.id, title: $0.title, due: $0.start, allDay: $0.allDay) }
  return out.sorted { $0.due < $1.due }
}

struct CalendarView: View {
  @Environment(\.widgetFamily) var family
  let entry: PlainEntry

  var body: some View {
    let snap = entry.snap
    let now = entry.date
    let big = family == .systemExtraLarge
    let items = upcoming(snap, now: now)
    let rows = big ? 12 : 9
    VStack(alignment: .leading, spacing: 6) {
      Header(
        title: now.formatted(.dateTime.month(.wide).year()), url: W.link("day"), add: W.link("add"))
      HStack(alignment: .top, spacing: 12) {
        MonthGrid(snap: snap, now: now, big: big)
          .frame(maxWidth: .infinity)
        VStack(alignment: .leading, spacing: 4) {
          if !snap.hasData {
            EmptyNote(text: openAppFirst)
          } else if items.isEmpty {
            EmptyNote(text: "Nothing in the next two weeks")
          }
          ForEach(items.prefix(rows)) { item in
            if let t = item.task {
              TaskRow(snap: snap, task: t, now: now, compact: true, short: true)
            } else {
              HStack(spacing: 6) {
                Image(systemName: "calendar").font(.caption).foregroundStyle(.secondary).frame(width: 20)
                Text(item.title).font(.caption).lineLimit(1)
                Spacer(minLength: 4)
                Text(item.allDay ? "Today" : W.shortDue(item.due, now: now)).font(.caption2).foregroundStyle(.secondary)
              }
              .padding(.horizontal, 8)
              .padding(.vertical, 3)
              .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
            }
          }
          if items.count > rows {
            Text("\(items.count - rows) more").font(.caption2).foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
      Spacer(minLength: 0)
    }
    .widgetCard()
  }
}

struct CalendarWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Calendar", provider: PlainProvider(hourly: true)) { CalendarView(entry: $0) }
      .configurationDisplayName("Calendar")
      .description("This month, and what's coming up: overdue, the next two weeks and today's events.")
      .supportedFamilies([.systemLarge, .systemExtraLarge])
  }
}

// MARK: - 12. At a glance, for the Lock Screen (iPad item 90)

struct GlanceView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<CategoryIntent>

  var body: some View {
    let snap = entry.snap
    let now = entry.date
    let cat = entry.config.category?.id
    let tasks = snap.tasks.filter { cat == nil || $0.cat == cat }
    let overdue = tasks.filter { ($0.due.map { $0 < now }) ?? false }.count
    let next = tasks.filter { $0.due != nil && !$0.locked }.sorted { $0.due! < $1.due! }
    Group {
      switch family {
      case .accessoryCircular:
        ZStack {
          AccessoryWidgetBackground()
          VStack(spacing: 0) {
            Text("\(overdue > 0 ? overdue : tasks.count)").font(.title2.bold())
            Text(overdue > 0 ? "late" : "open").font(.caption2)
          }
        }
      case .accessoryInline:
        if let t = next.first {
          Text("\(W.shortDue(t.due!, now: now)) \(t.title)")
        } else {
          Text("\(tasks.count) tasks open")
        }
      default:
        VStack(alignment: .leading, spacing: 1) {
          Text("\(tasks.count) open" + (overdue > 0 ? " · \(overdue) overdue" : "")).font(.headline)
          if next.isEmpty {
            Text(snap.hasData ? "Nothing with a due date" : "Open Task Blocks once").font(.caption)
          }
          ForEach(next.prefix(2), id: \.id) { t in
            Text("\(W.shortDue(t.due!, now: now))  \(t.title)").font(.caption).lineLimit(1)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .containerBackground(for: .widget) {}
    .widgetURL(W.link("home"))
  }
}

struct GlanceWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "Glance", intent: CategoryIntent.self, provider: SnapProvider<CategoryIntent>()) {
      GlanceView(entry: $0)
    }
    .configurationDisplayName("At a glance")
    .description("For the Lock Screen: how many tasks are open or overdue, and what's due next.")
    .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

// MARK: - 13. Today's plan (item 101)

struct PlanRow: Identifiable {
  let id: String
  let title: String
  let start: Date
  let end: Date
  var plan: WPlan? = nil
  var task: WTask? = nil
  var free = false
}

/** Today's planned times from the Day plan, with today's timed events, in time order. Tasks and
 * steps ticked on a widget drop out. */
func planRows(_ snap: Snapshot, now: Date) -> [PlanRow] {
  let cal = Calendar.current
  var out: [PlanRow] = snap.plan.compactMap { p in
    guard cal.isDate(p.at, inSameDayAs: now), let t = snap.task(p.id) else { return nil }
    if let st = p.step, t.steps.contains(where: { $0.id == st && $0.done }) { return nil }
    let title = p.task.map { "\(p.title) · \($0)" } ?? p.title
    return PlanRow(id: p.id + "/" + (p.step ?? "") + "/\(p.at.timeIntervalSince1970)", title: title, start: p.at, end: p.end, plan: p, task: t)
  }
  var events = Events.today(now).filter { !$0.allDay }.map { (id: "ev:" + $0.id, title: $0.title, start: $0.start, end: $0.end) }
  // Item 111: work meetings read from a photo of Outlook, shown like calendar events.
  events += snap.work.filter { cal.isDate($0.start, inSameDayAs: now) }
  out += events.map { PlanRow(id: $0.id, title: $0.title, start: $0.start, end: $0.end) }
  // Free time still to come, less calendar events, 15 minutes or more.
  var spans: [(Date, Date)] = snap.planFree.filter { cal.isDate($0.start, inSameDayAs: now) && $0.end > now }
    .map { (max($0.start, now), $0.end) }
  for e in events {
    spans = spans.flatMap { (s, f) -> [(Date, Date)] in
      if e.end <= s || e.start >= f { return [(s, f)] }
      var parts: [(Date, Date)] = []
      if e.start > s { parts.append((s, e.start)) }
      if e.end < f { parts.append((e.end, f)) }
      return parts
    }
  }
  for (s, f) in spans where f.timeIntervalSince(s) >= 15 * 60 {
    let m = Int(f.timeIntervalSince(s) / 60)
    let label = m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)"
    out.append(PlanRow(id: "free:\(s.timeIntervalSince1970)", title: "Free \(label)", start: s, end: f, free: true))
  }
  return out.sorted { $0.start < $1.start }
}

struct DayPlanView: View {
  @Environment(\.widgetFamily) var family
  let entry: PlainEntry

  var body: some View {
    let snap = entry.snap
    let now = entry.date
    let rows = planRows(snap, now: now)
    let fit = family == .systemMedium ? 3 : family == .systemExtraLarge ? 9 : 8
    let hm = Date.FormatStyle(date: .omitted, time: .shortened)
    VStack(alignment: .leading, spacing: 4) {
      Header(title: "Today's plan", url: W.link("dayplan"), add: W.link("add"))
      if !snap.hasData {
        EmptyNote(text: openAppFirst)
      } else if rows.isEmpty {
        EmptyNote(text: "Nothing planned today. Give tasks a time on the Day plan.")
      }
      ForEach(rows.prefix(fit)) { r in
        HStack(spacing: 6) {
          if let p = r.plan, let t = r.task {
            tick(p, t, now: now)
          } else if r.free {
            Color.clear.frame(width: 20, height: 1)
          } else {
            Image(systemName: "calendar").font(.caption).foregroundStyle(.secondary).frame(width: 20)
          }
          Link(destination: r.task.map { W.open($0.id) } ?? W.link("dayplan")) {
            HStack(spacing: 6) {
              Text(r.title).font(.subheadline).lineLimit(1)
              Spacer(minLength: 4)
              Text("\(r.start.formatted(hm))–\(r.end.formatted(hm))").font(.caption2).foregroundStyle(Color.black.opacity(0.6))
            }
            .foregroundStyle(Color.black.opacity(0.85))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
              r.task.map { W.colour(snap, $0, now: now) }
                ?? (r.free ? Color.secondary.opacity(0.08) : Color(red: 0.89, green: 0.93, blue: 0.96)),
              in: RoundedRectangle(cornerRadius: 6))
          }
        }
      }
      if rows.count > fit {
        Text("\(rows.count - fit) more").font(.caption2).foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
    }
    .widgetCard()
  }

  /** Ticks the step, or the task; with more of the task's time planned later, marks it worked
   * on today instead, as the Day plan does. */
  @ViewBuilder
  func tick(_ p: WPlan, _ t: WTask, now: Date) -> some View {
    if let step = p.step {
      Button(intent: TickStepAction(task: t.id, step: step)) {
        Image(systemName: "circle").font(.body).foregroundStyle(.secondary).frame(width: 20)
      }
      .buttonStyle(.plain)
    } else if p.later {
      let today = W.key(now)
      let worked = t.worked.contains(today)
      Button(intent: WorkedDayAction(id: t.id, day: today, on: !worked)) {
        Image(systemName: worked ? "checkmark.circle.fill" : "circle").font(.body).foregroundStyle(.secondary).frame(width: 20)
      }
      .buttonStyle(.plain)
    } else {
      Button(intent: TickTaskAction(id: t.id)) {
        Image(systemName: "circle").font(.body).foregroundStyle(.secondary).frame(width: 20)
      }
      .buttonStyle(.plain)
    }
  }
}

struct DayPlanWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "DayPlan", provider: PlainProvider(hourly: true)) { DayPlanView(entry: $0) }
      .configurationDisplayName("Today's plan")
      .description("The times planned on the Day plan today, with your calendar events and free time.")
      .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
  }
}

// MARK: - Focus mode (item 102)

struct ModeView: View {
  @Environment(\.widgetFamily) var family
  let entry: PlainEntry

  var body: some View {
    let snap = entry.snap
    let now = entry.date
    let m = snap.mode(at: now)
    let name = m?.name ?? "Everything"
    let colour = m?.colour ?? Color(red: 0, green: 0.42, blue: 0.42)
    let hm = Date.FormatStyle(date: .omitted, time: .shortened)
    let until: String? = snap.modeEnds(at: now).map {
      Calendar.current.isDate($0, inSameDayAs: now) ? "to \($0.formatted(hm))" : "till \($0.formatted(.dateTime.weekday(.abbreviated)))"
    }
    let hidden = snap.hiddenCount(at: now)
    let detail = [until, hidden > 0 ? "\(hidden) resting" : nil].compactMap { $0 }.joined(separator: " · ")
    if family == .systemMedium {
      // Item 108: a button for each mode (Everything first) switches straight away.
      VStack(alignment: .leading, spacing: 8) {
        Link(destination: W.link("mode")) {
          HStack(spacing: 10) {
            Circle().fill(colour).frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
              Text(name).font(.headline).lineLimit(1)
              Text(detail.isEmpty ? "Focus mode" : detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
          }
        }
        Spacer(minLength: 0)
        let current = m?.id ?? "all"
        let shown = Array(snap.modes.prefix(6))
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
          ForEach(shown, id: \.id) { md in
            Button(intent: ModePickAction(mode: md.id)) {
              HStack(spacing: 4) {
                Circle().fill(md.colour).frame(width: 8, height: 8)
                Text(md.name).font(.caption.bold()).lineLimit(1)
              }
              .frame(maxWidth: .infinity)
              .padding(.vertical, 6)
              .background(md.id == current ? md.colour.opacity(0.3) : Color.secondary.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
          }
        }
      }
      .widgetCard()
    } else if family == .accessoryRectangular {
      VStack(alignment: .leading) {
        Label(name, systemImage: "scope").font(.headline)
        Text(detail.isEmpty ? "Focus mode" : detail).font(.caption)
      }
      .widgetURL(W.link("mode"))
      .containerBackground(.clear, for: .widget)
    } else {
      VStack(alignment: .leading, spacing: 6) {
        Text("Focus mode").font(.caption).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Circle().fill(colour).frame(width: 26, height: 26)
        Text(name).font(.title3.bold()).lineLimit(2)
        Text(detail.isEmpty ? "Tap to change" : detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
      }
      .widgetURL(W.link("mode"))
      .widgetCard()
    }
  }
}

struct ModeWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Mode", provider: PlainProvider(hourly: true)) { ModeView(entry: $0) }
      .configurationDisplayName("Focus mode")
      .description("The focus mode you are in and when it changes. Tap to pick another; the wider size has a button for each mode.")
      .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
  }
}

// MARK: - Focus timer (item 102, part 4)

private let focusGreen = Color(red: 0.56, green: 0.88, blue: 0.35)
private let focusBlue = Color(red: 0.49, green: 0.78, blue: 0.95)
private let focusSoft = Color(red: 0.62, green: 0.83, blue: 0.80)
private let focusBg = Color(red: 0.06, green: 0.18, blue: 0.18)

func focusMinutes(_ m: Int) -> String {
  m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(String(format: "%02d", m % 60))"
}

struct FocusTimerView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<FocusTimerIntent>

  var body: some View {
    let snap = entry.snap
    let now = entry.date
    let state = snap.focus(at: now)
    let f = snap.focusTimer
    let idle = topTask(snap.tasks)
    let taskId = (f?["task"] as? String) ?? idle?.id
    let title = (f?["title"] as? String) ?? idle?.title ?? "Nothing to focus on"
    let today = (f?["today"] as? NSNumber)?.intValue ?? idle?.focusToday ?? 0
    let colour = state?.onBreak == true ? focusBlue : focusGreen
    let length = state?.length ?? Double(snap.focusLengths[0]) * 60
    let left = state?.left ?? length
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .top, spacing: 12) {
        VStack(spacing: 2) {
          ZStack {
            Circle().stroke(Color(red: 0.13, green: 0.27, blue: 0.27), lineWidth: 9)
            Circle().trim(from: 0, to: max(0, min(1, left / max(length, 1))))
              .stroke(colour, style: StrokeStyle(lineWidth: 9, lineCap: .round))
              .rotationEffect(.degrees(-90))
            if let end = state?.end {
              Text(timerInterval: now...max(end, now), countsDown: true)
                .font(.system(size: family == .systemSmall ? 20 : 24, weight: .light).monospacedDigit())
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .frame(maxWidth: 84)
            } else {
              Text(clock(left)).font(.system(size: family == .systemSmall ? 20 : 24, weight: .light).monospacedDigit())
                .foregroundStyle(.white)
            }
          }
          .frame(width: family == .systemSmall ? 92 : 104, height: family == .systemSmall ? 92 : 104)
          Text(roundText(state, snap)).font(.caption2).foregroundStyle(focusSoft).lineLimit(1)
        }
        if family != .systemSmall {
          VStack(alignment: .leading, spacing: 3) {
            Link(destination: W.link("focus")) {
              VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline).foregroundStyle(.white).lineLimit(2)
                Text(today > 0 ? "focused \(focusMinutes(today)) today" : f == nil ? "Top task · ready when you are" : "focusing")
                  .font(.caption).foregroundStyle(focusSoft)
              }
            }
            if family != .systemMedium, let id = taskId {
              ForEach(steps(f, idle).prefix(4)) { st in
                Button(intent: TickStepAction(task: id, step: st.id)) {
                  Text((st.done ? "☑ " : "☐ ") + st.title + (st.id == (f?["step"] as? String) ? "  ←" : ""))
                    .font(.subheadline).foregroundStyle(st.done ? Color.white.opacity(0.5) : .white).lineLimit(1)
                }
                .buttonStyle(.plain)
                .disabled(st.done)
              }
            }
            Spacer(minLength: 0)
          }
        }
      }
      HStack(spacing: 6) {
        ForEach(buttons(state, f == nil, idle)) { b in
          let label = Text(b.id).font(.caption.bold()).foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color(red: 0.14, green: 0.31, blue: 0.31), in: Capsule())
          // Item 108: the timer buttons work right here; "Pick" opens the app.
          if let op = b.query["op"] ?? nil, op != "pick" {
            Button(intent: FocusOpAction(op: op, task: (b.query["id"] ?? nil) ?? "")) { label }
              .buttonStyle(.plain)
          } else {
            Link(destination: W.link("focus", b.query)) { label }
          }
        }
      }
      if family == .systemLarge || family == .systemExtraLarge {
        Text(footer(snap, taskId)).font(.caption2).foregroundStyle(focusSoft).lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .containerBackground(focusBg, for: .widget)
  }

  func clock(_ t: TimeInterval) -> String {
    let s = Int(t.rounded())
    return String(format: "%02d:%02d", s / 60, s % 60)
  }

  func roundText(_ s: FocusState?, _ snap: Snapshot) -> String {
    guard let s = s else { return "\(snap.focusLengths[0]) min round" }
    if s.ready { return "Ready for round \(s.round)" }
    if s.onBreak { return s.phase == "longBreak" ? "Long break" : "Short break" }
    return s.running ? "Round \(s.round) of \(snap.focusLengths[3])" : "Round \(s.round) · paused"
  }

  struct StepRow: Identifiable {
    let id: String
    let title: String
    let done: Bool
  }

  struct TimerButton: Identifiable {
    let id: String
    let query: [String: String?]
  }

  func steps(_ f: [String: Any]?, _ idle: WTask?) -> [StepRow] {
    let list: [StepRow]
    if let f = f {
      list = ((f["steps"] as? [[String: Any]]) ?? []).map {
        StepRow(id: ($0["id"] as? String) ?? "", title: ($0["title"] as? String) ?? "", done: ($0["done"] as? Bool) ?? false)
      }
    } else {
      list = (idle?.steps ?? []).map { StepRow(id: $0.id, title: $0.title, done: $0.done) }
    }
    let current = f?["step"] as? String
    return list.sorted { a, b in a.done != b.done ? !a.done : (a.id == current) && b.id != current }
  }

  func buttons(_ state: FocusState?, _ idle: Bool, _ top: WTask?) -> [TimerButton] {
    guard !idle, let s = state else {
      if let t = top {
        return [TimerButton(id: "▶ Start", query: ["op": "start", "id": t.id]), TimerButton(id: "Pick another", query: ["op": "pick"])]
      }
      return [TimerButton(id: "Pick a task", query: ["op": "pick"])]
    }
    var out: [TimerButton] = []
    if s.ready {
      out.append(TimerButton(id: "▶ Round \(s.round)", query: ["op": "resume"]))
    } else if s.onBreak {
      out.append(TimerButton(id: "Skip break", query: ["op": "skip"]))
      out.append(TimerButton(id: "+5", query: ["op": "add"]))
    } else if s.running {
      out.append(TimerButton(id: "Pause", query: ["op": "pause"]))
      out.append(TimerButton(id: "+5", query: ["op": "add"]))
    } else {
      out.append(TimerButton(id: "▶ Resume", query: ["op": "resume"]))
      out.append(TimerButton(id: "+5", query: ["op": "add"]))
    }
    out.append(TimerButton(id: "Stop", query: ["op": "stop"]))
    return out
  }

  func footer(_ snap: Snapshot, _ current: String?) -> String {
    let total = snap.everything.reduce(0) { $0 + $1.focusToday }
    let next = snap.tasks.filter { $0.id != current && !$0.locked }.prefix(2).map { $0.title }.joined(separator: ", ")
    return [total > 0 ? "Today \(focusMinutes(total))" : nil, next.isEmpty ? nil : "next: \(next)"]
      .compactMap { $0 }.joined(separator: " · ")
  }
}

struct FocusTimerWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "FocusTimer", intent: FocusTimerIntent.self, provider: SnapProvider<FocusTimerIntent>()) {
      FocusTimerView(entry: $0)
    }
      .configurationDisplayName("Focus timer")
      .description("A pomodoro countdown on one task and its steps. Start, pause, +5 and skip work right on the widget.")
      .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

// MARK: - 16-21. Week and month widgets with two clocks (item 115)

/** Something on a day in the week widgets: a task, a dated step, a work meeting or an iPad event. */
struct WeekItem: Identifiable {
  let day: String
  let id: String
  let step: String?
  let title: String
  let task: String?
  let at: Date?
  let end: Date?
  /** "task", "step", "meet" (work meeting) or "event" (iPad calendar). */
  let kind: String
  let minutes: Int
  let over: Bool
  var isEvent: Bool { kind == "meet" || kind == "event" }
  var key: String { "\(day)/\(id)/\(step ?? "")/\(at?.timeIntervalSince1970 ?? 0)" }
}

/** The week as one widget sees it: what its focus mode hides is left out, iPad events added. */
struct WeekModel {
  var days: [String] = []
  var items: [WeekItem] = []
  var busy: [String: Int] = [:]
  var workday = 480
  var clocksOn = true
  var home = ""
  var zone = "Asia/Shanghai"
  var city = "Jingzhou"

  func on(_ day: String) -> [WeekItem] { items.filter { $0.day == day } }
  func minutes(_ day: String) -> Int { busy[day] ?? 0 }
  func level(_ day: String) -> Int { WeekKit.level(minutes(day), workday) }

  init() {}

  init(_ snap: Snapshot, now: Date) {
    let w = snap.week
    let today = W.key(now)
    days = WeekKit.days(monday: (w["shown"] as? String) == "monday", noWeekend: (w["noWeekend"] as? Bool) ?? false, now: now)
    for o in (w["items"] as? [[String: Any]]) ?? [] {
      let kind = (o["kind"] as? String) ?? ""
      let id = (o["id"] as? String) ?? ""
      let step = o["step"] as? String
      if kind == "task" || kind == "step" {
        guard let t = snap.tasks.first(where: { $0.id == id }) else { continue }
        if let step, t.steps.first(where: { $0.id == step })?.done == true { continue }
      }
      let sent = (o["day"] as? String) ?? today
      var day = sent
      // Overdue things stay on today when the day changes before the app is opened.
      if day < today && (kind == "task" || kind == "step") { day = today }
      if !days.contains(day) && !(day == today && kind != "meet") { continue }
      items.append(
        WeekItem(
          day: day, id: id, step: step, title: (o["title"] as? String) ?? "", task: o["task"] as? String,
          at: WeekKit.date(o["at"]), end: WeekKit.date(o["end"]), kind: kind,
          minutes: (o["min"] as? NSNumber)?.intValue ?? 0, over: ((o["over"] as? Bool) ?? false) || sent < today))
    }
    for (k, v) in (w["busy"] as? [String: Any]) ?? [:] { busy[k] = (v as? NSNumber)?.intValue ?? 0 }
    if let first = days.first.flatMap(WeekKit.parse), let last = days.last.flatMap(WeekKit.parse) {
      for e in Events.between(first, last.addingTimeInterval(W.day)) {
        items.append(
          WeekItem(
            day: W.key(e.start), id: "ev:" + e.id, step: nil, title: e.title, task: nil, at: e.allDay ? nil : e.start,
            end: e.allDay ? nil : e.end, kind: "event", minutes: 0, over: false))
      }
    }
    // iPad events count as busy too (the app only knows tasks and work meetings).
    let monthFrom = WeekKit.monthStart(0, now: now).addingTimeInterval(-7 * W.day)
    for e in Events.between(monthFrom, monthFrom.addingTimeInterval(84 * W.day)) where !e.allDay {
      busy[W.key(e.start), default: 0] += max(0, Int(e.end.timeIntervalSince(e.start) / 60))
    }
    items.sort {
      if $0.day != $1.day { return $0.day < $1.day }
      if $0.over != $1.over { return $0.over }
      return ($0.at ?? .distantFuture) < ($1.at ?? .distantFuture)
    }
    workday = (w["workday"] as? NSNumber)?.intValue ?? 480
    let c = (w["clocks"] as? [String: Any]) ?? [:]
    clocksOn = (c["on"] as? Bool) ?? true
    home = (c["home"] as? String) ?? ""
    if home.isEmpty {
      home = TimeZone.current.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "Here"
    }
    if let z = c["zone"] as? String, !z.isEmpty { zone = z }
    if let n = c["city"] as? String, !n.isEmpty { city = n }
  }
}

enum WeekKit {
  /** Free to full: the same greens as on Android and the mock-ups. */
  static let heat: [Color] = ([0xFFEEF2F2, 0xFFCFE9DC, 0xFF93D3B2, 0xFF4FAE83, 0xFF1F7A55] as [Int64]).map { argb($0) }
  static let event = argb(0xFFE3EBF7)
  static let teal = argb(0xFF006A6A)

  static func level(_ minutes: Int, _ workday: Int) -> Int {
    if minutes <= 0 { return 0 }
    let f = Double(minutes) / Double(max(60, workday))
    return f < 0.25 ? 1 : f < 0.55 ? 2 : f < 0.85 ? 3 : 4
  }

  static func ink(_ level: Int) -> Color { level >= 3 ? .white : Color.black.opacity(0.85) }

  /** Item 116: the days to show at [now], not when the app last shared its data: the next 7 or
      this Monday to Sunday, with or without the weekend (weekDays in lib/week_widgets.dart). */
  static func days(monday: Bool, noWeekend: Bool, now: Date) -> [String] {
    let c = cal
    func weekday(_ d: Date) -> Int { (c.component(.weekday, from: d) + 5) % 7 }
    var first = c.startOfDay(for: now)
    if monday { first = c.date(byAdding: .day, value: -weekday(first), to: first) ?? first }
    return (0..<7).compactMap { c.date(byAdding: .day, value: $0, to: first) }
      .filter { !(noWeekend && weekday($0) >= 5) }
      .map { W.key($0) }
  }

  static func date(_ v: Any?) -> Date? { (v as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }

  static func parse(_ k: String) -> Date? { W.keyFormat.date(from: k) }

  static var cal: Calendar {
    var c = Calendar.current
    c.firstWeekday = 2
    return c
  }

  /** The first of this month moved by [offset] months. */
  static func monthStart(_ offset: Int, now: Date) -> Date {
    let first = cal.dateInterval(of: .month, for: now)?.start ?? now
    return cal.date(byAdding: .month, value: offset, to: first) ?? first
  }

  static func hours(_ minutes: Int) -> String {
    if minutes <= 0 { return "" }
    if minutes < 60 { return "\(minutes)m" }
    let h = Double(minutes) / 60
    return h == h.rounded() ? "\(Int(h)) h" : String(format: "%.1f h", h)
  }

  static func time(_ d: Date, zone: TimeZone? = nil) -> String {
    let f = DateFormatter()
    f.timeStyle = .short
    f.dateStyle = .none
    if let zone { f.timeZone = zone }
    return f.string(from: d).replacingOccurrences(of: ":00 ", with: " ").lowercased()
  }

  /** "Today · Sun 22" or "Mon 23". */
  static func dayLabel(_ k: String, now: Date, long: Bool = false) -> String {
    guard let d = parse(k) else { return k }
    let name = d.formatted(.dateTime.weekday(long ? .wide : .abbreviated).day())
    return k == W.key(now) ? "Today · \(name)" : name
  }

  static func colour(_ snap: Snapshot, _ i: WeekItem, now: Date) -> Color {
    if i.isEvent { return event }
    guard let t = snap.task(i.id) else { return argb(0xFFBFE99A) }
    return W.colour(snap, t, now: now)
  }

  static func subtitle(_ i: WeekItem) -> String {
    if i.over { return "overdue" }
    if let at = i.at { return time(at) }
    if i.kind == "step" { return i.task ?? "step" }
    return ""
  }

  static func monthOffset(_ kind: String) -> Int { Snapshot.defaults?.integer(forKey: "wmoff_" + kind) ?? 0 }

  /** The day picked on a J widget: back to today once the pick is from an earlier day. */
  static func picked(_ kind: String, days: [String], now: Date) -> String {
    let d = Snapshot.defaults
    let today = W.key(now)
    if let k = d?.string(forKey: "wjday_" + kind), days.contains(k), d?.string(forKey: "wjday_at_" + kind) == today { return k }
    return days.first { $0 >= today } ?? days.first ?? today
  }
}

/** Redraws each minute while the clocks show (for the next two hours), else hourly. */
struct WeekProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> SnapEntry<WeekIntent> {
    SnapEntry(date: Date(), snap: Snapshot(), config: WeekIntent())
  }

  func load(_ c: WeekIntent) -> Snapshot { Snapshot.load().pinned(c.focusMode?.id) }

  func snapshot(for configuration: WeekIntent, in context: Context) async -> SnapEntry<WeekIntent> {
    SnapEntry(date: Date(), snap: load(configuration), config: configuration)
  }

  func timeline(for configuration: WeekIntent, in context: Context) async -> Timeline<SnapEntry<WeekIntent>> {
    let snap = load(configuration)
    let now = Date()
    let clocks = ((snap.week["clocks"] as? [String: Any])?["on"] as? Bool) ?? true
    var times = W.redrawTimes(snap, now: now, hours: clocks ? 2 : 6)
    if clocks {
      let minute = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
      times += (1...120).map { minute.addingTimeInterval(Double($0) * 60) }
      times = Array(Set(times)).sorted()
    }
    // Midnight too, so today moves on.
    let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(W.day + 1)
    if !clocks && midnight < now.addingTimeInterval(6 * 3600) { times = (times + [midnight]).sorted() }
    return Timeline(entries: times.map { SnapEntry(date: $0, snap: snap.at($0), config: configuration) }, policy: .atEnd)
  }
}

/** The clock strip: this iPad's time and the second city's, nothing else. */
struct ClockStrip: View {
  let model: WeekModel
  let now: Date

  var body: some View {
    if model.clocksOn {
      HStack(spacing: 6) {
        Text(model.home).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        Text(WeekKit.time(now)).font(.caption.weight(.semibold)).monospacedDigit()
        Spacer(minLength: 4)
        Text(model.city).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        Text(WeekKit.time(now, zone: TimeZone(identifier: model.zone) ?? .current)).font(.caption.weight(.semibold))
          .monospacedDigit()
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 2)
      .background(Color.secondary.opacity(0.12), in: Capsule())
    }
  }
}

/** A month: dots on busy days (A), or shaded by how busy each day is (G, H); the week ringed. */
struct WeekMonthGrid: View {
  let model: WeekModel
  let now: Date
  let offset: Int
  let heat: Bool
  var big = false

  var body: some View {
    let cal = WeekKit.cal
    let first = WeekKit.monthStart(offset, now: now)
    let lead = (cal.component(.weekday, from: first) + 5) % 7
    let start = cal.date(byAdding: .day, value: -lead, to: first) ?? first
    let month = cal.component(.month, from: first)
    let today = W.key(now)
    let rows = (lead + (cal.range(of: .day, in: .month, for: first)?.count ?? 30) + 6) / 7
    VStack(spacing: big ? 3 : 1) {
      HStack(spacing: 0) {
        ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, d in
          Text(d).font(.system(size: big ? 11 : 8)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
      }
      ForEach(0..<rows, id: \.self) { r in
        HStack(spacing: heat ? 1 : 0) {
          ForEach(0..<7, id: \.self) { c in
            let d = cal.date(byAdding: .day, value: r * 7 + c, to: start) ?? start
            cell(d, inMonth: cal.component(.month, from: d) == month, today: today)
          }
        }
      }
    }
  }

  @ViewBuilder
  private func cell(_ d: Date, inMonth: Bool, today: String) -> some View {
    let k = W.key(d)
    let lvl = model.level(k)
    let isToday = k == today
    let inWeek = model.days.contains(k)
    let n = Text("\(Calendar.current.component(.day, from: d))")
      .font(.system(size: big ? 12 : 9, weight: isToday ? .bold : .regular))
    Link(destination: W.link("day", ["d": k])) {
      Group {
        if heat {
          n.foregroundStyle(inMonth ? WeekKit.ink(lvl) : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: big ? 20 : 13)
            .background(inMonth ? WeekKit.heat[lvl] : Color.clear, in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(isToday ? Color.red : .clear, lineWidth: 1.5))
        } else {
          VStack(spacing: 0) {
            n.foregroundStyle(isToday ? Color.white : inMonth ? Color.primary : Color.secondary.opacity(0.6))
              .frame(width: big ? 20 : 14, height: big ? 16 : 11)
              .background(isToday ? WeekKit.teal : Color.clear, in: RoundedRectangle(cornerRadius: 3))
            Circle().fill(lvl > 0 && inMonth ? WeekKit.heat[max(3, lvl)] : Color.clear).frame(width: 3, height: 3)
          }
          .frame(maxWidth: .infinity)
          .background(inWeek && !isToday ? WeekKit.teal.opacity(0.08) : Color.clear)
        }
      }
    }
  }
}

/** A line in a week list: tick box, title, time or "overdue". */
struct WeekRow: View {
  let snap: Snapshot
  let item: WeekItem
  let now: Date

  var body: some View {
    HStack(spacing: 4) {
      if item.isEvent {
        Image(systemName: "calendar").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 14)
      } else if let s = item.step {
        Button(intent: TickStepAction(task: item.id, step: s)) {
          Image(systemName: "square").font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 14)
        }
        .buttonStyle(.plain)
      } else {
        Button(intent: TickTaskAction(id: item.id)) {
          Image(systemName: "circle").font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 14)
        }
        .buttonStyle(.plain)
      }
      Link(destination: item.isEvent ? W.link("day", ["d": item.day]) : W.open(item.id)) {
        HStack(spacing: 4) {
          Text(item.title).font(.system(size: 11)).lineLimit(1)
          Spacer(minLength: 2)
          Text(WeekKit.subtitle(item)).font(.system(size: 9)).lineLimit(1)
            .foregroundStyle(item.over ? Color.red : Color.black.opacity(0.6))
        }
        .foregroundStyle(Color.black.opacity(0.85))
        .padding(.horizontal, 5)
        .padding(.vertical, 1.5)
        .background(WeekKit.colour(snap, item, now: now), in: RoundedRectangle(cornerRadius: 4))
      }
    }
  }
}

/** The week as day headings with their items, up to [rows] lines. */
struct WeekList: View {
  let snap: Snapshot
  let model: WeekModel
  let now: Date
  let rows: Int

  var body: some View {
    let lines: [(String, WeekItem?)] = model.days.flatMap { d -> [(String, WeekItem?)] in
      let on = model.on(d)
      return on.isEmpty ? [] : [(d, nil)] + on.map { (d, $0) }
    }
    VStack(alignment: .leading, spacing: 2) {
      if !snap.hasData {
        EmptyNote(text: openAppFirst)
      } else if lines.isEmpty {
        EmptyNote(text: "Nothing on this week")
      }
      ForEach(Array(lines.prefix(rows).enumerated()), id: \.offset) { _, l in
        if let i = l.1 {
          WeekRow(snap: snap, item: i, now: now)
        } else {
          Text(WeekKit.dayLabel(l.0, now: now)).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.top, 1)
        }
      }
      if lines.count > rows {
        Text("\(lines.count - rows) more").font(.system(size: 9)).foregroundStyle(.secondary)
      }
    }
  }
}

/** A and G: the month on the left, the week's list on the right. */
struct WeekMonthView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<WeekIntent>
  let kind: String
  let heat: Bool

  var body: some View {
    let now = entry.date
    let model = WeekModel(entry.snap, now: now)
    let off = WeekKit.monthOffset(kind)
    let big = family != .systemMedium
    VStack(alignment: .leading, spacing: 4) {
      ClockStrip(model: model, now: now)
      HStack(alignment: .top, spacing: 8) {
        VStack(spacing: 2) {
          HStack(spacing: 4) {
            Button(intent: WeekOpAction(kind: kind, op: "prev")) { Image(systemName: "chevron.left").font(.caption2) }
              .buttonStyle(.plain)
            Button(intent: WeekOpAction(kind: kind, op: "today")) {
              Text(WeekKit.monthStart(off, now: now).formatted(off == 0 ? Date.FormatStyle.dateTime.month(.wide) : Date.FormatStyle.dateTime.month(.abbreviated).year()))
                .font(.caption.weight(.semibold)).lineLimit(1)
            }
            .buttonStyle(.plain)
            Button(intent: WeekOpAction(kind: kind, op: "next")) { Image(systemName: "chevron.right").font(.caption2) }
              .buttonStyle(.plain)
          }
          WeekMonthGrid(model: model, now: now, offset: off, heat: heat, big: big)
        }
        .frame(maxWidth: .infinity)
        VStack(alignment: .leading, spacing: 2) {
          HStack {
            Link(destination: W.link("day")) { Text("This week").font(.caption.weight(.semibold)) }
            Spacer(minLength: 0)
            Link(destination: W.link("add")) { Image(systemName: "plus.circle.fill").foregroundStyle(.tint) }
          }
          WeekList(snap: entry.snap, model: model, now: now, rows: big ? 16 : 6)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
      Spacer(minLength: 0)
    }
    .widgetCard()
  }
}

/** B and H: the week as 7 columns; the month is a tap away. */
struct WeekBoardView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<WeekIntent>
  let kind: String
  let heat: Bool

  var body: some View {
    let now = entry.date
    let snap = entry.snap
    let model = WeekModel(snap, now: now)
    let month = Snapshot.defaults?.bool(forKey: "wbmonth_" + kind) ?? false
    let big = family != .systemMedium
    let title: String = {
      if month { return now.formatted(.dateTime.month(.wide).year()) }
      guard let a = model.days.first.flatMap(WeekKit.parse), let b = model.days.last.flatMap(WeekKit.parse) else { return "" }
      return a.formatted(.dateTime.day()) + " – " + b.formatted(.dateTime.day().month(.wide))
    }()
    VStack(alignment: .leading, spacing: 4) {
      ClockStrip(model: model, now: now)
      HStack(spacing: 6) {
        Link(destination: W.link("day")) { Text(title).font(.caption.weight(.semibold)).lineLimit(1) }
        Spacer(minLength: 0)
        Button(intent: WeekOpAction(kind: kind, op: "toggle")) {
          Text(month ? "▤ week" : "▦ month").font(.caption2)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Color.secondary.opacity(0.15), in: Capsule())
        }
        .buttonStyle(.plain)
        Link(destination: W.link("add")) { Image(systemName: "plus.circle.fill").foregroundStyle(.tint) }
      }
      if month {
        WeekMonthGrid(model: model, now: now, offset: 0, heat: heat, big: big)
      } else {
        HStack(alignment: .top, spacing: 2) {
          ForEach(model.days, id: \.self) { d in column(d, model: model, snap: snap, now: now, rows: big ? 9 : 3) }
        }
      }
      Spacer(minLength: 0)
    }
    .widgetCard()
  }

  @ViewBuilder
  private func column(_ d: String, model: WeekModel, snap: Snapshot, now: Date, rows: Int) -> some View {
    let lvl = model.level(d)
    let isToday = d == W.key(now)
    let date = WeekKit.parse(d) ?? now
    let on = model.on(d)
    VStack(spacing: 2) {
      Link(destination: W.link("day", ["d": d])) {
        VStack(spacing: 0) {
          Text(date.formatted(.dateTime.weekday(.abbreviated))).font(.system(size: 8))
          Text(date.formatted(.dateTime.day())).font(.system(size: 11, weight: .bold))
          if heat { Text(WeekKit.hours(model.minutes(d)).isEmpty ? " " : WeekKit.hours(model.minutes(d))).font(.system(size: 7)) }
        }
        .foregroundStyle(isToday ? Color.white : heat ? WeekKit.ink(lvl) : Color.primary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 1)
        .background(isToday ? WeekKit.teal : heat ? WeekKit.heat[lvl] : Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
      }
      ForEach(on.prefix(rows), id: \.key) { i in
        Link(destination: i.isEvent ? W.link("day", ["d": d]) : W.open(i.id)) {
          Text(i.title).font(.system(size: 8)).lineLimit(2).multilineTextAlignment(.leading)
            .foregroundStyle(Color.black.opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2).padding(.vertical, 1)
            .background(WeekKit.colour(snap, i, now: now), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(i.over ? Color.red : .clear, lineWidth: 1))
        }
      }
      if on.count > rows {
        Link(destination: W.link("day", ["d": d])) { Text("+\(on.count - rows)").font(.system(size: 8)).foregroundStyle(.secondary) }
      }
    }
    .frame(maxWidth: .infinity, alignment: .top)
  }
}

/** I: one row per day: how full it is and what is on. */
struct WeekLoadView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<WeekIntent>

  var body: some View {
    let now = entry.date
    let snap = entry.snap
    let model = WeekModel(snap, now: now)
    let big = family != .systemMedium
    VStack(alignment: .leading, spacing: big ? 6 : 2) {
      ClockStrip(model: model, now: now)
      HStack {
        Link(destination: W.link("day")) { Text("Week load").font(.caption.weight(.semibold)) }
        Spacer(minLength: 0)
        Link(destination: W.link("add")) { Image(systemName: "plus.circle.fill").foregroundStyle(.tint) }
      }
      ForEach(model.days, id: \.self) { d in
        let mins = model.minutes(d)
        let on = model.on(d)
        Link(destination: W.link("day", ["d": d])) {
          HStack(spacing: 5) {
            Text((WeekKit.parse(d) ?? now).formatted(.dateTime.weekday(.abbreviated).day()))
              .font(.system(size: 9, weight: d == W.key(now) ? .bold : .regular))
              .foregroundStyle(d == W.key(now) ? WeekKit.teal : Color.primary)
              .frame(width: 40, alignment: .leading)
            GeometryReader { g in
              let f = min(1, Double(mins) / Double(max(60, model.workday)))
              ZStack(alignment: .leading) {
                Capsule().fill(WeekKit.heat[0])
                if f > 0 { Capsule().fill(WeekKit.heat[max(1, model.level(d))]).frame(width: max(g.size.height, g.size.width * f)) }
              }
            }
            .frame(width: big ? 90 : 56, height: 7)
            Text(WeekKit.hours(mins)).font(.system(size: 8)).foregroundStyle(.secondary).frame(width: 26, alignment: .leading)
            ForEach(on.prefix(big ? 3 : 2), id: \.key) { i in
              Text(i.title).font(.system(size: 8)).lineLimit(1)
                .foregroundStyle(Color.black.opacity(0.85))
                .padding(.horizontal, 3).padding(.vertical, 0.5)
                .background(WeekKit.colour(snap, i, now: now), in: RoundedRectangle(cornerRadius: 3))
            }
            if on.count > (big ? 3 : 2) { Text("+\(on.count - (big ? 3 : 2))").font(.system(size: 8)).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
          }
        }
      }
      Spacer(minLength: 0)
    }
    .widgetCard()
  }
}

/** J: 7 shaded day tiles; tap one to list that day below, with tick boxes. */
struct WeekDayView: View {
  @Environment(\.widgetFamily) var family
  let entry: SnapEntry<WeekIntent>
  let kind: String

  var body: some View {
    let now = entry.date
    let snap = entry.snap
    let model = WeekModel(snap, now: now)
    let day = WeekKit.picked(kind, days: model.days, now: now)
    let mins = model.minutes(day)
    let free = max(0, model.workday - mins)
    let head = WeekKit.dayLabel(day, now: now, long: true)
    let big = family != .systemMedium
    let on = model.on(day)
    let rows = big ? 12 : 3
    VStack(alignment: .leading, spacing: 4) {
      ClockStrip(model: model, now: now)
      HStack(spacing: 3) {
        ForEach(model.days, id: \.self) { d in
          let lvl = model.level(d)
          let date = WeekKit.parse(d) ?? now
          Button(intent: WeekOpAction(kind: kind, op: "pick", arg: d)) {
            VStack(spacing: 0) {
              Text(date.formatted(.dateTime.weekday(.abbreviated))).font(.system(size: 8))
              Text(date.formatted(.dateTime.day())).font(.system(size: 13, weight: .bold))
              Text(WeekKit.hours(model.minutes(d)).isEmpty ? " " : WeekKit.hours(model.minutes(d))).font(.system(size: 7))
            }
            .foregroundStyle(d == day ? Color.white : WeekKit.ink(lvl))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .background(d == day ? WeekKit.teal : WeekKit.heat[lvl], in: RoundedRectangle(cornerRadius: 5))
          }
          .buttonStyle(.plain)
        }
      }
      HStack {
        Link(destination: W.link("day", ["d": day])) {
          Text(mins > 0 ? "\(head) · \(WeekKit.hours(mins)) booked, \(WeekKit.hours(free).isEmpty ? "no time" : WeekKit.hours(free)) free" : head)
            .font(.caption2.weight(.semibold)).lineLimit(1)
        }
        Spacer(minLength: 0)
        Link(destination: W.link("add")) { Image(systemName: "plus.circle.fill").foregroundStyle(.tint) }
      }
      if !snap.hasData {
        EmptyNote(text: openAppFirst)
      } else if on.isEmpty {
        EmptyNote(text: "Nothing on this day")
      }
      ForEach(on.prefix(rows), id: \.key) { WeekRow(snap: snap, item: $0, now: now) }
      if on.count > rows { Text("\(on.count - rows) more").font(.system(size: 9)).foregroundStyle(.secondary) }
      Spacer(minLength: 0)
    }
    .widgetCard()
  }
}

private func weekConfig<V: View>(_ kind: String, _ name: String, _ what: String, _ view: @escaping (SnapEntry<WeekIntent>) -> V)
  -> some WidgetConfiguration
{
  AppIntentConfiguration(kind: kind, intent: WeekIntent.self, provider: WeekProvider()) { view($0) }
    .configurationDisplayName(name)
    .description(what)
    .supportedFamilies([.systemMedium, .systemLarge])
}

struct WeekMonthWidget: Widget {
  var body: some WidgetConfiguration {
    weekConfig("WeekMonth", "Month + week", "The month with dots on busy days, this week's tasks and events, and two clocks.") {
      WeekMonthView(entry: $0, kind: "WeekMonth", heat: false)
    }
  }
}

struct BusyMonthWidget: Widget {
  var body: some WidgetConfiguration {
    weekConfig("BusyMonth", "Busy month + week", "The month shaded by how busy each day is, this week's list, and two clocks.") {
      WeekMonthView(entry: $0, kind: "BusyMonth", heat: true)
    }
  }
}

struct WeekBoardWidget: Widget {
  var body: some WidgetConfiguration {
    weekConfig("WeekBoard", "Week board", "The week as seven columns of tasks and events, the month a tap away, and two clocks.") {
      WeekBoardView(entry: $0, kind: "WeekBoard", heat: false)
    }
  }
}

struct BusyBoardWidget: Widget {
  var body: some WidgetConfiguration {
    weekConfig("BusyBoard", "Busy week board", "The week as seven columns, each day shaded by how busy it is, and two clocks.") {
      WeekBoardView(entry: $0, kind: "BusyBoard", heat: true)
    }
  }
}

struct WeekLoadWidget: Widget {
  var body: some WidgetConfiguration {
    weekConfig("WeekLoad", "Week load", "One row per day: how full it is and what's on, with two clocks.") { WeekLoadView(entry: $0) }
  }
}

struct WeekDayWidget: Widget {
  var body: some WidgetConfiguration {
    weekConfig("WeekDay", "Week by day", "Seven day tiles shaded by how busy; tap one to see and tick that day's tasks. Two clocks.") {
      WeekDayView(entry: $0, kind: "WeekDay")
    }
  }
}

// MARK: - All of them

@main
struct TaskBlocksWidgets: WidgetBundle {
  var body: some Widget {
    TaskListWidget()
    SummaryWidget()
    FocusWidget()
    ChecklistWidget()
    MonthWidget()
    BoardWidget()
    MatrixWidget()
    WorkedWidget()
    ChartWidget()
    QuickAddWidget()
    CalendarWidget()
    GlanceWidget()
    DayPlanWidget()
    ModeWidget()
    FocusTimerWidget()
    WeekMonthWidget()
    BusyMonthWidget()
    WeekBoardWidget()
    BusyBoardWidget()
    WeekLoadWidget()
    WeekDayWidget()
  }
}
