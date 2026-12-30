import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../core/command.dart';
import '../core/command_interceptor.dart';
import '../core/command_metadata.dart';
import '../core/command_middleware.dart';
import '../core/command_scope.dart';
import '../core/commander_observer.dart';
import '../core/execution_policy.dart';
import '../core/intent.dart';
import '../core/retry_policy.dart';
import '../core/vm_service_extension.dart';
import 'command_registry.dart';
import 'command_runner.dart';

/// Thrown when a [CommandIntent] is dispatched without any matching registered [Command].
class UnregisteredIntentException implements Exception {
  /// The unmatched intent instance.
  final CommandIntent intent;

  /// The commander runtime type on which [intent] was dispatched.
  final Type? commanderType;

  /// All intent types registered on the commander when the lookup failed.
  final List<Type> registeredIntents;

  /// Creates an [UnregisteredIntentException] for [intent].
  const UnregisteredIntentException(
    this.intent, {
    this.commanderType,
    this.registeredIntents = const <Type>[],
  });

  @override
  String toString() {
    final target = commanderType != null ? ' on $commanderType' : '';
    final registered = registeredIntents.isNotEmpty
        ? ' Registered intents: ${registeredIntents.join(', ')}.'
        : ' No intents are currently registered.';
    return 'UnregisteredIntentException: No command registered for intent of type ${intent.runtimeType}$target.$registered '
        'Ensure you registered it via bind(...) or on<${intent.runtimeType}>((scope, intent) => ...).';
  }
}

