import 'execution_policy.dart';

/// Immutable metadata snapshot describing a registered command and its live
/// execution counters.
class CommandMetadata {
  /// The intent type mapped to this command.
  final Type intentType;

  /// The concrete runtime type of the registered command.
  final Type commandType;

  /// The concurrency policy configured for this command.
  final ExecutionPolicy policy;

  /// Optional debounce duration configured for this command.
  final Duration? debounce;

  /// Optional leading-edge throttle duration configured for this command.
  final Duration? throttle;

  /// Whether this command configures a multi-attempt [RetryPolicy].
  final bool hasRetry;

  /// Whether at least one execution of this command is currently running.
  final bool isRunning;

  /// The number of currently active executions for this command.
  final int activeCount;

  /// Creates an immutable [CommandMetadata] snapshot.
  const CommandMetadata({
    required this.intentType,
    required this.commandType,
    required this.policy,
    this.debounce,
    this.throttle,
    this.hasRetry = false,
    this.isRunning = false,
    this.activeCount = 0,
  });

  /// Serializes this metadata snapshot to a JSON-compatible map for DevTools
  /// inspection and structured telemetry.
  Map<String, Object?> toJson() => <String, Object?>{
        'intentType': intentType.toString(),
        'commandType': commandType.toString(),
        'policy': policy.name,
        if (debounce != null) 'debounceMs': debounce!.inMilliseconds,
        if (throttle != null) 'throttleMs': throttle!.inMilliseconds,
        'hasRetry': hasRetry,
        'isRunning': isRunning,
        'activeCount': activeCount,
      };

  @override
  String toString() =>
      'CommandMetadata(intent: $intentType, command: $commandType, '
      'policy: ${policy.name}, isRunning: $isRunning, activeCount: $activeCount)';
}
