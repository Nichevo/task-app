import 'dart:math';

import 'package:intl/intl.dart';

import 'auto_plan.dart' show isBlockedStage, nextStep;
import 'estimates.dart' show estimateOf;
import 'gantt.dart' show addDays, daysBetween;
import 'models.dart';
import 'pace.dart';
import 'week_plan.dart' show mondayOf;

/// Item 133: the work summary, a short report to send or paste: what got finished, what is going
/// on, what is late, what comes next and the time spent. Everything here is plain logic;
/// lib/screens/summary_page.dart shows it and lib/summary_export.dart writes it out.

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

enum SummaryPeriod {
  thisWeek('This week', 'Next week'),
  lastWeek('Last week', 'This week'),
  thisMonth('This month', 'Next month'),
  dates('Pick dates', 'Coming up');

  const SummaryPeriod(this.label, this.next);

  final String label;

  /// What the time after it is called.
  final String next;
}

enum SummarySection {
  finished('Finished'),
  doing('In progress'),
  late('Late or at risk'),
  next('Next week'),
  time('Time spent'),
  notes('Notes from each task');

  const SummarySection(this.label);

  final String label;

  /// The name of its tick box: the time after the period goes by the period.
  String labelFor(SummaryPeriod period) => this == next ? period.next : label;
}

enum SummaryStyle {
  bullets('Bullet points'),
  paragraphs('Short paragraphs');

  const SummaryStyle(this.label);

  final String label;
}

/// What goes in the summary, as chosen on this device.
class SummaryLook {
  const SummaryLook({
    this.period = SummaryPeriod.thisWeek,
    this.dates,
    this.categories,
    this.sections = usual,
    this.style = SummaryStyle.bullets,
    this.edits = const {},
  });

  static const usual = {
    SummarySection.finished,
    SummarySection.doing,
    SummarySection.late,
    SummarySection.next,
    SummarySection.time,
  };

  final SummaryPeriod period;

  /// The first and the last day picked, with [SummaryPeriod.dates].
  final (DateTime, DateTime)? dates;

  /// The ids of the categories in it, '' for the tasks without one. Null (nothing chosen yet) is all
  /// of them; once chosen, a category made later stays out until it is ticked, as this gets sent on.
  final Set<String>? categories;
  final Set<SummarySection> sections;
  final SummaryStyle style;

  /// Lines worded by hand, by the period ([keyFor]) and the line they are for; '' is a line taken
  /// out.
  final Map<String, Map<String, String>> edits;

  /// How many periods to remember wording for.
  static const editsKept = 6;

  SummaryLook copyWith({
    SummaryPeriod? period,
    (DateTime, DateTime)? dates,
    Set<String>? categories,
    Set<SummarySection>? sections,
    SummaryStyle? style,
    Map<String, Map<String, String>>? edits,
  }) =>
      SummaryLook(
        period: period ?? this.period,
        dates: dates ?? this.dates,
        categories: categories ?? this.categories,
        sections: sections ?? this.sections,
        style: style ?? this.style,
        edits: edits ?? this.edits,
      );

  bool has(SummarySection s) => sections.contains(s);

  /// Whether what is in category [id] goes in.
  bool takes(AppData data, String? id) => categories?.contains(data.category(id)?.id ?? '') ?? true;

  /// The first day of the period and the day after its last one.
  (DateTime, DateTime) range(DateTime now) {
    final monday = mondayOf(now);
    return switch (period) {
      SummaryPeriod.thisWeek => (monday, addDays(monday, 7)),
      SummaryPeriod.lastWeek => (addDays(monday, -7), monday),
      SummaryPeriod.thisMonth => (DateTime(now.year, now.month), DateTime(now.year, now.month + 1)),
      SummaryPeriod.dates => dates == null ? (monday, addDays(monday, 7)) : (_d(dates!.$1), addDays(_d(dates!.$2), 1)),
    };
  }

