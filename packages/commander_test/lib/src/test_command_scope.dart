import 'dart:async';

import 'package:flutter_commander/flutter_commander.dart';

/// Deterministic [CommandScope] implementation for unit-testing commands.
///
/// Records every emitted state ([states] / [history]), side effect ([effects]),
/// and chained intent ([dispatchedIntents]) in memory without requiring a full
/// [Commander] instance.
class TestCommandScope<S, E> implements CommandScope<S, E> {
  /// Creates a [TestCommandScope] starting at [initialState].
  ///
  /// Provide [onDispatch] to react to chained intents dispatched through
  /// [dispatch].
  TestCommandScope(
    this.initialState, {
    CancellationToken? cancellationToken,
    this.onDispatch,
  })  : _state = initialState,
        _history = <S>[initialState],
        _cancellationToken = cancellationToken ?? CancellationToken();

  /// The initial state supplied when creating or resetting this scope.
  final S initialState;

  /// Optional callback invoked when [dispatch] is called and not cancelled.
  final FutureOr<void> Function(CommandIntent intent)? onDispatch;

  S _state;
  final List<S> _states = <S>[];
  final List<S> _history;
  final List<E> _effects = <E>[];
  final List<CommandIntent> _dispatchedIntents = <CommandIntent>[];
  final List<void Function()> _onCancelCallbacks = <void Function()>[];
  CancellationToken _cancellationToken;
  bool _isCancelled = false;

  @override
  S get state => _state;

  /// States emitted via [updateState], excluding [initialState].
  List<S> get states => List<S>.unmodifiable(_states);

  /// Full state history including [initialState] followed by every emitted state.
  List<S> get history => List<S>.unmodifiable(_history);

  /// Side effects emitted via [emitSideEffect].
  List<E> get effects => List<E>.unmodifiable(_effects);

  /// Intents dispatched via [dispatch] while the scope was not cancelled.
  List<CommandIntent> get dispatchedIntents =>
      List<CommandIntent>.unmodifiable(_dispatchedIntents);

  @override
  CancellationToken get cancellationToken => _cancellationToken;

  @override
  bool get isCancelled => _isCancelled || _cancellationToken.isCancelled;

  /// Returns `true` if any emitted state in [states] satisfies [predicate].
  bool hasState(bool Function(S state) predicate) => _states.any(predicate);

  /// Returns `true` if any emitted effect in [effects] satisfies [predicate].
  bool hasEffect(bool Function(E effect) predicate) => _effects.any(predicate);

  /// Cancels this scope and invokes all registered cancellation callbacks.
  void cancel() {
    if (_isCancelled) {
      return;
    }
    _isCancelled = true;
    _cancellationToken.cancel();

    final List<void Function()> callbacks =
        List<void Function()>.of(_onCancelCallbacks);
    _onCancelCallbacks.clear();
    for (final void Function() callback in callbacks) {
      callback();
    }
  }

  /// Resets state, history, effects, dispatched intents, and cancellation status.
  void reset() {
    _state = initialState;
    _states.clear();
    _history
      ..clear()
      ..add(initialState);
    _effects.clear();
    _dispatchedIntents.clear();
    _isCancelled = false;
    _onCancelCallbacks.clear();
    _cancellationToken = CancellationToken();
  }

  @override
  void updateState(S Function(S current) reducer) {
    if (isCancelled) {
      return;
    }
    final S nextState = reducer(_state);
    if (identical(_state, nextState) || _state == nextState) {
      return;
    }
    _state = nextState;
    _states.add(nextState);
    _history.add(nextState);
  }

  @override
  void emitSideEffect(E effect) {
    if (isCancelled) {
      return;
    }
    _effects.add(effect);
  }

  @override
  Future<void> dispatch(CommandIntent intent) async {
    if (isCancelled) {
      return;
    }
    _dispatchedIntents.add(intent);
    final FutureOr<void> Function(CommandIntent intent)? handler = onDispatch;
    if (handler != null) {
      await handler(intent);
    }
  }

  @override
  void throwIfCancelled() {
    if (isCancelled) {
      _cancellationToken.throwIfCancelled();
    }
  }

