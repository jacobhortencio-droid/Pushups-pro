import 'dart:async';

/// Orders training-data writes and snapshot reads in the app's Dart isolate.
/// Does not lock other engines/processes or hold up workouts during a native
/// shadow copy. Operations in the queue must not enqueue and await each other.
abstract final class TrainingStorageQueue {
  static Future<void>? _tail;

  static Future<T> run<T>(Future<T> Function() action) {
    final result = (_tail ?? Future<void>.value()).then((_) => action());
    final drain =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    _tail = drain;
    unawaited(drain.then((_) {
      if (identical(_tail, drain)) _tail = null;
    }));
    return result;
  }
}