  /// What the wording by hand is kept under: "2027-01-11/2027-01-17". This week becomes last week on
  /// Monday and keeps its words.
  String keyFor(DateTime now) {
    final (from, end) = range(now);
    return '${dayKey(from)}/${dayKey(addDays(end, -1))}';
  }

  Map<String, String> editsFor(DateTime now) => edits[keyFor(now)] ?? const {};

  /// With other wording for the period now shown; the periods worded longest ago drop out.
  SummaryLook withEdits(DateTime now, Map<String, String> words) {
    final key = keyFor(now);
    final all = {
      for (final e in edits.entries)
        if (e.key != key) e.key: e.value,
      if (words.isNotEmpty) key: words,
    };
    return copyWith(edits: {
      for (final e in all.entries.skip(max(0, all.length - editsKept))) e.key: e.value,
    });
  }

  Map<String, dynamic> toJson() => {
        // Dates picked by hand were for that one time.
        if (period != SummaryPeriod.thisWeek && period != SummaryPeriod.dates) 'period': period.name,
        if (categories != null) 'categories': categories!.toList(),
        'sections': [for (final s in sections) s.name],
        if (style != SummaryStyle.bullets) 'style': style.name,
        if (edits.isNotEmpty) 'edits': edits,
      };

  factory SummaryLook.fromJson(Map<Object?, Object?> j) {
    T? named<T extends Enum>(List<T> values, Object? name) => values.where((v) => v.name == name).firstOrNull;
    return SummaryLook(
      period: named(SummaryPeriod.values, j['period']) ?? SummaryPeriod.thisWeek,
      categories: switch (j['categories']) { final List l => {for (final x in l) '$x'}, _ => null },
      sections: switch (j['sections']) {
        final List l => {for (final x in l) ?named(SummarySection.values, x)},
        _ => usual,
      },
      style: named(SummaryStyle.values, j['style']) ?? SummaryStyle.bullets,
      edits: switch (j['edits']) {
        final Map m => {
            for (final e in m.entries)
              if (e.value case final Map words) '${e.key}': {for (final w in words.entries) '${w.key}': '${w.value}'},
          },
        _ => const {},
      },
    );
  }
}

/// What a piece of the summary is.
enum SummaryKind { title, counts, heading, bullet, note, paragraph }

/// One piece of text in the summary.
class SummaryText {
  const SummaryText(this.kind, this.key, this.auto, this.text, {this.section});

  final SummaryKind kind;

  /// The section it is in; null at the top.
  final SummarySection? section;

  /// What its wording by hand is kept under.
  final String key;

  /// As the app words it, and as it is now.
  final String auto, text;

  bool get edited => text != auto;
}

/// A task in the table of time spent, in minutes. [planned] is null when nothing was.
class SummaryTime {
  const SummaryTime(this.title, this.planned, this.spent);

  final String title;
  final int? planned;
  final int spent;
}

/// The summary, ready to show or send.
class WorkSummary {
  const WorkSummary({required this.texts, required this.time, required this.look, required this.from});

  /// Top to bottom; the table in [time] goes after the last one.
  final List<SummaryText> texts;

  /// The most time first.
  final List<SummaryTime> time;
  final SummaryLook look;

  /// The first day of the period.
  final DateTime from;

  bool get isEmpty => time.isEmpty && !texts.any((t) => t.section != null);

  /// The heading; "Work summary" when that line was taken out.
  String get title => texts.where((t) => t.kind == SummaryKind.title).firstOrNull?.text ?? 'Work summary';

  int get spent => time.fold(0, (a, r) => a + r.spent);

  /// All that was planned; null when nothing was.
  int? get planned => time.every((r) => r.planned == null) ? null : time.fold<int>(0, (a, r) => a + (r.planned ?? 0));
}

/// "45 min", "2 h", "9 h 45".
String summaryLength(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  return h == 0 ? '$m min' : m == 0 ? '$h h' : '$h h ${m.toString().padLeft(2, '0')}';
}

