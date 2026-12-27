// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';

import 'package:flutter_commander/flutter_commander.dart';

/// Lightweight [Commander] stub for widget and integration tests.
///
/// Records every intent passed to [dispatch] without requiring registered
/// commands or throwing `UnregisteredIntentException`. Optional stub handlers
/// can be registered per intent type using [handle].
class FakeCommander<I extends CommandIntent, S, E> extends Commander<I, S, E> {
  /// Creates a [FakeCommander] starting at [initialState].
  FakeCommander(super.initialState);

  final List<I> _dispatchedIntents = <I>[];
  final Map<Type, FutureOr<void> Function(I intent)> _handlers =
      <Type, FutureOr<void> Function(I intent)>{};

  /// All intents recorded by [dispatch] since creation or last
  /// [clearDispatchedIntents].
  List<I> get dispatchedIntents => List<I>.unmodifiable(_dispatchedIntents);

  /// Clears the list of recorded [dispatchedIntents].
  void clearDispatchedIntents() {
    _dispatchedIntents.clear();
  }

  /// Registers an optional stub [handler] for intents of exact runtime type [T].
  void handle<T extends I>(FutureOr<void> Function(T intent) handler) {
    _handlers[T] = (I intent) => handler(intent as T);
  }

  @override
  Future<void> dispatch(I intent) {
    _dispatchedIntents.add(intent);
    final FutureOr<void> Function(I intent)? handler =
        _handlers[intent.runtimeType];
    if (handler == null) {
      return Future<void>.value();
    }
    final FutureOr<void> result = handler(intent);
    return result is Future<void> ? result : Future<void>.value();
  }

  /// Emits [nextState] to all listeners.
  void emitState(S nextState) => testEmitState(nextState);

  /// Emits [effect] to the [effects] stream.
  void emitEffect(E effect) => testEmitEffect(effect);
}
