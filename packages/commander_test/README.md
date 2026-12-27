# commander_test

Deterministic two-tier testing harness for `flutter_commander` v2.0+ (`v2.1` compatible).

## Installation

```bash
flutter pub add --dev commander_test
```

Or add to `pubspec.yaml`:

```yaml
dev_dependencies:
  commander_test: ^2.0.1
```

## Features

- **`commanderTest`**: Declarative integration test runner for `Commander` with:
  - `expectStates` and `expectEffects` assertions (with `skip` support).
  - `strictEffects: true` to fail when unexpected side effects are emitted.
  - `elapse` for deterministic zero-wall-clock timer advancement via `fake_async`.
  - Automatic error capture via a temporary `CommandInterceptor` plus `runZonedGuarded`, deduplicated by object identity.
- **`TestCommandScope`**: Unit-testing implementation of `CommandScope` with recorded `states`, `history`, `effects`, `dispatchedIntents`, `onDispatch` hook, and cancellation primitives (`race`, `runCancellable`, `sleep`, `listen`, `forEach`, `attach`).
- **`FakeCommander`**: Lightweight `Commander` stub for widget tests that records `dispatchedIntents`, supports optional `handle<T>()` overrides without throwing on unregistered intents, and exposes `emitState` / `emitEffect`.

## Quick Example

```dart
import 'package:commander_test/commander_test.dart';

void main() {
  commanderTest<CounterCommander, CounterIntent, int, String>(
    'debounces increment deterministically',
    build: CounterCommander.new,
    act: (commander) => commander.dispatch(const DebouncedIncrement()),
    elapse: const Duration(milliseconds: 500),
    expectStates: () => <int>[1],
    strictEffects: true,
  );
}
```
