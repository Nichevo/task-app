import 'package:flutter/material.dart';

import '../desktop.dart';
import '../models.dart';
import '../modes.dart';
import '../screens/smart_list_page.dart';
import '../smart_lists.dart';
import '../store.dart';
import 'mode_chip.dart';
import 'mouse_drag.dart';
import 'update_box.dart';

/// Item 124: the sidebar on a computer: the focus mode, the command box, every view, the
/// categories and smart lists with how many tasks are open, and Settings.
class DeskSidebar extends StatelessWidget {
  const DeskSidebar({
    super.key,
    required this.store,
    required this.view,
    required this.category,
    required this.onView,
    required this.onCategory,
    required this.onList,
    required this.onFind,
    required this.onSettings,
    required this.onHide,
  });

  static const width = 220.0;

  final AppStore store;

  /// The view that is open.
  final DeskView view;

  /// The category the task list shows ('' = no category), or null for all.
  final String? category;
  final ValueChanged<DeskView> onView;
  final ValueChanged<String> onCategory;
  final ValueChanged<SmartList> onList;
  final VoidCallback onFind;
  final VoidCallback onSettings;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final data = store.data;
    final now = DateTime.now();
    final open = [
      for (final t in data.active)
        if (!t.habit &&
            !t.isSnoozed(now) &&
            !(data.kanbanHideFromList && t.kanban) &&
            modeNow.showOf(data, t) != CatShow.hide)
          t,
    ];
    final known = {for (final c in data.categories) c.id};
    final counts = <String, int>{};
    for (final t in open) {
      final key = known.contains(t.categoryId) ? t.categoryId! : '';
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final categories = [
      for (final c in data.categories)
        if (!modeNow.filtering || modeNow.mode!.showFor(data, c.id) != CatShow.hide) (c.id, c.name),
      if ((counts[''] ?? 0) > 0) ('', 'No category'),
    ];
    final listsOn = data.helperOn(Helper.smartLists);
    final lists = listsOn ? data.smartLists : const <SmartList>[];
    final active = store.activeSmartList;
    final views = DeskView.shown;
    final onTasks = view == DeskView.tasks;

    Widget heading(String text, {Widget? trailing}) => SizedBox(
          height: 34,
          child: Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Row(children: [
              Expanded(
                child: Text(text,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant)),
              ),
              ?trailing,
            ]),
          ),
        );

    return Material(
      color: scheme.surfaceContainerLow,
      child: SafeArea(
        right: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 6, 6),
            child: Row(children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    child: ModeTitle(store: store, everything: 'Everything'),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Hide the sidebar (${keyHint('B')})',
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                icon: const Icon(Icons.keyboard_double_arrow_left),
                onPressed: onHide,
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Material(
              color: scheme.surface,
              shape: RoundedRectangleBorder(
                  side: BorderSide(color: scheme.outlineVariant), borderRadius: BorderRadius.circular(7)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onFind,
                child: SizedBox(
                  height: 34,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Row(children: [
                      Icon(Icons.search, size: 18, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Find or do', style: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant))),
                      Text(keyHint('K'), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(10, 0, 10, 8), children: [
              for (final (i, v) in views.indexed)
                _Row(
                  leading: Icon(v.icon, size: 19),
                  label: v.label,
                  tooltip: i < 9 ? '${v.label} (${keyHint('${i + 1}')})' : null,
                  trailing: v == DeskView.tasks
                      ? '${open.where((t) => modeNow.showOf(data, t) == CatShow.show).length}'
                      : null,
                  selected: v == view && (!onTasks || (category == null && active == null)),
                  onTap: () => onView(v),
                ),
              if (categories.isNotEmpty) heading('Categories'),
              for (final (id, name) in categories)
                _Row(
                  key: ValueKey('cat-$id'),
                  label: name,
                  trailing: '${counts[id] ?? 0}',
                  selected: onTasks && category == id,
                  onTap: () => onCategory(id),
                ),
              if (listsOn)
                heading(
                  'My lists',
                  trailing: IconButton(
                    tooltip: 'New list',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    icon: const Icon(Icons.add),
                    onPressed: () => editSmartList(context, store, SmartList.create('')),
                  ),
                ),
              if (listsOn && lists.isEmpty)
                _Row(
                  leading: const Icon(Icons.auto_awesome_outlined, size: 18),
                  label: 'Add a few to start with',
                  tooltip: 'Quick wins, Waiting on others, At risk, Due this week',
                  onTap: store.addStarterSmartLists,
                ),
              if (lists.isNotEmpty)
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: store.moveSmartList,
                  children: [
                    for (final (i, l) in lists.indexed)
                      HoldDragStart(
                        key: ValueKey(l.id),
                        index: i,
                        child: _Row(
                          leading: Text(l.emoji, style: const TextStyle(fontSize: 15)),
                          label: l.name,
                          tooltip: '${describeSmartList(l, data)}\nRight-click to change it',
                          trailing: '${open.where((t) => passesSmartList(t, l, data, now)).length}',
                          selected: active?.id == l.id,
                          onTap: () => onList(l),
                          onSecondaryTap: () => editSmartList(context, store, l),
                        ),
                      ),
                  ],
                ),
            ]),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            child: Column(children: [
              // Item 126: only while there is a new version to install.
              if (store.updater case final u?) UpdateButton(updater: u, onTap: onSettings),
              _Row(leading: const Icon(Icons.settings_outlined, size: 19), label: 'Settings', onTap: onSettings),
              if (store.dropbox != null)
                _Row(
                  leading: Icon(store.syncStatus.startsWith('Sync failed') ? Icons.sync_problem : Icons.sync, size: 19),
                  label: store.syncStatus.startsWith('Sync failed') ? 'Sync failed' : store.syncStatus,
                  tooltip: '${store.syncStatus}\nClick to sync now',
                  onTap: store.sync,
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    this.leading,
    required this.label,
    this.trailing,
    this.tooltip,
    this.selected = false,
    required this.onTap,
    this.onSecondaryTap,
  });

  final Widget? leading;
  final String label;
  final String? trailing;
  final String? tooltip;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = selected ? scheme.onSecondaryContainer : scheme.onSurface;
    final row = Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onSecondaryTap: onSecondaryTap,
        child: SizedBox(
          height: 33,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              if (leading != null) ...[
                IconTheme.merge(
                  data: IconThemeData(color: ink),
                  child: SizedBox(width: 20, child: Center(child: leading)),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: ink, fontWeight: selected ? FontWeight.w600 : null)),
              ),
              if (trailing != null)
                Text(trailing!, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
            ]),
          ),
        ),
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      child: tooltip == null ? row : Tooltip(message: tooltip!, waitDuration: const Duration(milliseconds: 700), child: row),
    );
  }
}
