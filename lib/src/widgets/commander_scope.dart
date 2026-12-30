import 'dart:async';
import 'dart:collection';

import 'package:flutter/widgets.dart';

import '../commander/commander.dart';
import 'safe_set_state.dart';

/// Injects and manages the lifecycle of a [Commander] in the widget tree.
///
/// Supports automatic disposal, lazy/eager creation, and fine-grained selector
/// subscriptions via Flutter's [InheritedModel].
class CommanderScope<C extends Commander<dynamic, dynamic, dynamic>>
    extends StatefulWidget {
  /// Factory to instantiate the commander.
  final C Function(BuildContext context)? create;

  /// Existing commander instance (will not be disposed automatically unless
  /// [autoDispose] is explicitly set to `true`).
  final C? value;

  /// Child widget subtree.
  final Widget child;

  /// Whether to automatically call [Commander.dispose] when this scope
  /// is unmounted. Defaults to `true` when using [CommanderScope.new] with `create`.
  final bool autoDispose;

  /// Whether to defer calling [create] until the commander is first accessed
  /// via [of], [dependOnCommander], or [select].
  ///
  /// Defaults to `false` (eagerly created and initialized in `initState`).
  final bool lazy;

  /// Standard constructor creating and owning a [Commander].
  const CommanderScope({
    super.key,
    required C Function(BuildContext context) this.create,
    required this.child,
    this.autoDispose = true,
    this.lazy = false,
  }) : value = null;

  /// Constructor supplying an existing [Commander] instance.
  /// [autoDispose] defaults to `false` to avoid disposing shared commanders.
  const CommanderScope.value({
    super.key,
    required C this.value,
    required this.child,
    this.autoDispose = false,
  })  : create = null,
        lazy = false;

  /// Retrieves the nearest [Commander] of type [C] from the widget tree.
  ///
  /// Set [listen] to `true` if the calling widget should rebuild whenever the
  /// commander's state updates. Defaults to `false`.
  static C of<C extends Commander<dynamic, dynamic, dynamic>>(
    BuildContext context, {
    bool listen = false,
  }) {
    final modelElement = context.getElementForInheritedWidgetOfExactType<
        _CommanderInheritedModel<C>>() as _CommanderInheritedModelElement<C>?;
    if (modelElement == null) {
      throw _buildMissingScopeError<C>(
        context,
        listen
            ? 'CommanderScope.of<$C>(listen: true)'
            : 'CommanderScope.of<$C>()',
      );
    }

    final commander = modelElement.resolveCommander();
    if (listen) {
      InheritedModel.inheritFrom<_CommanderInheritedModel<C>>(context);
    }
    return commander;
  }

  /// Obtains the nearest [Commander] of type [C] and registers a dependency ONLY
  /// on the commander instance itself (rebuilding dependencies only if the commander
  /// instance changes, not on normal state mutations).
  static C dependOnCommander<C extends Commander<dynamic, dynamic, dynamic>>(
    BuildContext context,
  ) {
    final modelElement = context.getElementForInheritedWidgetOfExactType<
        _CommanderInheritedModel<C>>() as _CommanderInheritedModelElement<C>?;
    if (modelElement == null) {
      throw _buildMissingScopeError<C>(
        context,
        'CommanderScope.dependOnCommander<$C>()',
      );
    }

    final commander = modelElement.resolveCommander();
    InheritedModel.inheritFrom<_CommanderInheritedModel<C>>(
      context,
      aspect: const _CommanderInstanceAspect(),
    );
    return commander;
  }

  /// Subscribes to a specific slice [R] from commander [C].
  ///
  /// Supports zero-ceremony type inference:
  /// ```dart
  /// final title = CommanderScope.select(context, (AppCommander c) => c.state.title);
  /// ```
  /// Or with explicit type arguments:
  /// ```dart
  /// final title = CommanderScope.select<AppCommander, String>(context, (c) => c.state.title);
  /// ```
  ///
  /// For optimal aspect equality caching during frequent rebuilds, supply an [aspectKey]
  /// (e.g. `aspectKey: #itemCount` or `aspectKey: 'itemCount'`).
  ///
  /// Recommendation: For isolated UI subtrees, consider using [CommanderSelector]
  /// which connects via direct local listeners without InheritedModel aspect registration.
  static R select<C extends Commander<dynamic, dynamic, dynamic>, R>(
    BuildContext context,
    R Function(C commander) selector, {
    Object? aspectKey,
  }) {
    final modelElement = context.getElementForInheritedWidgetOfExactType<
        _CommanderInheritedModel<C>>() as _CommanderInheritedModelElement<C>?;
    if (modelElement == null) {
      throw _buildMissingScopeError<C>(
        context,
        'CommanderScope.select<$C, $R>()',
      );
    }

    // 1. Resolve commander (creating lazily if needed) without full rebuild dependency
    final commander = modelElement.resolveCommander();
    final currentValue = selector(commander);

    // 2. Resolve slot-based aspect key if aspectKey is null
    final resolvedKey = aspectKey ??
        (context is Element ? modelElement.nextSlotKey(context) : 0);

    // 3. Register fine-grained aspect dependency
    final aspect = _SelectorAspect<C, R>(
      selector: selector,
      lastValue: currentValue,
      aspectKey: resolvedKey,
    );
    InheritedModel.inheritFrom<_CommanderInheritedModel<C>>(
      context,
      aspect: aspect,
    );

    return currentValue;
  }

  /// Subscribes to a specific slice [R] of state [S] from commander [C] directly.
  static R selectState<C extends Commander<dynamic, S, dynamic>, S, R>(
    BuildContext context,
    R Function(S state) selector, {
    Object? aspectKey,
  }) {
    return select<C, R>(
      context,
      (commander) => selector(commander.state),
      aspectKey: aspectKey,
    );
  }

  static FlutterError _buildMissingScopeError<C>(
    BuildContext context,
    String methodName,
  ) {
    final foundTypes = <String>[];
    context.visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is _CommanderInheritedModel<dynamic>) {
        final typeName = widget.commanderType.toString();
        if (!foundTypes.contains(typeName)) {
          foundTypes.add(typeName);
        }
      }
      return true;
    });

    final ancestorHint = foundTypes.isEmpty
        ? 'No ancestor CommanderScope widgets were found in the widget tree.'
        : 'Found ancestor scopes: [${foundTypes.join(', ')}].';

    return FlutterError(
      '$methodName could not find a matching CommanderScope<$C>.\n'
      'Ensure the widget is wrapped within a CommanderScope<$C>.\n'
      '$ancestorHint',
    );
  }

  @override
  State<CommanderScope<C>> createState() => _CommanderScopeState<C>();
}

