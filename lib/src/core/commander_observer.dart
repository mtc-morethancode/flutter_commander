import '../commander/commander.dart';
import 'command.dart';
import 'command_interceptor.dart';
import 'intent.dart';

/// Global observer for monitoring lifecycle events, executions, state mutations,
/// side-effects, and unhandled errors across all [Commander] instances in an application.
///
/// Ideal for centralized logging, Sentry / Crashlytics error reporting, and analytics.
///
/// Example:
/// ```dart
/// class AppObserver extends CommanderObserver {
///   @override
///   void onError(commander, command, intent, error, stackTrace) {
///     FirebaseCrashlytics.instance.recordError(error, stackTrace);
///   }
/// }
///
/// void main() {
///   Commander.observer = AppObserver();
///   runApp(const MyApp());
/// }
/// ```
abstract class CommanderObserver {
  /// Base const constructor.
  const CommanderObserver();

  /// Invoked when a [commander] is instantiated.
  void onCommanderCreated(Commander<dynamic, dynamic, dynamic> commander) {}

  /// Invoked immediately before a [command] begins execution.
  void onBeforeExecute(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
  ) {}

  /// Invoked after a [command] finishes execution (successful, cancelled, or error).
  void onAfterExecute(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
  ) {}

  /// Invoked when an incoming intent is dropped due to [ExecutionPolicy.drop]
  /// or leading-edge throttling.
  void onIntentDropped(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
  ) {}

  /// Invoked when an active execution is cancelled and restarted due to
  /// [ExecutionPolicy.restart].
  void onCommandRestarted(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
  ) {}

  /// Invoked when a command execution reaches a terminal [status] with its
  /// measured [duration].
  void onExecutionFinished(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
    Duration duration,
    CommandExecutionStatus status,
  ) {}

  /// Invoked whenever any commander's state changes.
  void onStateChanged(
    Commander<dynamic, dynamic, dynamic>? commander,
    dynamic oldState,
    dynamic newState,
  ) {}

  /// Invoked whenever any commander emits a side effect.
  void onEffectEmitted(
    Commander<dynamic, dynamic, dynamic>? commander,
    dynamic effect,
  ) {}

  /// Invoked whenever an error occurs during the execution of a command or commander lifecycle.
  void onError(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic>? command,
    CommandIntent? intent,
    Object error,
    StackTrace stackTrace,
  ) {}

  /// Invoked when a [commander] is disposed.
  void onCommanderDisposed(Commander<dynamic, dynamic, dynamic> commander) {}
}
