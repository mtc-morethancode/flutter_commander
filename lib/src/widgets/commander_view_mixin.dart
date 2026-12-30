import 'dart:async';

import 'package:flutter/widgets.dart';

import '../commander/commander.dart';
import '../core/intent.dart';
import 'commander_scope.dart';
import 'effect_subscription_manager.dart';
import 'safe_set_state.dart';

/// Adds full [CommanderView] ergonomics to a standard [State] subclass.
///
/// Ideal for screens that also need local Flutter controllers or mixins such as
/// [TextEditingController], [ScrollController], [TabController], or
/// [SingleTickerProviderStateMixin].
///
/// Example:
/// ```dart
/// class _SearchPageState extends State<SearchPage>
///     with CommanderViewMixin<SearchPage, SearchCommander, SearchIntent, SearchState, SearchEffect> {
///   final _controller = TextEditingController();
///
///   @override
///   SearchIntent? get initialIntent => const LoadRecentSearchesIntent();
///
///   @override
///   void onEffect(BuildContext context, SearchEffect effect) { ... }
///
///   @override
///   Widget build(BuildContext context) {
///     return TextField(
///       controller: _controller,
///       onSubmitted: (q) => dispatch(SubmitSearchIntent(q)),
///     );
///   }
///
///   @override
///   void dispose() {
///     _controller.dispose();
///     super.dispose();
///   }
/// }
/// ```
mixin CommanderViewMixin<W extends StatefulWidget, C extends Commander<I, S, E>,
    I extends CommandIntent, S, E> on State<W> {
  C? _commander;
  EffectSubscriptionManager<E>? _effectManager;
  late S _displayedState;
  bool _hasDisplayedState = false;
  bool _usingExplicitCommander = false;
  bool _initialIntentDispatched = false;
  bool _lastListenOnlyWhenActive = true;
  bool _lastBufferWhileInactive = false;

  /// Optional explicit commander instance.
  ///
  /// If `null`, resolved from the nearest [CommanderScope] in the widget tree.
  C? get explicitCommander => null;

  /// The resolved [Commander] instance.
  ///
  /// Only valid after [didChangeDependencies] has been called and before [dispose].
  C get commander {
    final instance = _commander;
    if (instance == null) {
      throw StateError(
        'CommanderViewMixin.commander was accessed before didChangeDependencies '
        'or after dispose on $runtimeType.',
      );
    }
    return instance;
  }

  /// The currently displayed state of [commander].
  ///
  /// Only updates when [shouldRebuild] returns `true`.
  /// Only valid after [didChangeDependencies] has been called and before [dispose].
  S get state {
    if (!_hasDisplayedState) {
      throw StateError(
        'CommanderViewMixin.state was accessed before didChangeDependencies '
        'or after dispose on $runtimeType.',
      );
    }
    return _displayedState;
  }

  /// Optional intent dispatched once on initial subscription.
  ///
  /// Dispatched asynchronously via a microtask so it never triggers `setState`
  /// during the build phase. Defaults to `null`.
  I? get initialIntent => null;

  /// Callback executed whenever a one-shot side [effect] is emitted.
  void onEffect(BuildContext context, E effect) {}

  /// Optional filter to condition which effects trigger [onEffect].
  bool listenWhen(E effect) => true;

  /// Whether to receive side-effects only when the enclosing route is active.
  bool get listenOnlyWhenActive => true;

  /// Whether to buffer inactive side-effects (FIFO, max 32) and flush when
  /// the enclosing route becomes active again.
  bool get bufferWhileInactive => false;

  /// Controls whether a state change triggers a rebuild and updates [state].
  bool shouldRebuild(S previous, S current) =>
      !identical(previous, current) && previous != current;

  /// Dispatches a strictly-typed intent [I] to [commander].
  Future<void> dispatch(I intent) => commander.dispatch(intent);

  EffectSubscriptionManager<E> get _manager {
    return _effectManager ??= EffectSubscriptionManager<E>(
      isMounted: () => mounted,
      contextProvider: () => context,
      onEffect: onEffect,
      listenWhen: listenWhen,
      listenOnlyWhenActive: () => listenOnlyWhenActive,
      bufferWhileInactive: () => bufferWhileInactive,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lastListenOnlyWhenActive = listenOnlyWhenActive;
    _lastBufferWhileInactive = bufferWhileInactive;
    _manager.updateRoute(context);
    _subscribeCommander();
  }

  @override
  void didUpdateWidget(covariant W oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!bufferWhileInactive) {
      _effectManager?.clearBuffer();
    }
    if (listenOnlyWhenActive != _lastListenOnlyWhenActive ||
        bufferWhileInactive != _lastBufferWhileInactive) {
      _lastListenOnlyWhenActive = listenOnlyWhenActive;
      _lastBufferWhileInactive = bufferWhileInactive;
      _manager.updateRoute(context);
    }
    final explicit = explicitCommander;
    final nowUsingExplicit = explicit != null;
    if (_usingExplicitCommander != nowUsingExplicit ||
        (explicit != null && !identical(_commander, explicit))) {
      _subscribeCommander();
    }
  }

  void _safeSetState(VoidCallback fn) => scheduleSafeSetState(
        isMounted: () => mounted,
        setState: setState,
        fn: fn,
      );

  void _subscribeCommander() {
    final explicit = explicitCommander;
    _usingExplicitCommander = explicit != null;
    final resolved = explicit ?? CommanderScope.dependOnCommander<C>(context);
    if (identical(_commander, resolved)) return;

    final isInitial = _commander == null;
    _commander?.removeListener(_onStateChanged);
    _commander = resolved;
    _displayedState = resolved.state;
    _hasDisplayedState = true;

    resolved.addListener(_onStateChanged);
    _manager.subscribe(resolved.effects);

    if (!_initialIntentDispatched) {
      _initialIntentDispatched = true;
      final intent = initialIntent;
      if (intent != null) {
        scheduleMicrotask(() {
          if (!mounted || !identical(_commander, resolved)) return;
          unawaited(resolved.dispatch(intent));
        });
      }
    }

    if (!isInitial && mounted) {
      _safeSetState(() {});
    }
  }

  void _onStateChanged() {
    final instance = _commander;
    if (instance == null) return;

    final newState = instance.state;
    if (shouldRebuild(_displayedState, newState)) {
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
    _hasDisplayedState = false;
    super.dispose();
  }
}
