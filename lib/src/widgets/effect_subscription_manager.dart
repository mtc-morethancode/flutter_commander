import 'dart:async';
import 'dart:collection';

import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';

/// Internal helper that manages route-aware side-effect subscriptions and a
/// bounded FIFO buffer for inactive routes.
///
/// Caches [ModalRoute.of] during [updateRoute] (called from
/// `didChangeDependencies`) so async stream callbacks never look up inherited
/// widgets.
@internal
class EffectSubscriptionManager<E> {
  static const int _maxInactiveBufferSize = 32;

  StreamSubscription<E>? _subscription;
  Stream<E>? _currentStream;
  final Queue<E> _inactiveBuffer = Queue<E>();
  ModalRoute<dynamic>? _cachedRoute;
  Animation<double>? _secondaryAnimation;
  bool _isDisposed = false;

  /// Returns whether the owning [State] is currently mounted.
  final bool Function() isMounted;

  /// Returns the owning [State]'s [BuildContext].
  final BuildContext Function() contextProvider;

  /// Invoked for each effect that passes filtering and route gating.
  final void Function(BuildContext context, E effect) onEffect;

  /// Predicate filtering which effects invoke [onEffect].
  final bool Function(E effect) listenWhen;

  /// Whether effects should only fire when the enclosing route is active.
  final bool Function() listenOnlyWhenActive;

  /// Whether inactive effects are buffered (FIFO, max 32) and flushed when
  /// the enclosing route becomes active again.
  final bool Function() bufferWhileInactive;

  /// Creates an [EffectSubscriptionManager].
  EffectSubscriptionManager({
    required this.isMounted,
    required this.contextProvider,
    required this.onEffect,
    required this.listenWhen,
    required this.listenOnlyWhenActive,
    required this.bufferWhileInactive,
  });

  /// Refreshes the cached [ModalRoute] and route animation listener.
  ///
  /// Must be called from `State.didChangeDependencies`.
  void updateRoute(BuildContext context) {
    if (_isDisposed) return;

    final route = listenOnlyWhenActive() ? ModalRoute.of(context) : null;
    if (!identical(route, _cachedRoute)) {
      _detachRouteListener();
      _cachedRoute = route;
    }

    if (!bufferWhileInactive()) {
      _inactiveBuffer.clear();
      return;
    }

    if (route != null) {
      _attachRouteListener(route);
      if (_inactiveBuffer.isNotEmpty && route.isCurrent) {
        _flushInactiveBuffer();
      }
    } else if (_inactiveBuffer.isNotEmpty) {
      _flushInactiveBuffer();
    }
  }

  /// Subscribes to [stream] if it differs from the currently subscribed stream.
  void subscribe(Stream<E> stream) {
    if (_isDisposed) return;
    if (identical(_currentStream, stream)) return;

    unsubscribe();
    _currentStream = stream;
    _subscription = stream.listen(_onIncomingEffect);
  }

  /// Drops any buffered inactive effects without dispatching them.
  void clearBuffer() {
    _inactiveBuffer.clear();
  }

  /// Cancels the active stream subscription and clears buffered effects.
  void unsubscribe() {
    _detachRouteListener();
    _inactiveBuffer.clear();
    unawaited(_subscription?.cancel());
    _subscription = null;
    _currentStream = null;
  }

  /// Permanently tears down this manager and releases all references.
  void dispose() {
    _isDisposed = true;
    unsubscribe();
    _cachedRoute = null;
  }

  void _onIncomingEffect(E effect) {
    if (_isDisposed || !isMounted()) return;
    final context = contextProvider();
    if (!context.mounted) return;

    if (listenOnlyWhenActive()) {
      final route = _cachedRoute;
      if (route != null && !route.isCurrent) {
        if (bufferWhileInactive()) {
          _enqueueInactive(effect);
          _attachRouteListener(route);
        }
        return;
      }
    }

    _dispatchEffect(context, effect);
  }

  void _enqueueInactive(E effect) {
    while (_inactiveBuffer.length >= _maxInactiveBufferSize) {
      _inactiveBuffer.removeFirst();
    }
    _inactiveBuffer.addLast(effect);
  }

  void _dispatchEffect(BuildContext context, E effect) {
    if (_isDisposed || !isMounted() || !context.mounted) return;
    if (listenWhen(effect)) {
      onEffect(context, effect);
    }
  }

  void _attachRouteListener(ModalRoute<dynamic> route) {
    final secAnim = route.secondaryAnimation;
    if (secAnim == null || identical(_secondaryAnimation, secAnim)) return;

    _detachRouteListener();
    _secondaryAnimation = secAnim;
    secAnim.addStatusListener(_onRouteAnimationStatus);
  }

  void _detachRouteListener() {
    _secondaryAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _secondaryAnimation = null;
  }

  void _onRouteAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) {
      _flushInactiveBuffer();
    }
  }

  void _flushInactiveBuffer() {
    if (_isDisposed || !isMounted() || _inactiveBuffer.isEmpty) return;
    final context = contextProvider();
    if (!context.mounted) return;

    final route = _cachedRoute;
    if (listenOnlyWhenActive() && route != null && !route.isCurrent) return;

    final pending = List<E>.of(_inactiveBuffer);
    _inactiveBuffer.clear();
    for (final effect in pending) {
      if (_isDisposed || !isMounted() || !context.mounted) return;
      _dispatchEffect(context, effect);
    }
  }
}