/// The core reactive orchestrator in `flutter_commander`.
///
/// Implements [ValueListenable] for high-performance reactive Flutter UI bindings
/// while orchestrating commands, concurrency policies, side-effect streams,
/// middlewares, and telemetry interceptors.
///
/// Example:
/// ```dart
/// class OrderCommander extends Commander<OrderIntent, OrderState, OrderEffect> {
///   OrderCommander(OrderRepository repo) : super(OrderState.initial()) {
///     bind(SubmitOrderCommand(repo));
///     on<ResetFormIntent>((scope, intent) {
///       scope.updateState((s) => OrderState.initial());
///     });
///   }
/// }
/// ```
abstract class Commander<I extends CommandIntent, S, E>
    with ChangeNotifier
    implements ValueListenable<S> {
  /// Global observer for monitoring telemetry, analytics, and crashes across
  /// all commanders in the application.
  static CommanderObserver? observer;

  /// In debug mode, logs a diagnostic warning when an `updateState` reducer
  /// returns the exact same state reference (`identical(oldState, newState)`).
  ///
  /// This helps catch in-place mutation bugs (e.g. `state.items.add(x); return state;`)
  /// which cause state updates to be skipped.
  static bool debugWarnOnIdenticalState = true;

  /// In debug mode, logs a diagnostic warning when a command is registered for
  /// an intent type that already has a registered handler.
  static bool debugWarnOnDuplicateRegistration = true;

  /// In debug mode, controls whether unhandled command errors may be logged.
  static bool debugLogUnhandledErrors = true;

  /// Whether to trace command executions, state mutations, and side-effects
  /// to the Dart VM Timeline and emit DevTools extension events.
  ///
  /// Defaults to `true` in debug and profile modes (`!kReleaseMode`), and
  /// `false` in production release builds for zero runtime overhead.
  static bool enableTimelineTracing = !kReleaseMode;

  /// Whether to include serialized `toString()` payloads for states and effects
  /// in timeline traces and DevTools events.
  ///
  /// Defaults to `kDebugMode` to avoid `toString()` overhead in profile builds.
  static bool includeStateDetailsInTracing = kDebugMode;

  static const int _maxPendingEffectsBuffer = 32;
  final Queue<E> _unhandledEffectsBuffer = Queue<E>();
  final List<void Function()> _disposables = <void Function()>[];

  S _state;
  bool _isDisposed = false;
  bool _isInitialized = false;

  late final StreamController<E> _effectsController;
  final List<CommandInterceptor> _interceptors = [];
  final List<CommandMiddleware> _middlewares = [];
  late final CommandRegistry<S, E> _registry;
  late final CommandRunner<S, E> _runner;

  /// Creates a [Commander] with an [initialState] and optional [interceptors]
  /// and [middlewares].
  ///
  /// [onInit] is NOT invoked synchronously inside the constructor. Instead, it
  /// runs automatically in the next microtask or on the first call to
  /// [ensureInitialized], [dispatch], [dispatchSystem], [isRunning],
  /// [registeredCommands], or [describe].
  Commander(
    S initialState, {
    List<CommandInterceptor>? interceptors,
    List<CommandMiddleware>? middlewares,
  }) : _state = initialState {
    if (interceptors != null) {
      _interceptors.addAll(interceptors);
    }
    if (middlewares != null) {
      _middlewares.addAll(middlewares);
    }

    _effectsController = StreamController<E>.broadcast(
      onListen: _flushPendingEffects,
    );

    try {
      Commander.observer?.onCommanderCreated(this);
    } catch (_) {}

    _registry = CommandRegistry<S, E>();
    _runner = CommandRunner<S, E>(
      commander: this,
      getState: () => _state,
      updateState: _handleUpdateState,
      emitSideEffect: _handleEmitSideEffect,
      dispatch: dispatchSystem,
      interceptors: _interceptors,
      middlewares: _middlewares,
      onError: (command, intent, error, stackTrace) {
        onError(error, stackTrace, intent);
      },
    );

    registerCommanderForInspection(this);
    scheduleMicrotask(_ensureInitialized);
  }

  /// Ensures [onInit] has been called exactly once if this commander has not
  /// yet been initialized or disposed.
  void ensureInitialized() => _ensureInitialized();

  void _ensureInitialized() {
    if (_isInitialized || _isDisposed) return;
    _isInitialized = true;
    onInit();
  }

  /// Lifecycle hook invoked once after construction finishes (via microtask or
  /// lazily before first command dispatch or inspection).
  ///
  /// Can be overridden by subclasses or mixins (such as `SavedStateMixin` or
  /// `UndoRedoMixin`) to perform initial setups, intent registrations, or
  /// asynchronous tasks.
  @protected
  @mustCallSuper
  void onInit() {}

  void _flushPendingEffects() {
    if (_unhandledEffectsBuffer.isEmpty) return;

    // Dispatch buffered cold-start effects to the newly attached listener
    scheduleMicrotask(() {
      while (_unhandledEffectsBuffer.isNotEmpty &&
          !_effectsController.isClosed &&
          _effectsController.hasListener) {
        final effect = _unhandledEffectsBuffer.removeFirst();
        _effectsController.add(effect);
      }
    });
  }

  /// The current state of this commander.
  S get state => _state;

  /// Implementation of [ValueListenable.value].
  @override
  S get value => _state;

  /// Broadcast stream of one-shot side effects.
  Stream<E> get effects => _effectsController.stream;

  /// Whether this commander has been disposed.
  bool get isDisposed => _isDisposed;

  /// Whether any execution for intent type [T] (optionally scoped by
  /// [concurrencyKey]) is currently running.
  bool isRunning<T extends CommandIntent>([Object? concurrencyKey]) {
    _ensureInitialized();
    return _runner.isRunning<T>(concurrencyKey);
  }

  /// Total number of currently active command executions.
  int get activeExecutionCount => _runner.activeExecutionCount;

  /// Reactive [Listenable] notified whenever active execution counts change.
  Listenable get executionStatus => _runner.executionStatus;

  /// Unmodifiable metadata snapshot of all registered commands and their live
  /// execution counters.
  List<CommandMetadata> get registeredCommands {
    _ensureInitialized();
    return List<CommandMetadata>.unmodifiable(
      _registry.entries.map((entry) {
        final cmd = entry.command;
        final active = _runner.activeCountForCommand(cmd);
        return CommandMetadata(
          intentType: entry.intentType,
          commandType: cmd.runtimeType,
          policy: cmd.policy,
          debounce: cmd.debounce,
          throttle: cmd.throttle,
          hasRetry: cmd.retry != null && cmd.retry!.maxAttempts > 1,
          isRunning: active > 0,
          activeCount: active,
        );
      }),
    );
  }

  /// Produces a JSON-compatible diagnostic snapshot of this commander.
  Map<String, Object?> describe() {
    _ensureInitialized();
    return <String, Object?>{
      'type': runtimeType.toString(),
      'state': _state.toString(),
      'isDisposed': _isDisposed,
      'activeExecutions': activeExecutionCount,
      'commands': registeredCommands.map((c) => c.toJson()).toList(),
    };
  }

  /// Adds a telemetry/logging [interceptor] to this commander.
  void addInterceptor(CommandInterceptor interceptor) {
    _interceptors.add(interceptor);
  }

  /// Removes an active [interceptor].
  void removeInterceptor(CommandInterceptor interceptor) {
    _interceptors.remove(interceptor);
  }

  /// Adds a [middleware] wrapping command executions on this commander.
  void addMiddleware(CommandMiddleware middleware) {
    _middlewares.add(middleware);
  }

  /// Removes an active [middleware].
  void removeMiddleware(CommandMiddleware middleware) {
    _middlewares.remove(middleware);
  }

  /// Registers a formal [Command] class for intent type [T] within [I].
  @protected
  void bind<T extends I>(Command<T, S, E> command) {
    _registry.register<T>(command);
  }

  /// Registers an inline DSL action for intent type [T] within [I].
  @protected
  void on<T extends I>(
    FutureOr<void> Function(CommandScope<S, E> scope, T intent) handler, {
    ExecutionPolicy policy = ExecutionPolicy.concurrent,
    Object? Function(T intent)? concurrencyKey,
    Duration? debounce,
    Duration? throttle,
    RetryPolicy? retry,
  }) {
    _registry.registerInline<T>(
      handler,
      policy: policy,
      concurrencyKey: concurrencyKey,
      debounce: debounce,
      throttle: throttle,
      retry: retry,
    );
  }

  /// Registers a formal [Command] class for any [CommandIntent] subtype [T],
  /// including system/mixin intents when [I] is a `sealed class`.
  @protected
  void bindSystem<T extends CommandIntent>(Command<T, S, E> command) {
    _registry.register<T>(command);
  }

  /// Registers an inline handler for any [CommandIntent] subtype [T],
  /// including system/mixin intents when [I] is a `sealed class`.
  @protected
  void onSystem<T extends CommandIntent>(
    FutureOr<void> Function(CommandScope<S, E> scope, T intent) handler, {
    ExecutionPolicy policy = ExecutionPolicy.concurrent,
    Object? Function(T intent)? concurrencyKey,
    Duration? debounce,
    Duration? throttle,
    RetryPolicy? retry,
  }) {
    _registry.registerInline<T>(
      handler,
      policy: policy,
      concurrencyKey: concurrencyKey,
      debounce: debounce,
      throttle: throttle,
      retry: retry,
    );
  }

  /// Observes state changes on [other] commander and invokes [listener] with
  /// the previous and current state whenever the state changes.
  ///
  /// The subscription is automatically cleaned up when this commander is disposed.
  @protected
  void listenTo<OI extends CommandIntent, OS, OE>(
    Commander<OI, OS, OE> other,
    void Function(OS previous, OS current) listener,
  ) {
    if (_isDisposed || other.isDisposed) return;

    var previous = other.state;
    void handleChange() {
      if (_isDisposed || other.isDisposed) return;
      final current = other.state;
      if (identical(previous, current) || previous == current) return;
      final prev = previous;
      previous = current;
      listener(prev, current);
    }

    other.addListener(handleChange);
    _disposables.add(() {
      if (!other.isDisposed) {
        other.removeListener(handleChange);
      }
    });
  }

  /// Subscribes to one-shot side effects emitted by [other] commander.
  ///
  /// The subscription is automatically cancelled when this commander is disposed.
  @protected
  void listenEffects<OI extends CommandIntent, OS, OE>(
    Commander<OI, OS, OE> other,
    void Function(OE effect) listener,
  ) {
    if (_isDisposed || other.isDisposed) return;

    final subscription = other.effects.listen((effect) {
      if (_isDisposed || other.isDisposed) return;
      listener(effect);
    });
    _disposables.add(() => unawaited(subscription.cancel()));
  }

  /// Hook invoked whenever an unhandled error occurs during the execution of a command.
  ///
  /// By default, this method rethrows the error with its original [stackTrace].
  /// Subclasses can override this method to handle errors globally (e.g. logging to
  /// Crashlytics, emitting an error side effect, or updating error state) without
  /// letting unhandled exceptions crash the UI layer.
  @protected
  void onError(
    Object error,
    StackTrace stackTrace,
    CommandIntent intent,
  ) {
    assert(() {
      if (debugLogUnhandledErrors && kDebugMode) {
        debugPrint(
          '[flutter_commander] [UnhandledError] in $runtimeType while '
          'handling ${intent.runtimeType}: $error\n$stackTrace',
        );
      }
      return true;
    }());
    Error.throwWithStackTrace(error, stackTrace);
  }

  /// Dispatches a strictly typed [intent] to be processed by its corresponding
  /// registered [Command].
  Future<void> dispatch(I intent) => _dispatchInternal(intent);

  /// Dispatches any [CommandIntent] (such as system/mixin intents like
  /// `UndoIntent` or chained intents) to its corresponding registered [Command].
  Future<void> dispatchSystem(CommandIntent intent) =>
      _dispatchInternal(intent);

  Future<void> _dispatchInternal(CommandIntent intent) {
    if (_isDisposed) return Future<void>.value();
    _ensureInitialized();

    final command = _registry.find(intent);
    if (command == null) {
      throw UnregisteredIntentException(
        intent,
        commanderType: runtimeType,
        registeredIntents: _registry.registeredIntentTypes,
      );
    }

    try {
      final result = _runner.run(command, intent);
      if (result is Future) {
        // Attach an internal error handler to the future chain so that if
        // the caller uses fire-and-forget (e.g. onPressed: () => dispatch(...))
        // and does not await it, an unhandled error will not crash the root Zone.
        // Callers that DO await or expectLater will still receive the error normally.
        result.catchError((_) {});
        return result;
      }
      return Future<void>.value();
    } catch (error, stackTrace) {
      final future = Future<void>.error(error, stackTrace);
      future.catchError((_) {});
      return future;
    }
  }

  /// Updates the state using the provided pure [reducer].
  ///
  /// Note: States must be immutable. If the [reducer] returns an identical or
  /// equal (`==`) state, [notifyListeners] is skipped to prevent redundant rebuilds.
  void _handleUpdateState(S Function(S current) reducer) {
    if (_isDisposed) return;

    final oldState = _state;
    final newState = reducer(oldState);

    // Skip if state is identical or equal
    if (identical(oldState, newState) || oldState == newState) {
      assert(() {
        if (identical(oldState, newState) &&
            debugWarnOnIdenticalState &&
            kDebugMode) {
          debugPrint(
            '[flutter_commander] [Warning] updateState reducer in $runtimeType returned the identical state instance. '
            'If you modified fields in-place on the existing state, the update was skipped because '
            'flutter_commander enforces immutability. Return a new state instance (e.g. using copyWith).',
          );
        }
        return true;
      }());
      return;
    }

    if (enableTimelineTracing) {
      final commanderName = runtimeType.toString();
      String? oldStateStr;
      String? newStateStr;
      if (includeStateDetailsInTracing) {
        oldStateStr = oldState.toString();
        newStateStr = newState.toString();
      }

      developer.Timeline.timeSync(
        'Commander: StateUpdate ($commanderName)',
        () {
          _state = newState;
        },
        arguments: <String, String>{
          'commander': commanderName,
          if (oldStateStr != null) 'oldState': oldStateStr,
          if (newStateStr != null) 'newState': newStateStr,
        },
      );
      final commanderId = commanderDebugId(this);
      developer.postEvent('flutter_commander:state_changed', <String, Object?>{
        if (commanderId != null) 'commanderId': commanderId,
        'commander': commanderName,
        if (oldStateStr != null) 'oldState': oldStateStr,
        if (newStateStr != null) 'newState': newStateStr,
      });
    } else {
      _state = newState;
    }

    if (Commander.observer != null) {
      try {
        Commander.observer!.onStateChanged(this, oldState, newState);
      } catch (_) {}
    }
    if (_interceptors.isNotEmpty) {
      for (var i = 0; i < _interceptors.length; i++) {
        try {
          _interceptors[i].onStateChanged(oldState, newState);
        } catch (_) {}
      }
    }

    onStateChanged(oldState, newState);

    notifyListeners();
  }

  /// Lifecycle hook called after state transitions from [oldState] to [newState].
  @protected
  @mustCallSuper
  void onStateChanged(S oldState, S newState) {}

  /// Lifecycle hook called when state is restored from persistence or history.
  @protected
  @mustCallSuper
  void onStateRestored(S oldState, S newState) {}

  /// Restores or overrides the state directly (e.g. from `SavedStateMixin` or undo/redo).
  ///
  /// If [restoredState] equals the current state, listeners are not notified.
  @protected
  void restoreState(S restoredState) {
    if (_isDisposed) return;

    final oldState = _state;
    if (identical(oldState, restoredState) || oldState == restoredState) {
      return;
    }

    if (enableTimelineTracing) {
      final commanderName = runtimeType.toString();
      String? oldStateStr;
      String? newStateStr;
      if (includeStateDetailsInTracing) {
        oldStateStr = oldState.toString();
        newStateStr = restoredState.toString();
      }

      developer.Timeline.timeSync(
        'Commander: StateRestore ($commanderName)',
        () {
          _state = restoredState;
        },
        arguments: <String, String>{
          'commander': commanderName,
          if (oldStateStr != null) 'oldState': oldStateStr,
          if (newStateStr != null) 'newState': newStateStr,
        },
      );
      final commanderId = commanderDebugId(this);
      developer.postEvent('flutter_commander:state_changed', <String, Object?>{
        if (commanderId != null) 'commanderId': commanderId,
        'commander': commanderName,
        if (oldStateStr != null) 'oldState': oldStateStr,
        if (newStateStr != null) 'newState': newStateStr,
      });
    } else {
      _state = restoredState;
    }

    if (Commander.observer != null) {
      try {
        Commander.observer!.onStateChanged(this, oldState, restoredState);
      } catch (_) {}
    }
    if (_interceptors.isNotEmpty) {
      for (var i = 0; i < _interceptors.length; i++) {
        try {
          _interceptors[i].onStateChanged(oldState, restoredState);
        } catch (_) {}
      }
    }

    onStateRestored(oldState, restoredState);
    notifyListeners();
  }

  /// Seeds an initial or intermediate [seedState] for testing purposes before actions execute.
  @visibleForTesting
  void testSeed(S seedState) {
    restoreState(seedState);
  }

  /// Emits [nextState] through the normal state-update pipeline for testing fakes.
  @visibleForTesting
  void testEmitState(S nextState) {
    _handleUpdateState((_) => nextState);
  }

  /// Emits a one-shot [effect] through the normal side-effect pipeline for testing fakes.
  @visibleForTesting
  void testEmitEffect(E effect) {
    _handleEmitSideEffect(effect);
  }

  /// Emits a one-shot side effect directly through this commander's effects stream.
  @protected
  void emitSideEffect(E effect) => _handleEmitSideEffect(effect);

  void _handleEmitSideEffect(E effect) {
    if (_isDisposed) return;

    if (Commander.observer != null) {
      try {
        Commander.observer!.onEffectEmitted(this, effect);
      } catch (_) {}
    }
    if (_interceptors.isNotEmpty) {
      for (var i = 0; i < _interceptors.length; i++) {
        try {
          _interceptors[i].onEffectEmitted(effect);
        } catch (_) {}
      }
    }

    if (enableTimelineTracing) {
      final commanderName = runtimeType.toString();
      final effectStr = includeStateDetailsInTracing ? effect.toString() : null;

      developer.Timeline.timeSync(
        'Commander: EmitEffect ($commanderName)',
        () {},
        arguments: <String, String>{
          'commander': commanderName,
          if (effectStr != null) 'effect': effectStr,
        },
      );
      final commanderId = commanderDebugId(this);
      developer.postEvent('flutter_commander:effect_emitted', <String, Object?>{
        if (commanderId != null) 'commanderId': commanderId,
        'commander': commanderName,
        if (effectStr != null) 'effect': effectStr,
      });
    }

    if (_effectsController.hasListener) {
      if (!_effectsController.isClosed) {
        _effectsController.add(effect);
      }
    } else {
      // Buffer cold-start effect until first listener subscribes
      if (_unhandledEffectsBuffer.length >= _maxPendingEffectsBuffer) {
        _unhandledEffectsBuffer.removeFirst();
      }
      _unhandledEffectsBuffer.add(effect);
    }
  }

  @override
  @mustCallSuper
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;

    unregisterCommanderForInspection(this);

    for (var i = 0; i < _disposables.length; i++) {
      try {
        _disposables[i]();
      } catch (_) {}
    }
    _disposables.clear();

    try {
      Commander.observer?.onCommanderDisposed(this);
    } catch (_) {}
    _unhandledEffectsBuffer.clear();
    _runner.dispose();
    _registry.clear();
    unawaited(_effectsController.close());

    super.dispose();
  }
}

/// Convenience base class for commanders that do not emit side effects.
///
/// Equivalent to `Commander<I, S, Never>`.
abstract class SimpleCommander<I extends CommandIntent, S>
    extends Commander<I, S, Never> {
  /// Creates a [SimpleCommander] with an [initialState] and optional
  /// [interceptors] and [middlewares].
  SimpleCommander(
    super.initialState, {
    super.interceptors,
    super.middlewares,
  });
}