/// A line about a task or a tick, before any wording by hand.
class _Line {
  const _Line(this.id, this.text, {this.count = 1, this.note = '', this.overdue = false});

  /// The task (or the repeating series) it is about.
  final String id;
  final String text;

  /// How many times it was finished.
  final int count;
  final String note;
  final bool overdue;
}

/// Item 133: the summary [look] asks for, as things stand at [now].
WorkSummary workSummary(AppData data, SummaryLook look, DateTime now) {
  final (from, end) = look.range(now);
  final edits = look.editsFor(now);
  final open = [
    for (final t in data.active)
      if (!t.habit && look.takes(data, t.categoryId)) t,
  ];
  final late = _late(data, open, now);
  final lateIds = {for (final l in late) l.id};
  final rest = [for (final t in open) if (!lateIds.contains(t.id)) t];
  final (next, nextTitle) = _next(rest, look.period, from, end, now);
  final nextIds = {for (final l in next) l.id};
  final parts = {
    SummarySection.finished: _finished(data, look, from, end),
    SummarySection.doing: _doing(data, rest, from, end, now, {if (look.has(SummarySection.next)) ...nextIds}),
    SummarySection.late: late,
    SummarySection.next: next,
  };

  SummaryText? text(SummaryKind kind, String key, String auto, [SummarySection? section]) {
    final now = edits[key] ?? auto;
    return now.trim().isEmpty ? null : SummaryText(kind, key, auto, now, section: section);
  }

  final body = <SummaryText>[];
  final counts = <SummarySection, int>{};
  var overdue = 0;
  final noted = <String>{};
  for (final MapEntry(key: section, value: lines) in parts.entries) {
    if (!look.has(section)) continue;
    final bullets = <SummaryText>[];
    final sentences = <String>[];
    for (final l in lines) {
      final line = text(SummaryKind.bullet, '${section.name}/${l.id}', l.text, section);
      if (line == null) continue;
      counts[section] = (counts[section] ?? 0) + l.count;
      if (l.overdue) overdue++;
      // A note once, where the task comes first.
      final note = look.has(SummarySection.notes) && l.note.isNotEmpty && noted.add(l.id)
          ? text(SummaryKind.note, '${section.name}/${l.id}/note', l.note, section)
          : null;
      bullets.addAll([line, ?note]);
      sentences.add(note == null ? line.text : '${line.text} (${note.text})');
    }
    if (bullets.isEmpty) continue;
    final all = look.style == SummaryStyle.bullets
        ? bullets
        : [?text(SummaryKind.paragraph, '${section.name}/all', _paragraph(sentences), section)];
    if (all.isEmpty) continue;
    body
      ..addAll([?text(SummaryKind.heading, section.name, section == SummarySection.next ? nextTitle : section.label, section)])
      ..addAll(all);
  }
  final time = look.has(SummarySection.time) ? _time(data, look, from, end, now) : <SummaryTime>[];
  if (time.isNotEmpty) {
    body.addAll([?text(SummaryKind.heading, SummarySection.time.name, SummarySection.time.label, SummarySection.time)]);
  }

  final done = counts[SummarySection.finished] ?? 0;
  final behind = counts[SummarySection.late] ?? 0;
  final tally = [
    if (look.has(SummarySection.finished)) done == 0 ? 'Nothing finished' : '$done finished',
    if (counts[SummarySection.doing] case final n?) '$n in progress',
    if (behind > 0)
      overdue == 0
          ? '$behind at risk'
          : overdue == behind
              ? '$behind late'
              : '$behind late or at risk',
  ].join(', ');
  return WorkSummary(
    texts: [
      ?text(SummaryKind.title, 'title', _title(look.period, from, end, now)),
      if (tally.isNotEmpty) ?text(SummaryKind.counts, 'counts', tally),
      ...body,
    ],
    time: time,
    look: look,
    from: from,
  );
}

