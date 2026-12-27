import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_commander/flutter_commander.dart';
import 'package:flutter_commander/src/commander/command_registry.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------------------------------------------------------------------------
// Shared test domain models
// ---------------------------------------------------------------------------

class CounterState {
  final int count;
  final String label;
  final bool isLoading;

  const CounterState({
    this.count = 0,
    this.label = 'init',
    this.isLoading = false,
  });

  CounterState copyWith({int? count, String? label, bool? isLoading}) =>
      CounterState(
        count: count ?? this.count,
        label: label ?? this.label,
        isLoading: isLoading ?? this.isLoading,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CounterState &&
          count == other.count &&
          label == other.label &&
          isLoading == other.isLoading;

  @override
  int get hashCode => Object.hash(count, label, isLoading);

  @override
  String toString() =>
      'CounterState(count: $count, label: $label, isLoading: $isLoading)';
}

sealed class TestIntent extends CommandIntent {
  const TestIntent();
}

class IncrementIntent extends TestIntent {
  final int amount;
  const IncrementIntent([this.amount = 1]);
}

class SetLabelIntent extends TestIntent {
  final String label;
  const SetLabelIntent(this.label);
}

class SetLoadingIntent extends TestIntent {
  final bool isLoading;
  const SetLoadingIntent(this.isLoading);
}

class ListenStreamIntent extends TestIntent {
  const ListenStreamIntent();
}

class SlowTaskIntent extends TestIntent {
  final Completer<void> completer;
  final String? key;
  const SlowTaskIntent(this.completer, {this.key});
}

class EmitEffectIntent extends TestIntent {
  final String message;
  const EmitEffectIntent(this.message);
}

class ChainedStartIntent extends TestIntent {
  final int amount;
  const ChainedStartIntent(this.amount);
}

class RetryIntent extends TestIntent {
  final int failTimes;
  const RetryIntent(this.failTimes);
}

class PostCancelErrorIntent extends TestIntent {
  final Completer<void> triggerError;
  const PostCancelErrorIntent(this.triggerError);
}

class ThrottledIntent extends TestIntent {
  final int value;
  const ThrottledIntent(this.value);
}

sealed class TestEffect {
  const TestEffect();
}

class ToastEffect extends TestEffect {
  final String message;
  const ToastEffect(this.message);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ToastEffect && message == other.message;

  @override
  int get hashCode => message.hashCode;
}

// ---------------------------------------------------------------------------
// Helper Commanders
// ---------------------------------------------------------------------------

class V2CounterCommander extends Commander<TestIntent, CounterState, TestEffect>
    with UndoRedoMixin<TestIntent, CounterState, TestEffect> {
  final StreamController<int>? streamController;
  final List<Object> caughtErrors = [];
  int retryAttempts = 0;

  V2CounterCommander({
    CounterState initialState = const CounterState(),
    this.streamController,
    super.middlewares,
    super.interceptors,
  }) : super(initialState) {
    on<IncrementIntent>((scope, intent) {
      scope.updateState((s) => s.copyWith(count: s.count + intent.amount));
    });
    on<SetLabelIntent>((scope, intent) {
      scope.updateState((s) => s.copyWith(label: intent.label));
    });
    on<SetLoadingIntent>((scope, intent) {
      scope.updateState((s) => s.copyWith(isLoading: intent.isLoading));
    });
    on<EmitEffectIntent>((scope, intent) {
      scope.emitSideEffect(ToastEffect(intent.message));
    });
    on<ChainedStartIntent>((scope, intent) async {
      scope.updateState((s) => s.copyWith(label: 'chaining'));
      await scope.dispatch(IncrementIntent(intent.amount));
    });
    on<ListenStreamIntent>(
      (scope, intent) {
        final ctrl = streamController!;
        scope.listen<int>(
          ctrl.stream,
          onData: (value) {
            scope.updateState((s) => s.copyWith(count: s.count + value));
          },
        );
      },
      policy: ExecutionPolicy.restart,
    );
    on<SlowTaskIntent>(
      (scope, intent) async {
        await scope.race(intent.completer.future);
      },
      policy: ExecutionPolicy.concurrent,
      concurrencyKey: (intent) => intent.key,
    );
    on<RetryIntent>(
      (scope, intent) async {
        retryAttempts++;
        if (retryAttempts <= intent.failTimes) {
          throw StateError('transient #$retryAttempts');
        }
        scope.updateState((s) => s.copyWith(count: retryAttempts));
      },
      policy: ExecutionPolicy.restart,
      retry: const RetryPolicy(
        maxAttempts: 4,
        initialDelay: Duration(milliseconds: 10),
        backoffMultiplier: 1.5,
      ),
    );
    on<PostCancelErrorIntent>(
      (scope, intent) async {
        await intent.triggerError.future;
        throw StateError('late failure after cancellation');
      },
      policy: ExecutionPolicy.restart,
    );
    on<ThrottledIntent>(
      (scope, intent) {
        scope.updateState((s) => s.copyWith(count: intent.value));
      },
      throttle: const Duration(milliseconds: 120),
    );
  }

  @override
  bool shouldRecordState(CounterState oldState, CounterState newState) =>
      oldState.count != newState.count;

  @override
  void onError(Object error, StackTrace stackTrace, CommandIntent intent) {
    caughtErrors.add(error);
    super.onError(error, stackTrace, intent);
  }
}

class LateFinalOnInitCommander
    extends Commander<TestIntent, CounterState, TestEffect> {
  late final int initialIncrement;
  bool initRan = false;

  LateFinalOnInitCommander(int inc) : super(const CounterState()) {
    on<IncrementIntent>((scope, intent) {
      scope.updateState((s) => s.copyWith(count: s.count + intent.amount));
    });
    initialIncrement = inc;
  }

  @override
  void onInit() {
    super.onInit();
    initRan = true;
    unawaited(dispatch(IncrementIntent(initialIncrement)));
  }
}

class SimpleCounterCommander extends SimpleCommander<TestIntent, CounterState> {
  SimpleCounterCommander() : super(const CounterState()) {
    on<IncrementIntent>((scope, intent) {
      scope.updateState((s) => s.copyWith(count: s.count + intent.amount));
    });
    on<SetLabelIntent>((scope, intent) {
      scope.updateState((s) => s.copyWith(label: intent.label));
    });
  }
}

class SimpleCounterScreen extends SimpleCommanderView<SimpleCounterCommander,
    TestIntent, CounterState> {
  const SimpleCounterScreen({super.key});

  @override
  Widget build(BuildContext context, CounterState state) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          Text('Simple: ${state.count}'),
          ElevatedButton(
            onPressed: () => dispatch(context, const IncrementIntent(3)),
            child: const Text('Add 3'),
          ),
        ],
      ),
    );
  }
}

