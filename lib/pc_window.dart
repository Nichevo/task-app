import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Item 131: what the Windows runner does with the app's window (windows/runner/background.cpp):
/// waiting by the clock when it is closed, starting with Windows, and opening where it was. The
/// runner keeps these three in the registry of this PC, as it needs them before the app has loaded.
class PcWindow extends ChangeNotifier {
  static const _channel = MethodChannel('app.taskblocks/windows');

  /// Closing the window leaves the app running, by the clock.
  bool keepRunning = true;

  /// Windows opens the app, hidden, when you sign in.
  bool withWindows = false;

  /// Called when the window was closed and the app stays running.
  VoidCallback? onHidden;

  Future<void> load() async {
    final now = await _ask<Map<Object?, Object?>>('background');
    if (now == null) return;
    keepRunning = now['keepRunning'] as bool? ?? true;
    withWindows = now['withWindows'] as bool? ?? false;
    notifyListeners();
  }

  Future<void> setKeepRunning(bool on) async {
    keepRunning = on;
    notifyListeners();
    await _ask<Object>('keepRunning', on);
  }

  /// Windows may refuse; then the switch goes back.
  Future<void> setWithWindows(bool on) async {
    withWindows = on;
    notifyListeners();
    await _ask<Object>('withWindows', on);
    await load();
  }

  Future<void> setReopen(bool on) => _ask<Object>('reopen', on);

  /// Shows the window in front of the others.
  Future<void> front() => _ask<Object>('front');

  /// Item 133: puts text on the clipboard with its headings, lists and tables, and as plain [text]
  /// for what doesn't take those. [html] is in the clipboard's own form (clipboardHtml). False when
  /// it couldn't.
  static Future<bool> copyFormatted(Uint8List html, String text) async =>
      await _ask<bool>('copy', {'html': html, 'text': text}) ?? false;

  static Future<T?> _ask<T>(String what, [Object? value]) async {
    try {
      return await _channel.invokeMethod<T>(what, value);
    } catch (e) {
      debugPrint('Windows: $what: $e');
      return null;
    }
  }
}
