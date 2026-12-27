import 'package:flutter/material.dart';

import '../models.dart' show Helper;
import '../pc_reminders.dart';

/// Item 131: Settings for this Windows PC: its reminders, and what the window does. Nothing here
/// syncs. Looking for new versions is in the update box above it (item 126).
class PcSettings extends StatelessWidget {
  const PcSettings({super.key, required this.pc});

  final PcReminders pc;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([pc, pc.store]),
      builder: (context, _) {
        final c = pc.choices, data = pc.data;
        final daily = data.helperOn(Helper.morningBrief) || data.helperOn(Helper.wrapUp) || data.weeklyReview;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _card(context, 'Reminders on this PC', [
            if (pc.works == false)
              const ListTile(
                leading: Icon(Icons.notifications_off_outlined),
                title: Text('Windows doesn\'t take notifications from Task Blocks here'),
                subtitle: Text('The switches below do nothing until it does.'),
              ),
            _switch('Show reminders on this PC', 'For tasks and steps with a time, and overdue tasks', c.tasks,
                (v) => pc.set(tasks: v)),
            _switch(
                'Morning brief and wrap-up',
                daily
                    ? 'At the times set under Smart helpers, and the weekly review'
                    : 'Both are switched off under Smart helpers',
                c.daily,
                daily ? (v) => pc.set(daily: v) : null),
            _switch('Hide what is already done on the phone', 'Checks for changes just before showing one', c.checkFirst || c.afterPhone,
                c.any && !c.afterPhone ? (v) => pc.set(checkFirst: v) : null),
            _switch('Quiet when the phone is reminding me',
                'Shows here only if the task is still open 5 minutes later', c.afterPhone,
                c.tasks ? (v) => pc.set(afterPhone: v) : null),
          ]),
          const SizedBox(height: 20),
          _card(context, 'Window', [
            ListTile(
              title: const Text('When I close the window'),
              subtitle: const Text('Reminders only show while the app is running'),
              trailing: DropdownButton<bool>(
                value: pc.window.keepRunning,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(value: true, child: Text('Keep running by the clock')),
                  DropdownMenuItem(value: false, child: Text('Close Task Blocks')),
                ],
                onChanged: (v) => pc.window.setKeepRunning(v ?? true),
              ),
            ),
            _switch('Start with Windows', 'Opens hidden, by the clock', pc.window.withWindows, pc.window.setWithWindows),
            _switch('Reopen where I left it', 'Same size, place and view', c.reopen, (v) => pc.set(reopen: v)),
          ]),
        ]);
      },
    );
  }

  static Widget _switch(String title, String about, bool on, ValueChanged<bool>? set) =>
      SwitchListTile(title: Text(title), subtitle: Text(about), value: on, onChanged: set);

  /// The same card as the update box.
  static Widget _card(BuildContext context, String title, List<Widget> rows) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(title, style: theme.textTheme.titleMedium)),
      Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, color: theme.colorScheme.outlineVariant),
            r,
          ],
        ]),
      ),
    ]);
  }
}