  @override
  Future<T> race<T>(Future<T> future) {
    throwIfCancelled();
    final Completer<T> completer = Completer<T>();

    final void Function() detach = attach(() {
      if (!completer.isCompleted) {
        try {
          throwIfCancelled();
        } catch (error, stackTrace) {
          completer.completeError(error, stackTrace);
        }
      }
    });

    future.then(
      (T value) {
        detach();
        if (!completer.isCompleted) {
          if (isCancelled) {
            try {
              throwIfCancelled();
            } catch (error, stackTrace) {
              completer.completeError(error, stackTrace);
            }
          } else {
            completer.complete(value);
          }
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        detach();
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
    );

    return completer.future;
  }

  @override
  Future<T> runCancellable<T>(FutureOr<T> Function() operation) async {
    throwIfCancelled();
    final FutureOr<T> result = operation();
    final T value = result is Future<T> ? await race<T>(result) : result;
    throwIfCancelled();
    return value;
  }

  @override
  Future<void> sleep(Duration duration) {
    throwIfCancelled();
    final Completer<void> completer = Completer<void>();
    late final Timer timer;

    final void Function() detach = attach(() {
      timer.cancel();
      if (!completer.isCompleted) {
        try {
          throwIfCancelled();
        } catch (error, stackTrace) {
          completer.completeError(error, stackTrace);
        }
      }
    });

    timer = Timer(duration, () {
      detach();
      if (!completer.isCompleted) {
        completer.complete();
      }
    });

    return completer.future;
  }

  @override
  StreamSubscription<T> listen<T>(
    Stream<T> stream, {
    void Function(T data)? onData,
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    if (isCancelled) {
      final StreamSubscription<T> emptySub = Stream<T>.empty().listen(null);
      unawaited(emptySub.cancel());
      return emptySub;
    }

    void Function()? detach;
    var detached = false;

    void release() {
      if (detached) return;
      detached = true;
      detach?.call();
    }

    final StreamSubscription<T> subscription = stream.listen(
      (T data) {
        if (isCancelled) {
          return;
        }
        onData?.call(data);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!isCancelled && onError != null) {
          _invokeErrorCallback(onError, error, stackTrace);
        }
        if (cancelOnError == true) {
          release();
        }
      },
      onDone: () {
        release();
        if (!isCancelled) {
          onDone?.call();
        }
      },
      cancelOnError: cancelOnError,
    );

    if (!detached) {
      detach = attach(() {
        unawaited(subscription.cancel());
      });
    }

    return subscription;
  }

  @override
  Future<void> forEach<T>(
    Stream<T> stream, {
    required void Function(T data) onData,
    Function? onError,
    bool? cancelOnError,
  }) {
    if (isCancelled) {
      return Future<void>.value();
    }

    final Completer<void> completer = Completer<void>();
    late final StreamSubscription<T> subscription;
    void Function()? detach;

    void completeCleanly() {
      detach?.call();
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    subscription = stream.listen(
      (T data) {
        if (isCancelled) {
          return;
        }
        try {
          onData(data);
        } catch (error, stackTrace) {
          detach?.call();
          unawaited(subscription.cancel());
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (isCancelled) return;
        if (onError != null) {
          _invokeErrorCallback(onError, error, stackTrace);
          if (cancelOnError == true) {
            completeCleanly();
          }
        } else {
          detach?.call();
          unawaited(subscription.cancel());
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        }
      },
      onDone: completeCleanly,
      cancelOnError: cancelOnError,
    );

    if (!completer.isCompleted) {
      detach = attach(() {
        unawaited(subscription.cancel());
        if (!completer.isCompleted) {
          completer.complete();
        }
      });
    }

    return completer.future;
  }

  @override
  void Function() attach(void Function() onCancel) {
    if (isCancelled) {
      onCancel();
      return () {};
    }
    _onCancelCallbacks.add(onCancel);
    var detached = false;
    return () {
      if (detached) {
        return;
      }
      detached = true;
      _onCancelCallbacks.remove(onCancel);
    };
  }
}

void _invokeErrorCallback(
  Function onError,
  Object error,
  StackTrace stackTrace,
) {
  if (onError is void Function(Object, StackTrace)) {
    onError(error, stackTrace);
  } else if (onError is void Function(Object)) {
    onError(error);
  } else {
    try {
      Function.apply(onError, <Object>[error, stackTrace]);
    } on NoSuchMethodError {
      Function.apply(onError, <Object>[error]);
    }
  }
}
