import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../dropbox.dart';
import '../google.dart';
import '../inbox_files.dart';
import '../input_parse.dart';
import '../location.dart';
import '../day_plan.dart' show describeLength;
import '../auto_plan.dart' show PlanPrefs;
import '../critical_path.dart' show Timing, TimingPrefs;
import '../ai_breakdown.dart' show AiPrefs;
import '../smart_lists.dart' show SmartListPrefs;
import '../week_widgets.dart';
import '../holidays.dart';
import '../models.dart';
import '../native.dart';
import '../store.dart';
import '../task_list.dart';
import '../places.dart';
import '../widgets/pc_settings.dart';
import '../widgets/update_box.dart';
import 'about_page.dart';
import 'archive_page.dart';
import 'backups_page.dart';
import 'kanban_page.dart';
import 'places_page.dart';
import 'side_panel.dart' show PanelSettingsPage;
import '../widgets/task_colors.dart';
import 'modes_page.dart';
import 'template_page.dart' show TemplatePage;
import 'work_import_page.dart' show importWorkMeetings;
import '../tags.dart';
import '../dock_views.dart' show dockViews;
import '../window_dock.dart';
import '../widgets/tag_widgets.dart';

/// Choices for the extra reminder before a task is due, in minutes.
const remindOptions = {0: 'At due time only', 15: '15 min before', 60: '1 hour before', 1440: '1 day before', 10080: '1 week before'};

/// How far back the Starred emails page looks (days; 0 = all).
const starredDaysOptions = {7: '1 week', 30: '1 month', 91: '3 months', 0: 'All'};

/// Item 70: how often Gmail is checked for email tasks while the app is open (minutes; 0 = off).
const emailCheckOptions = {0: 'Off', 30: 'Every 30 minutes', 60: 'Every hour', 120: 'Every 2 hours'};

/// Item 60: when the "Urgent?" hint shows, in days before the due date.
const urgentDaysOptions = {0: 'Off', 1: '1 day', 2: '2 days', 3: '3 days', 7: '1 week', 14: '2 weeks'};

/// Asks for a line of text, e.g. a category name.
Future<String?> askText(BuildContext context, String title, {String initial = ''}) {
  final field = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: field,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, field.text), child: const Text('OK')),
      ],
    ),
  );
}