class _CommanderScopeState<C extends Commander<dynamic, dynamic, dynamic>>
    extends State<CommanderScope<C>> {
  C? _commander;
  _CommanderInheritedModelElement<C>? _modelElement;
  int _stateVersion = 0;

  @override
  void initState() {
    super.initState();
    if (widget.create != null) {
      if (!widget.lazy) {
        final created = widget.create!(context);
        _commander = created;
        created.ensureInitialized();
        created.addListener(_onStateChanged);
      }
    } else {
      final provided = widget.value!;
      _commander = provided;
      provided.addListener(_onStateChanged);
    }
  }

  C _getOrCreateCommander() {
    final existing = _commander;
    if (existing != null) return existing;

    final factory = widget.create;
    if (factory == null) {
      return widget.value!;
    }

    final created = factory(context);
    _commander = created;
    created.ensureInitialized();
    created.addListener(_onStateChanged);
    return created;
  }

  void _onElementAttach(_CommanderInheritedModelElement<C> element) {
    _modelElement = element;
  }

  void _onElementDetach(_CommanderInheritedModelElement<C> element) {
    if (identical(_modelElement, element)) {
      _modelElement = null;
    }
  }

  @override
  void didUpdateWidget(CommanderScope<C> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != null && !identical(widget.value, oldWidget.value)) {
      _commander?.removeListener(_onStateChanged);
      final next = widget.value!;
      _commander = next;
      next.addListener(_onStateChanged);
    }
  }

  void _safeSetState(VoidCallback fn) => scheduleSafeSetState(
        isMounted: () => mounted,
        setState: setState,
        fn: fn,
      );

  void _onStateChanged() {
    final element = _modelElement;
    if (element == null || !element.hasStateDependents) {
      return;
    }
    _stateVersion++;
    _safeSetState(() {});
  }

  @override
  void dispose() {
    final commander = _commander;
    if (commander != null) {
      commander.removeListener(_onStateChanged);
      if (widget.autoDispose) {
        commander.dispose();
      }
    }
    _modelElement = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final commander = _commander;
    return _CommanderInheritedModel<C>(
      commander: commander,
      state: commander?.state,
      version: _stateVersion,
      resolveCommander: _getOrCreateCommander,
      onElementAttach: _onElementAttach,
      onElementDetach: _onElementDetach,
      child: widget.child,
    );
  }
}

