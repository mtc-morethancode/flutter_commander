import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../core/cancellation_token.dart';
import '../core/command.dart';
import '../core/command_interceptor.dart';
import '../core/command_middleware.dart';
import '../core/command_scope.dart';
import '../core/execution_policy.dart';
import '../core/intent.dart';
import '../core/retry_policy.dart';
import '../core/vm_service_extension.dart';
import 'commander.dart';

/// Runner responsible for orchestrating command execution under their specified
/// [ExecutionPolicy], managing queues, cancellation tokens, debounce timers,
/// leading-edge throttles, retries, middlewares, and interceptors.
class CommandRunner<S, E> {
  final Commander<dynamic, S, E>? _commander;
  final S Function() _getState;
  final void Function(S Function(S current) reducer) _updateState;
  final void Function(E effect) _emitSideEffect;
  final Future<void> Function(CommandIntent intent)? _dispatch;
  final List<CommandInterceptor> _interceptors;
  final List<CommandMiddleware> _middlewares;
  final void Function(
    Command<dynamic, S, E> command,
    CommandIntent intent,
    Object error,
    StackTrace stackTrace,
  )? _onError;

  // Active state tracked by execution key (command identity + optional concurrency key)
  final Map<_ExecutionKey, CancellationToken> _activeTokens = {};
  final Map<_ExecutionKey, Future<void>> _activeExecutions = {};
  final Map<_ExecutionKey, Queue<_QueuedExecution<S, E>>> _queues = {};
  final Map<_ExecutionKey, _DebounceState> _debounceTimers = {};
  final Map<_ExecutionKey, Timer> _throttleTimers = {};

  // All in-flight tokens (including concurrent executions and active streams)
  final Set<CancellationToken> _inFlightTokens = {};
  final Map<_ExecutionKey, Set<CancellationToken>> _activeStreamTokens = {};

  // Active execution counters for O(1) introspection
  final Map<_ExecutionKey, int> _activeCountByKey = {};
  final Map<Command<dynamic, S, E>, int> _activeCountByCommand = {};
  final Map<Type, Map<Object?, int>> _activeByIntentAndKey = {};
  final Map<CancellationToken, (CommandIntent intent, Object? key)>
      _activeEntries = {};
  int _totalActiveExecutions = 0;
  final _ExecutionStatusNotifier _executionStatus = _ExecutionStatusNotifier();

  bool _isDisposed = false;

  /// Creates a [CommandRunner] wired to the commander's state, effect channels,
  /// middlewares, interceptors, and error handler.
  CommandRunner({
    required Commander<dynamic, S, E>? commander,
    required S Function() getState,
    required void Function(S Function(S current) reducer) updateState,
    required void Function(E effect) emitSideEffect,
    required List<CommandInterceptor> interceptors,
    List<CommandMiddleware>? middlewares,
    Future<void> Function(CommandIntent intent)? dispatch,
    void Function(
      Command<dynamic, S, E> command,
      CommandIntent intent,
      Object error,
      StackTrace stackTrace,
    )? onError,
  })  : _commander = commander,
        _getState = getState,
        _updateState = updateState,
        _emitSideEffect = emitSideEffect,
        _dispatch = dispatch,
        _interceptors = interceptors,
        _middlewares = middlewares ?? const <CommandMiddleware>[],
        _onError = onError;

  /// Total number of currently active command executions.
  int get activeExecutionCount => _totalActiveExecutions;

  /// Reactive [Listenable] notified whenever active execution counts change.
  Listenable get executionStatus => _executionStatus;

  /// Returns whether an execution for intent type [T] (optionally scoped by
  /// [concurrencyKey]) is currently running.
  bool isRunning<T extends CommandIntent>([Object? concurrencyKey]) {
    if (T == CommandIntent) {
      if (concurrencyKey == null) {
        return _totalActiveExecutions > 0;
      }
      for (final byKey in _activeByIntentAndKey.values) {
        if ((byKey[concurrencyKey] ?? 0) > 0) {
          return true;
        }
      }
      return false;
    }

    final byKey = _activeByIntentAndKey[T];
    if (byKey != null && byKey.isNotEmpty) {
      if (concurrencyKey == null || (byKey[concurrencyKey] ?? 0) > 0) {
        return true;
      }
    }

    // Fallback for polymorphic base intent types (e.g. sealed class FeatureIntent).
    for (final entry in _activeEntries.values) {
      if (entry.$1 is T &&
          (concurrencyKey == null || entry.$2 == concurrencyKey)) {
        return true;
      }
    }
    return false;
  }

