import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_commander/flutter_commander.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------------------------------------------------------------------------
// Test fixtures
// ---------------------------------------------------------------------------

sealed class _AuditIntent extends CommandIntent {
  const _AuditIntent();
}

final class _ThrottleIntent extends _AuditIntent {
  const _ThrottleIntent(this.key);
  final String key;
}

final class _ListenIntent extends _AuditIntent {
  const _ListenIntent(this.stream);
  final Stream<int> stream;
}

final class _DebouncedRestartIntent extends _AuditIntent {
  const _DebouncedRestartIntent(this.query, this.completer);
  final String query;
  final Completer<String> completer;
}

final class _SlowChildIntent extends _AuditIntent {
  const _SlowChildIntent(this.completer, {this.key});
  final Completer<void> completer;
  final String? key;
}

final class _SyncRestartIntent extends _AuditIntent {
  const _SyncRestartIntent(this.value);
  final int value;
}

final class _UpdatePairIntent extends _AuditIntent {
  const _UpdatePairIntent({this.a, this.b});
  final int? a;
  final int? b;
}

final class _EmitEffectIntent extends _AuditIntent {
  const _EmitEffectIntent(this.message);
  final String message;
}

class _PairState {
  const _PairState({this.a = 0, this.b = 0, this.log = const []});
  final int a;
  final int b;
  final List<String> log;

  _PairState copyWith({int? a, int? b, List<String>? log}) => _PairState(
        a: a ?? this.a,
        b: b ?? this.b,
        log: log ?? this.log,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _PairState &&
          a == other.a &&
          b == other.b &&
          log.length == other.log.length &&
          log.every((e) => other.log.contains(e));

  @override
  int get hashCode => Object.hash(a, b, Object.hashAll(log));
}

class _AuditCommander extends Commander<_AuditIntent, _PairState, String> {
  _AuditCommander() : super(const _PairState()) {
    on<_ThrottleIntent>(
      (scope, intent) {
        scope.updateState((s) => s.copyWith(a: s.a + 1));
      },
      throttle: const Duration(milliseconds: 500),
      concurrencyKey: (i) => i.key,
    );

    on<_ListenIntent>((scope, intent) {
      scope.listen<int>(
        intent.stream,
        onData: (v) => scope.updateState((s) => s.copyWith(a: v)),
      );
    });

    on<_DebouncedRestartIntent>(
      (scope, intent) async {
        final result = await scope.race(intent.completer.future);
        scope.updateState((s) => s.copyWith(log: [...s.log, result]));
      },
      policy: ExecutionPolicy.restart,
      debounce: const Duration(milliseconds: 200),
    );

    on<_SlowChildIntent>(
      (scope, intent) async {
        await scope.race(intent.completer.future);
      },
      concurrencyKey: (i) => i.key,
    );

    on<_SyncRestartIntent>(
      (scope, intent) {
        scope.updateState((s) => s.copyWith(a: intent.value));
      },
      policy: ExecutionPolicy.restart,
    );

    on<_UpdatePairIntent>((scope, intent) {
      scope.updateState(
        (s) => s.copyWith(a: intent.a ?? s.a, b: intent.b ?? s.b),
      );
    });

    on<_EmitEffectIntent>((scope, intent) {
      scope.emitSideEffect(intent.message);
    });
  }
}

class _AsyncStore implements SavedStateStore {
  final Map<String, Map<String, dynamic>> data = {};
  final List<String> ops = [];
  Completer<void>? writeBlocker;
  Completer<Map<String, dynamic>?>? readBlocker;
  int readCalls = 0;
  bool throwOnSyncRead = false;

  @override
  FutureOr<Map<String, dynamic>?> read(String key) {
    readCalls++;
    ops.add('read:$key');
    if (throwOnSyncRead) {
      throw StateError('sync read failure');
    }
    if (readBlocker != null) {
      return readBlocker!.future;
    }
    return data[key];
  }

  @override
  FutureOr<void> write(String key, Map<String, dynamic> value) async {
    if (writeBlocker != null) {
      await writeBlocker!.future;
    }
    ops.add('write:$key:$value');
    data[key] = Map<String, dynamic>.from(value);
  }

