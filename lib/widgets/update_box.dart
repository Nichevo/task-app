import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../updates.dart';

/// Item 126: the "This version" box at the top of Settings on Windows.
class UpdateBox extends StatelessWidget {
  const UpdateBox({super.key, required this.updater, this.now});

  final Updater updater;

  /// For tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final u = updater;
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final title = theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w600);
        final sub = TextStyle(color: scheme.onSurfaceVariant);
        final newer = u.newer;
        final running = Text(_running(u), style: sub);
        final List<Widget> children;
        if (u.progress != null || u.closing) {
          final p = u.progress;
          children = [
            Text(u.closing ? 'Saving everything, and then the app closes. It opens again by itself.' : 'Fetching it: ${((p ?? 0) * 100).round()}%',
                style: title),
            LinearProgressIndicator(value: u.closing ? null : p),
            if (!u.closing) Text('Then: saving everything, and then the app closes. It opens again by itself.', style: sub),
            running,
          ];
        } else {
          children = [
            Text(
                newer != null
                    ? 'Version ${newer.version} is out'
                    : u.checking
                        ? 'Looking for a new version…'
                        : u.checkedAt == null
                            ? 'Not looked for a new version yet'
                            : 'This is the newest, checked ${_ago(u.checkedAt!, now ?? DateTime.now())}',
                style: title),
            running,
            if (newer != null)
              for (final r in u.whatsNew)
                Text.rich(TextSpan(children: [
                  TextSpan(text: r.version, style: const TextStyle(fontWeight: FontWeight.w600)),
                  TextSpan(text: '   ${r.notes.isEmpty ? 'No notes' : r.notes}'),
                ]))
            else if (u.thisOne case final t? when t.notes.isNotEmpty)
              Text('The last update brought: ${t.notes}', style: sub),
            if (u.problem case final p?)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(8)),
                child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('$p ', style: TextStyle(color: scheme.onErrorContainer)),
                  InkWell(
                    onTap: () => launchUrl(Uri.parse(Updater.releasesPage)),
                    child: Text('Get it by hand from the versions page',
                        style: TextStyle(color: scheme.primary, decoration: TextDecoration.underline)),
                  ),
                ]),
              ),
            Wrap(spacing: 10, runSpacing: 8, children: [
              if (newer != null)
                FilledButton(
                  onPressed: u.checking ? null : u.install,
                  child: Text(u.problem != null ? 'Try again' : 'Update and restart'),
                ),
              OutlinedButton(onPressed: u.checking ? null : () => u.check(), child: const Text('Look now')),
            ]),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Look for new versions a few times a day'),
              value: u.auto,
              onChanged: (v) => u.setAuto(v ?? true),
            ),
          ];
        }
        return Card(
          key: const Key('updateBox'),
          margin: EdgeInsets.zero,
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 10), child: c)],
            ),
          ),
        );
      },
    );
  }

  static String _running(Updater u) {
    final since = u.since == null ? '' : ' since ${DateFormat('d MMM, HH:mm').format(u.since!)}';
    final before = u.previous == null ? '' : ' Before that: ${u.previous}.';
    return 'Running ${u.current}$since.$before';
  }
}

/// "2 hours ago", "just now".
String _ago(DateTime t, DateTime now) {
  final d = now.difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} minute${d.inMinutes == 1 ? '' : 's'} ago';
  if (d.inHours < 24) return '${d.inHours} hour${d.inHours == 1 ? '' : 's'} ago';
  return 'on ${DateFormat('d MMM').format(t)}';
}

/// The small button above Settings in the sidebar, only while there is something to install.
class UpdateButton extends StatelessWidget {
  const UpdateButton({super.key, required this.updater, required this.onTap});

  final Updater updater;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final n = updater.newer;
        if (n == null) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Material(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(children: [
                  Icon(Icons.upgrade, size: 19, color: scheme.onSecondaryContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('New version ${n.version}',
                        style: TextStyle(fontWeight: FontWeight.w600, color: scheme.onSecondaryContainer)),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
