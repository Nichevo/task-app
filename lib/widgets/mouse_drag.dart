import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../desktop.dart';

/// Item 132: a mouse drags at once; a finger still holds first, as it also scrolls and swipes.
/// How far the mouse has to go before a press is a drag, so a click with a small slip stays a click.
const mouseDragSlop = 5.0;

/// A [LongPressDraggable] that a mouse drags without holding.
class HoldDraggable<T extends Object> extends LongPressDraggable<T> {
  const HoldDraggable({
    super.key,
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.maxSimultaneousDrags,
    super.dragAnchorStrategy = _nearPointer,
    super.onDragEnd,
  });

  @override
  DelayedMultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) =>
      _HoldRecognizer(delay: delay, allowedButtonsFilter: allowedButtonsFilter)..onStart = onStart;
}

/// A [Draggable] that lets a click slip a little.
class SlipDraggable<T extends Object> extends Draggable<T> {
  const SlipDraggable({
    super.key,
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.maxSimultaneousDrags,
    super.dragAnchorStrategy = _nearPointer,
    super.onDragEnd,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) =>
      _SlipRecognizer(allowedButtonsFilter: allowedButtonsFilter)..onStart = onStart;
}

/// A [ReorderableDelayedDragStartListener] that a mouse drags without holding.
class HoldDragStart extends ReorderableDelayedDragStartListener {
  const HoldDragStart({super.key, required super.child, required super.index});

  @override
  MultiDragGestureRecognizer createRecognizer() => _HoldRecognizer(debugOwner: this);
}

/// Where the card that is dragged hangs from the pointer. On a computer a row can be far wider
/// than the card, which would then float away from the mouse.
Offset _nearPointer(Draggable<Object> d, BuildContext context, Offset at) {
  final held = childDragAnchorStrategy(d, context, at);
  return isComputer ? Offset(min(held.dx, 110), held.dy) : held;
}

class _HoldRecognizer extends DelayedMultiDragGestureRecognizer {
  _HoldRecognizer({super.delay, super.debugOwner, super.allowedButtonsFilter});

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) => event.kind == PointerDeviceKind.mouse
      ? _MouseState(event.position, event.kind, gestureSettings)
      : super.createNewPointerState(event);
}

class _SlipRecognizer extends ImmediateMultiDragGestureRecognizer {
  _SlipRecognizer({super.allowedButtonsFilter});

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) => event.kind == PointerDeviceKind.mouse
      ? _MouseState(event.position, event.kind, gestureSettings)
      : super.createNewPointerState(event);
}

class _MouseState extends MultiDragPointerState {
  _MouseState(super.initialPosition, super.kind, super.gestureSettings);

  @override
  void checkForResolutionAfterMove() {
    if (pendingDelta!.distance > mouseDragSlop) resolve(GestureDisposition.accepted);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) => starter(initialPosition);
}

/// Lets a mouse drag [child] along [axis] at once, beside the press and hold it has for a finger.
class MouseDrag extends StatefulWidget {
  const MouseDrag({
    super.key,
    required this.axis,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
    required this.child,
  });

  final Axis axis;
  final VoidCallback onStart, onEnd;

  /// Gets how far the pointer is from where it was pressed.
  final ValueChanged<double> onMove;
  final Widget child;

  @override
  State<MouseDrag> createState() => _MouseDragState();
}

class _MouseDragState extends State<MouseDrag> {
  Offset _from = Offset.zero;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        gestures: {
          if (widget.axis == Axis.horizontal)
            _Across: GestureRecognizerFactoryWithHandlers<_Across>(_Across.new, _set)
          else
            _Down: GestureRecognizerFactoryWithHandlers<_Down>(_Down.new, _set),
        },
        child: widget.child,
      );

  void _set(DragGestureRecognizer r) => r
    ..dragStartBehavior = DragStartBehavior.down
    ..onStart = (d) {
      _from = d.globalPosition;
      widget.onStart();
    }
    ..onUpdate = (d) {
      final far = d.globalPosition - _from;
      widget.onMove(widget.axis == Axis.horizontal ? far.dx : far.dy);
    }
    ..onEnd = (_) => widget.onEnd();
}

class _Across extends HorizontalDragGestureRecognizer {
  _Across() : super(supportedDevices: const {PointerDeviceKind.mouse});

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind kind, double? touchSlop) =>
      globalDistanceMoved.abs() > mouseDragSlop;
}

class _Down extends VerticalDragGestureRecognizer {
  _Down() : super(supportedDevices: const {PointerDeviceKind.mouse});

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind kind, double? touchSlop) =>
      globalDistanceMoved.abs() > mouseDragSlop;
}