  @override
  FutureOr<void> delete(String key) {
    ops.add('delete:$key');
    data.remove(key);
  }
}

class _SavedAuditCommander extends Commander<_AuditIntent, _PairState, String>
    with SavedStateMixin<_AuditIntent, _PairState, String> {
  _SavedAuditCommander(this._store) : super(const _PairState()) {
    on<_UpdatePairIntent>((scope, intent) {
      scope.updateState(
        (s) => s.copyWith(a: intent.a ?? s.a, b: intent.b ?? s.b),
      );
    });
  }

  final _AsyncStore _store;
  int errorCount = 0;

  @override
  SavedStateStore get savedStateStore => _store;

  @override
  String get savedStateKey => 'saved_audit';

  @override
  Map<String, dynamic> stateToJson(_PairState state) =>
      <String, dynamic>{'a': state.a, 'b': state.b};

  @override
  _PairState stateFromJson(Map<String, dynamic> json) =>
      _PairState(a: json['a'] as int? ?? 0, b: json['b'] as int? ?? 0);

  @override
  void onSavedStateError(Object error, StackTrace stackTrace) {
    errorCount++;
  }
}

class _FilteredUndoCommander extends Commander<_AuditIntent, _PairState, String>
    with UndoRedoMixin<_AuditIntent, _PairState, String> {
  _FilteredUndoCommander() : super(const _PairState()) {
    on<_UpdatePairIntent>((scope, intent) {
      scope.updateState(
        (s) => s.copyWith(a: intent.a ?? s.a, b: intent.b ?? s.b),
      );
    });
  }

  @override
  bool shouldRecordState(_PairState oldState, _PairState newState) {
    // Only record increments of `a`; decrements/transient edits are skipped.
    return newState.a > oldState.a;
  }
}

void main() {
  group('v2.2.0 Hardening — Core & Concurrency', () {
    testWidgets('throttle advances deterministically under FakeAsync clock',
        (tester) async {
      final commander = _AuditCommander();
      addTearDown(commander.dispose);

      unawaited(commander.dispatch(const _ThrottleIntent('k1')));
      unawaited(commander.dispatch(const _ThrottleIntent('k1')));
      await tester.pump();
      expect(commander.state.a, 1);

      // Advance past the 500ms throttle window in virtual time (no real sleep).
      await tester.pump(const Duration(milliseconds: 501));
      unawaited(commander.dispatch(const _ThrottleIntent('k1')));
      await tester.pump();
      expect(commander.state.a, 2);

      // Dispose before testWidgets checks pending timers.
      commander.dispose();
    });

    test('scope.listen releases token cleanly when stream completes onDone',
        () async {
      final commander = _AuditCommander();
      addTearDown(commander.dispose);

      final c1 = StreamController<int>();
      final c2 = StreamController<int>();

      await commander.dispatch(_ListenIntent(c1.stream));
      await commander.dispatch(_ListenIntent(c2.stream));

      c1.add(10);
      await c1.close();
      await Future<void>.delayed(Duration.zero);
      expect(commander.state.a, 10);

      c2.add(20);
      await c2.close();
      await Future<void>.delayed(Duration.zero);
      expect(commander.state.a, 20);
    });

    test('CancellationToken.combine detaches prior listeners on early exit',
        () {
      final active = CancellationToken();
      final alreadyCancelled = CancellationToken()..cancel('done');

      expect(active.hasListeners, isFalse);
      final combined = CancellationToken.combine([active, alreadyCancelled]);
      expect(combined.isCancelled, isTrue);
      expect(combined.cancellationReason, 'done');
      expect(active.hasListeners, isFalse);
    });

    testWidgets(
        'debounce + ExecutionPolicy.restart eagerly cancels in-flight work',
        (tester) async {
      final commander = _AuditCommander();
      addTearDown(commander.dispose);

      final firstCompleter = Completer<String>();
      final secondCompleter = Completer<String>();

      unawaited(
        commander.dispatch(_DebouncedRestartIntent('flu', firstCompleter)),
      );
      // Let first debounce fire so first request is now in flight.
      await tester.pump(const Duration(milliseconds: 210));
      expect(commander.isRunning<_DebouncedRestartIntent>(), isTrue);

      // User types again while first request is still in flight.
      unawaited(
        commander.dispatch(_DebouncedRestartIntent('flut', secondCompleter)),
      );
      await tester.pump();

      // First request must already be cancelled during the new debounce window.
      firstCompleter.complete('stale-flu');
      await tester.pump();
      expect(commander.state.log, isEmpty);

      // Now second debounce expires and completes cleanly.
      await tester.pump(const Duration(milliseconds: 210));
      secondCompleter.complete('fresh-flut');
      await tester.pump();
      expect(commander.state.log, ['fresh-flut']);
    });

    test('isRunning<T>() matches polymorphic sealed base intent types',
        () async {
      final commander = _AuditCommander();
      addTearDown(commander.dispose);

      final completer = Completer<void>();
      final future =
          commander.dispatch(_SlowChildIntent(completer, key: 'job-1'));

      expect(commander.isRunning<_SlowChildIntent>(), isTrue);
      expect(commander.isRunning<_AuditIntent>(), isTrue);
      expect(commander.isRunning<_AuditIntent>('job-1'), isTrue);
      expect(commander.isRunning<_AuditIntent>('other'), isFalse);

      completer.complete();
      await future;

      expect(commander.isRunning<_AuditIntent>(), isFalse);
    });

    test('synchronous ExecutionPolicy.restart completes without stale locks',
        () async {
      final commander = _AuditCommander();
      addTearDown(commander.dispose);

      await commander.dispatch(const _SyncRestartIntent(42));
      expect(commander.state.a, 42);
      expect(commander.activeExecutionCount, 0);
    });

    test('RetryPolicy.delayForAttempt caps at maxDelay without overflow', () {
      const policy = RetryPolicy(
        maxAttempts: 200,
        initialDelay: Duration(milliseconds: 500),
        backoffMultiplier: 2.0,
        maxDelay: Duration(seconds: 30),
      );

      expect(policy.delayForAttempt(1), const Duration(milliseconds: 500));
      expect(policy.delayForAttempt(100), const Duration(seconds: 30));
      expect(policy.delayForAttempt(200), const Duration(seconds: 30));

      const uncapped = RetryPolicy(
        maxAttempts: 200,
        initialDelay: Duration(milliseconds: 500),
        backoffMultiplier: 2.0,
      );
      expect(() => uncapped.delayForAttempt(100), returnsNormally);
    });
  });

  group('v2.2.0 Hardening — Persistence & Undo/Redo', () {
    test('SavedStateHandle.clear() serializes after queued async writes',
        () async {
      final store = _AsyncStore();
      final blocker = Completer<void>();
      store.writeBlocker = blocker;

      final handle = SavedStateHandle(key: 'draft', store: store);
      handle.set('promo', 'SAVE20');
      handle.clear();

      // Release the blocked write — delete MUST execute AFTER write finishes.
      blocker.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(store.data.containsKey('draft'), isFalse);
      expect(store.ops.last, 'delete:draft');
    });

    test('SavedStateMixin flushes dirty mutations on dispose before async read',
        () async {
      final store = _AsyncStore();
      store.readBlocker = Completer<Map<String, dynamic>?>();

      final commander = _SavedAuditCommander(store);
      await commander.dispatch(const _UpdatePairIntent(a: 99));
      commander.dispose();

      // Allow queued write to settle.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(store.data['saved_audit'], <String, dynamic>{'a': 99, 'b': 0});
    });

    test('SavedStateMixin does not double-read failing sync store in onInit',
        () async {
      final store = _AsyncStore()..throwOnSyncRead = true;
      final commander = _SavedAuditCommander(store);
      addTearDown(commander.dispose);

      await commander.savedStateReady;
      expect(store.readCalls, 1);
      expect(commander.errorCount, 1);
    });

    test('UndoRedoMixin notifies listeners even when targetState == state',
        () async {
      final commander = _FilteredUndoCommander();
      addTearDown(commander.dispose);

      // Step 1: a: 0 -> 1 (recorded; undoStack = [Pair(0, 0)])
      await commander.dispatch(const _UpdatePairIntent(a: 1));
      expect(commander.canUndo, isTrue);

      // Step 2: a: 1 -> 0 (not recorded by shouldRecordState; state is now Pair(0, 0))
      await commander.dispatch(const _UpdatePairIntent(a: 0));
      expect(commander.state, const _PairState(a: 0, b: 0));
      expect(commander.canUndo, isTrue);

      var notifyCount = 0;
      commander.addListener(() => notifyCount++);

      // targetState == Pair(0, 0) == current state, yet canUndo/canRedo changed!
      commander.undo();
      expect(notifyCount, 1);
      expect(commander.canUndo, isFalse);
      expect(commander.canRedo, isTrue);
    });
  });

  group('v2.2.0 Hardening — Widgets', () {
    testWidgets(
        'CommanderBuilder preserves displayed value when buildWhen returns false',
        (tester) async {
      final commander = _AuditCommander();
      addTearDown(commander.dispose);

      final parentTrigger = ValueNotifier<int>(0);
      addTearDown(parentTrigger.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: CommanderScope<_AuditCommander>.value(
            value: commander,
            child: ValueListenableBuilder<int>(
              valueListenable: parentTrigger,
              builder: (_, tick, __) {
                return CommanderBuilder<_AuditCommander, _PairState, int>(
                  select: (s) => s.a,
                  buildWhen: (prev, curr) => curr.isEven,
                  builder: (_, val) => Text('val:$val:tick:$tick'),
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('val:0:tick:0'), findsOneWidget);

      // Dispatch odd value 1 -> suppressed by buildWhen
      await commander.dispatch(const _UpdatePairIntent(a: 1));
      await tester.pump();
      expect(find.text('val:0:tick:0'), findsOneWidget);

      // Parent rebuild MUST NOT leak the suppressed value 1
      parentTrigger.value = 1;
      await tester.pump();
      expect(find.text('val:0:tick:1'), findsOneWidget);

      // Dispatch even value 2 -> allowed by buildWhen
      await commander.dispatch(const _UpdatePairIntent(a: 2));
      await tester.pump();
      expect(find.text('val:2:tick:1'), findsOneWidget);
    });

    testWidgets(
        'CommanderScope(lazy: true) does not spuriously rebuild unaffected selectors on first mutation',
        (tester) async {
      var aBuilds = 0;
      var bBuilds = 0;
      late _AuditCommander captured;

      await tester.pumpWidget(
        MaterialApp(
          home: CommanderScope<_AuditCommander>(
            lazy: true,
            create: (_) {
              captured = _AuditCommander();
              return captured;
            },
            child: Column(
              children: [
                Builder(
                  builder: (context) {
                    aBuilds++;
                    final a = context.select((_AuditCommander c) => c.state.a);
                    return Text('a:$a');
                  },
                ),
                Builder(
                  builder: (context) {
                    bBuilds++;
                    final b = context.select((_AuditCommander c) => c.state.b);
                    return Text('b:$b');
                  },
                ),
              ],
            ),
          ),
        ),
      );

      expect(aBuilds, 1);
      expect(bBuilds, 1);

      // Mutate ONLY `b` on the very first state update after lazy creation.
      await captured.dispatch(const _UpdatePairIntent(b: 7));
      await tester.pump();

      expect(find.text('b:7'), findsOneWidget);
      expect(bBuilds, 2);
      expect(aBuilds, 1); // Unaffected selector MUST NOT rebuild!
    });

    testWidgets(
        'CommanderListener refreshes cached route when listenOnlyWhenActive flips false -> true',
        (tester) async {
      final commander = _AuditCommander();
      addTearDown(commander.dispose);

      final received = <String>[];
      final onlyActive = ValueNotifier<bool>(false);
      addTearDown(onlyActive.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: onlyActive,
            builder: (_, activeOnly, __) {
              return CommanderListener<_AuditCommander, String>(
                commander: commander,
                listenOnlyWhenActive: activeOnly,
                onEffect: (_, effect) => received.add(effect),
                child: const Text('home'),
              );
            },
          ),
        ),
      );

      // Flip listenOnlyWhenActive from false -> true dynamically.
      onlyActive.value = true;
      await tester.pump();

      // Push a covering route so home route is now inactive.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => const Text('overlay')),
        ),
      );
      await tester.pumpAndSettle();

      // Effect emitted while covered MUST be ignored now that listenOnlyWhenActive is true.
      await commander.dispatch(const _EmitEffectIntent('hidden'));
      await tester.pump();
      expect(received, isEmpty);
    });
  });
}
