import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../commander/commander.dart';

final Map<String, WeakReference<Commander<dynamic, dynamic, dynamic>>>
    _commanders =
    <String, WeakReference<Commander<dynamic, dynamic, dynamic>>>{};
final Expando<String> _commanderIds = Expando<String>('flutter_commander_id');
int _nextCommanderId = 0;
bool _extensionsRegistered = false;

/// Registers a live [commander] for debug-mode VM service inspection.
///
/// Completely no-op in profile and release builds.
void registerCommanderForInspection(
  Commander<dynamic, dynamic, dynamic> commander,
) {
  if (!kDebugMode) return;
  _ensureExtensionsRegistered();
  _pruneDeadReferences();

  final existingId = _commanderIds[commander];
  if (existingId != null) {
    _commanders[existingId] = WeakReference(commander);
    return;
  }

  final id = 'commander_${++_nextCommanderId}';
  _commanderIds[commander] = id;
  _commanders[id] = WeakReference(commander);
}

/// Unregisters a disposed [commander] from the debug-mode VM service registry.
///
/// Completely no-op in profile and release builds.
void unregisterCommanderForInspection(
  Commander<dynamic, dynamic, dynamic> commander,
) {
  if (!kDebugMode) return;
  final id = _commanderIds[commander];
  if (id != null) {
    _commanders.remove(id);
  }
  _pruneDeadReferences();
}

void _pruneDeadReferences() {
  _commanders.removeWhere((_, ref) => ref.target == null);
}

void _ensureExtensionsRegistered() {
  if (_extensionsRegistered) return;
  _extensionsRegistered = true;

  try {
    developer.registerExtension('ext.flutter_commander.list',
        (method, params) async {
      _pruneDeadReferences();
      final list = <Map<String, Object?>>[];
      _commanders.forEach((id, ref) {
        final commander = ref.target;
        if (commander != null && !commander.isDisposed) {
          list.add(<String, Object?>{
            'id': id,
            'type': commander.runtimeType.toString(),
            'activeExecutions': commander.activeExecutionCount,
          });
        }
      });
      return developer.ServiceExtensionResponse.result(
        jsonEncode(<String, Object?>{'commanders': list}),
      );
    });

    developer.registerExtension('ext.flutter_commander.inspect',
        (method, params) async {
      _pruneDeadReferences();
      final id = params['id'];
      if (id == null) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.invalidParams,
          'Missing required parameter "id".',
        );
      }
      final commander = _commanders[id]?.target;
      if (commander == null || commander.isDisposed) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.extensionError,
          'Commander "$id" not found or disposed.',
        );
      }
      return developer.ServiceExtensionResponse.result(
        jsonEncode(<String, Object?>{
          'id': id,
          ...commander.describe(),
        }),
      );
    });

    developer.registerExtension('ext.flutter_commander.snapshot',
        (method, params) async {
      _pruneDeadReferences();
      final snapshots = <Map<String, Object?>>[];
      _commanders.forEach((id, ref) {
        final commander = ref.target;
        if (commander != null && !commander.isDisposed) {
          snapshots.add(<String, Object?>{
            'id': id,
            ...commander.describe(),
          });
        }
      });
      return developer.ServiceExtensionResponse.result(
        jsonEncode(<String, Object?>{'commanders': snapshots}),
      );
    });
  } catch (_) {
    // Ignore registration failures in environments that do not support
    // custom VM service extensions or re-registration.
  }
}
