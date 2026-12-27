import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/command.dart';
import '../core/command_scope.dart';
import '../core/execution_policy.dart';
import '../core/intent.dart';
import '../core/retry_policy.dart';
import 'commander.dart';

/// Read-only descriptor linking a registered intent [Type] to its [Command].
class CommandEntryInfo<S, E> {
  /// The registered intent type.
  final Type intentType;

  /// The command instance mapped to [intentType].
  final Command<dynamic, S, E> command;

  /// Creates a [CommandEntryInfo].
  const CommandEntryInfo({
    required this.intentType,
    required this.command,
  });
}

/// Type-safe container holding registered commands mapped to their intent types.
///
/// Polymorphic registrations are ordered by subtype specificity (most specific
/// subtype first), with registration order as tie-breaker for unrelated types.
class CommandRegistry<S, E> {
  final Map<Type, Command<dynamic, S, E>> _exactEntries = {};
  final List<_CommandEntry<S, E>> _polymorphicEntries = [];

  /// Unmodifiable list of all explicitly registered intent types.
  List<Type> get registeredIntentTypes => List<Type>.unmodifiable(
        _polymorphicEntries.map((entry) => entry.intentType),
      );

  /// Unmodifiable list of all registered intent/command entries.
  List<CommandEntryInfo<S, E>> get entries =>
      List<CommandEntryInfo<S, E>>.unmodifiable(
        _polymorphicEntries.map(
          (entry) => CommandEntryInfo<S, E>(
            intentType: entry.intentType,
            command: entry.command,
          ),
        ),
      );

  /// Registers a formal [command] handling [I] intents.
  void register<I extends CommandIntent>(Command<I, S, E> command) {
    final hadExisting =
        _polymorphicEntries.any((entry) => entry.intentType == I);
    if (hadExisting) {
      assert(() {
        if (kDebugMode && Commander.debugWarnOnDuplicateRegistration) {
          debugPrint(
            '[flutter_commander] [Warning] Duplicate command registration for intent type $I. '
            'The previous handler is being replaced by ${command.runtimeType}.',
          );
        }
        return true;
      }());
      _polymorphicEntries.removeWhere((entry) => entry.intentType == I);
    }

    final newEntry = _CommandEntry<S, E>(
      intentType: I,
      command: command,
      isCompatible: (intent) => intent is I,
      isSubtypeOf: <B>() => <I>[] is List<B>,
      isSupertypeOf: (otherIsSubtypeOf) => otherIsSubtypeOf<I>(),
    );

    // Insert according to subtype specificity (most specific first) while
    // keeping registration order for incomparable types.
    var insertIndex = _polymorphicEntries.length;
    for (var i = 0; i < _polymorphicEntries.length; i++) {
      final existing = _polymorphicEntries[i];
      if (newEntry.isStrictlyMoreSpecificThan(existing)) {
        insertIndex = i;
        break;
      }
    }
    _polymorphicEntries.insert(insertIndex, newEntry);

    // Rebuild exact cache to invalidate any stale polymorphic lookups.
    _exactEntries.clear();
    for (var i = 0; i < _polymorphicEntries.length; i++) {
      final entry = _polymorphicEntries[i];
      _exactEntries[entry.intentType] = entry.command;
    }
  }

  /// Registers an inline handler for quick UI actions without creating a separate class.
  void registerInline<I extends CommandIntent>(
    FutureOr<void> Function(CommandScope<S, E> scope, I intent) handler, {
    ExecutionPolicy policy = ExecutionPolicy.concurrent,
    Object? Function(I intent)? concurrencyKey,
    Duration? debounce,
    Duration? throttle,
    RetryPolicy? retry,
  }) {
    final inlineCommand = _InlineCommand<I, S, E>(
      handler,
      policy,
      concurrencyKey,
      debounce,
      throttle,
      retry,
    );
    register<I>(inlineCommand);
  }

  /// Finds the registered command capable of handling [intent].
  ///
  /// First attempts an O(1) exact type lookup. If not found, checks for
  /// polymorphic inheritance compatibility ordered most-specific first.
  Command<dynamic, S, E>? find(CommandIntent intent) {
    // 1. O(1) exact match
    final exact = _exactEntries[intent.runtimeType];
    if (exact != null) {
      return exact;
    }

    // 2. Polymorphic match fallback (sorted most-specific first)
    for (var i = 0; i < _polymorphicEntries.length; i++) {
      final entry = _polymorphicEntries[i];
      if (entry.isCompatible(intent)) {
        // Cache polymorphic resolution for subsequent O(1) lookups
        _exactEntries[intent.runtimeType] = entry.command;
        return entry.command;
      }
    }

    return null;
  }

  /// Checks if any command is registered for [I].
  bool contains<I extends CommandIntent>() => _exactEntries.containsKey(I);

  /// Clears all registered commands.
  void clear() {
    _exactEntries.clear();
    _polymorphicEntries.clear();
  }
}

class _CommandEntry<S, E> {
  final Type intentType;
  final Command<dynamic, S, E> command;
  final bool Function(CommandIntent intent) isCompatible;
  final bool Function<B>() isSubtypeOf;
  final bool Function(bool Function<B>() otherIsSubtypeOf) isSupertypeOf;

  _CommandEntry({
    required this.intentType,
    required this.command,
    required this.isCompatible,
    required this.isSubtypeOf,
    required this.isSupertypeOf,
  });

  bool isStrictlyMoreSpecificThan(_CommandEntry<S, E> other) {
    final thisSubOfOther = other.isSupertypeOf(isSubtypeOf);
    final otherSubOfThis = isSupertypeOf(other.isSubtypeOf);
    return thisSubOfOther && !otherSubOfThis;
  }
}

class _InlineCommand<I extends CommandIntent, S, E> extends Command<I, S, E> {
  final FutureOr<void> Function(CommandScope<S, E> scope, I intent) _handler;
  final ExecutionPolicy _policy;
  final Object? Function(I intent)? _concurrencyKey;
  final Duration? _debounce;
  final Duration? _throttle;
  final RetryPolicy? _retry;

  _InlineCommand(
    this._handler,
    this._policy, [
    this._concurrencyKey,
    this._debounce,
    this._throttle,
    this._retry,
  ]);

  @override
  ExecutionPolicy get policy => _policy;

  @override
  Object? concurrencyKey(I intent) => _concurrencyKey?.call(intent);

  @override
  Duration? get debounce => _debounce;

  @override
  Duration? get throttle => _throttle;

  @override
  RetryPolicy? get retry => _retry;

  @override
  FutureOr<void> execute(CommandScope<S, E> scope, I intent) {
    return _handler(scope, intent);
  }

  @override
  String toString() => 'InlineCommand<$I>';
}