/// "Week of 11 January", "January 2027", "4 to 15 January".
String _title(SummaryPeriod period, DateTime from, DateTime end, DateTime now) {
  final last = addDays(end, -1);
  final year = last.year == now.year ? '' : ' ${last.year}';
  return switch (period) {
    SummaryPeriod.thisWeek || SummaryPeriod.lastWeek => 'Week of ${DateFormat('d MMMM').format(from)}$year',
    SummaryPeriod.thisMonth => DateFormat('MMMM yyyy').format(from),
    SummaryPeriod.dates => from == last
        ? '${DateFormat('EEEE d MMMM').format(from)}$year'
        : from.year == last.year && from.month == last.month
            ? '${from.day} to ${DateFormat('d MMMM').format(last)}$year'
            : from.year == last.year
                ? '${DateFormat('d MMMM').format(from)} to ${DateFormat('d MMMM').format(last)}$year'
                : '${DateFormat('d MMMM yyyy').format(from)} to ${DateFormat('d MMMM yyyy').format(last)}',
  };
}

/// "Mon 18", with the month when it isn't this one and the year when it isn't this one.
String _date(DateTime d, DateTime now) => DateFormat(d.year != now.year && d.difference(now).inDays.abs() > 180
        ? 'EEE d MMM yyyy'
        : d.month == now.month && d.year == now.year
            ? 'EEE d'
            : 'EEE d MMM')
    .format(d);

bool _in(DateTime? t, DateTime from, DateTime end) => t != null && !t.isBefore(from) && t.isBefore(end);

/// The start of a task's notes, on one line.
String _note(Task? t) {
  final all = (t?.notes ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  const most = 240;
  if (all.length <= most) return all;
  final cut = all.lastIndexOf(' ', most);
  // Never through the middle of an emoji.
  return '${String.fromCharCodes(all.substring(0, cut < most ~/ 2 ? most : cut).runes.where((r) => r < 0xD800 || r > 0xDFFF)).trimRight()}…';
}

/// What was ticked off in the period, in order; a repeating task once, with how many times.
List<_Line> _finished(AppData data, SummaryLook look, DateTime from, DateTime end) {
  final tasks = {for (final t in data.allTasks) t.id: t};
  final ticks = [
    for (final e in data.done.entries)
      if (_in(e.value.at, from, end) && look.takes(data, e.value.categoryId)) (e.key, e.value),
  ]..sort((a, b) => a.$2.at.compareTo(b.$2.at));
  final groups = <String, List<(String, DoneRecord)>>{};
  for (final x in ticks) {
    (groups[x.$2.series ?? x.$1] ??= []).add(x);
  }
  final out = <_Line>[];
  for (final MapEntry(key: id, value: all) in groups.entries) {
    final task = tasks[all.last.$1];
    final name = (task?.title ?? all.last.$2.title ?? '').trim();
    if (name.isEmpty) continue;
    out.add(_Line(id, all.length == 1 ? name : '$name (${all.length} times)', count: all.length, note: _note(task)));
  }
  return out;
}

/// Open tasks past their date, stuck in the board's Blocked column, or behind on their steps.
List<_Line> _late(AppData data, List<Task> open, DateTime now) {
  final out = <(DateTime, _Line)>[];
  for (final t in open) {
    final due = t.dueBy;
    final overdue = due != null && due.isBefore(now);
    final blocked = t.kanban && isBlockedStage(data, t.stageId);
    final pace = taskPace(t, now);
    if (!overdue && !blocked && pace.verdict != Pace.behind) continue;
    final days = overdue ? daysBetween(_d(due), _d(now)) : 0;
    final facts = [
      if (due != null) 'due ${_date(due, now)}',
      if (days > 0) '$days day${days == 1 ? '' : 's'} late' else if (overdue) 'not done yet',
      if (!overdue && pace.pastDeadline)
        'the plan misses the deadline'
      else if (!overdue && pace.verdict == Pace.behind)
        _small(pace.label ?? 'Behind'),
      if (blocked) 'blocked',
      if (_waiting(t) case final who?) 'waiting on $who',
    ];
    out.add((due ?? DateTime(9999), _Line(t.id, '${t.title.trim()}: ${facts.join(', ')}', note: _note(t), overdue: overdue)));
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, l) in out) l];
}