  /// Returns the number of currently active executions for [command].
  int activeCountForCommand(Command<dynamic, S, E> command) =>
      _activeCountByCommand[command] ?? 0;

  /// Runs [command] with [intent] respecting [command.debounce],
  /// [command.throttle], and [command.policy].
  FutureOr<void> run(Command<dynamic, S, E> command, CommandIntent intent) {
    if (_isDisposed) return null;

    if (command.debounce != null && command.debounce! > Duration.zero) {
      return _runDebounced(command, intent, command.debounce!);
    }

    return _dispatchToPolicy(command, intent);
  }

  Future<void> _runDebounced(
    Command<dynamic, S, E> command,
    CommandIntent intent,
    Duration duration,
  ) {
    final execKey = _ExecutionKey(command, _getConcurrencyKey(command, intent));

    // Cancel previous pending timer for this key
    final existing = _debounceTimers.remove(execKey);
    if (existing != null) {
      existing.timer.cancel();
      if (!existing.completer.isCompleted) {
        existing.completer.complete();
      }
    }

    // Under ExecutionPolicy.restart, eagerly cancel any already in-flight
    // execution (or retained stream) so stale results cannot land while the
    // new debounce window is pending.
    if (command.policy == ExecutionPolicy.restart) {
      _cancelActiveForRestart(execKey, command, intent);
    }

    final completer = Completer<void>();
    final timer = Timer(duration, () async {
      _debounceTimers.remove(execKey);
      if (_isDisposed) {
        if (!completer.isCompleted) completer.complete();
        return;
      }
      try {
        await _dispatchToPolicy(command, intent);
        if (!completer.isCompleted) completer.complete();
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });

    _debounceTimers[execKey] = _DebounceState(timer, completer);
    return completer.future;
  }

  FutureOr<void> _dispatchToPolicy(
    Command<dynamic, S, E> command,
    CommandIntent intent,
  ) {
    final throttle = command.throttle;
    if (throttle != null && throttle > Duration.zero) {
      final execKey =
          _ExecutionKey(command, _getConcurrencyKey(command, intent));
      final existingTimer = _throttleTimers[execKey];
      if (existingTimer != null && existingTimer.isActive) {
        _notifyIntentDropped(command, intent, 'throttle');
        return null;
      }
      _throttleTimers[execKey] = Timer(throttle, () {
        _throttleTimers.remove(execKey);
      });
    }

    switch (command.policy) {
      case ExecutionPolicy.drop:
        return _runDrop(command, intent);
      case ExecutionPolicy.restart:
        return _runRestart(command, intent);
      case ExecutionPolicy.queue:
        return _runQueue(command, intent);
      case ExecutionPolicy.concurrent:
        return _runConcurrent(command, intent);
    }
  }

  Object? _getConcurrencyKey(
    Command<dynamic, S, E> command,
    CommandIntent intent,
  ) {
    return command.resolveConcurrencyKey(intent);
  }

  FutureOr<void> _runDrop(
    Command<dynamic, S, E> command,
    CommandIntent intent,
  ) {
    final execKey = _ExecutionKey(command, _getConcurrencyKey(command, intent));
    final active = _activeExecutions[execKey];
    if (active != null) {
      _notifyIntentDropped(command, intent, ExecutionPolicy.drop.name);
      return null;
    }

    final token = CancellationToken();
    _activeTokens[execKey] = token;

    try {
      final execution = _executeCommand(command, intent, token, execKey);
      if (execution is Future) {
        _activeExecutions[execKey] = execution;
        return execution.whenComplete(() {
          if (_activeExecutions[execKey] == execution) {
            _activeExecutions.remove(execKey);
            _activeTokens.remove(execKey);
          }
        });
      } else {
        _activeTokens.remove(execKey);
        return null;
      }
    } catch (_) {
      _activeTokens.remove(execKey);
      _activeExecutions.remove(execKey);
      rethrow;
    }
  }

  void _cancelActiveForRestart(
    _ExecutionKey execKey,
    Command<dynamic, S, E> command,
    CommandIntent intent,
  ) {
    final previousToken = _activeTokens[execKey];
    final previousStreamTokens = _activeStreamTokens.remove(execKey);
    var didRestart = false;

    if (previousToken != null && !previousToken.isCancelled) {
      didRestart = true;
      previousToken.cancel();
    }

    if (previousStreamTokens != null && previousStreamTokens.isNotEmpty) {
      for (final streamToken
          in List<CancellationToken>.from(previousStreamTokens)) {
        if (!streamToken.isCancelled) {
          didRestart = true;
          streamToken.cancel();
        }
      }
    }

    if (didRestart) {
      _notifyCommandRestarted(command, intent);
    }
  }

  FutureOr<void> _runRestart(
    Command<dynamic, S, E> command,
    CommandIntent intent,
  ) {
    final execKey = _ExecutionKey(command, _getConcurrencyKey(command, intent));

    // 1. Cancel previous running token AND any retained stream tokens for this key
    _cancelActiveForRestart(execKey, command, intent);

    // 2. Setup fresh cancellation token
    final token = CancellationToken();
    _activeTokens[execKey] = token;

    try {
      final execution = _executeCommand(command, intent, token, execKey);
      if (execution is Future) {
        _activeExecutions[execKey] = execution;
        return execution.whenComplete(() {
          if (_activeTokens[execKey] == token) {
            _activeTokens.remove(execKey);
            final _ = _activeExecutions.remove(execKey);
          }
        });
      } else {
        if (_activeTokens[execKey] == token) {
          _activeTokens.remove(execKey);
          final _ = _activeExecutions.remove(execKey);
        }
        return null;
      }
    } catch (_) {
      if (_activeTokens[execKey] == token) {
        _activeTokens.remove(execKey);
        final _ = _activeExecutions.remove(execKey);
      }
      rethrow;
    }
  }

  Future<void> _runQueue(
    Command<dynamic, S, E> command,
    CommandIntent intent,
  ) {
    final execKey = _ExecutionKey(command, _getConcurrencyKey(command, intent));
    final queue =
        _queues.putIfAbsent(execKey, () => Queue<_QueuedExecution<S, E>>());
    final completer = Completer<void>();
    final token = CancellationToken();

    final queuedItem = _QueuedExecution<S, E>(
      command: command,
      intent: intent,
      token: token,
      completer: completer,
      execKey: execKey,
    );

    queue.add(queuedItem);

    if (queue.length == 1) {
      unawaited(_processQueue(execKey));
    }

    return completer.future;
  }

  Future<void> _processQueue(_ExecutionKey execKey) async {
    final queue = _queues[execKey];
    if (queue == null) return;

    while (queue.isNotEmpty && !_isDisposed) {
      final current = queue.first;
      _activeTokens[execKey] = current.token;

      try {
        await _executeCommand(
          current.command,
          current.intent,
          current.token,
          execKey,
        );
        if (!current.completer.isCompleted) {
          current.completer.complete();
        }
      } catch (error, stackTrace) {
        if (!current.completer.isCompleted) {
          current.completer.completeError(error, stackTrace);
        }
      } finally {
        if (queue.isNotEmpty && queue.first == current) {
          queue.removeFirst();
        }
        if (_activeTokens[execKey] == current.token) {
          _activeTokens.remove(execKey);
        }
      }
    }

    if (queue.isEmpty) {
      _queues.remove(execKey);
    }
  }

  FutureOr<void> _runConcurrent(
    Command<dynamic, S, E> command,
    CommandIntent intent,
  ) {
    final execKey = _ExecutionKey(command, _getConcurrencyKey(command, intent));
    final token = CancellationToken();
    return _executeCommand(command, intent, token, execKey);
  }

  FutureOr<void> _executeCommand(
    Command<dynamic, S, E> command,
    CommandIntent intent,
    CancellationToken token,
    _ExecutionKey execKey,
  ) {
    final intentType = intent.runtimeType;
    final stopwatch = Stopwatch()..start();
    final startedAt = DateTime.now();

    developer.TimelineTask? timelineTask;
    if (Commander.enableTimelineTracing) {
      timelineTask = developer.TimelineTask()
        ..start(
          'Command: ${command.runtimeType}',
          arguments: <String, String>{
            'intent': intentType.toString(),
            'policy': command.policy.name,
            if (execKey.key != null) 'concurrencyKey': execKey.key.toString(),
          },
        );
    }

    _incrementActive(execKey, command, intent, token);

    if (Commander.enableTimelineTracing) {
      final commanderId =
          _commander != null ? commanderDebugId(_commander!) : null;
      developer.postEvent(
        'flutter_commander:command_started',
        <String, Object?>{
          if (commanderId != null) 'commanderId': commanderId,
          if (_commander != null)
            'commander': _commander.runtimeType.toString(),
          'command': command.runtimeType.toString(),
          'intent': intentType.toString(),
          'policy': command.policy.name,
        },
      );
    }

    final hasObserver = Commander.observer != null;
    final hasInterceptors = _interceptors.isNotEmpty;

    if (hasObserver) {
      try {
        Commander.observer!.onBeforeExecute(_commander, command, intent);
      } catch (_) {}
    }
    if (hasInterceptors) {
      for (var i = 0; i < _interceptors.length; i++) {
        try {
          _interceptors[i].onBeforeExecute(command, intent);
        } catch (_) {}
      }
    }

    final scope = _ControlledCommandScope<S, E>(
      getState: _getState,
      updateState: _updateState,
      emitSideEffect: _emitSideEffect,
      dispatch: _dispatch,
      cancellationToken: token,
    );

    try {
      final result =
          _invokeWithPipeline(command, scope, intent, token, startedAt);
      if (result is Future) {
        _inFlightTokens.add(token);
        return result.then(
          (_) {
            stopwatch.stop();
            _inFlightTokens.remove(token);
            _retainStreamTokenIfNeeded(execKey, token, scope);
            _decrementActive(execKey, command, intentType, token);
            timelineTask?.finish(
              arguments: const <String, String>{'status': 'completed'},
            );
            _notifyExecutionFinished(
              command,
              intent,
              stopwatch.elapsed,
              CommandExecutionStatus.completed,
            );
            _notifyAfterExecute(command, intent);
          },
          onError: (Object error, StackTrace stackTrace) {
            stopwatch.stop();
            _inFlightTokens.remove(token);
            final isCancelled =
                error is CancellationException || token.isCancelled;
            if (isCancelled) {
              timelineTask?.finish(
                arguments: const <String, String>{'status': 'cancelled'},
              );
            } else {
              timelineTask?.finish(
                arguments: <String, String>{
                  'status': 'error',
                  'error': _safeString(error),
                },
              );
            }
            _decrementActive(execKey, command, intentType, token);
            try {
              if (!isCancelled) {
                _reportError(
                  command,
                  intent,
                  error,
                  stackTrace,
                  hasObserver,
                  hasInterceptors,
                );
              }
            } finally {
              _notifyExecutionFinished(
                command,
                intent,
                stopwatch.elapsed,
                isCancelled
                    ? CommandExecutionStatus.cancelled
                    : CommandExecutionStatus.error,
              );
              _notifyAfterExecute(command, intent);
            }
          },
        );
      } else {
        // Synchronous completion
        stopwatch.stop();
        _retainStreamTokenIfNeeded(execKey, token, scope);
        _decrementActive(execKey, command, intentType, token);
        timelineTask?.finish(
          arguments: const <String, String>{'status': 'completed'},
        );
        _notifyExecutionFinished(
          command,
          intent,
          stopwatch.elapsed,
          CommandExecutionStatus.completed,
        );
        _notifyAfterExecute(command, intent);
        return null;
      }
    } on CancellationException {
      stopwatch.stop();
      timelineTask?.finish(
        arguments: const <String, String>{'status': 'cancelled'},
      );
      _decrementActive(execKey, command, intentType, token);
      _notifyExecutionFinished(
        command,
        intent,
        stopwatch.elapsed,
        CommandExecutionStatus.cancelled,
      );
      _notifyAfterExecute(command, intent);
      return null;
    } catch (error, stackTrace) {
      stopwatch.stop();
      final isCancelled = token.isCancelled;
      timelineTask?.finish(
        arguments: isCancelled
            ? const <String, String>{'status': 'cancelled'}
            : <String, String>{
                'status': 'error',
                'error': _safeString(error),
              },
      );
      _decrementActive(execKey, command, intentType, token);
      try {
        if (!isCancelled) {
          _reportError(
            command,
            intent,
            error,
            stackTrace,
            hasObserver,
            hasInterceptors,
          );
        }
      } finally {
        _notifyExecutionFinished(
          command,
          intent,
          stopwatch.elapsed,
          isCancelled
              ? CommandExecutionStatus.cancelled
              : CommandExecutionStatus.error,
        );
        _notifyAfterExecute(command, intent);
      }
      return null;
    }
  }

  FutureOr<void> _invokeWithPipeline(
    Command<dynamic, S, E> command,
    CommandScope<S, E> scope,
    CommandIntent intent,
    CancellationToken token,
    DateTime startedAt,
  ) {
    FutureOr<void> invokeCore() =>
        _executeWithRetry(command, scope, intent, token);

    if (_middlewares.isEmpty) {
      return invokeCore();
    }

    final context = CommandExecutionContext<S, E>(
      commander: _commander,
      command: command,
      intent: intent,
      scope: scope,
      metadata: <String, Object?>{},
      startedAt: startedAt,
    );

    FutureOr<void> Function() next = invokeCore;
    for (var i = _middlewares.length - 1; i >= 0; i--) {
      final middleware = _middlewares[i];
      final currentNext = next;
      next = () => middleware.intercept(context, currentNext);
    }

    return next();
  }

  FutureOr<void> _executeWithRetry(
    Command<dynamic, S, E> command,
    CommandScope<S, E> scope,
    CommandIntent intent,
    CancellationToken token,
  ) {
    final retry = command.retry;
    if (retry == null || retry.maxAttempts <= 1) {
      return command.execute(scope, intent);
    }
    return _runWithRetry(command, scope, intent, token, retry);
  }

  Future<void> _runWithRetry(
    Command<dynamic, S, E> command,
    CommandScope<S, E> scope,
    CommandIntent intent,
    CancellationToken token,
    RetryPolicy retry,
  ) async {
    for (var attempt = 1;; attempt++) {
      token.throwIfCancelled();
      try {
        await command.execute(scope, intent);
        return;
      } on CancellationException {
        rethrow;
      } catch (error, stackTrace) {
        if (token.isCancelled) {
          throw token.cancellationReason != null
              ? CancellationException(token.cancellationReason!)
              : const CancellationException();
        }
        final canRetry = attempt < retry.maxAttempts &&
            (retry.shouldRetry?.call(error, attempt) ?? true);
        if (!canRetry) {
          Error.throwWithStackTrace(error, stackTrace);
        }
        final delay = retry.delayForAttempt(attempt);
        if (delay > Duration.zero) {
          await token.sleep(delay);
        }
      }
    }
  }

  void _retainStreamTokenIfNeeded(
    _ExecutionKey execKey,
    CancellationToken token,
    _ControlledCommandScope<S, E> scope,
  ) {
    if (!token.hasListeners || token.isCancelled) return;
    _inFlightTokens.add(token);
    final streamSet =
        _activeStreamTokens.putIfAbsent(execKey, () => <CancellationToken>{});
    streamSet.add(token);

    var released = false;
    void Function()? detachRetention;

    void releaseToken() {
      if (released) return;
      released = true;
      detachRetention?.call();
      _inFlightTokens.remove(token);
      final set = _activeStreamTokens[execKey];
      if (set != null) {
        set.remove(token);
        if (set.isEmpty) {
          _activeStreamTokens.remove(execKey);
        }
      }
    }

    detachRetention = token.attach(releaseToken);

    if (scope.hasActiveStreams) {
      scope.onLastStreamClosed = () {
        if (!released) {
          releaseToken();
        }
      };
    }
  }

  void _incrementActive(
    _ExecutionKey execKey,
    Command<dynamic, S, E> command,
    CommandIntent intent,
    CancellationToken token,
  ) {
    final intentType = intent.runtimeType;
    _totalActiveExecutions++;
    _activeCountByKey[execKey] = (_activeCountByKey[execKey] ?? 0) + 1;
    _activeCountByCommand[command] = (_activeCountByCommand[command] ?? 0) + 1;
    final byKey =
        _activeByIntentAndKey.putIfAbsent(intentType, () => <Object?, int>{});
    byKey[execKey.key] = (byKey[execKey.key] ?? 0) + 1;
    _activeEntries[token] = (intent, execKey.key);
    if (!_isDisposed) {
      _executionStatus.notify();
    }
  }

  void _decrementActive(
    _ExecutionKey execKey,
    Command<dynamic, S, E> command,
    Type intentType,
    CancellationToken token,
  ) {
    _activeEntries.remove(token);
    if (_totalActiveExecutions > 0) {
      _totalActiveExecutions--;
    }

    final keyCount = _activeCountByKey[execKey];
    if (keyCount != null) {
      if (keyCount <= 1) {
        _activeCountByKey.remove(execKey);
      } else {
        _activeCountByKey[execKey] = keyCount - 1;
      }
    }

    final cmdCount = _activeCountByCommand[command];
    if (cmdCount != null) {
      if (cmdCount <= 1) {
        _activeCountByCommand.remove(command);
      } else {
        _activeCountByCommand[command] = cmdCount - 1;
      }
    }

    final byKey = _activeByIntentAndKey[intentType];
    if (byKey != null) {
      final count = byKey[execKey.key];
      if (count != null) {
        if (count <= 1) {
          byKey.remove(execKey.key);
        } else {
          byKey[execKey.key] = count - 1;
        }
      }
      if (byKey.isEmpty) {
        _activeByIntentAndKey.remove(intentType);
      }
    }

    if (!_isDisposed) {
      _executionStatus.notify();
    }
  }

  void _notifyIntentDropped(
    Command<dynamic, S, E> command,
    CommandIntent intent,
    String reason,
  ) {
    if (Commander.enableTimelineTracing) {
      final commanderId =
          _commander != null ? commanderDebugId(_commander!) : null;
      developer.postEvent(
        'flutter_commander:intent_dropped',
        <String, Object?>{
          if (commanderId != null) 'commanderId': commanderId,
          if (_commander != null)
            'commander': _commander.runtimeType.toString(),
          'command': command.runtimeType.toString(),
          'intent': intent.runtimeType.toString(),
          'policy': reason,
        },
      );
    }
    if (Commander.observer != null) {
      try {
        Commander.observer!.onIntentDropped(_commander, command, intent);
      } catch (_) {}
    }
    for (var i = 0; i < _interceptors.length; i++) {
      try {
        _interceptors[i].onIntentDropped(command, intent);
      } catch (_) {}
    }
    _notifyExecutionFinished(
      command,
      intent,
      Duration.zero,
      CommandExecutionStatus.dropped,
    );
  }

  void _notifyCommandRestarted(
    Command<dynamic, S, E> command,
    CommandIntent intent,
  ) {
    if (Commander.enableTimelineTracing) {
      final commanderId =
          _commander != null ? commanderDebugId(_commander!) : null;
      developer.postEvent(
        'flutter_commander:command_restarted',
        <String, Object?>{
          if (commanderId != null) 'commanderId': commanderId,
          if (_commander != null)
            'commander': _commander.runtimeType.toString(),
          'command': command.runtimeType.toString(),
          'intent': intent.runtimeType.toString(),
        },
      );
    }
    if (Commander.observer != null) {
      try {
        Commander.observer!.onCommandRestarted(_commander, command, intent);
      } catch (_) {}
    }
    for (var i = 0; i < _interceptors.length; i++) {
      try {
        _interceptors[i].onCommandRestarted(command, intent);
      } catch (_) {}
    }
  }

  void _notifyExecutionFinished(
    Command<dynamic, S, E> command,
    CommandIntent intent,
    Duration duration,
    CommandExecutionStatus status,
  ) {
    if (Commander.enableTimelineTracing) {
      final commanderId =
          _commander != null ? commanderDebugId(_commander!) : null;
      developer.postEvent(
        'flutter_commander:command_finished',
        <String, Object?>{
          if (commanderId != null) 'commanderId': commanderId,
          if (_commander != null)
            'commander': _commander.runtimeType.toString(),
          'command': command.runtimeType.toString(),
          'intent': intent.runtimeType.toString(),
          'policy': command.policy.name,
          'durationMs': duration.inMilliseconds,
          'status': status.name,
        },
      );
    }
    if (Commander.observer != null) {
      try {
        Commander.observer!.onExecutionFinished(
          _commander,
          command,
          intent,
          duration,
          status,
        );
      } catch (_) {}
    }
    for (var i = 0; i < _interceptors.length; i++) {
      try {
        _interceptors[i].onExecutionFinished(
          command,
          intent,
          duration,
          status,
        );
      } catch (_) {}
    }
  }

  void _notifyAfterExecute(
    Command<dynamic, S, E> command,
    CommandIntent intent,
  ) {
    if (Commander.observer != null) {
      try {
        Commander.observer!.onAfterExecute(_commander, command, intent);
      } catch (_) {}
    }
    for (var i = 0; i < _interceptors.length; i++) {
      try {
        _interceptors[i].onAfterExecute(command, intent);
      } catch (_) {}
    }
  }

  void _reportError(
    Command<dynamic, S, E> command,
    CommandIntent intent,
    Object error,
    StackTrace stackTrace,
    bool hasObserver,
    bool hasInterceptors,
  ) {
    if (hasObserver) {
      try {
        Commander.observer!
            .onError(_commander, command, intent, error, stackTrace);
      } catch (_) {}
    }
    if (hasInterceptors) {
      for (var i = 0; i < _interceptors.length; i++) {
        try {
          _interceptors[i].onError(command, intent, error, stackTrace);
        } catch (_) {}
      }
    }
    if (_onError != null) {
      _onError!(command, intent, error, stackTrace);
    } else {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  String _safeString(Object value) {
    try {
      return value.toString();
    } catch (_) {
      return value.runtimeType.toString();
    }
  }

  /// Cancels all active, queued, debounce, stream, and in-flight operations
  /// and cleans up runner resources.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;

    // Cancel all debounce timers
    for (final state in _debounceTimers.values) {
      state.timer.cancel();
      if (!state.completer.isCompleted) {
        state.completer.complete();
      }
    }
    _debounceTimers.clear();

    for (final timer in _throttleTimers.values) {
      timer.cancel();
    }
    _throttleTimers.clear();

    // Cancel all in-flight tokens across all policies (including concurrent & streams)
    for (final token in List<CancellationToken>.from(_inFlightTokens)) {
      token.cancel();
    }
    _inFlightTokens.clear();

    for (final token in List<CancellationToken>.from(_activeTokens.values)) {
      token.cancel();
    }
    _activeTokens.clear();
    _activeExecutions.clear();

    final streamTokenSets =
        List<Set<CancellationToken>>.from(_activeStreamTokens.values);
    _activeStreamTokens.clear();
    for (final tokenSet in streamTokenSets) {
      for (final token in List<CancellationToken>.from(tokenSet)) {
        token.cancel();
      }
    }

    for (final queue in _queues.values) {
      while (queue.isNotEmpty) {
        final item = queue.removeFirst();
        item.token.cancel();
        if (!item.completer.isCompleted) {
          item.completer.completeError(
            const CancellationException('Commander was disposed.'),
          );
        }
      }
    }
    _queues.clear();

    _activeCountByKey.clear();
    _activeCountByCommand.clear();
    _activeByIntentAndKey.clear();
    _activeEntries.clear();
    _totalActiveExecutions = 0;
    _executionStatus.dispose();
  }
}

class _ExecutionStatusNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

class _DebounceState {
  final Timer timer;
  final Completer<void> completer;

  _DebounceState(this.timer, this.completer);
}

class _ExecutionKey {
  final Command<dynamic, dynamic, dynamic> command;
  final Object? key;

  const _ExecutionKey(this.command, this.key);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _ExecutionKey &&
          identical(command, other.command) &&
          key == other.key;

  @override
  int get hashCode => Object.hash(identityHashCode(command), key);

  @override
  String toString() => '_ExecutionKey(${command.runtimeType}, key: $key)';
}

class _QueuedExecution<S, E> {
  final Command<dynamic, S, E> command;
  final CommandIntent intent;
  final CancellationToken token;
  final Completer<void> completer;
  final _ExecutionKey execKey;

  _QueuedExecution({
    required this.command,
    required this.intent,
    required this.token,
    required this.completer,
    required this.execKey,
  });
}

class _ControlledCommandScope<S, E> implements CommandScope<S, E> {
  final S Function() _getState;
  final void Function(S Function(S current) reducer) _updateState;
  final void Function(E effect) _emitSideEffect;
  final Future<void> Function(CommandIntent intent)? _dispatch;
  @override
  final CancellationToken cancellationToken;
  int _activeStreamCount = 0;
  void Function()? onLastStreamClosed;

  bool get hasActiveStreams => _activeStreamCount > 0;

  _ControlledCommandScope({
    required S Function() getState,
    required void Function(S Function(S current) reducer) updateState,
    required void Function(E effect) emitSideEffect,
    required Future<void> Function(CommandIntent intent)? dispatch,
    required this.cancellationToken,
  })  : _getState = getState,
        _updateState = updateState,
        _emitSideEffect = emitSideEffect,
        _dispatch = dispatch;

  @override
  S get state => _getState();

  @override
  bool get isCancelled => cancellationToken.isCancelled;

  @override
  void throwIfCancelled() => cancellationToken.throwIfCancelled();

  @override
  void updateState(S Function(S current) reducer) {
    // Prevent stale or cancelled commands from mutating state
    if (cancellationToken.isCancelled) return;
    _updateState(reducer);
  }

  @override
  void emitSideEffect(E effect) {
    // Prevent stale or cancelled commands from emitting side effects
    if (cancellationToken.isCancelled) return;
    _emitSideEffect(effect);
  }

  @override
  Future<void> dispatch(CommandIntent intent) {
    if (cancellationToken.isCancelled || _dispatch == null) {
      return Future<void>.value();
    }
    return _dispatch!(intent);
  }

  @override
  Future<T> race<T>(Future<T> future) => cancellationToken.race<T>(future);

  @override
  Future<T> runCancellable<T>(FutureOr<T> Function() operation) =>
      cancellationToken.runCancellable<T>(operation);

  @override
  Future<void> sleep(Duration duration) => cancellationToken.sleep(duration);

  @override
  void Function() attach(void Function() onCancel) =>
      cancellationToken.attach(onCancel);

  @override
  StreamSubscription<T> listen<T>(
    Stream<T> stream, {
    void Function(T data)? onData,
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    if (cancellationToken.isCancelled) {
      final emptySub = Stream<T>.empty().listen(null);
      unawaited(emptySub.cancel());
      return emptySub;
    }

    void Function()? detach;
    var released = false;
    _activeStreamCount++;

    void releaseStream() {
      if (released) return;
      released = true;
      detach?.call();
      if (_activeStreamCount > 0) {
        _activeStreamCount--;
        if (_activeStreamCount == 0) {
          onLastStreamClosed?.call();
        }
      }
    }

    final subscription = stream.listen(
      (data) {
        if (!cancellationToken.isCancelled && onData != null) {
          onData(data);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!cancellationToken.isCancelled && onError != null) {
          if (onError is void Function(Object, StackTrace)) {
            onError(error, stackTrace);
          } else if (onError is void Function(Object)) {
            onError(error);
          } else {
            onError(error, stackTrace);
          }
        }
        if (cancelOnError == true) {
          releaseStream();
        }
      },
      onDone: () {
        releaseStream();
        if (!cancellationToken.isCancelled && onDone != null) {
          onDone();
        }
      },
      cancelOnError: cancelOnError,
    );

    if (!released) {
      detach = cancellationToken.attach(() {
        unawaited(subscription.cancel());
        releaseStream();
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
  }) =>
      cancellationToken.forEach<T>(
        stream,
        onData: onData,
        onError: onError,
        cancelOnError: cancelOnError,
      );
}
