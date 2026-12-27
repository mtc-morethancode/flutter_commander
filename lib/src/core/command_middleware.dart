import 'dart:async';

import '../commander/commander.dart';
import 'command.dart';
import 'command_scope.dart';
import 'intent.dart';

/// Mutable context passed through the [CommandMiddleware] pipeline around a
/// single command execution.
class CommandExecutionContext<S, E> {
  /// The commander executing the command, if available.
  final Commander<dynamic, S, E>? commander;

  /// The command being executed.
  final Command<dynamic, S, E> command;

  /// The intent triggering this execution.
  final CommandIntent intent;

  /// The execution scope provided to the command.
  final CommandScope<S, E> scope;

  /// Per-execution metadata bag shared across middlewares.
  final Map<String, Object?> metadata;

  /// Timestamp captured when execution entered the pipeline.
  final DateTime startedAt;

  /// Creates a [CommandExecutionContext].
  CommandExecutionContext({
    required this.commander,
    required this.command,
    required this.intent,
    required this.scope,
    Map<String, Object?>? metadata,
    DateTime? startedAt,
  })  : metadata = metadata ?? <String, Object?>{},
        startedAt = startedAt ?? DateTime.now();
}

/// Composable middleware wrapping [Command.execute].
///
/// Middlewares can short-circuit execution, measure timings, attach correlation
/// IDs in [CommandExecutionContext.metadata], or enrich cross-cutting behavior.
abstract class CommandMiddleware {
  /// Base const constructor.
  const CommandMiddleware();

  /// Intercepts the execution of [context.command].
  ///
  /// Call [next] to continue down the middleware chain and invoke the command.
  FutureOr<void> intercept(
    CommandExecutionContext<dynamic, dynamic> context,
    FutureOr<void> Function() next,
  );
}