class InitialIntentAndRebuildView extends CommanderView<V2CounterCommander,
    TestIntent, CounterState, TestEffect> {
  final VoidCallback onBuild;
  const InitialIntentAndRebuildView({
    super.key,
    required this.onBuild,
  });

  @override
  TestIntent? get initialIntent => const IncrementIntent(5);

  @override
  bool shouldRebuild(CounterState previous, CounterState current) =>
      previous.count != current.count;

  @override
  Widget build(BuildContext context, CounterState state) {
    onBuild();
    return Text('${state.count}:${state.label}');
  }
}

class MixinTestPage extends StatefulWidget {
  const MixinTestPage({super.key});

  @override
  State<MixinTestPage> createState() => _MixinTestPageState();
}

class _MixinTestPageState extends State<MixinTestPage>
    with
        CommanderViewMixin<MixinTestPage, V2CounterCommander, TestIntent,
            CounterState, TestEffect> {
  final TextEditingController _controller = TextEditingController();
  final List<String> effects = [];

  @override
  TestIntent? get initialIntent => const SetLabelIntent('mixin_ready');

  @override
  void onEffect(BuildContext context, TestEffect effect) {
    if (effect is ToastEffect) {
      effects.add(effect.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Text('Label: ${state.label}'),
          Text('Count: ${state.count}'),
          TextField(
            controller: _controller,
            onSubmitted: (text) => dispatch(SetLabelIntent(text)),
          ),
          ElevatedButton(
            key: const Key('mixin_submit'),
            onPressed: () => dispatch(SetLabelIntent(_controller.text)),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

class CountingSyncStore implements SavedStateStore {
  final Map<String, Map<String, dynamic>> _data = {};
  int readCount = 0;

  @override
  Map<String, dynamic>? read(String key) {
    readCount++;
    final value = _data[key];
    return value == null ? null : Map<String, dynamic>.from(value);
  }

  @override
  void write(String key, Map<String, dynamic> data) {
    _data[key] = Map<String, dynamic>.from(data);
  }

  @override
  void delete(String key) {
    _data.remove(key);
  }
}

class OutOfOrderAsyncStore implements SavedStateStore {
  final Map<String, Map<String, dynamic>> _data = {};
  final List<int> writeOrder = [];
  int _callCount = 0;
  final Completer<void> firstWriteGate = Completer<void>();

  @override
  Future<Map<String, dynamic>?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, Map<String, dynamic> data) async {
    _callCount++;
    final callIndex = _callCount;
    if (callIndex == 1) {
      await firstWriteGate.future;
    }
    writeOrder.add(data['count'] as int);
    _data[key] = Map<String, dynamic>.from(data);
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }
}

class SavedStateQueueCommander
    extends Commander<TestIntent, CounterState, TestEffect>
    with SavedStateMixin<TestIntent, CounterState, TestEffect> {
  final SavedStateStore _store;

  SavedStateQueueCommander(this._store, {bool callSyncRestore = false})
      : super(const CounterState()) {
    on<IncrementIntent>((scope, intent) {
      scope.updateState((s) => s.copyWith(count: s.count + intent.amount));
    });
    if (callSyncRestore) {
      restoreStateSync();
    }
  }

  @override
  String get savedStateKey => 'v2_queue_key';

  @override
  SavedStateStore get savedStateStore => _store;

  @override
  Map<String, dynamic> stateToJson(CounterState state) =>
      {'count': state.count, 'label': state.label};

  @override
  CounterState stateFromJson(Map<String, dynamic> json) => CounterState(
        count: json['count'] as int? ?? 0,
        label: json['label'] as String? ?? 'init',
      );
}

class RecordingMiddleware extends CommandMiddleware {
  final String name;
  final List<String> log;
  final bool abort;

  const RecordingMiddleware(this.name, this.log, {this.abort = false});

  @override
  FutureOr<void> intercept(
    CommandExecutionContext<dynamic, dynamic> context,
    FutureOr<void> Function() next,
  ) async {
    log.add('before:$name:${context.intent.runtimeType}');
    if (abort) {
      context.metadata['abortedBy'] = name;
      log.add('abort:$name');
      return;
    }
    context.metadata[name] = true;
    await next();
    log.add('after:$name:${context.intent.runtimeType}');
  }
}

class RecordingObserver extends CommanderObserver {
  final List<String> dropped = [];
  final List<Object> errors = [];
  final List<CommandExecutionStatus> statuses = [];

  @override
  void onIntentDropped(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
  ) {
    dropped.add('${intent.runtimeType}');
  }

  @override
  void onError(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic>? command,
    CommandIntent? intent,
    Object error,
    StackTrace stackTrace,
  ) {
    errors.add(error);
  }

  @override
  void onExecutionFinished(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
    Duration duration,
    CommandExecutionStatus status,
  ) {
    statuses.add(status);
  }
}

class ListenerCommander
    extends Commander<TestIntent, CounterState, TestEffect> {
  final V2CounterCommander source;
  final List<String> observedStates = [];
  final List<TestEffect> observedEffects = [];

  ListenerCommander(this.source) : super(const CounterState()) {
    listenTo(source, (prev, curr) {
      observedStates.add('${prev.count}->${curr.count}');
    });
    listenEffects(source, observedEffects.add);
  }
}

class UnregisteredTestIntent extends TestIntent {
  const UnregisteredTestIntent();
}

// Hierarchy for subtype specificity check
abstract class BaseHierarchyIntent extends CommandIntent {
  const BaseHierarchyIntent();
}

class MidHierarchyIntent extends BaseHierarchyIntent {
  const MidHierarchyIntent();
}

class LeafHierarchyIntent extends MidHierarchyIntent {
  const LeafHierarchyIntent();
}

class HierarchyCommand<I extends BaseHierarchyIntent>
    extends Command<I, int, void> {
  final String tag;
  HierarchyCommand(this.tag);

  @override
  void execute(CommandScope<int, void> scope, I intent) {}

  @override
  String toString() => 'HierarchyCommand($tag)';
}

class LimitedUndoCommander
    extends Commander<TestIntent, CounterState, TestEffect>
    with UndoRedoMixin<TestIntent, CounterState, TestEffect> {
  LimitedUndoCommander() : super(const CounterState()) {
    on<IncrementIntent>((scope, intent) {
      scope.updateState((s) => s.copyWith(count: s.count + intent.amount));
    });
  }

  @override
  int? get historyLimit => 3;
}

class OtherCommander extends SimpleCommander<TestIntent, CounterState> {
  final SimpleCounterCommander dependency;
  OtherCommander(this.dependency) : super(const CounterState()) {
    on<SetLabelIntent>((scope, intent) {
      scope.updateState((s) => s.copyWith(label: intent.label));
    });
  }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('v2.0.0 Improvements & Bug Fixes', () {
    test('scope.listen retains token and cancels on restart and dispose',
        () async {
      final controller = StreamController<int>.broadcast();
      final commander = V2CounterCommander(streamController: controller);

      await commander.dispatch(const ListenStreamIntent());
      controller.add(1);
      await Future<void>.delayed(Duration.zero);
      expect(commander.state.count, 1);

      // Restart: previous subscription MUST be cancelled so event adds only once
      await commander.dispatch(const ListenStreamIntent());
      controller.add(10);
      await Future<void>.delayed(Duration.zero);
      expect(commander.state.count, 11);

      // Dispose: active subscription MUST be cancelled
      commander.dispose();
      controller.add(100);
      await Future<void>.delayed(Duration.zero);
      expect(commander.state.count, 11);

      await controller.close();
    });

    test('onInit runs post-construction and can read late final and dispatch',
        () async {
      final commander = LateFinalOnInitCommander(7);
      expect(commander.initRan, isFalse);

      await Future<void>.delayed(Duration.zero);
      expect(commander.initRan, isTrue);
      expect(commander.state.count, 7);

      commander.dispose();
    });

    testWidgets(
        'CommanderScope.value notifies dependents when swapped to equal-state commander',
        (tester) async {
      final commanderA = V2CounterCommander();
      final commanderB = V2CounterCommander();

      Widget buildTree(V2CounterCommander c) => MaterialApp(
            home: CommanderScope<V2CounterCommander>.value(
              value: c,
              child: Builder(
                builder: (context) => Text(
                    'Count: ${context.watch<V2CounterCommander>().state.count}'),
              ),
            ),
          );

      await tester.pumpWidget(buildTree(commanderA));
      expect(find.text('Count: 0'), findsOneWidget);

      await tester.pumpWidget(buildTree(commanderB));
      expect(find.text('Count: 0'), findsOneWidget);

      // Mutating old commander A must NOT update UI
      await commanderA.dispatch(const IncrementIntent(1));
      await tester.pump();
      expect(find.text('Count: 0'), findsOneWidget);

      // Mutating new commander B MUST update UI
      await commanderB.dispatch(const IncrementIntent(9));
      await tester.pump();
      expect(find.text('Count: 9'), findsOneWidget);

      commanderA.dispose();
      commanderB.dispose();
    });

    testWidgets(
        'CommanderScope(lazy: true) defers creation and disposes only if created',
        (tester) async {
      var createCalls = 0;
      late V2CounterCommander created;

      // Case 1: never accessed -> never created
      await tester.pumpWidget(
        MaterialApp(
          home: CommanderScope<V2CounterCommander>(
            lazy: true,
            create: (_) {
              createCalls++;
              created = V2CounterCommander();
              return created;
            },
            child: const Text('Static'),
          ),
        ),
      );
      expect(createCalls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(createCalls, 0);

      // Case 2: accessed -> created lazily and auto-disposed on unmount
      await tester.pumpWidget(
        MaterialApp(
          home: CommanderScope<V2CounterCommander>(
            lazy: true,
            create: (_) {
              createCalls++;
              created = V2CounterCommander();
              return created;
            },
            child: Builder(
              builder: (context) => Text(
                'Lazy: ${context.commander<V2CounterCommander>().state.count}',
              ),
            ),
          ),
        ),
      );
      expect(createCalls, 1);
      expect(created.isDisposed, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(created.isDisposed, isTrue);
    });

    testWidgets(
        'conditional context.select stops executing removed selector after branch flips',
        (tester) async {
      final commander = V2CounterCommander();
      var showLabel = true;
      var labelSelectorRuns = 0;
      late StateSetter setOuterState;

      await tester.pumpWidget(
        MaterialApp(
          home: CommanderScope<V2CounterCommander>.value(
            value: commander,
            child: StatefulBuilder(
              builder: (context, setState) {
                setOuterState = setState;
                final count =
                    context.select((V2CounterCommander c) => c.state.count);
                final label = showLabel
                    ? context.select((V2CounterCommander c) {
                        labelSelectorRuns++;
                        return c.state.label;
                      })
                    : 'hidden';
                return Text('$count:$label');
              },
            ),
          ),
        ),
      );

      expect(find.text('0:init'), findsOneWidget);
      expect(labelSelectorRuns, 1);

      // Hide label branch and wait for slot counter microtask reset
      setOuterState(() => showLabel = false);
      await tester.pump();
      expect(find.text('0:hidden'), findsOneWidget);
      final runsAfterHide = labelSelectorRuns;

      // Mutating label must NOT trigger the removed selector
      await commander.dispatch(const SetLabelIntent('changed'));
      await tester.pump();
      expect(labelSelectorRuns, runsAfterHide);

      // Mutating count rebuilds normally without re-running label selector
      await commander.dispatch(const IncrementIntent(1));
      await tester.pump();
      expect(find.text('1:hidden'), findsOneWidget);
      expect(labelSelectorRuns, runsAfterHide);

      commander.dispose();
    });

    testWidgets(
        'CommanderScope skips setState when only direct-listener widgets are mounted',
        (tester) async {
      final commander = V2CounterCommander();
      final rebuiltTypes = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: CommanderScope<V2CounterCommander>.value(
            value: commander,
            child: Column(
              children: [
                CommanderBuilder<V2CounterCommander, CounterState, int>(
                  select: (s) => s.count,
                  builder: (context, count) => Text('Builder: $count'),
                ),
                CommanderListener<V2CounterCommander, TestEffect>(
                  onEffect: (_, __) {},
                  child: const Text('Listener'),
                ),
              ],
            ),
          ),
        ),
      );

      final prevCallback = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        rebuiltTypes.add(element.widget.runtimeType.toString());
      };
      try {
        await commander.dispatch(const IncrementIntent(2));
        await tester.pump();
      } finally {
        debugOnRebuildDirtyWidget = prevCallback;
      }

      expect(find.text('Builder: 2'), findsOneWidget);
      expect(
        rebuiltTypes.any((t) => t.startsWith('CommanderScope')),
        isFalse,
      );

      commander.dispose();
    });

    testWidgets(
        'MultiCommanderScope and CommanderProvider provide multiple commanders cleanly',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MultiCommanderScope(
            scopes: [
              CommanderProvider<SimpleCounterCommander>(
                create: (_) => SimpleCounterCommander(),
              ),
              CommanderProvider<OtherCommander>(
                create: (context) => OtherCommander(
                  context.commander<SimpleCounterCommander>(),
                ),
              ),
            ],
            child: Builder(
              builder: (context) {
                final primary = context.watch<SimpleCounterCommander>();
                final secondary = context.watch<OtherCommander>();
                return Column(
                  children: [
                    Text('Primary: ${primary.state.count}'),
                    Text('Secondary: ${secondary.state.label}'),
                    ElevatedButton(
                      onPressed: () =>
                          context.dispatch<OtherCommander, TestIntent>(
                              const SetLabelIntent('wired')),
                      child: const Text('Wire'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('Primary: 0'), findsOneWidget);
      expect(find.text('Secondary: init'), findsOneWidget);

      await tester.tap(find.text('Wire'));
      await tester.pump();
      expect(find.text('Secondary: wired'), findsOneWidget);
    });

    testWidgets(
        'CommanderView initialIntent dispatches once and shouldRebuild is respected on parent rebuilds',
        (tester) async {
      final commander = V2CounterCommander();
      var buildCount = 0;
      late StateSetter setParentState;

      await tester.pumpWidget(
        MaterialApp(
          home: CommanderScope<V2CounterCommander>.value(
            value: commander,
            child: StatefulBuilder(
              builder: (context, setState) {
                setParentState = setState;
                return InitialIntentAndRebuildView(
                  onBuild: () => buildCount++,
                );
              },
            ),
          ),
        ),
      );
      await tester.pump(); // flush microtask initialIntent

      expect(find.text('5:init'), findsOneWidget);
      final buildsAfterInit = buildCount;

      // Updating unrelated field (label) must NOT rebuild CommanderView
      await commander.dispatch(const SetLabelIntent('ignored_by_view'));
      await tester.pump();
      expect(buildCount, buildsAfterInit);

      // Force parent widget rebuild: CommanderView still displays _displayedState
      // ('5:init', NOT '5:ignored_by_view') and initialIntent does NOT re-fire.
      setParentState(() {});
      await tester.pump();
      expect(find.text('5:init'), findsOneWidget);
      expect(commander.state.count, 5);
      expect(commander.state.label, 'ignored_by_view');

      // Updating count rebuilds view with latest state
      await commander.dispatch(const IncrementIntent(1));
      await tester.pump();
      expect(find.text('6:ignored_by_view'), findsOneWidget);
      expect(commander.state.count, 6);

      commander.dispose();
    });

    testWidgets(
        'CommanderViewMixin works on StatefulWidget with TextEditingController',
        (tester) async {
      final commander = V2CounterCommander();

      await tester.pumpWidget(
        MaterialApp(
          home: CommanderScope<V2CounterCommander>.value(
            value: commander,
            child: const MixinTestPage(),
          ),
        ),
      );
      await tester.pump(); // flush initialIntent

      expect(find.text('Label: mixin_ready'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'flutter_v2');
      await tester.tap(find.byKey(const Key('mixin_submit')));
      await tester.pump();

      expect(find.text('Label: flutter_v2'), findsOneWidget);

      await commander.dispatch(const EmitEffectIntent('saved'));
      await tester.pump();
      final state = tester.state(find.byType(MixinTestPage)) as dynamic;
      expect(state.effects, equals(['saved']));

      commander.dispose();
    });

    testWidgets(
        'SimpleCommander and SimpleCommanderView work without side-effect boilerplate',
        (tester) async {
      final commander = SimpleCounterCommander();

      await tester.pumpWidget(
        CommanderScope<SimpleCounterCommander>.value(
          value: commander,
          child: const SimpleCounterScreen(),
        ),
      );

      expect(find.text('Simple: 0'), findsOneWidget);
      await tester.tap(find.text('Add 3'));
      await tester.pump();
      expect(find.text('Simple: 3'), findsOneWidget);

      commander.dispose();
    });

    testWidgets('context.watch, context.undo, and context.redo work together',
        (tester) async {
      final commander = V2CounterCommander();

      await tester.pumpWidget(
        MaterialApp(
          home: CommanderScope<V2CounterCommander>.value(
            value: commander,
            child: Builder(
              builder: (context) {
                final c = context.watch<V2CounterCommander>();
                return Column(
                  children: [
                    Text('Value: ${c.state.count}'),
                    ElevatedButton(
                      key: const Key('btn_inc'),
                      onPressed: () =>
                          context.dispatch<V2CounterCommander, TestIntent>(
                        const IncrementIntent(4),
                      ),
                      child: const Text('Inc'),
                    ),
                    ElevatedButton(
                      key: const Key('btn_undo'),
                      onPressed: () => context.undo<V2CounterCommander>(),
                      child: const Text('Undo'),
                    ),
                    ElevatedButton(
                      key: const Key('btn_redo'),
                      onPressed: () => context.redo<V2CounterCommander>(),
                      child: const Text('Redo'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('btn_inc')));
      await tester.pump();
      expect(find.text('Value: 4'), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_undo')));
      await tester.pump();
      expect(find.text('Value: 0'), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_redo')));
      await tester.pump();
      expect(find.text('Value: 4'), findsOneWidget);

      commander.dispose();
    });

    test(
        'SavedStateMixin serializes async writes so slow write #1 cannot overwrite fast write #2',
        () async {
      final store = OutOfOrderAsyncStore();
      final commander = SavedStateQueueCommander(store);
      await commander.savedStateReady;

      await commander.dispatch(const IncrementIntent(1)); // slow write #1
      await commander.dispatch(const IncrementIntent(1)); // fast write #2

      // Wait briefly to confirm write #2 has NOT overtaken write #1
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(store.writeOrder, isEmpty);

      // Release slow write #1 and wait for queue drain
      store.firstWriteGate.complete();
      await commander.persistState();
      expect(store.writeOrder, equals([1, 2, 2]));
      expect((await store.read('v2_queue_key'))?['count'], 2);

      commander.dispose();
    });

    test(
        'SavedStateMixin restoreStateSync returning null skips redundant second read in onInit',
        () async {
      final store = CountingSyncStore();
      final commander = SavedStateQueueCommander(store, callSyncRestore: true);

      expect(store.readCount, 1);
      expect(commander.isRestored, isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(store.readCount, 1);

      commander.dispose();
    });

    test(
        'UndoRedoMixin uses FIFO eviction and does not push transient skipped state onto redo stack',
        () async {
      // 1. FIFO eviction with historyLimit = 3
      final limited = LimitedUndoCommander();
      for (var i = 0; i < 5; i++) {
        await limited.dispatch(const IncrementIntent(1));
      }
      expect(limited.undoHistoryCount, 3);
      expect(
        limited.undoStack.map((s) => s.count).toList(),
        equals([2, 3, 4]),
      );
      limited.dispose();

      // 2. Transient state skipped by shouldRecordState is NOT pushed to redoStack
      final commander = V2CounterCommander();
      await commander.dispatch(const IncrementIntent(1)); // 0 -> 1 (recorded)
      await commander.dispatch(const SetLoadingIntent(true)); // transient
      expect(commander.state, const CounterState(count: 1, isLoading: true));

      commander.undo();
      expect(commander.state.count, 0);
      expect(commander.redoStack.single.isLoading, isFalse);
      expect(commander.redoStack.single.count, 1);

      commander.dispose();
    });

    test(
        'CommandMiddleware executes in pipeline order and supports short-circuit',
        () async {
      final log = <String>[];
      final commander = V2CounterCommander(
        middlewares: [
          RecordingMiddleware('m1', log),
          RecordingMiddleware('m2', log),
        ],
      );

      await commander.dispatch(const IncrementIntent(2));
      expect(commander.state.count, 2);
      expect(
        log,
        equals([
          'before:m1:IncrementIntent',
          'before:m2:IncrementIntent',
          'after:m2:IncrementIntent',
          'after:m1:IncrementIntent',
        ]),
      );

      final abortLog = <String>[];
      final abortedCommander = V2CounterCommander(
        middlewares: [
          RecordingMiddleware('m1', abortLog),
          RecordingMiddleware('gate', abortLog, abort: true),
        ],
      );
      await abortedCommander.dispatch(const IncrementIntent(10));
      expect(abortedCommander.state.count, 0);
      expect(
        abortLog,
        equals([
          'before:m1:IncrementIntent',
          'before:gate:IncrementIntent',
          'abort:gate',
          'after:m1:IncrementIntent',
        ]),
      );

      commander.dispose();
      abortedCommander.dispose();
    });

    test('throttle drops rapid duplicates and invokes observer onIntentDropped',
        () async {
      final observer = RecordingObserver();
      Commander.observer = observer;
      final commander = V2CounterCommander();

      try {
        await commander.dispatch(const ThrottledIntent(1));
        await commander.dispatch(const ThrottledIntent(2));
        await commander.dispatch(const ThrottledIntent(3));

        expect(commander.state.count, 1);
        expect(
            observer.dropped, equals(['ThrottledIntent', 'ThrottledIntent']));

        await Future<void>.delayed(const Duration(milliseconds: 140));
        await commander.dispatch(const ThrottledIntent(4));
        expect(commander.state.count, 4);
      } finally {
        commander.dispose();
        Commander.observer = null;
      }
    });

    test('RetryPolicy retries transient failures and aborts on cancellation',
        () async {
      final commander = V2CounterCommander();

      // Succeeds on 3rd attempt (fails twice first)
      await commander.dispatch(const RetryIntent(2));
      expect(commander.retryAttempts, 3);
      expect(commander.state.count, 3);
      expect(commander.caughtErrors, isEmpty);

      // Cancel mid-retry via restart
      commander.retryAttempts = 0;
      final first = commander.dispatch(const RetryIntent(10));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      commander.dispose();
      await first;
      expect(commander.caughtErrors, isEmpty);
    });

    test('scope.dispatch chains follow-up intents cleanly', () async {
      final commander = V2CounterCommander();
      await commander.dispatch(const ChainedStartIntent(6));
      expect(commander.state.label, 'chaining');
      expect(commander.state.count, 6);
      commander.dispose();
    });

    test(
        'isRunning, activeExecutionCount, and executionStatus track live tasks',
        () async {
      final commander = V2CounterCommander();
      var notifications = 0;
      commander.executionStatus.addListener(() => notifications++);

      expect(commander.isRunning<SlowTaskIntent>(), isFalse);
      expect(commander.activeExecutionCount, 0);

      final c1 = Completer<void>();
      final c2 = Completer<void>();
      final f1 = commander.dispatch(SlowTaskIntent(c1, key: 'a'));
      final f2 = commander.dispatch(SlowTaskIntent(c2, key: 'b'));

      expect(commander.isRunning<SlowTaskIntent>(), isTrue);
      expect(commander.isRunning<SlowTaskIntent>('a'), isTrue);
      expect(commander.isRunning<SlowTaskIntent>('b'), isTrue);
      expect(commander.isRunning<SlowTaskIntent>('missing'), isFalse);
      expect(commander.activeExecutionCount, 2);
      expect(notifications, 2);

      c1.complete();
      await f1;
      expect(commander.isRunning<SlowTaskIntent>('a'), isFalse);
      expect(commander.isRunning<SlowTaskIntent>('b'), isTrue);
      expect(commander.activeExecutionCount, 1);

      c2.complete();
      await f2;
      expect(commander.isRunning<SlowTaskIntent>(), isFalse);
      expect(commander.activeExecutionCount, 0);
      expect(notifications, 4);

      commander.dispose();
    });

    test('listenTo and listenEffects auto-cleanup on dispose', () async {
      final source = V2CounterCommander();
      final listener = ListenerCommander(source);

      await source.dispatch(const IncrementIntent(3));
      await source.dispatch(const EmitEffectIntent('ping'));
      await Future<void>.delayed(Duration.zero);

      expect(listener.observedStates, equals(['0->3']));
      expect(listener.observedEffects, equals([const ToastEffect('ping')]));

      listener.dispose();

      await source.dispatch(const IncrementIntent(7));
      await source.dispatch(const EmitEffectIntent('pong'));
      await Future<void>.delayed(Duration.zero);

      expect(listener.observedStates, equals(['0->3']));
      expect(listener.observedEffects, equals([const ToastEffect('ping')]));

      source.dispose();
    });

    test(
        'UnregisteredIntentException includes commander type and registered intents',
        () {
      final commander = V2CounterCommander();
      expect(
        () => commander.dispatch(const UnregisteredTestIntent()),
        throwsA(
          isA<UnregisteredIntentException>()
              .having((e) => e.commanderType, 'commanderType',
                  equals(V2CounterCommander))
              .having((e) => e.registeredIntents, 'registeredIntents',
                  contains(IncrementIntent))
              .having(
                (e) => e.toString(),
                'toString',
                allOf(
                  contains('UnregisteredTestIntent'),
                  contains('V2CounterCommander'),
                  contains('IncrementIntent'),
                ),
              ),
        ),
      );
      commander.dispose();
    });

    test('registeredCommands and describe return structured JSON introspection',
        () {
      final commander = V2CounterCommander();
      final cmds = commander.registeredCommands;
      expect(cmds, isNotEmpty);
      expect(
        cmds.any((c) => c.intentType == RetryIntent && c.hasRetry),
        isTrue,
      );
      expect(
        cmds.any((c) =>
            c.intentType == ThrottledIntent &&
            c.throttle == const Duration(milliseconds: 120)),
        isTrue,
      );

      final snapshot = commander.describe();
      expect(snapshot['type'], equals('V2CounterCommander'));
      expect(snapshot['isDisposed'], isFalse);
      expect(snapshot['activeExecutions'], equals(0));
      expect(snapshot['commands'], isA<List<Object?>>());

      final retryJson = (snapshot['commands']! as List<Object?>)
          .cast<Map<String, Object?>>()
          .firstWhere((c) => c['intentType'] == 'RetryIntent');
      expect(retryJson['hasRetry'], isTrue);
      expect(retryJson['policy'], equals('restart'));

      commander.dispose();
    });

    test(
        'CommandRegistry matches most specific subtype regardless of registration order',
        () {
      final reg1 = CommandRegistry<int, void>();
      final leafCmd = HierarchyCommand<LeafHierarchyIntent>('leaf');
      final midCmd = HierarchyCommand<MidHierarchyIntent>('mid');
      final baseCmd = HierarchyCommand<BaseHierarchyIntent>('base');

      // Register leaf -> mid -> base
      reg1.register<LeafHierarchyIntent>(leafCmd);
      reg1.register<MidHierarchyIntent>(midCmd);
      reg1.register<BaseHierarchyIntent>(baseCmd);
      expect(
          identical(reg1.find(const LeafHierarchyIntent()), leafCmd), isTrue);
      expect(identical(reg1.find(const MidHierarchyIntent()), midCmd), isTrue);

      // Register base -> leaf -> mid (reverse/mixed order)
      final reg2 = CommandRegistry<int, void>();
      reg2.register<BaseHierarchyIntent>(baseCmd);
      reg2.register<LeafHierarchyIntent>(leafCmd);
      reg2.register<MidHierarchyIntent>(midCmd);
      expect(
          identical(reg2.find(const LeafHierarchyIntent()), leafCmd), isTrue);
      expect(identical(reg2.find(const MidHierarchyIntent()), midCmd), isTrue);
    });

    test('CancellationToken.none.forEach respects onError and cancelOnError',
        () async {
      final none = CancellationToken.none;
      final controller = StreamController<int>();
      final received = <int>[];
      final errors = <Object>[];

      final future = none.forEach<int>(
        controller.stream,
        onData: received.add,
        onError: (Object e) => errors.add(e),
        cancelOnError: false,
      );

      controller.add(1);
      controller.addError(StateError('non-fatal'));
      controller.add(2);
      await controller.close();
      await future;

      expect(received, equals([1, 2]));
      expect(errors.single, isA<StateError>());

      // cancelOnError: true cancels after first error
      final controller2 = StreamController<int>();
      final received2 = <int>[];
      final errors2 = <Object>[];
      final future2 = none.forEach<int>(
        controller2.stream,
        onData: received2.add,
        onError: (Object e) => errors2.add(e),
        cancelOnError: true,
      );

      controller2.add(10);
      controller2.addError(StateError('fatal'));
      await future2;
      if (!controller2.isClosed) {
        await controller2.close();
      }
      expect(received2, equals([10]));
      expect(errors2.single, isA<StateError>());
    });

    test(
        'post-cancellation async error does not trigger onError or observer error reporting',
        () async {
      final observer = RecordingObserver();
      Commander.observer = observer;
      final commander = V2CounterCommander();

      try {
        final trigger1 = Completer<void>();
        final trigger2 = Completer<void>();

        final first = commander.dispatch(PostCancelErrorIntent(trigger1));
        await Future<void>.delayed(Duration.zero);

        // Restart cancels the first execution before it throws
        final second = commander.dispatch(PostCancelErrorIntent(trigger2));
        await Future<void>.delayed(Duration.zero);

        trigger1.complete();
        await first;

        expect(commander.caughtErrors, isEmpty);
        expect(observer.errors, isEmpty);
        expect(observer.statuses, contains(CommandExecutionStatus.cancelled));

        commander.dispose();
        trigger2.complete();
        await second;
      } finally {
        Commander.observer = null;
      }
    });
  });
}
