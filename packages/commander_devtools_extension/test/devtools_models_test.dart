import 'dart:async';
import 'dart:convert';

import 'package:commander_devtools_extension/src/controller/commander_devtools_controller.dart';
import 'package:commander_devtools_extension/src/models/devtools_models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeServiceClient implements CommanderServiceClient {
  _FakeServiceClient({
    bool initiallyConnected = true,
  }) : _connected = ValueNotifier<bool>(initiallyConnected);

  final ValueNotifier<bool> _connected;
  final StreamController<CommanderExtensionEvent> _events =
      StreamController<CommanderExtensionEvent>.broadcast();
  final List<String> calledMethods = <String>[];
  final Map<String, Map<String, Object?> Function(Map<String, String>? args)>
      handlers =
      <String, Map<String, Object?> Function(Map<String, String>? args)>{};

  @override
  ValueListenable<bool> get connectedState => _connected;

  @override
  Stream<CommanderExtensionEvent> get onExtensionEvent => _events.stream;

  void emitEvent(
    String extensionKind,
    Map<String, Object?> data, {
    DateTime? timestamp,
  }) {
    _events.add(
      CommanderExtensionEvent(
        extensionKind: extensionKind,
        data: data,
        timestamp: timestamp,
      ),
    );
  }

  @override
  Future<Map<String, Object?>> callExtension(
    String method, {
    Map<String, String>? args,
  }) async {
    calledMethods.add(method);
    final handler = handlers[method];
    if (handler == null) {
      throw StateError('No handler registered for $method');
    }
    return handler(args);
  }

  Future<void> dispose() async {
    await _events.close();
    _connected.dispose();
  }
}