String? _waiting(Task t) => switch (t.waitingOn?.trim()) { null || '' => null, final who => who };

String _small(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

/// Open tasks being worked on: in the board's In progress column, or with a step ticked, a day
/// ticked, a planned time ticked or focus time in the period.
List<_Line> _doing(AppData data, List<Task> open, DateTime from, DateTime end, DateTime now, Set<String> dated) {
  final out = <(DateTime, _Line)>[];
  for (final t in open) {
    final on = t.kanban && (t.stageId == 'doing' || data.stage(t.stageId)?.name.trim().toLowerCase() == 'in progress');
    if (!on && !_workedOn(t, from, end)) continue;
    final next = nextStep(t, data);
    final facts = [
      if (t.steps.isNotEmpty)
        '${t.stepsDone} of ${t.steps.length} step${t.steps.length == 1 ? '' : 's'} done'
            '${next == null || t.stepsDone == 0 ? '' : ', then ${next.title.trim()}${_when(t, next, now)}'}'
      else if (t.progress case final p? when p > 0)
        '$p% done',
      if (_waiting(t) case final who?) 'waiting on $who',
      // Said under what comes next, when it is there.
      if (t.dueBy case final due? when !dated.contains(t.id)) 'due ${_date(due, now)}',
    ];
    out.add((
      t.dueBy ?? DateTime(9999),
      _Line(t.id, facts.isEmpty ? t.title.trim() : '${t.title.trim()}: ${facts.join(', ')}', note: _note(t)),
    ));
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, l) in out) l];
}

bool _workedOn(Task t, DateTime from, DateTime end) {
  bool day(String key) => _in(DateTime.tryParse(key), from, end);
  return t.steps.any((s) => s.done && _in(s.doneAt, from, end)) ||
      t.worked.any(day) ||
      t.focus.entries.any((e) => e.value > 0 && day(e.key)) ||
      t.slots.any((s) => _in(s.doneAt, from, end));
}

/// When step [s] is planned or due, from now on: " on Monday", " on Mon 18".
String _when(Task t, TaskStep s, DateTime now) {
  final planned = [for (final x in t.slotsOf(s)) if (x.doneAt == null && !x.start.isBefore(_d(now))) x.start]..sort();
  final at = planned.firstOrNull ?? (s.dueAt == null || s.dueAt!.isBefore(_d(now)) ? null : s.dueAt);
  if (at == null) return '';
  return ' on ${daysBetween(_d(now), _d(at)) < 7 ? DateFormat('EEEE').format(at) : _date(at, now)}';
}