class _CommanderInheritedModel<C extends Commander<dynamic, dynamic, dynamic>>
    extends InheritedModel<_Aspect> {
  final C? commander;
  final dynamic state;
  final int version;
  final C Function() resolveCommander;
  final void Function(_CommanderInheritedModelElement<C> element)
      onElementAttach;
  final void Function(_CommanderInheritedModelElement<C> element)
      onElementDetach;

  const _CommanderInheritedModel({
    super.key,
    required this.commander,
    required this.state,
    required this.version,
    required this.resolveCommander,
    required this.onElementAttach,
    required this.onElementDetach,
    required super.child,
  });

  Type get commanderType => C;

  @override
  InheritedModelElement<_Aspect> createElement() =>
      _CommanderInheritedModelElement<C>(this);

  @override
  bool updateShouldNotify(_CommanderInheritedModel<C> oldWidget) {
    return !identical(commander, oldWidget.commander) ||
        (!identical(state, oldWidget.state) && state != oldWidget.state) ||
        version != oldWidget.version;
  }

  @override
  bool updateShouldNotifyDependent(
    _CommanderInheritedModel<C> oldWidget,
    Set<_Aspect> dependencies,
  ) {
    // Only force-notify all dependents when swapping one concrete commander
    // instance for another — not on the first state update after lazy creation
    // (where oldWidget.commander was null).
    if (oldWidget.commander != null &&
        !identical(commander, oldWidget.commander)) {
      return true;
    }

    if (dependencies.isEmpty) {
      return true;
    }

    for (final aspect in dependencies) {
      if (aspect.hasChanged(commander, oldWidget.state, state)) {
        return true;
      }
    }

    return false;
  }
}

