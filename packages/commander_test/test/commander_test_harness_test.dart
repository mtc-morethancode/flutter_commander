import 'dart:async';

import 'package:commander_test/commander_test.dart';
import 'package:flutter_test/flutter_test.dart';

sealed class _TestIntent extends CommandIntent {
  const _TestIntent();
}

final class _IncrementIntent extends _TestIntent {
  const _IncrementIntent();
}

final class _EmitEffectIntent extends _TestIntent {
  const _EmitEffectIntent(this.effect);

  final String effect;
}

final class _DelayedIncrementIntent extends _TestIntent {
  const _DelayedIncrementIntent(this.delay);

  final Duration delay;
}

final class _DebouncedIncrementIntent extends _TestIntent {
  const _DebouncedIncrementIntent(this.delay);

  final Duration delay;
}

final class _ThrowIntent extends _TestIntent {
  const _ThrowIntent(this.error);

  final Object error;
}

final class _AsyncThrowIntent extends _TestIntent {
  const _AsyncThrowIntent(this.error);

  final Object error;
}

final class _ThrottledCommander extends Commander<_TestIntent, int, String> {
  _ThrottledCommander() : super(0) {
    on<_IncrementIntent>(
      (CommandScope<int, String> scope, _IncrementIntent intent) {
        scope.updateState((int s) => s + 1);
      },
      throttle: const Duration(milliseconds: 500),
    );
  }
}

final class _TestCommander extends Commander<_TestIntent, int, String> {
  _TestCommander([super.initialState = 0]);

  Timer? _debounceTimer;
  final List<_TestIntent> dispatched = <_TestIntent>[];
  bool initCalled = false;

  @override
  void ensureInitialized() {
    super.ensureInitialized();
    initCalled = true;
  }

