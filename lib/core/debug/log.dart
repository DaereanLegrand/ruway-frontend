import 'dart:isolate';

import 'package:flutter/foundation.dart';

/// A tiny, dependency-free debug logger.
///
/// Every line carries a millisecond timestamp, the current isolate's role and a
/// tag, so a stalled frame or a slow native call can be traced from the log.
/// Intentionally always on for now; gate with `kDebugMode` later if noisy.
void dlog(String tag, Object? message) {
  final ms = DateTime.now().millisecondsSinceEpoch % 100000;
  final iso = Isolate.current.debugName ?? 'main';
  debugPrint('[$ms][$iso][$tag] $message');
}

/// Logs a user interaction and returns the action to run, so every button can
/// be traced: `onPressed: tlog('library.add', () => _createPlay())`.
///
/// Usage note: pass the real callback; `null` stays `null` (a disabled control
/// stays disabled and logs nothing).
VoidCallback? tlog(String name, VoidCallback? action) {
  if (action == null) return null;
  return () {
    dlog('tap', name);
    action();
  };
}

/// Same as [tlog] for async actions.
Future<void> Function()? tlogAsync(
  String name,
  Future<void> Function()? action,
) {
  if (action == null) return null;
  return () async {
    dlog('tap', name);
    await action();
  };
}

/// Same as [tlog] but passes the value through (TextFields, chips, sliders).
ValueChanged<T>? tlogValue<T>(String name, ValueChanged<T>? action) {
  if (action == null) return null;
  return (value) {
    dlog('tap', '$name($value)');
    action(value);
  };
}

/// A stopwatch that logs elapsed time on each call.
class DStopwatch {
  DStopwatch(this.tag) : _sw = Stopwatch()..start();

  final String tag;
  final Stopwatch _sw;

  /// Logs `elapsed · message`.
  void call(Object? message) =>
      dlog(tag, '${_sw.elapsedMilliseconds}ms · $message');
}

/// `final t = dtimer('download'); ... t('file done');`
DStopwatch dtimer(String tag) => DStopwatch(tag);
