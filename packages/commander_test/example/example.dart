import 'package:commander_test/commander_test.dart';
import 'package:flutter_test/flutter_test.dart';

sealed class CounterIntent extends CommandIntent {
  const CounterIntent();
}

final class IncrementIntent extends CounterIntent {
  const IncrementIntent();
}

final class DebouncedSearchIntent extends CounterIntent {
  final String query;
  const DebouncedSearchIntent(this.query);
}

final class CounterState {
  final int count;
  final String query;
  const CounterState({this.count = 0, this.query = ''});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CounterState && count == other.count && query == other.query;

  @override
  int get hashCode => Object.hash(count, query);
}

sealed class CounterEffect {
  const CounterEffect();
}

final class MilestoneEffect extends CounterEffect {
  final int value;
  const MilestoneEffect(this.value);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MilestoneEffect && value == other.value;

  @override
  int get hashCode => value.hashCode;
}

final class IncrementCommand
    extends Command<IncrementIntent, CounterState, CounterEffect> {
  const IncrementCommand();

  @override
  void execute(
    CommandScope<CounterState, CounterEffect> scope,
    IncrementIntent intent,
  ) {
    final next = scope.state.count + 1;
    scope.updateState((s) => CounterState(count: next, query: s.query));
    if (next == 5) {
      scope.emitSideEffect(const MilestoneEffect(5));
    }
  }
}

final class CounterCommander
    extends Commander<CounterIntent, CounterState, CounterEffect> {
  CounterCommander() : super(const CounterState()) {
    bind(const IncrementCommand());
    on<DebouncedSearchIntent>(
      (scope, intent) {
        scope.updateState(
          (s) => CounterState(count: s.count, query: intent.query),
        );
      },
      policy: ExecutionPolicy.restart,
      debounce: const Duration(milliseconds: 300),
    );
  }
}

void main() {
  // 1. Declarative orchestrator test with strictEffects
  commanderTest<CounterCommander, CounterIntent, CounterState, CounterEffect>(
    'increments count and emits MilestoneEffect at 5',
    build: CounterCommander.new,
    seed: () => const CounterState(count: 4),
    act: (commander) => commander.dispatch(const IncrementIntent()),
    strictEffects: true,
    expectStates: () => const <CounterState>[CounterState(count: 5)],
    expectEffects: () => const <CounterEffect>[MilestoneEffect(5)],
  );

  // 2. Deterministic 0ms debounce testing with fakeAsync via `elapse`
  commanderTest<CounterCommander, CounterIntent, CounterState, CounterEffect>(
    'debounces rapid search intents deterministically',
    build: CounterCommander.new,
    act: (commander) {
      commander.dispatch(const DebouncedSearchIntent('fl'));
      commander.dispatch(const DebouncedSearchIntent('flutter'));
    },
    elapse: const Duration(milliseconds: 300),
    expectStates: () => const <CounterState>[CounterState(query: 'flutter')],
  );

  // 3. Isolated atomic Command unit test with TestCommandScope
  test('IncrementCommand updates state in isolation', () {
    final scope =
        TestCommandScope<CounterState, CounterEffect>(const CounterState());
    const IncrementCommand().execute(scope, const IncrementIntent());

    expect(scope.states, const <CounterState>[CounterState(count: 1)]);
    expect(scope.effects, isEmpty);
  });

  // 4. Lightweight widget-test stub with FakeCommander
  test('FakeCommander records dispatched intents and emits synthetic states',
      () async {
    final fake = FakeCommander<CounterIntent, CounterState, CounterEffect>(
      const CounterState(),
    );
    await fake.dispatch(const IncrementIntent());
    fake.emitState(const CounterState(count: 42));

    expect(fake.dispatchedIntents, const <CounterIntent>[IncrementIntent()]);
    expect(fake.state, const CounterState(count: 42));
    fake.dispose();
  });
}