void main() {
  group('Model parsing', () {
    test('LiveCommanderSummary parses v2.1.0 list payload', () {
      final summary = LiveCommanderSummary.fromJson(<String, Object?>{
        'id': 'commander_1',
        'type': 'ShopCommander',
        'activeExecutions': 2,
        'commandCount': 5,
        'hasUndoRedo': true,
        'canUndo': true,
        'canRedo': false,
        'undoCount': 3,
        'redoCount': 0,
      });

      expect(summary.id, 'commander_1');
      expect(summary.type, 'ShopCommander');
      expect(summary.activeExecutions, 2);
      expect(summary.commandCount, 5);
      expect(summary.hasUndoRedo, isTrue);
      expect(summary.canUndo, isTrue);
      expect(summary.canRedo, isFalse);
      expect(summary.undoCount, 3);
      expect(summary.redoCount, 0);
    });

    test('CommanderDetails parses both "type" and "commander" keys', () {
      final fromDescribe = CommanderDetails.fromJson(<String, Object?>{
        'id': 'commander_1',
        'type': 'CartCommander',
        'state': 'CartState(items: 2, total: 50)',
        'isDisposed': false,
        'activeExecutions': 1,
        'commands': <Object?>[
          <String, Object?>{
            'intentType': 'CheckoutIntent',
            'commandType': 'CheckoutCommand',
            'policy': 'drop',
            'debounceMs': 300,
            'throttleMs': 500,
            'hasRetry': true,
            'isRunning': true,
            'activeCount': 1,
          },
        ],
        'hasUndoRedo': true,
        'canUndo': true,
        'canRedo': false,
        'undoCount': 2,
        'redoCount': 0,
      });

      expect(fromDescribe.id, 'commander_1');
      expect(fromDescribe.commander, 'CartCommander');
      expect(fromDescribe.commands, hasLength(1));
      expect(fromDescribe.commands.first.policy, 'drop');
      expect(fromDescribe.commands.first.debounceMs, 300);
      expect(fromDescribe.commands.first.throttleMs, 500);
      expect(fromDescribe.commands.first.hasRetry, isTrue);
      expect(fromDescribe.commands.first.isRunning, isTrue);

      final fromCommanderKey = CommanderDetails.fromJson(<String, Object?>{
        'id': 'commander_2',
        'commander': 'SearchCommander',
        'intentType': 'SearchIntent',
        'stateType': 'SearchState',
        'effectType': 'SearchEffect',
        'isInitialized': true,
      });

      expect(fromCommanderKey.commander, 'SearchCommander');
      expect(fromCommanderKey.intentType, 'SearchIntent');
      expect(fromCommanderKey.stateType, 'SearchState');
      expect(fromCommanderKey.effectType, 'SearchEffect');
    });

    test('TimelineEventEntry matches all filters accurately', () {
      final completed = TimelineEventEntry.fromExtensionEvent(
        extensionKind: 'flutter_commander:command_finished',
        data: <String, Object?>{
          'commanderId': 'commander_1',
          'commander': 'ShopCommander',
          'command': 'LoadProducts',
          'intent': 'LoadProductsIntent',
          'policy': 'restart',
          'durationMs': 42,
          'status': 'completed',
        },
      );
      final error = TimelineEventEntry.fromExtensionEvent(
        extensionKind: 'flutter_commander:command_finished',
        data: <String, Object?>{
          'commander': 'ShopCommander',
          'command': 'PayCommand',
          'status': 'error',
        },
      );
      final effect = TimelineEventEntry.fromExtensionEvent(
        extensionKind: 'flutter_commander:effect_emitted',
        data: <String, Object?>{
          'commander': 'ShopCommander',
          'effect': 'ShowToast(Saved)',
        },
      );
      final dropped = TimelineEventEntry.fromExtensionEvent(
        extensionKind: 'flutter_commander:intent_dropped',
        data: <String, Object?>{
          'commander': 'ShopCommander',
          'command': 'SubmitCommand',
          'policy': 'drop',
        },
      );
      final restarted = TimelineEventEntry.fromExtensionEvent(
        extensionKind: 'flutter_commander:command_restarted',
        data: <String, Object?>{
          'commander': 'SearchCommander',
          'command': 'SearchCommand',
        },
      );

      expect(completed.matchesFilter(TimelineEventFilter.all), isTrue);
      expect(completed.matchesFilter(TimelineEventFilter.completed), isTrue);
      expect(completed.matchesFilter(TimelineEventFilter.errors), isFalse);

      expect(error.matchesFilter(TimelineEventFilter.errors), isTrue);
      expect(error.matchesFilter(TimelineEventFilter.completed), isFalse);

      expect(effect.matchesFilter(TimelineEventFilter.effects), isTrue);
      expect(dropped.matchesFilter(TimelineEventFilter.dropped), isTrue);
      expect(restarted.matchesFilter(TimelineEventFilter.restarted), isTrue);

      expect(completed.matchesQuery('loadprod'), isTrue);
      expect(completed.matchesQuery('nonexistent'), isFalse);
    });
  });

  group('computeStateDiff & formatStatePretty', () {
    test('formats JSON state with indentation', () {
      const raw = '{"count":1,"items":["a","b"]}';
      final formatted = formatStatePretty(raw);
      expect(formatted, contains('  "count": 1,'));
      expect(formatted, contains('  "items": ['));
    });

    test('formats Dart toString() state onto lines', () {
      const raw = 'CartState(items: [a, b], total: 42, isLoading: false)';
      final formatted = formatStatePretty(raw);
      expect(
        formatted,
        'CartState(\n'
        '  items: [a, b],\n'
        '  total: 42,\n'
        '  isLoading: false,\n'
        ')',
      );
    });

    test('computes minimal diff for changed Dart state fields', () {
      final diff = computeStateDiff(
        'CartState(items: 1, total: 10, loading: true)',
        'CartState(items: 2, total: 25, loading: false)',
      );

      expect(
        diff.where((l) => l.type == StateDiffLineType.unchanged).length,
        greaterThanOrEqualTo(2),
      );
      expect(
        diff
            .where((l) => l.type == StateDiffLineType.removed)
            .map((l) => l.text),
        containsAll(
            <String>['  items: 1,', '  total: 10,', '  loading: true,']),
      );
      expect(
        diff.where((l) => l.type == StateDiffLineType.added).map((l) => l.text),
        containsAll(
            <String>['  items: 2,', '  total: 25,', '  loading: false,']),
      );
    });

    test('handles identical and null states cleanly', () {
      expect(computeStateDiff(null, null), isEmpty);
      expect(
        computeStateDiff('A(x: 1)', 'A(x: 1)')
            .every((l) => l.type == StateDiffLineType.unchanged),
        isTrue,
      );
      expect(
        computeStateDiff(null, 'A(x: 1)')
            .every((l) => l.type == StateDiffLineType.added),
        isTrue,
      );
      expect(
        computeStateDiff('A(x: 1)', null)
            .every((l) => l.type == StateDiffLineType.removed),
        isTrue,
      );
    });
  });

  group('buildAiSnapshotJson', () {
    test('produces valid compact JSON with capped events and state diff', () {
      final commanders = <LiveCommanderSummary>[
        const LiveCommanderSummary(
          id: 'commander_1',
          type: 'ShopCommander',
          activeExecutions: 1,
          commandCount: 2,
        ),
      ];
      const details = CommanderDetails(
        id: 'commander_1',
        commander: 'ShopCommander',
        state: 'ShopState(total: 20)',
        activeExecutions: 1,
      );
      final events = List<TimelineEventEntry>.generate(
        5,
        (i) => TimelineEventEntry.fromExtensionEvent(
          extensionKind: 'flutter_commander:command_finished',
          data: <String, Object?>{
            'commanderId': 'commander_1',
            'commander': 'ShopCommander',
            'command': 'Cmd$i',
            'status': 'completed',
          },
          timestamp: DateTime.utc(2026, 12, 27, 4, 0, i),
        ),
      );

      final diff = computeStateDiff(
        'ShopState(total: 10)',
        'ShopState(total: 20)',
      );

      final jsonStr = buildAiSnapshotJson(
        commanders: commanders,
        selectedCommander: details,
        recentEvents: events,
        stateDiff: diff,
        maxEvents: 2,
        generatedAt: DateTime.utc(2026, 12, 27, 4, 5),
      );

      final decoded = jsonDecode(jsonStr) as Map<String, Object?>;
      expect(decoded['tool'], 'flutter_commander_devtools');
      expect(decoded['version'], '2.1.0');
      expect(decoded['liveCommanderCount'], 1);
      expect(decoded['totalActiveExecutions'], 1);
      expect(decoded['recentEvents'], hasLength(2));
      expect(decoded['stateDiff'], isNotEmpty);
      expect(decoded['selectedCommander'], isA<Map<String, Object?>>());
    });
  });

  group('CommanderDevToolsController', () {
    test('refreshes commanders, enforces ring buffer cap, and runs undo/redo',
        () async {
      final client = _FakeServiceClient(initiallyConnected: false);
      addTearDown(client.dispose);

      var stateText = 'CounterState(count: 2)';
      client.handlers['ext.flutter_commander.list'] = (_) => <String, Object?>{
            'commanders': <Object?>[
              <String, Object?>{
                'id': 'commander_1',
                'type': 'CounterCommander',
                'activeExecutions': 0,
                'commandCount': 1,
                'hasUndoRedo': true,
                'canUndo': true,
                'canRedo': false,
                'undoCount': 2,
                'redoCount': 0,
              },
            ],
          };
      client.handlers['ext.flutter_commander.inspect'] =
          (_) => <String, Object?>{
                'id': 'commander_1',
                'type': 'CounterCommander',
                'state': stateText,
                'isDisposed': false,
                'activeExecutions': 0,
                'commands': <Object?>[],
                'hasUndoRedo': true,
                'canUndo': true,
                'canRedo': false,
                'undoCount': 2,
                'redoCount': 0,
              };
      client.handlers['ext.flutter_commander.undo'] = (_) {
        stateText = 'CounterState(count: 1)';
        return <String, Object?>{
          'id': 'commander_1',
          'type': 'CounterCommander',
          'state': stateText,
          'hasUndoRedo': true,
          'canUndo': true,
          'canRedo': true,
          'undoCount': 1,
          'redoCount': 1,
        };
      };
      client.handlers['ext.flutter_commander.redo'] = (_) {
        stateText = 'CounterState(count: 2)';
        return <String, Object?>{
          'id': 'commander_1',
          'type': 'CounterCommander',
          'state': stateText,
          'hasUndoRedo': true,
          'canUndo': true,
          'canRedo': false,
          'undoCount': 2,
          'redoCount': 0,
        };
      };

      final controller = CommanderDevToolsController(
        client: client,
        maxEvents: 3,
      );
      addTearDown(controller.dispose);

      // Connect and refresh explicitly.
      client._connected.value = true;
      await controller.refresh();

      expect(controller.commanders, hasLength(1));
      expect(controller.selectedCommanderId, 'commander_1');
      expect(controller.selectedDetails?.state, 'CounterState(count: 2)');

      await controller.undo();
      expect(controller.selectedDetails?.state, 'CounterState(count: 1)');
      expect(controller.selectedDetails?.canRedo, isTrue);

      await controller.redo();
      expect(controller.selectedDetails?.state, 'CounterState(count: 2)');

      // Emit 5 events and confirm ring buffer stays bounded at 3.
      for (var i = 0; i < 5; i++) {
        client.emitEvent('flutter_commander:effect_emitted', <String, Object?>{
          'commanderId': 'commander_1',
          'commander': 'CounterCommander',
          'effect': 'E$i',
        });
      }
      await Future<void>.delayed(Duration.zero);

      expect(controller.events, hasLength(3));
      expect(controller.events.first.effect, 'E4');
      expect(controller.events.last.effect, 'E2');

      controller.clearEvents();
      expect(controller.events, isEmpty);
    });
  });
}
