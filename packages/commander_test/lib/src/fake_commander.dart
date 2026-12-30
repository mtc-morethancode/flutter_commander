// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_commander/flutter_commander.dart';

/// Lightweight [Commander] stub for widget and integration tests.
///
/// Records every intent passed to [dispatch] (and [dispatchSystem]) without
/// requiring registered commands or throwing `UnregisteredIntentException`.
/// Supports optional stub handlers via [handle] and simulated running states
/// via [setRunning].
class FakeCommander<I extends CommandIntent, S, E> extends Commander<I, S, E> {
  /// Creates a [FakeCommander] starting at [initialState].
  FakeCommander(super.initialState);

  final List<I> _dispatchedIntents = <I>[];
  final List<CommandIntent> _dispatchedSystemIntents = <CommandIntent>[];
  final Map<Type, FutureOr<void> Function(CommandIntent intent)> _handlers =
      <Type, FutureOr<void> Function(CommandIntent intent)>{};
  final Set<(Type, Object?)> _runningEntries = <(Type, Object?)>{};
  final _FakeExecutionStatusNotifier _fakeExecutionStatus =
      _FakeExecutionStatusNotifier();

  /// All intents recorded by [dispatch] since creation or last
  /// [clearDispatchedIntents].
  List<I> get dispatchedIntents => List<I>.unmodifiable(_dispatchedIntents);

  /// All intents recorded by [dispatchSystem] since creation or last
  /// [clearDispatchedSystemIntents].
  List<CommandIntent> get dispatchedSystemIntents =>
      List<CommandIntent>.unmodifiable(_dispatchedSystemIntents);

  /// Clears the list of recorded [dispatchedIntents].
  void clearDispatchedIntents() {
    _dispatchedIntents.clear();
  }

  /// Clears the list of recorded [dispatchedSystemIntents].
  void clearDispatchedSystemIntents() {
    _dispatchedSystemIntents.clear();
  }

  /// Registers an optional stub [handler] for intents of exact runtime type [T].
  void handle<T extends I>(FutureOr<void> Function(T intent) handler) {
    _handlers[T] = (CommandIntent intent) => handler(intent as T);
  }

  /// Registers an optional stub [handler] for system intents of exact runtime
  /// type [T] (e.g. `UndoIntent`, `RedoIntent`).
  void handleSystem<T extends CommandIntent>(
    FutureOr<void> Function(T intent) handler,
  ) {
    _handlers[T] = (CommandIntent intent) => handler(intent as T);
  }

  /// Simulates whether an execution for intent type [T] (optionally scoped by
  /// [concurrencyKey]) is currently running, notifying [executionStatus].
  void setRunning<T extends CommandIntent>(
    bool running, {
    Object? concurrencyKey,
  }) {
    final entry = (T, concurrencyKey);
    final changed =
        running ? _runningEntries.add(entry) : _runningEntries.remove(entry);
    if (changed && !isDisposed) {
      _fakeExecutionStatus.notify();
    }
  }

  /// Clears all simulated running entries and notifies [executionStatus].
  void clearRunning() {
    if (_runningEntries.isEmpty) return;
    _runningEntries.clear();
    if (!isDisposed) {
      _fakeExecutionStatus.notify();
    }
  }

  @override
  bool isRunning<T extends CommandIntent>([Object? concurrencyKey]) {
    if (T == CommandIntent) {
      if (concurrencyKey == null) {
        return _runningEntries.isNotEmpty;
      }
      return _runningEntries.any((entry) => entry.$2 == concurrencyKey);
    }
    if (concurrencyKey == null) {
      return _runningEntries.any((entry) => entry.$1 == T);
    }
    return _runningEntries.contains((T, concurrencyKey));
  }

  @override
  int get activeExecutionCount => _runningEntries.length;

  @override
  Listenable get executionStatus => _fakeExecutionStatus;

  @override
  Future<void> dispatch(I intent) {
    _dispatchedIntents.add(intent);
    return _invokeHandler(intent);
  }

  @override
  Future<void> dispatchSystem(CommandIntent intent) {
    _dispatchedSystemIntents.add(intent);
    return _invokeHandler(intent);
  }

  Future<void> _invokeHandler(CommandIntent intent) {
    final FutureOr<void> Function(CommandIntent intent)? handler =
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

  @override
  void dispose() {
    _runningEntries.clear();
    _fakeExecutionStatus.dispose();
    super.dispose();
  }
}

class _FakeExecutionStatusNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}