class _CommanderInheritedModelElement<
        C extends Commander<dynamic, dynamic, dynamic>>
    extends InheritedModelElement<_Aspect> {
  _CommanderInheritedModelElement(_CommanderInheritedModel<C> super.widget);

  final Map<Element, Set<_Aspect>> _managedDependencies = {};
  final Set<Element> _fullStateDependents = HashSet<Element>();
  final Map<Element, int> _elementSlotCounters = {};
  bool _slotResetScheduled = false;
  C? _lastResolvedCommander;
  bool _isCommanderSwap = false;

  bool get hasStateDependents {
    if (_fullStateDependents.isNotEmpty) return true;
    for (final aspects in _managedDependencies.values) {
      for (final aspect in aspects) {
        if (aspect is! _CommanderInstanceAspect) {
          return true;
        }
      }
    }
    return false;
  }

  C resolveCommander() {
    final model = widget as _CommanderInheritedModel<C>;
    final resolved = model.resolveCommander();
    _lastResolvedCommander ??= resolved;
    return resolved;
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    final model = widget as _CommanderInheritedModel<C>;
    _lastResolvedCommander = model.commander;
    model.onElementAttach(this);
  }

  @override
  void unmount() {
    (widget as _CommanderInheritedModel<C>).onElementDetach(this);
    _fullStateDependents.clear();
    _managedDependencies.clear();
    _elementSlotCounters.clear();
    _lastResolvedCommander = null;
    super.unmount();
  }

  Object nextSlotKey(Element dependent) {
    final slot = _elementSlotCounters[dependent] ?? 0;
    _elementSlotCounters[dependent] = slot + 1;
    if (!_slotResetScheduled) {
      _slotResetScheduled = true;
      scheduleMicrotask(() {
        _slotResetScheduled = false;
        _elementSlotCounters.clear();
      });
    }
    return _SlotAspectKey(slot);
  }

  @override
  void notifyClients(covariant _CommanderInheritedModel<C> oldWidget) {
    final current = widget as _CommanderInheritedModel<C>;
    _isCommanderSwap = !identical(current.commander, _lastResolvedCommander);
    try {
      super.notifyClients(oldWidget);
    } finally {
      _lastResolvedCommander = current.commander;
      _isCommanderSwap = false;
    }
  }

  @override
  void notifyDependent(
    covariant _CommanderInheritedModel<C> oldWidget,
    Element dependent,
  ) {
    if (!_isCommanderSwap) {
      final deps = getDependencies(dependent);
      if (deps is Set<_Aspect> &&
          deps.isNotEmpty &&
          deps.every((aspect) => aspect is _CommanderInstanceAspect)) {
        return;
      }
    }
    super.notifyDependent(oldWidget, dependent);
  }

  @override
  void updateDependencies(Element dependent, Object? aspect) {
    final Set<Object?>? existing = getDependencies(dependent) as Set<Object?>?;
    if (existing != null && existing.isEmpty) {
      return;
    }

    if (aspect == null) {
      _managedDependencies.remove(dependent);
      _elementSlotCounters.remove(dependent);
      _fullStateDependents.add(dependent);
      setDependencies(dependent, HashSet<_Aspect>());
      return;
    }

    assert(aspect is _Aspect);
    final managed = _managedDependencies.putIfAbsent(dependent, () {
      final set = <_Aspect>{};
      setDependencies(dependent, set);
      return set;
    });

    if (aspect is _Aspect) {
      // Starting a new build cycle for slot-based selectors resets previously
      // registered slot aspects so conditional context.select calls cannot leak,
      // while preserving explicit user-provided aspectKeys.
      if (aspect is _SelectorAspect<dynamic, dynamic>) {
        final key = aspect.aspectKey;
        if (key is _SlotAspectKey && key.slot == 0) {
          managed.removeWhere(
            (item) =>
                item is _SelectorAspect<dynamic, dynamic> &&
                item.aspectKey is _SlotAspectKey,
          );
        }
      }

      // Replace existing equivalent aspect so the closure, return type, and
      // cached value are refreshed without accumulating duplicates.
      managed.remove(aspect);
      managed.add(aspect);
    }
  }

  @override
  void removeDependent(Element dependent) {
    _fullStateDependents.remove(dependent);
    _managedDependencies.remove(dependent);
    _elementSlotCounters.remove(dependent);
    super.removeDependent(dependent);
  }
}

abstract class _Aspect {
  bool hasChanged(dynamic commander, dynamic oldState, dynamic newState);
}

class _CommanderInstanceAspect implements _Aspect {
  const _CommanderInstanceAspect();

  @override
  bool hasChanged(dynamic commander, dynamic oldState, dynamic newState) =>
      false;
}

class _SlotAspectKey {
  final int slot;
  const _SlotAspectKey(this.slot);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is _SlotAspectKey && slot == other.slot;

  @override
  int get hashCode => slot.hashCode;

  @override
  String toString() => '_SlotAspectKey($slot)';
}

class _SelectorAspect<C extends Commander<dynamic, dynamic, dynamic>, R>
    implements _Aspect {
  final R Function(C commander) selector;
  R lastValue;
  final Object aspectKey;

  _SelectorAspect({
    required this.selector,
    required this.lastValue,
    required this.aspectKey,
  });

  Type get commanderType => C;

  @override
  bool hasChanged(dynamic commander, dynamic oldState, dynamic newState) {
    if (commander is! C) return true;
    final newValue = selector(commander);
    final changed = !identical(lastValue, newValue) && lastValue != newValue;
    if (changed) {
      lastValue = newValue;
      return true;
    }
    return false;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _SelectorAspect<dynamic, dynamic> &&
        commanderType == other.commanderType &&
        aspectKey == other.aspectKey;
  }

  @override
  int get hashCode => Object.hash(C, aspectKey);
}
