import 'dart:async';

import 'package:commander_test/commander_test.dart';
import 'package:flutter_test/flutter_test.dart';

sealed class _FakeIntent extends CommandIntent {
  const _FakeIntent();
}

final class _LoadIntent extends _FakeIntent {
  const _LoadIntent();
}

final class _SaveIntent extends _FakeIntent {
  const _SaveIntent(this.value);

  final String value;
}

void main() {
  group('FakeCommander', () {
    test('records dispatched intents without throwing for unregistered intents',
        () async {
      final FakeCommander<_FakeIntent, String, String> commander =
          FakeCommander<_FakeIntent, String, String>('idle');

      await commander.dispatch(const _LoadIntent());
      await commander.dispatch(const _SaveIntent('hello'));

      expect(
        commander.dispatchedIntents,
        <Matcher>[isA<_LoadIntent>(), isA<_SaveIntent>()],
      );

      commander.clearDispatchedIntents();
      expect(commander.dispatchedIntents, isEmpty);

      commander.dispose();
    });

    test('runs registered handler for matching intent type', () async {
      final FakeCommander<_FakeIntent, String, String> commander =
          FakeCommander<_FakeIntent, String, String>('idle');

      commander.handle<_SaveIntent>((_SaveIntent intent) async {
        commander
          ..emitState('saved:${intent.value}')
          ..emitEffect('toast:${intent.value}');
      });

      final List<String> effects = <String>[];
      final StreamSubscription<String> sub =
          commander.effects.listen(effects.add);

      await commander.dispatch(const _LoadIntent());
      expect(commander.state, 'idle');

      await commander.dispatch(const _SaveIntent('doc'));
      await Future<void>.delayed(Duration.zero);

      expect(commander.state, 'saved:doc');
      expect(effects, <String>['toast:doc']);
      expect(commander.dispatchedIntents, hasLength(2));

      await sub.cancel();
      commander.dispose();
    });

    test('emitState and emitEffect notify listeners and stream subscribers',
        () async {
      final FakeCommander<_FakeIntent, int, String> commander =
          FakeCommander<_FakeIntent, int, String>(0);

      final List<int> states = <int>[];
      final List<String> effects = <String>[];

      void listener() {
        states.add(commander.state);
      }

      commander.addListener(listener);
      final StreamSubscription<String> sub =
          commander.effects.listen(effects.add);

      commander
        ..emitState(1)
        ..emitState(2)
        ..emitEffect('ping');

      await Future<void>.delayed(Duration.zero);

      expect(states, <int>[1, 2]);
      expect(effects, <String>['ping']);

      commander.removeListener(listener);
      await sub.cancel();
      commander.dispose();
    });

    test(
        'setRunning stubs isRunning, activeExecutionCount, and executionStatus',
        () {
      final FakeCommander<_FakeIntent, int, String> commander =
          FakeCommander<_FakeIntent, int, String>(0);

      var notifications = 0;
      commander.executionStatus.addListener(() => notifications++);

      expect(commander.isRunning<_SaveIntent>(), isFalse);
      expect(commander.activeExecutionCount, 0);

      commander.setRunning<_SaveIntent>(true, concurrencyKey: 'item-1');
      expect(commander.isRunning<_SaveIntent>(), isTrue);
      expect(commander.isRunning<_SaveIntent>('item-1'), isTrue);
      expect(commander.isRunning<_SaveIntent>('item-2'), isFalse);
      expect(commander.isRunning<CommandIntent>(), isTrue);
      expect(commander.activeExecutionCount, 1);
      expect(notifications, 1);

      commander.setRunning<_SaveIntent>(false, concurrencyKey: 'item-1');
      expect(commander.isRunning<_SaveIntent>(), isFalse);
      expect(commander.activeExecutionCount, 0);
      expect(notifications, 2);

      commander.setRunning<_LoadIntent>(true);
      commander.clearRunning();
      expect(commander.activeExecutionCount, 0);
      expect(notifications, 4);

      commander.dispose();
    });

    test('records dispatchedSystemIntents and runs handleSystem stub',
        () async {
      final FakeCommander<_FakeIntent, int, String> commander =
          FakeCommander<_FakeIntent, int, String>(0);

      commander.handleSystem<UndoIntent>((_) {
        commander.emitState(-1);
      });

      await commander.dispatchSystem(const UndoIntent());

      expect(commander.dispatchedSystemIntents, <Matcher>[isA<UndoIntent>()]);
      expect(commander.state, -1);

      commander.clearDispatchedSystemIntents();
      expect(commander.dispatchedSystemIntents, isEmpty);

      commander.dispose();
    });
  });
}
