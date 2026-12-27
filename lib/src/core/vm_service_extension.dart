import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../commander/commander.dart';
import '../undo_redo/undo_redo_mixin.dart';

final Map<String, WeakReference<Commander<dynamic, dynamic, dynamic>>>
    _commanders =
    <String, WeakReference<Commander<dynamic, dynamic, dynamic>>>{};
final Expando<String> _commanderIds = Expando<String>('flutter_commander_id');
int _nextCommanderId = 0;
bool _extensionsRegistered = false;

/// Returns the debug inspection ID assigned to [commander], or `null` outside
/// debug mode.
String? commanderDebugId(Commander<dynamic, dynamic, dynamic> commander) {
  if (!kDebugMode) return null;
  return _commanderIds[commander];
}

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

  if (Commander.enableTimelineTracing) {
    developer.postEvent('flutter_commander:created', <String, Object?>{
      'commanderId': id,
      'commander': commander.runtimeType.toString(),
    });
  }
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
    _commanderIds[commander] = null;
    if (Commander.enableTimelineTracing) {
      developer.postEvent('flutter_commander:disposed', <String, Object?>{
        'commanderId': id,
        'commander': commander.runtimeType.toString(),
      });
    }
  }
  _pruneDeadReferences();
}

void _pruneDeadReferences() {
  _commanders.removeWhere((_, ref) => ref.target == null);
}

Map<String, Object?> _undoRedoMetadata(
  Commander<dynamic, dynamic, dynamic> commander,
) {
  if (commander is UndoRedoMixin<dynamic, dynamic, dynamic>) {
    return <String, Object?>{
      'hasUndoRedo': true,
      'canUndo': commander.canUndo,
      'canRedo': commander.canRedo,
      'undoCount': commander.undoHistoryCount,
      'redoCount': commander.redoHistoryCount,
    };
  }
  return const <String, Object?>{
    'hasUndoRedo': false,
    'canUndo': false,
    'canRedo': false,
    'undoCount': 0,
    'redoCount': 0,
  };
}

Map<String, Object?> _summaryPayload(
  String id,
  Commander<dynamic, dynamic, dynamic> commander,
) {
  return <String, Object?>{
    'id': id,
    'type': commander.runtimeType.toString(),
    'activeExecutions': commander.activeExecutionCount,
    'commandCount': commander.registeredCommands.length,
    ..._undoRedoMetadata(commander),
  };
}

Map<String, Object?> _inspectPayload(
  String id,
  Commander<dynamic, dynamic, dynamic> commander,
) {
  return <String, Object?>{
    'id': id,
    ...commander.describe(),
    ..._undoRedoMetadata(commander),
  };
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
          list.add(_summaryPayload(id, commander));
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
        jsonEncode(_inspectPayload(id, commander)),
      );
    });

    developer.registerExtension('ext.flutter_commander.snapshot',
        (method, params) async {
      _pruneDeadReferences();
      final snapshots = <Map<String, Object?>>[];
      _commanders.forEach((id, ref) {
        final commander = ref.target;
        if (commander != null && !commander.isDisposed) {
          snapshots.add(_inspectPayload(id, commander));
        }
      });
      return developer.ServiceExtensionResponse.result(
        jsonEncode(<String, Object?>{'commanders': snapshots}),
      );
    });

    developer.registerExtension('ext.flutter_commander.undo',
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
      if (commander is! UndoRedoMixin<dynamic, dynamic, dynamic>) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.extensionError,
          'Commander "$id" does not use UndoRedoMixin.',
        );
      }
      commander.undo();
      return developer.ServiceExtensionResponse.result(
        jsonEncode(_inspectPayload(id, commander)),
      );
    });

    developer.registerExtension('ext.flutter_commander.redo',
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
      if (commander is! UndoRedoMixin<dynamic, dynamic, dynamic>) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.extensionError,
          'Commander "$id" does not use UndoRedoMixin.',
        );
      }
      commander.redo();
      return developer.ServiceExtensionResponse.result(
        jsonEncode(_inspectPayload(id, commander)),
      );
    });
  } catch (_) {
    // Ignore registration failures in environments that do not support
    // custom VM service extensions or re-registration.
  }
}
