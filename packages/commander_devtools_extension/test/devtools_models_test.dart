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
      final started = TimelineEventEntry.fromExtensionEvent(
        extensionKind: 'flutter_commander:command_started',
        data: <String, Object?>{
          'commanderId': 'commander_1',
          'commander': 'ShopCommander',
          'command': 'LoadProducts',
          'intent': 'LoadProductsIntent',
          'policy': 'restart',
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

      expect(started.kind, TimelineEventKind.commandStarted);
      expect(started.shortLabel, 'Started');
      expect(started.commanderId, 'commander_1');
      expect(started.commander, 'ShopCommander');
      expect(started.command, 'LoadProducts');
      expect(started.intent, 'LoadProductsIntent');
      expect(started.policy, 'restart');
      expect(started.matchesFilter(TimelineEventFilter.all), isTrue);
      expect(started.matchesFilter(TimelineEventFilter.completed), isFalse);
      expect(started.matchesQuery('started'), isTrue);
      expect(started.matchesQuery('loadproducts'), isTrue);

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
      expect(decoded['version'], '2.2.0');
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

    test(
        'syncs activeExecutions live on command_started and command_finished '
        'for selected and non-selected commanders', () async {
      final client = _FakeServiceClient(initiallyConnected: false);
      addTearDown(client.dispose);

      var inspectCount = 0;
      client.handlers['ext.flutter_commander.list'] = (_) => <String, Object?>{
            'commanders': <Object?>[
              <String, Object?>{
                'id': 'commander_1',
                'type': 'AuthCommander',
                'activeExecutions': 0,
                'commandCount': 2,
              },
              <String, Object?>{
                'id': 'commander_2',
                'type': 'FeedCommander',
                'activeExecutions': 0,
                'commandCount': 3,
              },
            ],
          };
      client.handlers['ext.flutter_commander.inspect'] = (args) {
        inspectCount++;
        final id = args?['id'] ?? 'commander_1';
        return <String, Object?>{
          'id': id,
          'type': id == 'commander_1' ? 'AuthCommander' : 'FeedCommander',
          'state': 'State(ok: true)',
          'activeExecutions': 1,
          'commands': <Object?>[],
        };
      };

      final controller = CommanderDevToolsController(client: client);
      addTearDown(controller.dispose);

      client._connected.value = true;
      await controller.refresh();

      expect(controller.selectedCommanderId, 'commander_1');
      final initialInspectCount = inspectCount;

      // Reset commander_1 activeExecutions to 0 via command_finished, and check clamp at >= 0.
      client.emitEvent('flutter_commander:command_finished', <String, Object?>{
        'commanderId': 'commander_1',
        'commander': 'AuthCommander',
        'command': 'InitCommand',
        'status': 'completed',
      });
      await Future<void>.delayed(Duration.zero);
      expect(controller.commanders[0].activeExecutions, 0);

      client.emitEvent('flutter_commander:command_finished', <String, Object?>{
        'commanderId': 'commander_1',
        'commander': 'AuthCommander',
        'command': 'ExtraFinishCommand',
        'status': 'completed',
      });
      await Future<void>.delayed(Duration.zero);
      expect(controller.commanders[0].activeExecutions, 0);

      // Start a command on the NON-selected commander (commander_2).
      client.emitEvent('flutter_commander:command_started', <String, Object?>{
        'commanderId': 'commander_2',
        'commander': 'FeedCommander',
        'command': 'FetchFeedCommand',
        'intent': 'FetchFeedIntent',
        'policy': 'restart',
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.events.first.kind, TimelineEventKind.commandStarted);
      expect(controller.events.first.shortLabel, 'Started');
      expect(controller.commanders[1].activeExecutions, 1);
      expect(controller.totalActiveExecutions, 1);

      // Start a command on the SELECTED commander (commander_1).
      client.emitEvent('flutter_commander:command_started', <String, Object?>{
        'commanderId': 'commander_1',
        'commander': 'AuthCommander',
        'command': 'LoginCommand',
        'intent': 'LoginIntent',
        'policy': 'drop',
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.commanders[0].activeExecutions, 1);
      expect(controller.commanders[1].activeExecutions, 1);
      expect(controller.totalActiveExecutions, 2);

      // Wait for debounced inspect triggered by selected commander's command_started.
      await Future<void>.delayed(const Duration(milliseconds: 160));
      expect(inspectCount, greaterThan(initialInspectCount));

      // Finish command on non-selected commander (commander_2) -> decrements to 0.
      client.emitEvent('flutter_commander:command_finished', <String, Object?>{
        'commanderId': 'commander_2',
        'commander': 'FeedCommander',
        'command': 'FetchFeedCommand',
        'status': 'completed',
        'durationMs': 35,
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.commanders[1].activeExecutions, 0);
      expect(controller.commanders[0].activeExecutions, 1);
      expect(controller.totalActiveExecutions, 1);
    });

    test('memoizes currentStateDiff across unrelated UI updates', () async {
      final client = _FakeServiceClient(initiallyConnected: false);
      addTearDown(client.dispose);

      var remoteState = 'CounterState(count: 1)';
      client.handlers['ext.flutter_commander.list'] = (_) => <String, Object?>{
            'commanders': <Object?>[
              <String, Object?>{
                'id': 'commander_1',
                'type': 'CounterCommander',
                'activeExecutions': 0,
                'commandCount': 1,
              },
            ],
          };
      client.handlers['ext.flutter_commander.inspect'] =
          (_) => <String, Object?>{
                'id': 'commander_1',
                'type': 'CounterCommander',
                'state': remoteState,
                'activeExecutions': 0,
                'commands': <Object?>[],
              };

      final controller = CommanderDevToolsController(client: client);
      addTearDown(controller.dispose);

      client._connected.value = true;
      await controller.refresh();

      // Fallback state snapshot diff is cached across unrelated filter/search updates.
      final initialDiff = controller.currentStateDiff;
      expect(initialDiff, isNotEmpty);

      controller.setSearchQuery('counter');
      expect(identical(controller.currentStateDiff, initialDiff), isTrue);

      controller.setFilter(TimelineEventFilter.errors);
      expect(identical(controller.currentStateDiff, initialDiff), isTrue);

      controller.setSearchQuery('');
      controller.setFilter(TimelineEventFilter.all);
      expect(identical(controller.currentStateDiff, initialDiff), isTrue);

      // Recomputes when a state_changed event arrives for the selected commander.
      client.emitEvent('flutter_commander:state_changed', <String, Object?>{
        'commanderId': 'commander_1',
        'commander': 'CounterCommander',
        'oldState': 'CounterState(count: 1)',
        'newState': 'CounterState(count: 2)',
      });
      await Future<void>.delayed(Duration.zero);

      final firstTransitionDiff = controller.currentStateDiff;
      expect(identical(firstTransitionDiff, initialDiff), isFalse);
      expect(
        firstTransitionDiff
            .where((l) => l.type == StateDiffLineType.added)
            .map((l) => l.text),
        contains('  count: 2,'),
      );

      // Cached again across unrelated updates.
      controller.setSearchQuery('abc');
      expect(
        identical(controller.currentStateDiff, firstTransitionDiff),
        isTrue,
      );

      // Emit a second state_changed event and verify selecting the older event recomputes.
      final firstEvent = controller.events.first;
      client.emitEvent('flutter_commander:state_changed', <String, Object?>{
        'commanderId': 'commander_1',
        'commander': 'CounterCommander',
        'oldState': 'CounterState(count: 2)',
        'newState': 'CounterState(count: 3)',
      });
      await Future<void>.delayed(Duration.zero);

      final secondTransitionDiff = controller.currentStateDiff;
      expect(identical(secondTransitionDiff, firstTransitionDiff), isFalse);
      expect(
        secondTransitionDiff
            .where((l) => l.type == StateDiffLineType.added)
            .map((l) => l.text),
        contains('  count: 3,'),
      );

      // Selecting the older event recomputes diff for that event.
      controller.selectEvent(firstEvent);
      final selectedEventDiff = controller.currentStateDiff;
      expect(identical(selectedEventDiff, secondTransitionDiff), isFalse);
      expect(
        selectedEventDiff
            .where((l) => l.type == StateDiffLineType.added)
            .map((l) => l.text),
        contains('  count: 2,'),
      );

      // Cached across filter changes while event is selected.
      controller.setFilter(TimelineEventFilter.completed);
      expect(identical(controller.currentStateDiff, selectedEventDiff), isTrue);

      // Clearing selectedEvent recomputes back to latest transition.
      controller.selectEvent(null);
      final backToLatestDiff = controller.currentStateDiff;
      expect(identical(backToLatestDiff, selectedEventDiff), isFalse);
      expect(
        backToLatestDiff
            .where((l) => l.type == StateDiffLineType.added)
            .map((l) => l.text),
        contains('  count: 3,'),
      );
    });
  });
}