  @override
  Future<void> dispatch(_TestIntent intent) async {
    dispatched.add(intent);
    switch (intent) {
      case _IncrementIntent():
        testEmitState(state + 1);
      case _EmitEffectIntent(:final String effect):
        testEmitEffect(effect);
      case _DelayedIncrementIntent(:final Duration delay):
        await Future<void>.delayed(delay);
        if (!isDisposed) {
          testEmitState(state + 1);
        }
      case _DebouncedIncrementIntent(:final Duration delay):
        _debounceTimer?.cancel();
        _debounceTimer = Timer(delay, () {
          if (!isDisposed) {
            testEmitState(state + 1);
          }
        });
      case _ThrowIntent(:final Object error):
        throw error;
      case _AsyncThrowIntent(:final Object error):
        await Future<void>.microtask(() => throw error);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }
}

void main() {
  group('commanderTest', () {
    commanderTest<_TestCommander, _TestIntent, int, String>(
      'records state transitions in expectStates',
      build: _TestCommander.new,
      act: (_TestCommander commander) async {
        await commander.dispatch(const _IncrementIntent());
        await commander.dispatch(const _IncrementIntent());
      },
      expectStates: () => <int>[1, 2],
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'applies seed before act without recording seed state',
      build: _TestCommander.new,
      seed: () => 10,
      act: (_TestCommander commander) =>
          commander.dispatch(const _IncrementIntent()),
      expectStates: () => <int>[11],
      verify: (_TestCommander commander) {
        expect(commander.initCalled, isTrue);
        expect(commander.state, 11);
      },
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'skips leading states when skip is set',
      build: _TestCommander.new,
      act: (_TestCommander commander) async {
        await commander.dispatch(const _IncrementIntent());
        await commander.dispatch(const _IncrementIntent());
        await commander.dispatch(const _IncrementIntent());
      },
      skip: 2,
      expectStates: () => <int>[3],
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'returns empty state list when skip exceeds recorded states',
      build: _TestCommander.new,
      act: (_TestCommander commander) =>
          commander.dispatch(const _IncrementIntent()),
      skip: 5,
      expectStates: () => <int>[],
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'verifies emitted side effects with expectEffects',
      build: _TestCommander.new,
      act: (_TestCommander commander) async {
        await commander.dispatch(const _EmitEffectIntent('saved'));
        await commander.dispatch(const _EmitEffectIntent('notified'));
      },
      expectStates: () => <int>[],
      expectEffects: () => <String>['saved', 'notified'],
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'passes strictEffects when no effects are emitted',
      build: _TestCommander.new,
      act: (_TestCommander commander) =>
          commander.dispatch(const _IncrementIntent()),
      expectStates: () => <int>[1],
      strictEffects: true,
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'allows explicit expectEffects even when strictEffects is true',
      build: _TestCommander.new,
      act: (_TestCommander commander) =>
          commander.dispatch(const _EmitEffectIntent('toast')),
      expectEffects: () => <String>['toast'],
      strictEffects: true,
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'waits for delayed async work when wait is provided',
      build: _TestCommander.new,
      act: (_TestCommander commander) {
        unawaited(
          commander.dispatch(
            const _DelayedIncrementIntent(Duration(milliseconds: 20)),
          ),
        );
      },
      wait: const Duration(milliseconds: 40),
      expectStates: () => <int>[1],
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'advances debounced timers deterministically with elapse',
      build: _TestCommander.new,
      act: (_TestCommander commander) {
        unawaited(
          commander.dispatch(
            const _DebouncedIncrementIntent(Duration(milliseconds: 500)),
          ),
        );
        unawaited(
          commander.dispatch(
            const _DebouncedIncrementIntent(Duration(milliseconds: 500)),
          ),
        );
      },
      elapse: const Duration(milliseconds: 500),
      expectStates: () => <int>[1],
      strictEffects: true,
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'does not emit debounced state before elapse reaches debounce duration',
      build: _TestCommander.new,
      act: (_TestCommander commander) {
        unawaited(
          commander.dispatch(
            const _DebouncedIncrementIntent(Duration(milliseconds: 500)),
          ),
        );
      },
      elapse: const Duration(milliseconds: 499),
      expectStates: () => <int>[],
      strictEffects: true,
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'captures awaited errors in errors assertion',
      build: _TestCommander.new,
      act: (_TestCommander commander) =>
          commander.dispatch(_ThrowIntent(StateError('boom'))),
      errors: () => <Object>[isA<StateError>()],
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'captures fire-and-forget dispatch errors without awaiting',
      build: _TestCommander.new,
      act: (_TestCommander commander) {
        unawaited(commander.dispatch(_AsyncThrowIntent(StateError('async'))));
      },
      errors: () => <Object>[
        predicate<Object>(
          (Object error) => error is StateError && error.message == 'async',
        ),
      ],
    );

    commanderTest<_TestCommander, _TestIntent, int, String>(
      'captures fire-and-forget errors in elapse mode',
      build: _TestCommander.new,
      act: (_TestCommander commander) {
        unawaited(commander.dispatch(_AsyncThrowIntent(StateError('fake'))));
      },
      elapse: const Duration(milliseconds: 10),
      errors: () => <Object>[
        predicate<Object>(
          (Object error) => error is StateError && error.message == 'fake',
        ),
      ],
    );

    group('fakeAsync throttle parity', () {
      commanderTest<_ThrottledCommander, _TestIntent, int, String>(
        'advances real Commander throttle window deterministically with elapse',
        build: _ThrottledCommander.new,
        act: (_ThrottledCommander commander) {
          unawaited(commander.dispatch(const _IncrementIntent()));
          unawaited(commander.dispatch(const _IncrementIntent()));
          Timer(const Duration(milliseconds: 600), () {
            unawaited(commander.dispatch(const _IncrementIntent()));
          });
        },
        elapse: const Duration(milliseconds: 700),
        expectStates: () => <int>[1, 2],
        strictEffects: true,
      );
    });

    group('lifecycle ordering', () {
      final List<String> events = <String>[];

      commanderTest<_TestCommander, _TestIntent, int, String>(
        'runs setUp, build, seed, act, verify, and tearDown in order',
        setUp: () {
          events
            ..clear()
            ..add('setUp');
        },
        build: () {
          events.add('build');
          return _TestCommander();
        },
        seed: () {
          events.add('seed');
          return 5;
        },
        act: (_TestCommander commander) async {
          events.add('act');
          await commander.dispatch(const _IncrementIntent());
        },
        expectStates: () => <int>[6],
        verify: (_TestCommander commander) {
          events.add('verify');
          expect(commander.isDisposed, isFalse);
        },
        tearDown: (_TestCommander commander) {
          events.add('tearDown');
          expect(
            events,
            <String>['setUp', 'build', 'seed', 'act', 'verify', 'tearDown'],
          );
        },
      );
    });
  });
}