/// What has a date or a planned time from today up to the end of the next week (or month), and what
/// to call that.
(List<_Line>, String) _next(List<Task> open, SummaryPeriod period, DateTime from, DateTime end, DateTime now) {
  final today = _d(now);
  final to = switch (period) {
    SummaryPeriod.thisWeek || SummaryPeriod.lastWeek => addDays(end, 7),
    SummaryPeriod.thisMonth => DateTime(end.year, end.month + 1),
    SummaryPeriod.dates => addDays(end.isAfter(today) ? end : today, 7),
  };
  // The first planned time still to come, for the task ([step] null) or a step.
  DateTime? planned(Task t, TaskStep? step) => ([
        for (final s in t.slots)
          if (s.stepId == step?.id && s.doneAt == null && _in(s.start, today, to)) s.start,
      ]..sort())
          .firstOrNull;
  final out = <(DateTime, _Line)>[];
  for (final t in open) {
    final name = t.title.trim();
    if (_in(t.dueBy, today, to)) {
      out.add((t.dueBy!, _Line(t.id, '$name, due ${_date(t.dueBy!, now)}', note: _note(t))));
      continue;
    }
    if (planned(t, null) case final at?) {
      out.add((at, _Line(t.id, '$name, planned ${_date(at, now)}', note: _note(t))));
      continue;
    }
    // Otherwise the first of its steps with a date.
    final steps = [
      for (final s in t.steps)
        if (!s.done)
          if (_in(s.dueAt, today, to)) (s.dueAt!, s, 'due') else if (planned(t, s) case final at?) (at, s, 'planned'),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    if (steps.firstOrNull case (final at, final s, final how)?) {
      out.add((at, _Line(t.id, '$name: ${s.title.trim()}, $how ${_date(at, now)}', note: _note(t))));
    }
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  // Some of it may still be in the period itself: on Wednesday, Friday isn't next week.
  final title = period != SummaryPeriod.lastWeek && out.any((x) => x.$1.isBefore(end)) ? 'Coming up' : period.next;
  return ([for (final (_, l) in out) l], title);
}

/// The time spent in the period on each task: per day the focus timer or the ticked planned times,
/// whichever is more; for what was finished in it, the real time when that was filled in, less what
/// was spent before. Planned is its planned times in the period, or else the estimate of what was
/// finished.
List<SummaryTime> _time(AppData data, SummaryLook look, DateTime from, DateTime end, DateTime now) {
  final rows = <String, SummaryTime>{};
  void add(String id, String title, int? planned, int spent) {
    if (spent <= 0 || title.isEmpty) return;
    final was = rows[id];
    rows[id] = SummaryTime(
      title,
      was?.planned == null && planned == null ? null : (was?.planned ?? 0) + (planned ?? 0),
      (was?.spent ?? 0) + spent,
    );
  }

  final here = <String>{};
  for (final t in data.allTasks) {
    here.add(t.id);
    if (t.habit || !look.takes(data, t.categoryId)) continue;
    final days = <DateTime, (int, int)>{};
    t.focus.forEach((key, minutes) {
      final day = DateTime.tryParse(key);
      if (day != null) days[_d(day)] = (minutes, 0);
    });
    for (final s in t.slots) {
      if (s.doneAt == null) continue;
      final day = _d(s.start);
      final (focus, ticked) = days[day] ?? (0, 0);
      days[day] = (focus, ticked + s.minutes);
    }
    var spent = 0, before = 0;
    days.forEach((day, m) {
      if (_in(day, from, end)) spent += max(m.$1, m.$2);
      if (day.isBefore(from)) before += max(m.$1, m.$2);
    });
    final tick = data.done[t.id];
    final finished = tick != null && _in(tick.at, from, end);
    if (finished) spent = max(spent, (tick.actMinutes ?? 0) - before);
    final slots = [for (final s in t.slots) if (_in(s.start, from, end)) s.minutes];
    final planned = slots.isNotEmpty
        ? slots.fold(0, (a, b) => a + b)
        : finished
            ? tick.estMinutes ?? estimateOf(t, data)
            : null;
    add(t.series, t.title.trim(), planned, spent);
  }
  // Tasks the archive clean-up took, from the record of what was finished.
  data.done.forEach((id, r) {
    if (here.contains(id) || !_in(r.at, from, end) || !look.takes(data, r.categoryId)) return;
    add(r.series ?? id, (r.title ?? '').trim(), r.estMinutes, r.actMinutes ?? 0);
  });
  return rows.values.toList()..sort((a, b) => b.spent.compareTo(a.spent));
}

/// The lines of a section as one sentence: with "and" before the last, or semicolons when they
/// have commas themselves.
String _paragraph(List<String> lines) {
  final all = [for (final l in lines) l.replaceFirst(RegExp(r'[.;,\s]+$'), '')];
  if (all.isEmpty) return '';
  final plain = !all.any((l) => l.contains(RegExp('[,;:]')));
  final text = all.length == 1
      ? all.single
      : plain
          ? '${all.take(all.length - 1).join(', ')} and ${all.last}'
          : all.join('; ');
  return RegExp(r'[!?…]$').hasMatch(text) ? text : '$text.';
}
