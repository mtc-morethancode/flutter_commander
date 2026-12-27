import 'package:flutter_commander/flutter_commander.dart';
import 'package:flutter_commander/src/core/vm_service_extension.dart';
import 'package:flutter_test/flutter_test.dart';

sealed class _DevToolsIntent extends CommandIntent {
  const _DevToolsIntent();
}

final class _IncIntent extends _DevToolsIntent {
  const _IncIntent();
}

final class _State {
  final int count;
  const _State(this.count);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is _State && other.count == count;

  @override
  int get hashCode => count.hashCode;

  @override
  String toString() => '_State(count: $count)';
}

final class _UndoCommander extends Commander<_DevToolsIntent, _State, Never>
    with UndoRedoMixin<_DevToolsIntent, _State, Never> {
  _UndoCommander() : super(const _State(0)) {
    on<_IncIntent>((scope, intent) {
      scope.updateState((s) => _State(s.count + 1));
    });
  }
}

void main() {
  group('v2.1.0 DevTools telemetry & extension hooks', () {
    test(
        'commanderDebugId assigns stable id in debug mode and clears on dispose',
        () {
      final commander = _UndoCommander();
      final id = commanderDebugId(commander);
      expect(id, isNotNull);
      expect(id, startsWith('commander_'));
      expect(commanderDebugId(commander), equals(id));

      commander.dispose();
      expect(commanderDebugId(commander), isNull);
    });

    test('observer receives command finished event metadata on completion',
        () async {
      final events = <(CommandExecutionStatus, Duration)>[];
      final previousObserver = Commander.observer;
      Commander.observer = _CaptureObserver(events);
      addTearDown(() => Commander.observer = previousObserver);

      final commander = _UndoCommander();
      addTearDown(commander.dispose);

      await commander.dispatch(const _IncIntent());
      expect(commander.state.count, equals(1));
      expect(events, hasLength(1));
      expect(events.first.$1, equals(CommandExecutionStatus.completed));
    });

    test('UndoRedoMixin exposes accurate undo/redo state for inspection',
        () async {
      final commander = _UndoCommander();
      addTearDown(commander.dispose);

      expect(commander.canUndo, isFalse);
      expect(commander.canRedo, isFalse);

      await commander.dispatch(const _IncIntent());
      expect(commander.state.count, equals(1));
      expect(commander.canUndo, isTrue);
      expect(commander.undoHistoryCount, equals(1));

      commander.undo();
      expect(commander.state.count, equals(0));
      expect(commander.canRedo, isTrue);
      expect(commander.redoHistoryCount, equals(1));

      commander.redo();
      expect(commander.state.count, equals(1));
    });
  });
}

final class _CaptureObserver extends CommanderObserver {
  final List<(CommandExecutionStatus, Duration)> events;
  _CaptureObserver(this.events);

  @override
  void onExecutionFinished(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
    Duration duration,
    CommandExecutionStatus status,
  ) {
    events.add((status, duration));
  }
}
