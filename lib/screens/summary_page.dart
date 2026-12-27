import 'dart:async';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:url_launcher/url_launcher.dart';

import '../desktop.dart';
import '../gantt.dart' show addDays;
import '../models.dart';
import '../pc_window.dart';
import '../store.dart';
import '../summary_export.dart';
import '../widgets/head_button.dart';
import '../work_summary.dart';

/// Item 133: the work summary on a computer. On the left what goes in, on the right the report, to
/// reword with a click and then copy, send or save.
class SummaryPage extends StatefulWidget {
  const SummaryPage({super.key, required this.store});

  final AppStore store;

  @override
  State<SummaryPage> createState() => _SummaryPageState();
}

class _SummaryPageState extends State<SummaryPage> {
  AppStore get store => widget.store;
  AppData get data => store.data;
  SummaryLook get _look => store.summaryLook;

  /// Below this the choices go above the summary.
  static const _sideBySide = 760.0;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: store,
            builder: (context, _) => LayoutBuilder(builder: (context, box) {
              final scheme = Theme.of(context).colorScheme;
              final summary = workSummary(data, _look, DateTime.now());
              final ground = scheme.surfaceContainerHigh;
              if (box.maxWidth < _sideBySide) {
                return Column(children: [
                  _bar(context, summary, box.maxWidth),
                  Expanded(
                    child: ListView(children: [
                      _choices(context),
                      ColoredBox(color: ground, child: Padding(padding: const EdgeInsets.all(14), child: _sheet(context, summary))),
                    ]),
                  ),
                ]);
              }
              return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  width: box.maxWidth < 1000 ? 240 : 290,
                  child: SingleChildScrollView(child: _choices(context)),
                ),
                VerticalDivider(width: 1, color: scheme.outlineVariant.withValues(alpha: 0.7)),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _bar(context, summary, box.maxWidth - 290),
                    Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.7)),
                    Expanded(
                      child: ColoredBox(
                        color: ground,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(22),
                          child: _sheet(context, summary),
                        ),
                      ),
                    ),
                  ]),
                ),
              ]);
            }),
          ),
        ),
      );

  // --- What goes in ---

  void _set(SummaryLook look) => store.setSummaryLook(look);

  Widget _choices(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ids = [for (final c in data.categories) c.id, ''];
    // Nothing without a category: then that tick box says nothing.
    final loose = [...data.active, ...data.archived].any((t) => !t.habit && data.category(t.categoryId) == null);
    final on = {for (final id in ids) if (_look.categories?.contains(id) ?? true) id};

    Widget part(String title, Widget child) => Padding(
          padding: const EdgeInsets.only(top: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(title,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant)),
            ),
            child,
          ]),
        );
    Widget chips(List<(String, bool, VoidCallback)> all) => Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (label, picked, onTap) in all)
            ChoiceChip(
              label: Text(label),
              selected: picked,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              labelPadding: const EdgeInsets.symmetric(horizontal: 5),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              onSelected: (_) => onTap(),
            ),
        ]);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (Navigator.canPop(context))
            const Padding(padding: EdgeInsets.only(right: 4), child: BackButton()),
          Expanded(
            child: Text('Work summary', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
          ),
        ]),
        part(
          'Period',
          chips([
            for (final p in SummaryPeriod.values)
              if (p == SummaryPeriod.dates)
                (_datesLabel, _look.period == p, _pickDates)
              else
                (p.label, _look.period == p, () => _set(_look.copyWith(period: p))),
          ]),
        ),
        if (data.categories.isNotEmpty)
          part(
            'Categories',
            Column(children: [
              for (final id in ids)
                if (id.isNotEmpty || loose)
                  _Tick(
                    label: id.isEmpty ? 'No category' : data.category(id)!.name,
                    on: on.contains(id),
                    onTap: () => _set(_look.copyWith(categories: _flip(on, id))),
                  ),
            ]),
          ),
        part(
          'Sections',
          Column(children: [
            for (final s in SummarySection.values)
              _Tick(
                label: s.labelFor(_look.period),
                on: _look.has(s),
                onTap: () => _set(_look.copyWith(sections: _flip(_look.sections, s))),
              ),
          ]),
        ),
        part(
          'Written as',
          chips([
            for (final s in SummaryStyle.values) (s.label, _look.style == s, () => _set(_look.copyWith(style: s))),
          ]),
        ),
      ]),
    );
  }

  static Set<T> _flip<T>(Set<T> all, T x) => all.contains(x) ? ({...all}..remove(x)) : {...all, x};

  String get _datesLabel {
    final dates = _look.dates;
    if (_look.period != SummaryPeriod.dates || dates == null) return SummaryPeriod.dates.label;
    final (from, to) = dates;
    final day = DateFormat('d MMM');
    return from == to ? day.format(from) : '${day.format(from)} to ${day.format(to)}';
  }

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final (from, end) = _look.range(now);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: DateTimeRange(start: from, end: addDays(end, -1)),
      helpText: 'Days to sum up',
      saveText: 'Use these days',
      // It would fill the whole window.
      builder: (context, child) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, maxHeight: 640),
          child: ClipRRect(borderRadius: BorderRadius.circular(16), child: child),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _set(_look.copyWith(period: SummaryPeriod.dates, dates: (picked.start, picked.end)));
  }

  // --- The buttons ---

  Widget _bar(BuildContext context, WorkSummary summary, double width) {
    final scheme = Theme.of(context).colorScheme;
    final compact = width < 640;
    final edited = _look.editsFor(DateTime.now()).isNotEmpty;
    final off = summary.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 9, 12, 9),
      child: Row(children: [
        Expanded(
          child: Row(children: [
            Flexible(
              child: Text(
                compact ? 'Click a line to change it.' : 'Click any line to change the wording.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ),
            if (edited)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: TextButton(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: _undoWording,
                  child: const Text('Undo my changes'),
                ),
              ),
          ]),
        ),
        const SizedBox(width: 8),
        IgnorePointer(
          ignoring: off,
          child: Opacity(
            opacity: off ? 0.4 : 1,
            child: Row(children: [
              HeadButton(
                icon: Icons.mail_outline,
                label: 'New email',
                compact: compact,
                onPressed: (_) => _email(summary),
              ),
              HeadButton(
                icon: Icons.description_outlined,
                label: 'Save as Word',
                compact: compact,
                onPressed: (_) => _word(summary),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                icon: const Icon(Icons.copy_outlined, size: 18),
                label: const Text('Copy'),
                onPressed: () async {
                  await _copy(summary);
                  _say('Copied. Paste it with ${keyHint('V')} in an email, a chat or a document.');
                },
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  void _say(String text, {(String, VoidCallback)? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(text),
        // One with a button stays until it is clicked away otherwise.
        persist: false,
        action: action == null ? null : SnackBarAction(label: action.$1, onPressed: action.$2),
      ));
  }

  /// With its headings, lists and table on Windows; as plain text elsewhere.
  Future<void> _copy(WorkSummary s) async {
    if (Theme.of(context).platform == TargetPlatform.windows) {
      final done = await PcWindow.copyFormatted(clipboardHtml(summaryHtml(s)), summaryPlain(s, newLine: '\r\n'));
      if (done) return;
    }
    await Clipboard.setData(ClipboardData(text: summaryPlain(s)));
  }

  Future<void> _email(WorkSummary s) async {
    final mail = summaryEmail(s);
    if (!mail.full) await _copy(s);
    var opened = false;
    try {
      opened = await launchUrl(mail.uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('New email: $e');
    }
    if (!opened) {
      if (mail.full) await _copy(s);
      _say('No mail app opened. The summary is copied, so you can paste it with ${keyHint('V')}.');
    } else if (!mail.full) {
      _say('The summary is too long to go into the email by itself. It is copied: paste it there with ${keyHint('V')}.');
    }
  }

  Future<void> _word(WorkSummary s) async {
    final name = summaryFileName(s);
    try {
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save as Word',
        fileName: name,
        bytes: summaryDocx(s),
        mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      );
      if (saved != null) _say('Saved the summary as a Word file');
    } catch (e) {
      _say('Saving failed: $e');
    }
  }

  // --- The wording ---

  void _reword(SummaryText t, String words) {
    final now = DateTime.now(), was = _look.editsFor(now);
    final text = words.trim();
    if (text == t.text.trim()) return;
    _set(_look.withEdits(now, {
      for (final e in was.entries)
        if (e.key != t.key) e.key: e.value,
      if (text != t.auto.trim()) t.key: text,
    }));
    if (text.isEmpty) _say('Taken out of the summary', action: ('Undo', () => _set(_look.withEdits(now, was))));
  }

  void _undoWording() {
    final now = DateTime.now(), was = _look.editsFor(now);
    _set(_look.withEdits(now, const {}));
    _say('Back to the words of the app', action: ('Undo', () => _set(_look.withEdits(now, was))));
  }

  // --- The summary itself ---

  Widget _sheet(BuildContext context, WorkSummary summary) {
    final scheme = Theme.of(context).colorScheme;
    final plain = TextStyle(fontSize: 14.5, height: 1.5, color: scheme.onSurface);
    final soft = plain.copyWith(color: scheme.onSurfaceVariant);

    Widget line(SummaryText t) {
      final style = switch (t.kind) {
        SummaryKind.title => plain.copyWith(fontSize: 24, height: 1.3, fontWeight: FontWeight.w600),
        SummaryKind.heading => plain.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
        SummaryKind.counts || SummaryKind.note => soft,
        SummaryKind.bullet || SummaryKind.paragraph => plain,
      };
      final words = _Wording(key: ValueKey(t.key), text: t, style: style, onSave: (v) => _reword(t, v));
      return switch (t.kind) {
        SummaryKind.heading => Padding(padding: const EdgeInsets.only(top: 16, bottom: 2), child: words),
        SummaryKind.bullet => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 5, 0),
              child: ExcludeSemantics(child: Text('•', style: plain)),
            ),
            Expanded(child: words),
          ]),
        SummaryKind.note => Padding(padding: const EdgeInsets.only(left: 18), child: words),
        _ => words,
      };
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(40, 32, 40, 34),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
            boxShadow: const [BoxShadow(color: Color(0x170A1E1A), blurRadius: 22, offset: Offset(0, 6))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final t in summary.texts) line(t),
            if (summary.time.isNotEmpty)
              Padding(padding: const EdgeInsets.fromLTRB(6, 4, 6, 0), child: _time(context, summary, plain)),
            if (summary.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 16, 6, 0),
                child: Text('Nothing to show for these days, categories and sections.', style: soft),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _time(BuildContext context, WorkSummary summary, TextStyle plain) {
    final scheme = Theme.of(context).colorScheme;
    final bold = plain.copyWith(fontSize: 13, fontWeight: FontWeight.w600);
    TableRow row(List<String> cells, TextStyle style, {bool line = true}) => TableRow(
          decoration: line ? BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant))) : null,
          children: [
            for (final c in cells)
              Padding(padding: const EdgeInsets.fromLTRB(0, 6, 10, 6), child: Text(c, style: style)),
          ],
        );
    return Table(
      columnWidths: const {0: FlexColumnWidth(2.2)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        row(timeHeads(summary), bold),
        for (final r in timeCells(summary)) row(r, plain),
        row(timeTotal(summary), bold, line: false),
      ],
    );
  }
}

/// A tick box with its words, the whole line to click.
class _Tick extends StatelessWidget {
  const _Tick({required this.label, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: SizedBox(
            height: 34,
            child: Row(children: [
              ExcludeFocus(
                child: SizedBox(
                  width: 28,
                  child: Checkbox(
                    value: on,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (_) => onTap(),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
          ),
        ),
      );
}

/// A piece of the summary: a click turns it into a text box. Enter or a click elsewhere keeps what
/// was typed, Escape leaves it as it was, and Shift with Enter starts a new line. Emptied, the line
/// goes out.
class _Wording extends StatefulWidget {
  const _Wording({super.key, required this.text, required this.style, required this.onSave});

  final SummaryText text;
  final TextStyle style;
  final ValueChanged<String> onSave;

  @override
  State<_Wording> createState() => _WordingState();
}

class _WordingState extends State<_Wording> {
  final _words = TextEditingController();
  late final _focus = FocusNode(onKeyEvent: _onKey)..addListener(_left);
  bool _typing = false, _over = false;

  @override
  void dispose() {
    _focus.dispose();
    _words.dispose();
    super.dispose();
  }

  void _start() {
    _words.value = TextEditingValue(
      text: widget.text.text,
      selection: TextSelection.collapsed(offset: widget.text.text.length),
    );
    setState(() => _typing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _left() {
    if (!_focus.hasFocus && _typing) _stop(save: true);
  }

  void _stop({required bool save}) {
    final typed = _words.text;
    setState(() => _typing = false);
    if (save) widget.onSave(typed);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || !_typing) return KeyEventResult.ignored;
    // Not while the keyboard is still putting a character together (Chinese, for example).
    if (_words.value.isComposingRangeValid && !_words.value.composing.isCollapsed) return KeyEventResult.ignored;
    final enter = e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (enter && HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    if (!enter && e.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    if (e is KeyDownEvent) _stop(save: enter);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = BorderRadius.circular(5);
    if (_typing) {
      return Container(
        decoration: BoxDecoration(
          borderRadius: shape,
          border: Border.all(color: scheme.primary),
          color: scheme.surface,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        child: TextField(
          controller: _words,
          focusNode: _focus,
          style: widget.style,
          minLines: 1,
          maxLines: null,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration.collapsed(hintText: 'Empty takes the line out'),
        ),
      );
    }
    final t = widget.text;
    return Semantics(
      button: true,
      hint: 'Change the wording',
      child: InkWell(
        borderRadius: shape,
        mouseCursor: SystemMouseCursors.text,
        onHover: (v) => setState(() => _over = v),
        onTap: _start,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(t.text, style: widget.style)),
            if (t.edited)
              Opacity(
                opacity: _over ? 1 : 0.55,
                child: Tooltip(
                  message: 'Back to "${t.auto}"',
                  child: InkWell(
                    borderRadius: shape,
                    onTap: () => widget.onSave(t.auto),
                    child: SizedBox(
                      width: 22,
                      height: min(22, (widget.style.fontSize ?? 14) * (widget.style.height ?? 1.4)),
                      child: Icon(Icons.undo, size: 16, color: scheme.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
