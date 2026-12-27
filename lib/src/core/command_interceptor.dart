import 'command.dart';
import 'intent.dart';

/// Terminal outcome status reported when a command execution finishes.
enum CommandExecutionStatus {
  /// The command finished normally.
  completed,

  /// The command was cancelled before completion (e.g. restart or disposal).
  cancelled,

  /// The command failed with an unhandled error.
  error,

  /// The incoming intent was dropped (e.g. by [ExecutionPolicy.drop] or throttle).
  dropped,
}

/// Interceptor interface for cross-cutting observability, telemetry, and debugging.
abstract class CommandInterceptor {
  /// Base const constructor.
  const CommandInterceptor();

  /// Invoked immediately before a command starts execution.
  void onBeforeExecute(
      Command<dynamic, dynamic, dynamic> command, CommandIntent intent) {}

  /// Invoked after a command finishes execution (successful, cancelled, or error).
  void onAfterExecute(
      Command<dynamic, dynamic, dynamic> command, CommandIntent intent) {}

  /// Invoked when an incoming intent is dropped due to [ExecutionPolicy.drop]
  /// or leading-edge throttling.
  void onIntentDropped(
      Command<dynamic, dynamic, dynamic> command, CommandIntent intent) {}

  /// Invoked when an active execution is cancelled and restarted due to
  /// [ExecutionPolicy.restart].
  void onCommandRestarted(
      Command<dynamic, dynamic, dynamic> command, CommandIntent intent) {}

  /// Invoked when a command execution reaches a terminal [status] with its
  /// measured [duration].
  void onExecutionFinished(
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
    Duration duration,
    CommandExecutionStatus status,
  ) {}

  /// Invoked whenever the commander's state is updated.
  void onStateChanged(dynamic oldState, dynamic newState) {}

  /// Invoked whenever a side effect is emitted.
  void onEffectEmitted(dynamic effect) {}

  /// Invoked if a command execution throws an unhandled error.
  void onError(
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
    Object error,
    StackTrace stackTrace,
  ) {}
}
