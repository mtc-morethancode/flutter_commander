import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../commander/commander.dart';
import '../core/intent.dart';
import 'commander_scope.dart';
import 'effect_subscription_manager.dart';

/// A clean, declarative base widget for building full screens and features in `flutter_commander`.
///
/// [CommanderView] eliminates the need for nesting builder, listener, or consumer widgets.
/// It automatically:
/// 1. Resolves the nearest [Commander] of type [C] from [CommanderScope] (or uses an explicitly provided [commander]).
/// 2. Subscribes to one-shot [E] side-effects and invokes [onEffect] without triggering UI rebuilds.
/// 3. Rebuilds reactively when [S] state changes, passing the latest state directly to [build].
/// 4. Provides strictly-typed [dispatch] and [commanderOf] helper methods.
///
/// ### Example:
/// ```dart
/// class CartPage extends CommanderView<CartCommander, CartIntent, CartState, CartEffect> {
///   const CartPage({super.key, super.commander});
///
///   @override
///   void onEffect(BuildContext context, CartEffect effect) {
///     switch (effect) {
///       case ShowToastEffect(:final message):
///         ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
///       case NavigateToCheckoutEffect():
///         Navigator.of(context).pushNamed('/checkout');
///     }
///   }
///
///   @override
///   Widget build(BuildContext context, CartState state) {
///     return Scaffold(
///       appBar: AppBar(title: Text('Cart (${state.itemCount})')),
///       body: DumbProductList(items: state.items),
///       floatingActionButton: FloatingActionButton(
///         onPressed: () => dispatch(context, const CheckoutIntent()),
///         child: const Icon(Icons.payment),
///       ),
///     );
///   }
/// }
/// ```
abstract class CommanderView<C extends Commander<I, S, E>,
    I extends CommandIntent, S, E> extends StatefulWidget {
  /// Optional explicit [commander] instance.
  /// If omitted, resolved from the nearest [CommanderScope] in the widget tree.
  final C? commander;

  /// Creates a [CommanderView].
  const CommanderView({super.key, this.commander});

  /// Builds the widget tree given the current [context] and [state].
  Widget build(BuildContext context, S state);

  /// Optional intent dispatched once when this view first subscribes to its [Commander].
  ///
  /// Dispatched asynchronously via a microtask so it never triggers `setState`
  /// during the build phase. Defaults to `null`.
  I? get initialIntent => null;

  /// Callback executed whenever a one-shot side [effect] is emitted by the [Commander].
  ///
  /// This execution is purely imperative and does NOT trigger a widget rebuild.
  /// It is guaranteed to only be invoked when the widget is actively mounted in the tree (`mounted == true`).
  void onEffect(BuildContext context, E effect) {}

  /// Optional filter to condition which effects trigger [onEffect].
  ///
  /// Defaults to returning `true` for all effects.
  bool listenWhen(E effect) => true;

  /// Whether to receive side-effects via [onEffect] only when this view's enclosing route
  /// is the top-most, active route in the [Navigator].
  ///
  /// Defaults to `true` to prevent covered screens in the backstack from firing
  /// ghost notifications or conflicting navigations.
  bool get listenOnlyWhenActive => true;

  /// Whether to buffer side-effects received while this view's route is inactive
  /// and flush them in chronological order once this view becomes top-most and active again.
  ///
  /// Buffering uses a bounded FIFO queue (max 32 effects).
  /// Defaults to `false` (drops inactive effects).
  bool get bufferWhileInactive => false;

  /// Optional condition to control whether this view should rebuild when the commander's state changes.
  ///
  /// Defaults to checking value inequality (`previous != current`).
  ///
  /// Override this method to selectively ignore specific state mutations:
  /// ```dart
  /// @override
  /// bool shouldRebuild(CartState previous, CartState current) {
  ///   return previous.items != current.items;
  /// }
  /// ```
  bool shouldRebuild(S previous, S current) =>
      !identical(previous, current) && previous != current;

  /// Dispatches a strictly-typed intent [I] to the bound [Commander].
  ///
  /// Resolves the commander from [commander] or from [context] via [CommanderScope].
  Future<void> dispatch(BuildContext context, I intent) {
    return commanderOf(context).dispatch(intent);
  }

  /// Obtains the bound [Commander] from [commander] or [CommanderScope].
  C commanderOf(BuildContext context) {
    return commander ?? CommanderScope.of<C>(context, listen: false);
  }

  @override
  State<CommanderView<C, I, S, E>> createState() =>
      _CommanderViewState<C, I, S, E>();
}

/// A simplified [CommanderView] for commanders that do not emit side effects (`E = Never`).
///
/// Eliminates specifying [Never] as a type argument or overriding [onEffect].
abstract class SimpleCommanderView<C extends Commander<I, S, Never>,
    I extends CommandIntent, S> extends CommanderView<C, I, S, Never> {
  /// Creates a [SimpleCommanderView].
  const SimpleCommanderView({super.key, super.commander});

  @override
  void onEffect(BuildContext context, Never effect) {}
}

class _CommanderViewState<C extends Commander<I, S, E>, I extends CommandIntent,
    S, E> extends State<CommanderView<C, I, S, E>> {
  C? _commander;
  EffectSubscriptionManager<E>? _effectManager;
  late S _displayedState;
  bool _initialIntentDispatched = false;

  EffectSubscriptionManager<E> get _manager {
    return _effectManager ??= EffectSubscriptionManager<E>(
      isMounted: () => mounted,
      contextProvider: () => context,
      onEffect: (ctx, effect) => widget.onEffect(ctx, effect),
      listenWhen: (effect) => widget.listenWhen(effect),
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
  void didUpdateWidget(CommanderView<C, I, S, E> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.bufferWhileInactive) {
      _effectManager?.clearBuffer();
    }
    if (!identical(widget.commander, oldWidget.commander)) {
      _subscribe();
    }
  }

  void _safeSetState(VoidCallback fn) {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(fn);
        }
      });
    } else {
      setState(fn);
    }
  }

  void _subscribe() {
    final commander =
        widget.commander ?? CommanderScope.dependOnCommander<C>(context);
    if (identical(_commander, commander)) return;

    final isInitial = _commander == null;
    _commander?.removeListener(_onStateChanged);
    _commander = commander;
    _displayedState = commander.state;

    commander.addListener(_onStateChanged);
    _manager.subscribe(commander.effects);

    if (!_initialIntentDispatched) {
      _initialIntentDispatched = true;
      final intent = widget.initialIntent;
      if (intent != null) {
        scheduleMicrotask(() {
          if (!mounted || !identical(_commander, commander)) return;
          unawaited(commander.dispatch(intent));
        });
      }
    }

    if (!isInitial && mounted) {
      _safeSetState(() {});
    }
  }

  void _onStateChanged() {
    final commander = _commander;
    if (commander == null) return;

    final newState = commander.state;
    if (widget.shouldRebuild(_displayedState, newState)) {
      _displayedState = newState;
      if (mounted) {
        _safeSetState(() {});
      }
    }
  }

  @override
  void dispose() {
    _effectManager?.dispose();
    _effectManager = null;
    _commander?.removeListener(_onStateChanged);
    _commander = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.build(context, _displayedState);
  }
}
