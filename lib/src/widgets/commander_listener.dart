import 'package:flutter/widgets.dart';

import '../commander/commander.dart';
import 'commander_scope.dart';
import 'effect_subscription_manager.dart';

/// Listens exclusively to one-shot side effect emissions of type [E] from a [Commander]
/// without rebuilding the widget tree.
///
/// Ideal for navigation, showing SnackBar messages, alerts, and modal dialogs.
///
/// Example:
/// ```dart
/// CommanderListener<OrderCommander, OrderEffect>(
///   onEffect: (context, effect) {
///     switch (effect) {
///       case NavigateToConfirmationEffect():
///         Navigator.of(context).pushNamed('/confirmation');
///       case ShowErrorSnackbarEffect(:final message):
///         ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
///     }
///   },
///   child: const OrderFormView(),
/// )
/// ```
class CommanderListener<C extends Commander<dynamic, dynamic, E>, E>
    extends StatefulWidget {
  /// Optional commander instance. If omitted, resolved from the nearest [CommanderScope].
  final C? commander;

  /// Callback executed whenever an effect is emitted.
  final void Function(BuildContext context, E effect) onEffect;

  /// Optional filter to condition which effects trigger [onEffect].
  final bool Function(E effect)? listenWhen;

  /// Whether to receive side-effects only when this widget's enclosing route is the current/active
  /// top-most route in the [Navigator].
  ///
  /// Defaults to `true` to prevent inactive or covered screens in the navigation stack
  /// from triggering unintended SnackBars, dialogs, or duplicate navigations.
  final bool listenOnlyWhenActive;

  /// Whether to buffer side-effects received while this widget's route is inactive
  /// and flush them in chronological order once the route becomes top-most and active again.
  ///
  /// Buffering uses a bounded FIFO queue (max 32 effects).
  /// Defaults to `false` (drops inactive effects).
  final bool bufferWhileInactive;

  /// Child widget.
  final Widget child;

  /// Creates a [CommanderListener].
  const CommanderListener({
    super.key,
    this.commander,
    required this.onEffect,
    this.listenWhen,
    this.listenOnlyWhenActive = true,
    this.bufferWhileInactive = false,
    required this.child,
  });

  @override
  State<CommanderListener<C, E>> createState() =>
      _CommanderListenerState<C, E>();
}

class _CommanderListenerState<C extends Commander<dynamic, dynamic, E>, E>
    extends State<CommanderListener<C, E>> {
  C? _commander;
  EffectSubscriptionManager<E>? _effectManager;

  EffectSubscriptionManager<E> get _manager {
    return _effectManager ??= EffectSubscriptionManager<E>(
      isMounted: () => mounted,
      contextProvider: () => context,
      onEffect: (ctx, effect) => widget.onEffect(ctx, effect),
      listenWhen: (effect) => widget.listenWhen?.call(effect) ?? true,
      listenOnlyWhenActive: () => widget.listenOnlyWhenActive,
      bufferWhileInactive: () => widget.bufferWhileInactive,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _manager.updateRoute(context);
    _subscribe();
  }

  @override
  void didUpdateWidget(CommanderListener<C, E> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.bufferWhileInactive) {
      _effectManager?.clearBuffer();
    }
    if (widget.listenOnlyWhenActive != oldWidget.listenOnlyWhenActive ||
        widget.bufferWhileInactive != oldWidget.bufferWhileInactive) {
      _manager.updateRoute(context);
    }
    if (!identical(widget.commander, oldWidget.commander)) {
      _subscribe();
    }
  }

  void _subscribe() {
    final commander =
        widget.commander ?? CommanderScope.dependOnCommander<C>(context);
    if (identical(_commander, commander)) return;

    _commander = commander;
    _manager.subscribe(commander.effects);
  }

  @override
  void dispose() {
    _effectManager?.dispose();
    _effectManager = null;
    _commander = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
