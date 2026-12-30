import 'dart:async';

import 'package:commander_test/commander_test.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

final class _ChainIntent extends CommandIntent {
  const _ChainIntent(this.name);

  final String name;
}

void main() {
  group('TestCommandScope', () {
    test('records state updates, history, and side effects', () {
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(0);

      expect(scope.initialState, 0);
      expect(scope.state, 0);
      expect(scope.states, isEmpty);
      expect(scope.history, <int>[0]);
      expect(scope.effects, isEmpty);

      scope
        ..updateState((int current) => current + 1)
        ..updateState((int current) => current * 10)
        ..emitSideEffect('done');

      expect(scope.state, 10);
      expect(scope.states, <int>[1, 10]);
      expect(scope.history, <int>[0, 1, 10]);
      expect(scope.effects, <String>['done']);
      expect(scope.hasState((int value) => value == 10), isTrue);
      expect(scope.hasState((int value) => value == 99), isFalse);
      expect(scope.hasEffect((String effect) => effect == 'done'), isTrue);
      expect(scope.hasEffect((String effect) => effect == 'other'), isFalse);
    });

    test('records dispatchedIntents and invokes onDispatch callback', () async {
      final List<CommandIntent> callbackIntents = <CommandIntent>[];
      final TestCommandScope<int, String> scope = TestCommandScope<int, String>(
        0,
        onDispatch: (CommandIntent intent) async {
          callbackIntents.add(intent);
        },
      );

      const _ChainIntent first = _ChainIntent('first');
      const _ChainIntent second = _ChainIntent('second');

      await scope.dispatch(first);
      await scope.dispatch(second);

      expect(scope.dispatchedIntents, <CommandIntent>[first, second]);
      expect(callbackIntents, <CommandIntent>[first, second]);
    });

    test('ignores state, effects, and dispatch after cancel', () async {
      bool onDispatchCalled = false;
      final TestCommandScope<int, String> scope = TestCommandScope<int, String>(
        0,
        onDispatch: (CommandIntent intent) {
          onDispatchCalled = true;
        },
      );

      scope.cancel();

      expect(scope.isCancelled, isTrue);
      expect(scope.cancellationToken.isCancelled, isTrue);
      expect(scope.throwIfCancelled, throwsA(isA<Exception>()));

      scope
        ..updateState((int current) => current + 1)
        ..emitSideEffect('ignored');
      await scope.dispatch(const _ChainIntent('ignored'));

      expect(scope.state, 0);
      expect(scope.states, isEmpty);
      expect(scope.effects, isEmpty);
      expect(scope.dispatchedIntents, isEmpty);
      expect(onDispatchCalled, isFalse);
    });

    test('reset restores initial state and clears all recorded collections',
        () async {
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(42);

      scope
        ..updateState((int current) => current + 1)
        ..emitSideEffect('effect');
      await scope.dispatch(const _ChainIntent('chain'));
      scope.cancel();

      scope.reset();

      expect(scope.isCancelled, isFalse);
      expect(scope.cancellationToken.isCancelled, isFalse);
      expect(scope.state, 42);
      expect(scope.states, isEmpty);
      expect(scope.history, <int>[42]);
      expect(scope.effects, isEmpty);
      expect(scope.dispatchedIntents, isEmpty);
    });

    test('race resolves value when not cancelled and rejects on cancel',
        () async {
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(0);

      final int result = await scope.race<int>(Future<int>.value(7));
      expect(result, 7);

      final Completer<int> pending = Completer<int>();
      final Future<int> raced = scope.race<int>(pending.future);
      scope.cancel();

      await expectLater(raced, throwsA(isA<Exception>()));
      pending.complete(99);
    });

    test('runCancellable executes sync and async operations', () async {
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(0);

      final int syncValue = await scope.runCancellable<int>(() => 5);
      final int asyncValue = await scope.runCancellable<int>(() async => 10);

      expect(syncValue, 5);
      expect(asyncValue, 10);

      scope.cancel();
      await expectLater(
        scope.runCancellable<int>(() => 1),
        throwsA(isA<Exception>()),
      );
    });

    test('sleep completes after duration and cancels cleanly', () {
      fakeAsync((FakeAsync async) {
        final TestCommandScope<int, String> scope =
            TestCommandScope<int, String>(0);
        bool completed = false;

        unawaited(
          scope.sleep(const Duration(milliseconds: 200)).then((_) {
            completed = true;
          }),
        );

        async.elapse(const Duration(milliseconds: 199));
        expect(completed, isFalse);

        async.elapse(const Duration(milliseconds: 1));
        expect(completed, isTrue);

        Object? cancelError;
        unawaited(
          scope.sleep(const Duration(milliseconds: 200)).catchError(
            (Object error) {
              cancelError = error;
            },
          ),
        );
        scope.cancel();
        async.flushMicrotasks();
        expect(cancelError, isNotNull);
      });
    });

    test('listen stops receiving events when cancelled', () async {
      final StreamController<int> controller =
          StreamController<int>.broadcast();
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(0);
      final List<int> received = <int>[];

      final StreamSubscription<int> subscription = scope.listen<int>(
        controller.stream,
        onData: received.add,
      );

      controller.add(1);
      await Future<void>.delayed(Duration.zero);
      expect(received, <int>[1]);

      scope.cancel();
      controller.add(2);
      await Future<void>.delayed(Duration.zero);
      expect(received, <int>[1]);

      await subscription.cancel();
      await controller.close();
    });

    test('forEach processes all events until stream closes', () async {
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(0);
      final List<int> received = <int>[];

      await scope.forEach<int>(
        Stream<int>.fromIterable(<int>[1, 2, 3]),
        onData: received.add,
      );

      expect(received, <int>[1, 2, 3]);
    });

    test('forEach completes cleanly on cancel (matching production parity)',
        () async {
      final StreamController<int> controller = StreamController<int>();
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(0);
      final List<int> received = <int>[];

      final Future<void> done = scope.forEach<int>(
        controller.stream,
        onData: received.add,
      );

      controller.add(1);
      await Future<void>.delayed(Duration.zero);
      scope.cancel();

      await expectLater(done, completes);
      expect(received, <int>[1]);
      await controller.close();
    });

    test(
        'forEach completes cleanly when onError handles error with cancelOnError',
        () async {
      final StreamController<int> controller = StreamController<int>();
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(0);
      final List<Object> caught = <Object>[];

      final Future<void> done = scope.forEach<int>(
        controller.stream,
        onData: (_) {},
        onError: (Object error) => caught.add(error),
        cancelOnError: true,
      );

      controller.addError(StateError('boom'));
      await expectLater(done, completes);
      expect(caught, hasLength(1));
      await controller.close();
    });

    test('updateState deduplicates equal states matching Commander behavior',
        () {
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(5);

      scope
        ..updateState((int s) => s)
        ..updateState((int s) => 5)
        ..updateState((int s) => 6)
        ..updateState((int s) => 6);

      expect(scope.states, <int>[6]);
      expect(scope.history, <int>[5, 6]);
    });

    test('listen suppresses onError after cancel and detaches on cancelOnError',
        () async {
      final StreamController<int> controller =
          StreamController<int>.broadcast();
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(0);
      final List<Object> errors = <Object>[];

      scope.listen<int>(
        controller.stream,
        onError: (Object e) => errors.add(e),
        cancelOnError: true,
      );

      controller.addError(StateError('first'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, hasLength(1));

      scope.cancel();
      controller.addError(StateError('after-cancel'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, hasLength(1));

      await controller.close();
    });

    test('attach invokes callback on cancel unless detached', () {
      final TestCommandScope<int, String> scope =
          TestCommandScope<int, String>(0);
      int calls = 0;
      int detachedCalls = 0;

      scope.attach(() => calls++);
      final void Function() detach = scope.attach(() => detachedCalls++);
      detach();

      scope.cancel();

      expect(calls, 1);
      expect(detachedCalls, 0);
    });
  });
}
