import 'dart:async';
import 'dart:collection';

/// Single-subscription buffered reader over a broadcast BLE control stream.
///
/// Keeps frames arriving during async writes so no ACK/RESULT frame is lost,
/// and enforces a caller-supplied deadline without leaking stream waiters.
class ControlInbox<T> {
  final Queue<T> _queue = Queue<T>();
  StreamSubscription<T>? _sub;
  Completer<void>? _waiter;
  Object? _streamError;
  StackTrace? _streamStack;
  bool _streamDone = false;

  ControlInbox(Stream<T> stream) {
    _sub = stream.listen(
      (event) {
        _queue.addLast(event);
        _wake();
      },
      onError: (Object error, StackTrace stack) {
        _streamError ??= error;
        _streamStack ??= stack;
        _wake();
      },
      onDone: () {
        _streamDone = true;
        _wake();
      },
    );
  }

  void _wake() {
    final w = _waiter;
    if (w != null && !w.isCompleted) {
      w.complete();
    }
  }

  Future<T> nextMatching(
    bool Function(T frame) predicate,
    Duration timeout,
  ) async {
    final watch = Stopwatch()..start();
    while (true) {
      while (_queue.isNotEmpty) {
        final item = _queue.removeFirst();
        if (predicate(item)) return item;
      }
      if (_streamError != null) {
        final err = _streamError!;
        final st = _streamStack!;
        _streamError = null;
        _streamStack = null;
        Error.throwWithStackTrace(err, st);
      }
      if (_streamDone) {
        throw StateError('Control stream closed unexpectedly');
      }
      final remaining = timeout - watch.elapsed;
      if (remaining <= Duration.zero) {
        throw TimeoutException(
            'Timed out waiting for BLE control frame', timeout);
      }
      final waiter = Completer<void>();
      _waiter = waiter;
      try {
        await waiter.future.timeout(remaining);
      } finally {
        if (identical(_waiter, waiter)) _waiter = null;
      }
    }
  }

  Future<void> dispose() async {
    final sub = _sub;
    _sub = null;
    _wake();
    await sub?.cancel();
    _queue.clear();
  }
}
