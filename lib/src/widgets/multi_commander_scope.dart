import 'package:flutter/widgets.dart';

import '../commander/commander.dart';
import 'commander_scope.dart';

/// Contract for entries supplied to [MultiCommanderScope].
abstract interface class CommanderScopeEntry {
  /// Wraps [child] with this entry's [CommanderScope].
  Widget buildWithChild(Widget child);
}

/// Typed [CommanderScopeEntry] entry for use inside [MultiCommanderScope].
class CommanderProvider<C extends Commander<dynamic, dynamic, dynamic>>
    implements CommanderScopeEntry {
  /// Optional widget key passed to the underlying [CommanderScope].
  final Key? key;

  final C Function(BuildContext context)? _create;
  final C? _value;

  /// Whether to dispose the commander when the scope unmounts.
  final bool autoDispose;

  /// Whether to defer instantiating the commander until first access.
  final bool lazy;

  /// Creates a [CommanderProvider] that instantiates and manages a [Commander].
  const CommanderProvider({
    this.key,
    required C Function(BuildContext context) create,
    this.autoDispose = true,
    this.lazy = false,
  })  : _create = create,
        _value = null;

  /// Creates a [CommanderProvider] supplying an existing [Commander] instance.
  const CommanderProvider.value({
    this.key,
    required C value,
    this.autoDispose = false,
  })  : _create = null,
        _value = value,
        lazy = false;

  @override
  Widget buildWithChild(Widget child) {
    final create = _create;
    if (create != null) {
      return CommanderScope<C>(
        key: key,
        create: create,
        autoDispose: autoDispose,
        lazy: lazy,
        child: child,
      );
    }
    return CommanderScope<C>.value(
      key: key,
      value: _value!,
      autoDispose: autoDispose,
      child: child,
    );
  }
}

/// Flattens multiple nested [CommanderScope] widgets into a single readable list.
///
/// The first entry in [scopes] is mounted as the outermost scope so later
/// entries can resolve earlier commanders from their `create` callbacks.
///
/// Example:
/// ```dart
/// MultiCommanderScope(
///   scopes: [
///     CommanderProvider<AuthCommander>(create: (_) => AuthCommander()),
///     CommanderProvider<CartCommander>(
///       create: (context) => CartCommander(context.commander<AuthCommander>()),
///     ),
///   ],
///   child: const MyApp(),
/// )
/// ```
class MultiCommanderScope extends StatelessWidget {
  /// Ordered list of commander scope entries to nest around [child].
  final List<CommanderScopeEntry> scopes;

  /// Descendant subtree with access to all provided commanders.
  final Widget child;

  /// Creates a [MultiCommanderScope].
  const MultiCommanderScope({
    super.key,
    required this.scopes,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return scopes.reversed.fold<Widget>(
      child,
      (nested, entry) => entry.buildWithChild(nested),
    );
  }
}
