import 'package:flutter/material.dart';

import 'task_menu.dart' show taskMenuStyle;

/// A button at the top of a view on a computer: an icon with its words in a thin line, or just the
/// icon when there is no room ([compact]).
class HeadButton extends StatelessWidget {
  const HeadButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.tooltip,
    this.compact = false,
  });

  final IconData icon;
  final String label;

  /// What the mouse shows; the words themselves when [compact].
  final String? tooltip;
  final bool compact;

  /// Called with the place just under the button, for a menu.
  final void Function(Offset below) onPressed;

  @override
  Widget build(BuildContext context) {
    void press() {
      final box = context.findRenderObject()! as RenderBox;
      onPressed(box.localToGlobal(Offset(0, box.size.height)));
    }

    if (compact) return IconButton(tooltip: tooltip ?? label, icon: Icon(icon), onPressed: press);
    final scheme = Theme.of(context).colorScheme;
    final button = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      icon: Icon(icon, size: 18),
      label: Text(label),
      onPressed: press,
    );
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: tooltip == null ? button : Tooltip(message: tooltip, child: button),
    );
  }
}

/// A [HeadButton] that opens a menu with [lines] under it.
class HeadMenu extends StatefulWidget {
  const HeadMenu({super.key, required this.icon, required this.label, required this.lines, this.compact = false});

  final IconData icon;
  final String label;
  final List<Widget> lines;
  final bool compact;

  @override
  State<HeadMenu> createState() => _HeadMenuState();
}

class _HeadMenuState extends State<HeadMenu> {
  final _menu = MenuController();

  @override
  Widget build(BuildContext context) => MenuAnchor(
        controller: _menu,
        style: taskMenuStyle,
        menuChildren: widget.lines,
        child: HeadButton(
          icon: widget.icon,
          label: widget.label,
          compact: widget.compact,
          onPressed: (_) => _menu.isOpen ? _menu.close() : _menu.open(),
        ),
      );
}