/// Asks for several lines (one item per line), e.g. the steps of a template.
Future<List<String>?> askLines(BuildContext context, String title, {List<String> initial = const [], String hint = 'One step per line'}) {
  final field = TextEditingController(text: initial.join('\n'));
  return showDialog<List<String>>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: field,
        autofocus: true,
        minLines: 4,
        maxLines: 12,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(c, [for (final l in field.text.split('\n')) l.trim()].where((l) => l.isNotEmpty).toList()),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// Choices for how long closed tasks stay in the archive, in days (0 = forever).
const archiveKeepOptions = {0: 'Never', 30: '1 month', 90: '3 months', 180: '6 months', 365: '1 year'};

/// Choices for how far ahead to look in the calendar, in days.
const eventDaysOptions = {7: '1 week', 14: '2 weeks', 30: '1 month', 60: '2 months', 90: '3 months', 180: '6 months', 365: '1 year'};

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.store});

  final AppStore store;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final _key = TextEditingController(text: widget.store.dropboxAppKey);
  late final _gId = TextEditingController(text: widget.store.googleClientId);
  late final _gSecret = TextEditingController(text: widget.store.googleClientSecret);
  bool _gBusy = false;
  List<DeviceCalendar>? _calendars;

  AppStore get store => widget.store;
  AppData get data => store.data;

  @override
  void dispose() {
    _key.dispose();
    _gId.dispose();
    _gSecret.dispose();
    super.dispose();
  }

  int get _speedIndex {
    final h = data.hoursToRed;
    var best = 0;
    for (var i = 0; i < speedSteps.length; i++) {
      if ((speedSteps[i] - h).abs() < (speedSteps[best] - h).abs()) best = i;
    }
    return best;
  }

  void _set(VoidCallback change) {
    change();
    store.changed(settings: true);
  }

  Future<void> _connect() async {
    final key = _key.text.trim();
    if (key.isEmpty) return;
    store.dropboxAppKey = key;
    final client = DropboxClient(key);
    await launchUrl(client.authorizeUrl(), mode: LaunchMode.externalApplication);
    if (!mounted) return;
    final code = await showDialog<String>(
      context: context,
      builder: (c) {
        final field = TextEditingController();
        return AlertDialog(
          title: const Text('Paste the Dropbox code'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Approve access in the browser, then copy the code Dropbox shows and paste it here.'),
            TextField(controller: field, autofocus: true, decoration: const InputDecoration(labelText: 'Code')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, field.text), child: const Text('Connect')),
          ],
        );
      },
    );
    if (code == null || code.trim().isEmpty) return;
    try {
      await store.connectDropbox(client, code);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not connect: $e')));
      }
    }
  }

  /// Item 69: picks a device's saved settings from Dropbox and puts them on this one.
  Future<void> _restoreDevice() async {
    List<DeviceBackup> found;
    try {
      found = await store.deviceBackups();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not look: $e')));
      return;
    }
    if (!mounted) return;
    if (found.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No device settings saved in Dropbox yet. They are saved on each sync.')));
      return;
    }
    final fmt = DateFormat('d MMM HH:mm');
    final pick = await showDialog<DeviceBackup>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Restore settings from'),
        children: [
          for (final b in found)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, b),
              child: ListTile(
                title: Text('${b.device}${b.device == AppStore.deviceName ? ' (this kind of device)' : ''}'),
                subtitle: Text('Saved ${fmt.format(b.savedAt.toLocal())}: ${b.describe()}'),
              ),
            ),
        ],
      ),
    );
    if (pick == null) return;
    await store.restoreDeviceSettings(pick);
    _gId.text = store.googleClientId;
    _gSecret.text = store.googleClientSecret;
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Settings from ${pick.device} restored')));
  }

  /// Item 53: Google sign-in in the browser; the answer comes back to the app by itself.
  Future<void> _connectGoogle() async {
    final id = _gId.text.trim(), secret = _gSecret.text.trim();
    if (id.isEmpty || secret.isEmpty) return;
    store.googleClientId = id;
    store.googleClientSecret = secret;
    setState(() => _gBusy = true);
    try {
      // On iPad a switch to Safari would pause the app and the small sign-in server with it, so
      // the page opens in a Safari view inside the app instead, closed once the answer is in.
      final ios = Platform.isIOS;
      await store.connectGoogle(
          (url) => launchUrl(url, mode: ios ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication));
      if (ios) await closeInAppWebView();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not sign in: $e')));
      }
    } finally {
      if (mounted) setState(() => _gBusy = false);
    }
  }

  Widget _googleSection(AppData data) {
    final g = store.google;
    final hint = TextStyle(fontSize: 12, color: Theme.of(context).hintColor);
    if (!googleSupported) {
      return Text('Google sign-in is on the phone, iPad, Windows and Mac.', style: hint);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (g == null) ...[
        Text(
          'One-time setup (about 10 minutes, steps in docs/GOOGLE.md on GitHub): in Google Cloud make a project, '
          'turn on the Gmail API, set up the consent screen for just you and publish it, then create an OAuth '
          'client of type "Desktop app". Copy its client ID and secret here. They stay on this device.',
          style: hint,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _gId,
          decoration: const InputDecoration(labelText: 'Client ID', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _gSecret,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Client secret', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _gBusy ? null : _connectGoogle,
          icon: _gBusy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.login),
          label: Text(_gBusy ? 'Waiting for the browser…' : 'Sign in with Google'),
        ),
        const SizedBox(height: 8),
        Text('The app reads emails and changes their labels and stars. Google\'s screen says the permission also covers sending, but the app never sends or deletes mail.',
            style: hint),
      ] else ...[
        Text('Signed in as ${g.email ?? 'your Google account'}'),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: store.disconnectGoogle, child: const Text('Sign out')),
      ],
      const SizedBox(height: 8),
      ..._emailTasksSection(data, hint),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Starred emails: look back'),
        subtitle: const Text('How far back the Starred emails page looks.'),
        trailing: DropdownButton<int>(
          value: starredDaysOptions.containsKey(data.starredDays) ? data.starredDays : 30,
          items: [
            for (final e in starredDaysOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) => _set(() => data.starredDays = v ?? 30),
        ),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('After using a starred email'),
        subtitle: Text(data.starredAfter.label),
        trailing: PopupMenuButton<StarredAfter>(
          icon: const Icon(Icons.arrow_drop_down),
          onSelected: (v) => _set(() => data.starredAfter = v),
          itemBuilder: (_) => [for (final v in StarredAfter.values) PopupMenuItem(value: v, child: Text(v.label))],
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Line at the top of the list'),
        subtitle: const Text('"4 starred emails not yet tasks", checked when the app opens.'),
        value: data.starredLine,
        onChanged: (v) => _set(() => data.starredLine = v),
      ),
    ]);
  }

  /// Item 54: emails from allowed senders become tasks.
  List<Widget> _emailTasksSection(AppData data, TextStyle hint) {
    final weekAgo = DateTime.now().subtract(const Duration(days: 7));
    final ignored = [for (final i in store.ignoredEmails) if (i.message.date == null || i.message.date!.isAfter(weekAgo)) i];
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Email to tasks'),
        subtitle: const Text('An email from an allowed sender whose subject starts with "Task" (or that has the '
            'label "Task") becomes a task, for example "Task: Pay council tax friday #Home". Checked when the app '
            'opens and on each sync; the email is then labelled "Tasked".'),
        value: data.emailTasks,
        onChanged: (v) {
          _set(() => data.emailTasks = v);
          if (v) store.checkEmailTasks(force: true);
        },
      ),
      if (data.emailTasks) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Also check while the app is open'),
          subtitle: const Text('Opening the app or coming back to it always checks. This is for a computer that '
              'stays open all day (this device only).'),
          trailing: DropdownButton<int>(
            value: emailCheckOptions.containsKey(store.emailCheckMinutes) ? store.emailCheckMinutes : 0,
            items: [for (final e in emailCheckOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => store.setEmailCheckMinutes(v ?? 0),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Allowed senders'),
          subtitle: Text(data.allowedSenders.isEmpty
              ? 'None yet: no email can become a task'
              : data.allowedSenders.join(', ')),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            final lines = await askLines(context, 'Allowed senders',
                initial: data.allowedSenders,
                hint: 'One address per line. Write @example.com to allow a whole domain.');
            if (lines == null) return;
            _set(() => data.allowedSenders
              ..clear()
              ..addAll({for (final l in lines) if (l.trim().isNotEmpty) l.trim().toLowerCase()}));
          },
        ),
        Text('Emails from anyone else are never added. Gmail\'s own sender check (SPF or DKIM) must pass too, '
            'because the From line of an email can be faked.', style: hint),
        if (store.emailTasksNote != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(store.emailTasksNote!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        if (ignored.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('${ignored.length} ignored this week'),
            children: [
              for (final i in ignored)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(i.message.subject),
                  subtitle: Text('${i.message.from}\n${i.reason}'),
                  isThreeLine: true,
                  trailing: i.reason.startsWith('Not on')
                      ? TextButton(
                          onPressed: () => store.allowSender(i.message.address),
                          child: const Text('Allow this sender'))
                      : null,
                ),
            ],
          ),
        const SizedBox(height: 8),
      ],
    ];
  }

  Future<void> _editCategory(TaskCategory c) async {
    final name = TextEditingController(text: c.name);
    final keywords = TextEditingController(text: c.keywords.join(', '));
    final stages = data.stages;
    var board = c.boardByDefault;
    var stageId = data.stage(c.boardStage)?.id ?? stages.firstOrNull?.id;
    var steps = c.stepsOnBoard;
    var dayPlan = c.dayPlan;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInner) => AlertDialog(
          title: const Text('Category'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
              const SizedBox(height: 12),
              TextField(
                controller: keywords,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Keywords',
                  helperText: 'Separated by commas. A new task with one of these words always goes here.',
                  helperMaxLines: 2,
                ),
              ),
              if (stages.isNotEmpty) ...[
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('New tasks go on the board'),
                  subtitle: const Text('Also when a task is moved into this category'),
                  value: board,
                  onChanged: (v) => setInner(() => board = v),
                ),
                if (board) ...[
                  Row(children: [
                    const Text('Stage'),
                    const SizedBox(width: 16),
                    Expanded(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: stageId,
                        items: [for (final s in stages) DropdownMenuItem(value: s.id, child: Text(s.name))],
                        onChanged: (v) => setInner(() => stageId = v),
                      ),
                    ),
                  ]),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Steps on the board too'),
                    value: steps,
                    onChanged: (v) => setInner(() => steps = v ?? false),
                  ),
                ],
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Its tasks go on the Day plan'),
                subtitle: const Text('They wait in the "To plan" tray until you give them a time'),
                value: dayPlan,
                onChanged: (v) => setInner(() => dayPlan = v),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (name.text.trim().isNotEmpty) store.renameCategory(c, name.text);
    store.setKeywords(c, keywords.text.split(','));
    final turnedOn = board && !c.boardByDefault;
    store.setCategoryBoard(c, on: board, stageId: stageId, steps: steps);
    if (dayPlan != c.dayPlan) store.setCategoryDayPlan(c, dayPlan);
    final off = store.offBoardIn(c);
    if (!turnedOn || off.isEmpty || !mounted) return;
    final all = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('Put your ${off.length} open ${c.name} task${off.length == 1 ? '' : 's'} on the board now?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Only new ones')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Put them on')),
        ],
      ),
    );
    if (all == true) store.boardAllIn(c);
  }

  /// Item 60: the matrix box names and the "Urgent?" hint.
  List<Widget> _matrixSection(AppData data) => [
        _heading('Matrix'),
        Text('Only tasks you put on the matrix show there. Tap a box to rename it.',
            style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
        for (final b in MatrixBox.values)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.grid_view),
            title: Text(data.boxName(b)),
            subtitle: Text(b.meaning),
            onTap: () async {
              final n = await askText(context, 'Name for "${b.meaning}"', initial: data.boxName(b));
              if (n != null) store.setBoxName(b, n);
            },
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.priority_high),
          title: const Text('"Urgent?" hint'),
          subtitle: const Text('On a task in a not-urgent box when its due date is close'),
          trailing: DropdownButton<int>(
            value: urgentDaysOptions.containsKey(data.urgentDays) ? data.urgentDays : 0,
            items: [for (final e in urgentDaysOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => store.setUrgentDays(v ?? 0),
          ),
        ),
      ];

  /// Item 64: every word the add box understands, in one place.
  List<Widget> _quickWordsSection(AppData data) {
    final hint = TextStyle(fontSize: 12, color: Theme.of(context).hintColor);
    final cats = data.categories.map((c) => '#${c.name.toLowerCase().replaceAll(' ', '')}').join(', ');
    return [
      _heading('Quick-add words'),
      Text('Words you can type in the add box. They come off the task name.', style: hint),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.tag),
        title: const Text('#category'),
        subtitle: Text(cats.isEmpty ? 'Puts it in that category (add categories above)' : 'Puts it in that category: $cats'),
      ),
      // Item 107.
      const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.sell_outlined),
        title: Text('#tag'),
        subtitle: Text('Any other #word becomes a tag, e.g. #meeting #coding. A task can have several.'),
      ),
      const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.event_outlined),
        title: Text('Dates and times'),
        subtitle: Text('today, tomorrow, friday, next week, 20 nov, 3pm, in 2 days'),
      ),
      for (final w in QuickWord.values)
        Builder(builder: (context) {
          final word = quickWord(data, w);
          final what = w.box == null ? w.what : '${w.what} ${data.boxName(w.box!)}';
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bolt_outlined),
            title: Text(word == null ? 'Off' : '!$word',
                style: TextStyle(color: word == null ? Theme.of(context).disabledColor : null)),
            subtitle: Text(what),
            onTap: word == null
                ? null
                : () async {
                    final n = await askText(context, 'Word for: $what', initial: word);
                    if (n == null) return;
                    store.setQuickWord(w.id, n.trim().isEmpty ? null : n);
                  },
            trailing: Switch(
              value: word != null,
              onChanged: (on) => store.setQuickWord(w.id, on ? null : ''),
            ),
          );
        }),
    ];
  }

  Future<void> _loadCalendars() async {
    if (!await Native.requestCalendarAccess()) return;
    final cals = await Native.calendars();
    if (mounted) setState(() => _calendars = cals);
  }

  Future<TimeOfDay?> _pickTime(int minutes) =>
      showTimePicker(context: context, initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60));

  static const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  static String _time(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  /// Item 114 B: estimates, morning brief and wrap up.
  List<Widget> _helperSettings() {
    final hint = TextStyle(fontSize: 12.5, color: Theme.of(context).hintColor);
    String describe(DailyAt d, {bool end = false}) {
      final scheduled = d.follow && data.modeSchedule.isNotEmpty;
      if (scheduled) {
        return end
            ? 'At ${_time(d.at)} or when your scheduled focus modes end, on days that have one'
            : 'At ${_time(d.at)} on days with a scheduled focus mode';
      }
      final days = d.days.length == 7
          ? 'every day'
          : d.days.length == 5 && DailyAt.weekdays.containsAll(d.days)
              ? 'weekdays'
              : (d.days.toList()..sort()).map((x) => _weekdays[x - 1].substring(0, 3)).join(', ');
      return 'At ${_time(d.at)}, $days';
    }

    Widget daily(String name, IconData icon, String title, String about, DailyAt d, void Function(DailyAt) set,
        {bool end = false}) {
      final on = data.helperOn(name);
      return Column(children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: Icon(icon),
          title: Text(title),
          subtitle: Text(on ? describe(d, end: end) : about),
          value: on,
          onChanged: (v) => store.setHelper(name, v),
        ),
        if (on)
          Padding(
            padding: const EdgeInsets.only(left: 56),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                ActionChip(
                  avatar: const Icon(Icons.schedule, size: 18),
                  label: Text(_time(d.at)),
                  onPressed: () async {
                    final t = await _pickTime(d.at);
                    if (t != null) _set(() => set(DailyAt(at: t.hour * 60 + t.minute, days: d.days, follow: d.follow)));
                  },
                ),
                if (!(d.follow && data.modeSchedule.isNotEmpty))
                  for (var i = 1; i <= 7; i++)
                    FilterChip(
                      label: Text(_weekdays[i - 1].substring(0, 2)),
                      selected: d.days.contains(i),
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (v) => _set(() => set(DailyAt(
                          at: d.at, days: v ? {...d.days, i} : ({...d.days}..remove(i)), follow: d.follow))),
                    ),
              ]),
              if (data.modeSchedule.isNotEmpty)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Follow my focus mode schedule'),
                  value: d.follow,
                  onChanged: (v) => _set(() => set(DailyAt(at: d.at, days: d.days, follow: v))),
                ),
            ]),
          ),
      ]);
    }

    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.timer_outlined),
        title: const Text('Learn from my estimates'),
        subtitle: const Text('Keeps how long tasks with a "How long" really took, and shows how good the guesses are '
            'on the Statistics page'),
        value: data.helperOn(Helper.learnEstimates),
        onChanged: (v) => store.setHelper(Helper.learnEstimates, v),
      ),
      if (data.helperOn(Helper.learnEstimates))
        Padding(
          padding: const EdgeInsets.only(left: 56),
          child: Row(children: [
            Expanded(child: Text('Ask how long it took', style: hint)),
            DropdownButton<String>(
              value: data.askActual,
              items: const [
                DropdownMenuItem(value: 'always', child: Text('Every time')),
                DropdownMenuItem(value: 'unrecorded', child: Text('Only if nothing was timed')),
                DropdownMenuItem(value: 'never', child: Text('Never (use the timed time)')),
              ],
              onChanged: (v) => _set(() => data.askActual = v ?? 'always'),
            ),
          ]),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.auto_awesome),
        title: const Text('Plan my day'),
        subtitle: const Text('A button on the Day plan that fills the free time between meetings with what matters most; '
            'you check it before keeping it'),
        value: data.helperOn(Helper.planMyDay),
        onChanged: (v) => store.setHelper(Helper.planMyDay, v),
      ),
      if (data.helperOn(Helper.planMyDay))
        Padding(
          padding: const EdgeInsets.only(left: 56),
          child: Column(children: [
            Row(children: [
              Expanded(child: Text('Leave free', style: hint)),
              DropdownButton<double>(
                value: const [0.0, 0.1, 0.15, 0.2, 0.3].contains(data.planLeaveFree) ? data.planLeaveFree : 0.15,
                items: [
                  for (final f in const [0.0, 0.1, 0.15, 0.2, 0.3])
                    DropdownMenuItem(value: f, child: Text(f == 0 ? 'Nothing' : '${(f * 100).round()}% of the free time')),
                ],
                onChanged: (v) => _set(() => data.planLeaveFree = v ?? 0.15),
              ),
            ]),
            Row(children: [
              Expanded(child: Text('Keep lunch free', style: hint)),
              TextButton(
                onPressed: () async {
                  final t = await _pickTime(data.lunchStart ?? 12 * 60);
                  if (t != null) _set(() => data.lunchStart = t.hour * 60 + t.minute);
                },
                child: Text(data.lunchStart == null
                    ? 'No'
                    : '${_time(data.lunchStart!)} to ${_time(data.lunchStart! + data.lunchMinutes)}'),
              ),
              if (data.lunchStart != null)
                IconButton(
                  tooltip: 'No lunch break',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => _set(() => data.lunchStart = null),
                ),
            ]),
            // Item 120.
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Split long tasks'),
              subtitle: const Text('Something longer than any free stretch goes over several, and over the next days if needed'),
              value: data.planSplit,
              onChanged: (v) => _set(() => data.planSplit = v),
            ),
            if (data.planSplit)
              Row(children: [
                Expanded(child: Text('Shortest block', style: hint)),
                DropdownButton<int>(
                  value: const [15, 30, 45, 60, 90].contains(data.planMinBlock) ? data.planMinBlock : 30,
                  items: [
                    for (final m in const [15, 30, 45, 60, 90]) DropdownMenuItem(value: m, child: Text('$m min')),
                  ],
                  onChanged: (v) => _set(() => data.planMinBlock = v ?? 30),
                ),
              ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Several steps of a task'),
              subtitle: const Text('Off: only the next open step of each task goes on a day'),
              value: data.planManySteps,
              onChanged: (v) => _set(() => data.planManySteps = v),
            ),
          ]),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.my_location_outlined),
        title: const Text('What should I do now?'),
        subtitle: const Text('A top bar button (and a widget) that picks one task or step for the time you have'),
        value: data.helperOn(Helper.whatNow),
        onChanged: (v) => store.setHelper(Helper.whatNow, v),
      ),
      if (data.helperOn(Helper.whatNow))
        Padding(
          padding: const EdgeInsets.only(left: 56),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Use where I am'),
            subtitle: const Text('Tasks at the saved place you\'re at go first; ones for somewhere else wait'),
            value: data.nowUsesPlace,
            onChanged: (v) => _set(() => data.nowUsesPlace = v),
          ),
        ),
      daily(Helper.morningBrief, Icons.wb_sunny_outlined, 'Morning brief',
          'A notification each morning with the day\'s meetings, plan and what is due', data.briefAt, (v) => data.briefAt = v),
      daily(Helper.wrapUp, Icons.nightlight_outlined, 'Wrap up the day',
          'A notification at the end of the day to move on what is left (also in the ⋮ menu)', data.wrapAt,
          (v) => data.wrapAt = v,
          end: true),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.route_outlined),
        title: const Text('Critical path and timing'),
        subtitle: const Text('On the Gantt chart: the critical path button, tap a bar to say when it should happen, '
            'and Plan back from the due date'),
        value: data.helperOn(Helper.criticalPath),
        onChanged: (v) => store.setHelper(Helper.criticalPath, v),
      ),
      if (data.helperOn(Helper.criticalPath))
        Padding(
          padding: const EdgeInsets.only(left: 56),
          child: Row(children: [
            Expanded(child: Text('New tasks and steps', style: hint)),
            DropdownButton<Timing>(
              value: data.newTiming,
              items: [
                for (final x in Timing.values) DropdownMenuItem(value: x, child: Text(x.label)),
              ],
              onChanged: (v) => _set(() => data.newTiming = v ?? Timing.asap),
            ),
          ]),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.fact_check_outlined),
        title: const Text('Weekly review screen'),
        subtitle: const Text('Last week, what slipped, what is ageing or stalled, and next week, one pile at a time. '
            'Opens from the weekly review notification (Reminders) or the ⋮ menu'),
        value: data.helperOn(Helper.weeklyReview),
        onChanged: (v) => store.setHelper(Helper.weeklyReview, v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.view_timeline_outlined),
        title: const Text('Project templates'),
        subtitle: Text('Templates with timed steps and links; New from template in the ⋮ menu · '
            '${data.templates.length} template${data.templates.length == 1 ? '' : 's'}'),
        value: data.helperOn(Helper.projectTemplates),
        onChanged: (v) => store.setHelper(Helper.projectTemplates, v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.auto_awesome_outlined),
        title: const Text('AI step breakdown'),
        subtitle: const Text('A ✨ button by a task\'s steps asks Claude or your own Ollama model for steps. '
            'Only the title, notes, category, due date, step names and the line about you are sent'),
        value: data.helperOn(Helper.aiBreakdown),
        onChanged: (v) => store.setHelper(Helper.aiBreakdown, v),
      ),
      if (data.helperOn(Helper.aiBreakdown)) ..._aiSettings(),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.playlist_add_check),
        title: const Text('My lists'),
        subtitle: Text('Saved mixes of filters in the ☰ menu, also on the board and matrix · '
            '${data.smartLists.length} list${data.smartLists.length == 1 ? '' : 's'}'),
        value: data.helperOn(Helper.smartLists),
        onChanged: (v) => store.setHelper(Helper.smartLists, v),
      ),
    ];
  }

  /// Item 114 G: which AI, the Claude key (kept on this device only) or the Ollama address.
  List<Widget> _aiSettings() {
    final hint = Theme.of(context).textTheme.bodySmall;
    Future<void> text(String title, String initial, void Function(String) set) async {
      final v = await askText(context, title, initial: initial);
      if (v != null) _set(() => set(v));
    }

    return [
      Padding(
        padding: const EdgeInsets.only(left: 56),
        child: Row(children: [
          Expanded(child: Text('Use', style: hint)),
          DropdownButton<String>(
            value: data.aiProvider,
            items: const [
              DropdownMenuItem(value: 'claude', child: Text('Claude (your API key)')),
              DropdownMenuItem(value: 'ollama', child: Text('Ollama (home network)')),
            ],
            onChanged: (v) => _set(() => data.aiProvider = v ?? 'claude'),
          ),
        ]),
      ),
      if (data.aiProvider == 'claude')
        ListTile(
          contentPadding: const EdgeInsets.only(left: 56),
          title: const Text('Claude API key'),
          subtitle: Text(store.claudeKey.isEmpty
              ? 'Not set. Get one at console.anthropic.com. Kept on this device only, never in backups'
              : 'Set (…${store.claudeKey.substring(store.claudeKey.length < 4 ? 0 : store.claudeKey.length - 4)}). Kept on this device only'),
          trailing: const Icon(Icons.key_outlined),
          onTap: () async {
            final v = await _askKey();
            if (v == null) return;
            setState(() => store.claudeKey = v.trim());
            await store.saveDeviceSettings();
          },
        )
      else ...[
        ListTile(
          contentPadding: const EdgeInsets.only(left: 56),
          title: const Text('Ollama address'),
          subtitle: Text(data.ollamaUrl.isEmpty
              ? 'Not set, e.g. http://192.168.1.20:11434. Ollama must listen on the network (OLLAMA_HOST=0.0.0.0) '
                  'and you need to be on the same Wi-Fi'
              : data.ollamaUrl),
          onTap: () => text('Ollama address', data.ollamaUrl, (v) => data.ollamaUrl = v),
        ),
        ListTile(
          contentPadding: const EdgeInsets.only(left: 56),
          title: const Text('Ollama model'),
          subtitle: Text(data.ollamaModel),
          onTap: () => text('Ollama model', data.ollamaModel, (v) => data.ollamaModel = v.isEmpty ? 'llama3.1' : v),
        ),
      ],
      ListTile(
        contentPadding: const EdgeInsets.only(left: 56),
        title: const Text('About me'),
        subtitle: Text(data.aiAbout.isEmpty ? 'Optional, e.g. "Data analyst in supply chain", so the steps fit your work' : data.aiAbout),
        onTap: () => text('About me', data.aiAbout, (v) => data.aiAbout = v),
      ),
    ];
  }

  Future<String?> _askKey() {
    final field = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Claude API key'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: field,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(hintText: 'sk-ant-…'),
          ),
          const SizedBox(height: 8),
          const Text('Leave empty and press Save to remove the key.'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, field.text), child: const Text('Save')),
        ],
      ),
    );
  }

  /// Item 115: the week and month widgets and their two clocks.
  /// Item 118.
  List<Widget> _holidaySettings() {
    Widget use(HolidayUse v, ValueChanged<HolidayUse> set) => DropdownButton<HolidayUse>(
          value: v,
          items: const [
            DropdownMenuItem(value: HolidayUse.off, child: Text('Off')),
            DropdownMenuItem(value: HolidayUse.show, child: Text('Only show')),
            DropdownMenuItem(value: HolidayUse.skip, child: Text('Days off')),
          ],
          onChanged: (x) => _set(() => set(x ?? v)),
        );
    return [
      _heading('Public holidays'),
      Text(
        'Days off are left out like weekends: by the Gantt chart, by repeats that skip weekends, and by the weekly '
        'review. The calendar, Day plan, Gantt chart and week widgets show their names.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('New Zealand'),
        trailing: use(data.nzHolidayUse, (v) => data.nzHolidayUse = v),
      ),
      if (data.nzHolidayUse != HolidayUse.off)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Anniversary day'),
          subtitle: Text(nzRegions[data.nzRegion] ?? nzRegions['']!),
          onTap: () async {
            final v = await showDialog<String>(
              context: context,
              builder: (c) => SimpleDialog(
                title: const Text('Region'),
                children: [
                  for (final e in nzRegions.entries)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(c, e.key),
                      child: Text('${e.value}${e.key == data.nzRegion ? '  ✓' : ''}'),
                    ),
                ],
              ),
            );
            if (v != null) _set(() => data.nzRegion = v);
          },
        ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('China'),
        subtitle: Text('Official dates up to $cnAnnouncedUntil; later years are the usual days, marked expected'),
        trailing: use(data.cnHolidayUse, (v) => data.cnHolidayUse = v),
      ),
    ];
  }

  List<Widget> _weekWidgetSettings() {
    final hint = Theme.of(context).textTheme.bodySmall;
    final zone = clockCities.where((c) => c.zone == data.clockZone).firstOrNull;
    return [
      _heading('Week widgets and clocks'),
      Text('For the Month + week, Busy month + week, Week board, Busy week board, Week load and Week by day '
          'widgets. Each widget follows a focus mode, chosen when you place it (long-press it to change).', style: hint),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Show two clocks'),
        subtitle: const Text('Your time and a second city\'s, along the top'),
        value: data.clocksOn,
        onChanged: (v) => _set(() => data.clocksOn = v),
      ),
      if (data.clocksOn) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Your clock is called'),
          subtitle: Text(data.clockHome.isEmpty ? 'Your phone\'s time zone city (e.g. Auckland)' : data.clockHome),
          onTap: () async {
            final v = await askText(context, 'Name for your clock (empty = time zone city)', initial: data.clockHome);
            if (v != null) _set(() => data.clockHome = v);
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Second clock is called'),
          subtitle: Text(data.clockCity),
          onTap: () async {
            final v = await askText(context, 'Name for the second clock', initial: data.clockCity);
            if (v != null && v.trim().isNotEmpty) _set(() => data.clockCity = v);
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Second clock\'s time zone'),
          subtitle: Text(zone == null ? data.clockZone : '${zone.area} (${zone.zone})'),
          onTap: () async {
            final picked = await showDialog<ClockCity>(
              context: context,
              builder: (c) => SimpleDialog(
                title: const Text('Time zone'),
                children: [
                  for (final z in clockCities)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(c, z),
                      child: Text('${z.area}${z.zone == data.clockZone ? '  ✓' : ''}'),
                    ),
                ],
              ),
            );
            if (picked == null) return;
            _set(() {
              // Keep a name of your own; otherwise take the zone's city.
              final own = !clockCities.any((z) => z.name == data.clockCity);
              data.clockZone = picked.zone;
              if (!own) data.clockCity = picked.name;
            });
          },
        ),
      ],
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Which week'),
        trailing: DropdownButton<String>(
          value: data.weekShown,
          items: const [
            DropdownMenuItem(value: 'next7', child: Text('Next 7 days')),
            DropdownMenuItem(value: 'monday', child: Text('Monday to Sunday')),
          ],
          onChanged: (v) => _set(() => data.weekShown = v ?? 'next7'),
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Leave out Saturday and Sunday'),
        value: data.weekNoWeekend,
        onChanged: (v) => _set(() => data.weekNoWeekend = v),
      ),
    ];
  }

  /// Item 101: the Day plan.
  List<Widget> _dayPlanSettings() {
    final d = data.dayPlan;
    String hm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
    Future<int?> pick(int m) async {
      final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
      return t == null ? null : t.hour * 60 + t.minute;
    }

    Widget range(String title, String sub, int a, int b, void Function(int, int) set) => ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: Text(sub),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            TextButton(
              onPressed: () async {
                final v = await pick(a);
                if (v != null && v < b) _set(() => set(v, b));
              },
              child: Text(hm(a)),
            ),
            const Text('–'),
            TextButton(
              onPressed: () async {
                final v = await pick(b);
                if (v != null && v > a) _set(() => set(a, v));
              },
              child: Text(hm(b)),
            ),
          ]),
        );

    Widget minutes(String title, String sub, int? value, List<int?> options, String Function(int?) label, void Function(int?) set) =>
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: Text(sub),
          trailing: DropdownButton<int?>(
            value: options.contains(value) ? value : options.first,
            items: [for (final o in options) DropdownMenuItem(value: o, child: Text(label(o)))],
            onChanged: (v) => _set(() => set(v)),
          ),
        );

    return [
      _heading('Day plan'),
      const Text('The Calendar\'s Day mode: tasks and steps with a planned time, as blocks as long as they take.'),
      range('Hours shown', 'Things planned outside them still show', d.dayStart, d.dayEnd, (a, b) {
        d.dayStart = a;
        d.dayEnd = b;
      }),
      range('Working hours', 'Free time and how full a day is', d.workStart, d.workEnd, (a, b) {
        d.workStart = a;
        d.workEnd = b;
      }),
      minutes('Time steps', 'Moving and stretching snap to this', d.snap, const [5, 10, 15, 30], (m) => '$m min',
          (v) => d.snap = v ?? 15),
      minutes('Gap after each block', 'A planned time can set its own', d.gap, const [null, 0, 5, 10, 15, 30],
          (m) => m == null ? 'Same as time steps' : m == 0 ? 'None' : '$m min', (v) => d.gap = v),
      minutes('Length when none is set', 'A task\'s "Time needed" comes first', d.length, const [15, 30, 45, 60, 90, 120],
          (m) => describeLength(m!), (v) => d.length = v ?? 30),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Tray: tasks due that day'),
        subtitle: const Text('In the "To plan" tray until given a time'),
        value: d.trayDue,
        onChanged: (v) => _set(() => d.trayDue = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Tray: Gantt work for that day'),
        subtitle: const Text('Tasks whose Gantt bar covers the day'),
        value: d.trayGantt,
        onChanged: (v) => _set(() => d.trayGantt = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Tray: In progress cards'),
        subtitle: const Text('From the Kanban board'),
        value: d.trayInProgress,
        onChanged: (v) => _set(() => d.trayInProgress = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Tray: all other open tasks'),
        subtitle: const Text('Due later or with no date, so you can plan them early'),
        value: d.trayAll,
        onChanged: (v) => _set(() => d.trayAll = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Hidden categories leave a strip'),
        subtitle: const Text('A faint "Hidden" strip keeps their time, so free time isn\'t overstated'),
        value: d.hiddenStrip,
        onChanged: (v) => _set(() => d.hiddenStrip = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Show calendar events'),
        subtitle: const Text('Your phone\'s events show in grey and count as busy time (the calendars chosen under Calendar events)'),
        value: d.showEvents,
        onChanged: (v) => _set(() => d.showEvents = v),
      ),
      if (Native.supported)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.work_outline),
          title: const Text('Work meetings from a photo'),
          subtitle: Text(widget.store.data.workMeetings.isEmpty
              ? 'Photograph your Outlook calendar (Work week view) and its meetings show in blue'
              : '${widget.store.data.workMeetings.length} saved. Tap to import again'),
          trailing: widget.store.data.workMeetings.isEmpty
              ? null
              : TextButton(
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Remove all work meetings?'),
                        content: const Text('Tasks linked to them keep their place in the list but lose the planned time.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove all')),
                        ],
                      ),
                    );
                    if (ok == true) setState(widget.store.clearWork);
                  },
                  child: const Text('Remove all'),
                ),
          onTap: () async {
            await importWorkMeetings(context, widget.store);
            if (mounted) setState(() {});
          },
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Remind me when a planned time starts'),
        value: d.remindStart,
        onChanged: (v) => _set(() => d.remindStart = v),
      ),
    ];
  }

  /// Item 123: the list Task Blocks gives Window Dock (Windows only).
  List<Widget> _windowDockSettings() {
    final lists = data.smartLists;
    final listId = lists.any((l) => l.id == store.dockList) ? store.dockList! : '';
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.view_sidebar_outlined),
        title: const Text('Show my tasks on Window Dock'),
        subtitle: const Text('A short list at the side of the screen. Click a task there to open it, or tick it off '
            'without opening Task Blocks.'),
        value: store.dockOn,
        onChanged: (v) => store.setDock(on: v),
      ),
      if (store.dockOn) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('What to show'),
          subtitle: Text(listId.isEmpty
              ? 'Key tasks: late, due today and starred, filled up from What should I do now'
              : 'A smart list'),
          trailing: DropdownButton<String>(
            value: listId,
            items: [
              const DropdownMenuItem(value: '', child: Text('Key tasks')),
              for (final l in lists) DropdownMenuItem(value: l.id, child: Text('${l.emoji} ${l.name}')),
            ],
            onChanged: (v) => v == null || v.isEmpty ? store.setDock(keyTasks: true) : store.setDock(list: v),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('How many at most'),
          trailing: DropdownButton<int>(
            value: store.dockMax,
            items: [
              for (var n = dockMinLimit; n <= dockMaxLimit; n++) DropdownMenuItem(value: n, child: Text('$n')),
            ],
            onChanged: (v) => store.setDock(max: v),
          ),
        ),
      ],
      const SizedBox(height: 12),
      Text('Views', style: Theme.of(context).textTheme.titleSmall),
      const Text('Pick one on the dock for the card that opens when you point at the Task Blocks button.'),
      for (final v in dockViews)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(v.name),
          subtitle: Text(v.about),
          value: !store.dockViewsOff.contains(v.id),
          onChanged: (on) => store.setDockView(v.id, on),
        ),
      const SizedBox(height: 4),
      const Text('While any of these is on, Dropbox is checked every 5 minutes for changes from your other devices.'),
    ];
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final idx = _speedIndex;
        final connected = store.dropbox != null;
        final sample = DateTime.now();
        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            // Item 126: updates, on Windows.
            if (store.updater case final u?) ...[
              _heading('This version'),
              UpdateBox(updater: u),
              const Divider(height: 40),
            ],
            // Item 131: this PC's reminders and window.
            if (store.pc case final pc?) ...[
              PcSettings(pc: pc),
              const Divider(height: 40),
            ],
            // Item 114: one switch per helper; off hides it everywhere and keeps what it had.
            _heading('Smart helpers'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.view_agenda_outlined),
              title: const Text('Simple view'),
              subtitle: const Text('A button on the task list that shows just big task cards with their steps '
                  'under them, for reading only (no dragging or ticking)'),
              value: data.helperOn(Helper.simpleView),
              onChanged: (v) => store.setHelper(Helper.simpleView, v),
            ),
            ..._helperSettings(),
            const Divider(height: 40),
            _heading('Colour speed'),
            Text('Tasks go from green to red in ${describeHours(speedSteps[idx])}.'),
            Slider(
              value: idx.toDouble(),
              min: 0,
              max: (speedSteps.length - 1).toDouble(),
              divisions: speedSteps.length - 1,
              label: describeHours(speedSteps[idx]),
              onChanged: (v) => _set(() => data.hoursToRed = speedSteps[v.round()]),
            ),
            // Preview of the colour a task has at each fifth of the way to red.
            Row(children: [
              for (var i = 0; i <= 5; i++)
                Expanded(
                  child: Container(
                    height: 22,
                    color: ageColor(
                      Task(id: '', title: '', createdAt: sample.subtract(
                          Duration(minutes: (data.hoursToRed * 60 * i / 5).round()))),
                      data.hoursToRed,
                      now: sample,
                    ),
                  ),
                ),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Colour by due date'),
              subtitle: const Text('Tasks with a due date turn red as the due date gets closer, '
                  'instead of by the speed above.'),
              value: data.colourByDue,
              onChanged: (v) => _set(() => data.colourByDue = v),
            ),
            const Divider(height: 40),
            _heading('List'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Sort by'),
              subtitle: Text(data.sort == ListSort.manual
                  ? 'Drag the handle on a task to move it.'
                  : 'Drag the handle on a task to move it. What a drag does is set just below.'),
              trailing: DropdownButton<ListSort>(
                value: data.sort,
                items: [
                  for (final e in sortLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => _set(() => data.sort = v ?? ListSort.due),
              ),
            ),
            if (data.sort != ListSort.manual)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('When you drag a task'),
                subtitle: Text(switch (data.dragInSort) {
                  DragInSort.auto => 'Into another category: it changes category and the list stays sorted. '
                      'Within its category: switches to hand-made order, keeping the order you see.',
                  DragInSort.handMade => 'Every drag switches to hand-made order, keeping the order you see.',
                  DragInSort.keepSort => 'The list always stays sorted. Dragging into another category '
                      'changes the category; the task then goes where the sort puts it.',
                }),
                trailing: DropdownButton<DragInSort>(
                  value: data.dragInSort,
                  items: const [
                    DropdownMenuItem(value: DragInSort.auto, child: Text('Keep sort across categories')),
                    DropdownMenuItem(value: DragInSort.handMade, child: Text('Switch to hand-made')),
                    DropdownMenuItem(value: DragInSort.keepSort, child: Text('Always keep sort')),
                  ],
                  onChanged: (v) => _set(() => data.dragInSort = v ?? DragInSort.auto),
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Starred at the top'),
              subtitle: const Text('Starred tasks come first, in the order above.'),
              value: data.starredTop,
              onChanged: (v) => _set(() => data.starredTop = v),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ticking a repeating task off early'),
              subtitle: Text('${switch (data.earlyTick) {
                EarlyTick.keepDate => 'More than half a round before it is due (a monthly task three weeks early): '
                    'the next one is still due on the same date.',
                EarlyTick.fromTick => 'More than half a round before it is due: the next one is a round after '
                    'the day you ticked it.',
                EarlyTick.moveOn => 'The next one is always a round after the due date, however early you tick it.',
              }} Ticked closer to the date (a weekly task the day before), it moves on to the next round. '
                  'Repeats counted from when done are not affected.'),
              trailing: DropdownButton<EarlyTick>(
                value: data.earlyTick,
                items: const [
                  DropdownMenuItem(value: EarlyTick.keepDate, child: Text('Keep the date')),
                  DropdownMenuItem(value: EarlyTick.fromTick, child: Text('Count from the tick')),
                  DropdownMenuItem(value: EarlyTick.moveOn, child: Text('Always move on')),
                ],
                onChanged: (v) => _set(() => data.earlyTick = v ?? EarlyTick.keepDate),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Quick filters above the list'),
              subtitle: const Text('All, Today, Next 7 days, Next 2 weeks, Next 30 days, Overdue, Starred, No date. '
                  'Each device remembers its own choice.'),
              value: data.showQuickFilters,
              onChanged: (v) => _set(() => data.showQuickFilters = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Group by category'),
              subtitle: const Text('Show a bold heading for each category with its tasks underneath. '
                  'Tap a heading to collapse it; drag a task under another heading to move it.'),
              value: data.groupByCategory,
              onChanged: (v) => _set(() => data.groupByCategory = v),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto category'),
              subtitle: const Text('For a new task with no #tag: learn from tasks already filed and from '
                  'category keywords. Everything stays on this device.'),
              trailing: DropdownButton<AutoCategory>(
                value: data.autoCategory,
                items: const [
                  DropdownMenuItem(value: AutoCategory.off, child: Text('Off')),
                  DropdownMenuItem(value: AutoCategory.suggest, child: Text('Suggest')),
                  DropdownMenuItem(value: AutoCategory.apply, child: Text('Apply')),
                ],
                onChanged: (v) => _set(() => data.autoCategory = v ?? AutoCategory.suggest),
              ),
            ),
            const Divider(height: 40),
            ..._holidaySettings(),
            const Divider(height: 40),
            _heading('Gantt chart'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Count weekends'),
              subtitle: const Text('When a task "takes" a number of days, weekends and public holidays count. '
                  'Each task can say otherwise.'),
              value: data.ganttWeekends,
              onChanged: (v) => _set(() => data.ganttWeekends = v),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('When a task moves later'),
              subtitle: const Text('The tasks after it that would start too early'),
              trailing: DropdownButton<GanttPush>(
                value: data.ganttPush,
                items: const [
                  DropdownMenuItem(value: GanttPush.ask, child: Text('Ask')),
                  DropdownMenuItem(value: GanttPush.always, child: Text('Move them too')),
                  DropdownMenuItem(value: GanttPush.never, child: Text('Leave them')),
                ],
                onChanged: (v) => _set(() => data.ganttPush = v ?? GanttPush.ask),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('In progress fills the start date'),
              subtitle: const Text('Moving a card into In progress on the board sets its start to that day, '
                  'when it has none.'),
              value: data.ganttStartOnProgress,
              onChanged: (v) => _set(() => data.ganttStartOnProgress = v),
            ),
            const Divider(height: 40),
            ..._dayPlanSettings(),
            const Divider(height: 40),
            ..._weekWidgetSettings(),
            const Divider(height: 40),
            _heading('Top bar icons'),
            const Text('Icons at the top of the task list on this device. Anything switched off is still in the ⋮ menu.'),
            for (final name in TopIcon.all)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(TopIcon.labels[name]!),
                value: store.topIconShown(name),
                onChanged: (v) => setState(() => store.setTopIcon(name, v)),
              ),
            const Divider(height: 40),
            _heading('Reminders'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Before the due time'),
              subtitle: const Text('Default for tasks with a due date (each task can change it)'),
              trailing: DropdownButton<int>(
                value: remindOptions.containsKey(data.defaultRemindBefore) ? data.defaultRemindBefore : 0,
                items: [for (final e in remindOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => _set(() => data.defaultRemindBefore = v ?? 0),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Overdue tasks'),
              subtitle: Text(switch (data.overdueMode) {
                OverdueMode.off => 'No extra reminders once a task is overdue.',
                OverdueMode.daily => 'One summary a day at ${_time(data.overdueAt)} listing what is overdue.',
                OverdueMode.nudge => 'A reminder every ${data.nudgeHours} hour${data.nudgeHours == 1 ? '' : 's'} per overdue task until it is done or snoozed.',
              }),
              trailing: DropdownButton<OverdueMode>(
                value: data.overdueMode,
                items: const [
                  DropdownMenuItem(value: OverdueMode.off, child: Text('Off')),
                  DropdownMenuItem(value: OverdueMode.daily, child: Text('Daily summary')),
                  DropdownMenuItem(value: OverdueMode.nudge, child: Text('Keep nudging')),
                ],
                onChanged: (v) => _set(() => data.overdueMode = v ?? OverdueMode.off),
              ),
            ),
            if (data.overdueMode == OverdueMode.daily)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Summary time'),
                trailing: Text(_time(data.overdueAt)),
                onTap: () async {
                  final t = await _pickTime(data.overdueAt);
                  if (t != null) _set(() => data.overdueAt = t.hour * 60 + t.minute);
                },
              ),
            if (data.overdueMode == OverdueMode.nudge) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Nudge every'),
                trailing: DropdownButton<int>(
                  value: const [1, 3, 6].contains(data.nudgeHours) ? data.nudgeHours : 3,
                  items: const [
                    DropdownMenuItem(value: 1, child: Text('1 hour')),
                    DropdownMenuItem(value: 3, child: Text('3 hours')),
                    DropdownMenuItem(value: 6, child: Text('6 hours')),
                  ],
                  onChanged: (v) => _set(() => data.nudgeHours = v ?? 3),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Quiet hours'),
                subtitle: Text('No nudges from ${_time(data.quietStart)} to ${_time(data.quietEnd)}'),
                onTap: () async {
                  final from = await _pickTime(data.quietStart);
                  if (from == null || !mounted) return;
                  final to = await _pickTime(data.quietEnd);
                  if (to == null) return;
                  _set(() {
                    data.quietStart = from.hour * 60 + from.minute;
                    data.quietEnd = to.hour * 60 + to.minute;
                  });
                },
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Weekly review'),
              subtitle: Text(data.weeklyReview
                  ? 'Every ${_weekdays[data.weeklyDay - 1]} at ${_time(data.weeklyAt)}: last week\'s added and done, '
                      'what is overdue and what is due next. Tap it to see the next 7 days.'
                  : 'A note once a week with last week\'s numbers and what is coming up.'),
              value: data.weeklyReview,
              onChanged: (v) => _set(() => data.weeklyReview = v),
            ),
            if (data.weeklyReview)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Review day and time'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButton<int>(
                    value: data.weeklyDay,
                    items: [
                      for (final (i, d) in _weekdays.indexed) DropdownMenuItem(value: i + 1, child: Text(d)),
                    ],
                    onChanged: (v) => _set(() => data.weeklyDay = v ?? DateTime.sunday),
                  ),
                  TextButton(
                    onPressed: () async {
                      final t = await _pickTime(data.weeklyAt);
                      if (t != null) _set(() => data.weeklyAt = t.hour * 60 + t.minute);
                    },
                    child: Text(_time(data.weeklyAt)),
                  ),
                ]),
              ),
            Text('Every reminder has Done and Snooze buttons.', style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
            const Divider(height: 40),
            // Item 102.
            _heading('Focus modes'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.filter_center_focus),
              title: Text(data.modes.isEmpty ? 'Set up modes' : '${data.modes.length} mode${data.modes.length == 1 ? '' : 's'}: ${data.modes.map((m) => m.name).join(', ')}'),
              subtitle: const Text('Work, Weekend, Travel...: which categories and tools show, and a weekly schedule'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ModesPage(store: store))),
            ),
            const Divider(height: 40),
            Row(children: [
              Expanded(child: _heading('Categories')),
              TextButton.icon(
                onPressed: () async {
                  final name = await askText(context, 'New category');
                  if (name != null && name.trim().isNotEmpty) store.addCategory(name);
                },
                icon: const Icon(Icons.add),
                label: const Text('Add'),
              ),
            ]),
            if (data.categories.isEmpty)
              const Text('No categories yet. Add some, then pick one in each task or type #name when adding.'),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: store.moveCategory,
              children: [
                for (final (i, c) in data.categories.indexed)
                  ListTile(
                    key: ValueKey(c.id),
                    contentPadding: EdgeInsets.zero,
                    leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                    title: Text(c.name),
                    subtitle: c.keywords.isEmpty ? null : Text('Keywords: ${c.keywords.join(', ')}'),
                    onTap: () => _editCategory(c),
                    trailing: IconButton(
                      tooltip: 'Delete category (its tasks are kept)',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => store.deleteCategory(c),
                    ),
                  ),
              ],
            ),
            const Divider(height: 40),
            ..._quickWordsSection(data),
            const Divider(height: 40),
            ..._matrixSection(data),
            const Divider(height: 40),
            Row(children: [
              Expanded(child: _heading('Checklist templates')),
              TextButton.icon(
                onPressed: () async {
                  final name = await askText(context, 'Template name');
                  if (name == null || name.trim().isEmpty || !context.mounted) return;
                  final lines = await askLines(context, 'Steps for "${name.trim()}"');
                  if (lines != null && lines.isNotEmpty) store.saveTemplate(name, lines);
                },
                icon: const Icon(Icons.add),
                label: const Text('Add'),
              ),
            ]),
            if (data.templates.isEmpty)
              const Text('Save a task\'s checklist as a template from the Templates button on the task, '
                  'then add it to any task in one tap.'),
            if (data.helperOn(Helper.projectTemplates))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: const Text('Add the supply-chain starter templates'),
                  onPressed: () {
                    final n = store.addStarterTemplates();
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(n == 0 ? 'They are already there' : 'Added $n starter template${n == 1 ? '' : 's'}')));
                  },
                ),
              ),
            for (final t in data.templates)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(t.project ? Icons.view_timeline_outlined : Icons.checklist),
                title: Text(t.name),
                subtitle: Text(t.steps.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () async {
                  if (data.helperOn(Helper.projectTemplates)) {
                    // Item 114 F: each step's length, timing and links.
                    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TemplatePage(store: store, template: t)));
                    return;
                  }
                  final lines = await askLines(context, t.name, initial: t.steps);
                  if (lines != null) store.updateTemplate(t, steps: lines);
                },
                trailing: Wrap(children: [
                  IconButton(
                    tooltip: 'Rename',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () async {
                      final name = await askText(context, 'Template name', initial: t.name);
                      if (name != null && name.trim().isNotEmpty) store.updateTemplate(t, name: name);
                    },
                  ),
                  IconButton(
                    tooltip: 'Delete template',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => store.deleteTemplate(t),
                  ),
                ]),
              ),
            if (Native.supported) ...[
              const Divider(height: 40),
              _heading('Calendar events'),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Suggest tasks from events'),
                subtitle: const Text('Upcoming events is always in the menu. This also shows a line at the top of the '
                    'list now and then, which you can dismiss.'),
                trailing: DropdownButton<EventSuggest>(
                  value: data.eventSuggest,
                  items: const [
                    DropdownMenuItem(value: EventSuggest.off, child: Text('Only when I look')),
                    DropdownMenuItem(value: EventSuggest.daily, child: Text('Once a day')),
                    DropdownMenuItem(value: EventSuggest.weekly, child: Text('Once a week')),
                  ],
                  onChanged: (v) => _set(() => data.eventSuggest = v ?? EventSuggest.off),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Look ahead'),
                subtitle: const Text('How far into the calendar to look for events to make tasks from.'),
                trailing: DropdownButton<int>(
                  value: data.eventDays,
                  items: [
                    for (final e in {...eventDaysOptions, data.eventDays: '${data.eventDays} days'}.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => _set(() => data.eventDays = v ?? 14),
                ),
              ),
              if (_calendars == null)
                TextButton.icon(
                  onPressed: _loadCalendars,
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(data.eventCalendars.isEmpty ? 'Choose calendars (all for now)' : 'Choose calendars (${data.eventCalendars.length} chosen)'),
                )
              else ...[
                const Text('Calendars to take events from (none ticked = all):'),
                for (final c in _calendars!)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(c.name),
                    subtitle: Text(c.account),
                    value: data.eventCalendars.contains(c.id),
                    onChanged: (v) => _set(() => v == true ? data.eventCalendars.add(c.id) : data.eventCalendars.remove(c.id)),
                  ),
              ],
              const Divider(height: 40),
              Row(children: [
                Expanded(child: _heading('Suggestions from notifications')),
                Chip(label: const Text('Coming later'), visualDensity: VisualDensity.compact, backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest),
              ]),
              Text(
                'Planned: watch notifications from a few apps you choose (deliveries, appointments, bills) and '
                'offer them as tasks. Not built yet, so these are switched off.',
                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
              ),
              const SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Suggest tasks from notifications'),
                value: false,
                onChanged: null,
              ),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: false,
                title: Text('Apps to watch'),
                subtitle: Text('None chosen'),
                trailing: Icon(Icons.chevron_right),
              ),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: false,
                title: Text('Look for'),
                subtitle: Text('Dates and times; appointment, due, deliver, renew, pay'),
                trailing: Icon(Icons.chevron_right),
              ),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: false,
                title: Text('Where suggestions go'),
                subtitle: Text('The same list as calendar event suggestions'),
              ),
            ],
            if (LocationRecorder.supported) ...[
              const Divider(height: 40),
              _heading('Location'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Record where tasks are added and done'),
                subtitle: const Text('Saves the location with each task when you add it and when you tick it off, '
                    'ready for place-based reminders later. Shown on the task page; synced with your tasks.'),
                value: store.recordLocation,
                onChanged: (v) async {
                  final ok = await store.setRecordLocation(v);
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Location access was not allowed. You can allow it in the phone\'s settings.')));
                  }
                },
              ),
            ],
            if (PlaceReminders.supported)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.place_outlined),
                title: const Text('Places'),
                subtitle: Text(store.places.isEmpty
                    ? 'Reminders when you arrive at or leave a place'
                    : store.places.map((p) => p.name).join(', ')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlacesPage(store: store))),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.vertical_split_outlined),
              title: const Text('Right-hand panel'),
              subtitle: Text('On wide screens: starts on ${store.panelStart.label}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PanelSettingsPage(store: store))),
            ),
            // Item 107.
            Builder(builder: (context) {
              final tags = tagsInUse(data);
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.tag),
                title: const Text('Tags'),
                subtitle: Text(tags.isEmpty
                    ? 'Words like meeting or coding on tasks, to filter by'
                    : tags.map((x) => '#${x.tag}').join(' '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TagsPage(store: store))),
              );
            }),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.view_kanban_outlined),
              title: const Text('Kanban board'),
              subtitle: Text(data.stages.map((s) => s.name).join(', ')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => KanbanSettingsPage(store: store))),
            ),
            const Divider(height: 40),
            _heading('Archive'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.inventory_2_outlined),
              title: const Text('Open the archive'),
              subtitle: Text('${data.archived.length} ticked-off task${data.archived.length == 1 ? '' : 's'}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ArchivePage(store: store))),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Delete archived tasks after'),
              subtitle: const Text('Statistics keep counting tasks after they are deleted.'),
              trailing: DropdownButton<int>(
                value: archiveKeepOptions.containsKey(data.archiveKeepDays) ? data.archiveKeepDays : 0,
                items: [
                  for (final e in archiveKeepOptions.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => _set(() => data.archiveKeepDays = v ?? 0),
              ),
            ),
            const Divider(height: 40),
            if (WindowDock.supported) ...[
              _heading('Window Dock'),
              ..._windowDockSettings(),
              const Divider(height: 40),
            ],
            _heading('Dropbox sync'),
            Text('Status: ${store.syncStatus}'),
            const SizedBox(height: 12),
            if (!connected) ...[
              const Text(
                'One-time setup: at dropbox.com/developers/apps create an app with '
                '"Scoped access" and "App folder". On its Permissions tab tick '
                'files.content.read, files.content.write and files.metadata.read, then copy the App key here.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _key,
                decoration: const InputDecoration(labelText: 'Dropbox app key', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _connect,
                icon: const Icon(Icons.cloud_outlined),
                label: const Text('Connect Dropbox'),
              ),
            ] else
              Wrap(spacing: 12, children: [
                FilledButton.icon(
                  onPressed: store.syncing ? null : store.sync,
                  icon: const Icon(Icons.sync),
                  label: const Text('Sync now'),
                ),
                OutlinedButton(onPressed: store.disconnectDropbox, child: const Text('Disconnect')),
              ]),
            if (connected)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _restoreDevice,
                  icon: const Icon(Icons.settings_backup_restore),
                  label: const Text('Restore settings from a device'),
                ),
              ),
            if (connected)
              Text(
                'Most settings sync with your tasks. The ones kept on each device (places, list and board view choices, '
                'location recording, the Google client ID and secret) are saved to Dropbox too, in the devices folder. '
                'Sign-ins are not.',
                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
              ),
            if (store.inboxFolderNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(store.inboxFolderNote!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (connected)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(const ClipboardData(text: inboxExample));
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('Example inbox file copied')));
                  },
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('Copy an example inbox file'),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              'Your tasks are saved to Apps/<your app name>/tasks.json in Dropbox. '
              'Connect the same app key on your phone and PC to share one list.\n\n'
              'Inbox: any line written to Apps/<your app name>/inbox.txt becomes a task on the next sync '
              '(handy with email-to-Dropbox, IFTTT or Zapier). Dates and #categories in the line are read too.\n\n'
              'Inbox folder: tools can also drop one .json file per task into Apps/<your app name>/inbox/ '
              '(title, notes, due, category, steps, source, ref; format in docs/PUSH_TASKS.md). Each file is '
              'deleted once added; one that can\'t be read goes to inbox/failed. A repeated "ref" is never '
              'added twice.',
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
            ),
            const Divider(height: 40),
            _heading('Google'),
            _googleSection(data),
            const Divider(height: 40),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history),
              title: const Text('Backups'),
              subtitle: const Text('A copy every day for the last week; restore one, or save and open backup files'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BackupsPage(store: store))),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.info_outline),
              title: const Text('About Task Blocks'),
              subtitle: const Text('Version, what\'s new in each version, and the project on GitHub'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AboutPage())),
            ),
          ]),
        );
      },
    );
  }
}
