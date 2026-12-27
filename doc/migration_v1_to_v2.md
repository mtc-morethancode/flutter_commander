# Migrating from `flutter_commander` v1.x to v2 🚀

`flutter_commander` v2 (`^2.1.0`) introduces strictly typed intent hierarchies, extracts testing utilities into a dedicated `commander_test` dev package, removes deprecated aliases, adds middleware, throttling, retries, `SimpleCommander`, `CommanderViewMixin`, `MultiCommanderScope`, runtime introspection, a built-in Flutter DevTools extension, and the `commander_lint` static analysis companion.

---

## Upgrade Checklist

1. Bump `flutter_commander` to `^2.1.0`, add `commander_test: ^2.0.1` to `dev_dependencies`, and optionally add `custom_lint` + `commander_lint`.
2. Switch test imports from `package:flutter_commander/testing.dart` to `package:commander_test/commander_test.dart`.
3. Add a `sealed` intent base class `I extends CommandIntent` to each `Commander`, `SavedStateMixin`, `UndoRedoMixin`, `CommanderView`, and `CommanderViewMixin`.
4. Replace removed aliases (`ExecutionPolicy.DROP`, `withCancellation`, `expect:`).
5. Use `dispatchSystem(...)` for `UndoIntent` / `RedoIntent` / `ClearHistoryIntent` (or `context.undo<C>()` / `context.redo<C>()`).
6. Update any `shouldRecordHistory` references to `shouldRecordState`.

---

## 1. Dependencies & Test Imports

Update `pubspec.yaml`:

```yaml
dependencies:
  flutter_commander: ^2.1.0

dev_dependencies:
  commander_test: ^2.0.1
  # Optional: static analysis lint rules for humans & AI coding agents
  custom_lint: ^0.8.1
  commander_lint: ^2.1.1
```

Replace imports in `test/`:

```dart
// Before (v1.x)
import 'package:flutter_commander/testing.dart';

// After (v2)
import 'package:commander_test/commander_test.dart';
```

Production builds no longer pull in `test_api` or `matcher`.

---

## 2. Strictly Typed Intents (`I extends CommandIntent`)

Define a `sealed` intent base class per feature:

```dart
// Before (v1.x)
class IncrementIntent extends CommandIntent {
  const IncrementIntent();
}

class CounterCommander extends Commander<CounterState, CounterEffect>
    with SavedStateMixin<CounterState, CounterEffect>,
         UndoRedoMixin<CounterState, CounterEffect> { ... }

class CounterPage extends CommanderView<CounterCommander, CounterState, CounterEffect> { ... }
```

```dart
// After (v2)
sealed class CounterIntent extends CommandIntent {
  const CounterIntent();
}

class IncrementIntent extends CounterIntent {
  const IncrementIntent();
}

class CounterCommander
    extends Commander<CounterIntent, CounterState, CounterEffect>
    with SavedStateMixin<CounterIntent, CounterState, CounterEffect>,
         UndoRedoMixin<CounterIntent, CounterState, CounterEffect> { ... }

class CounterPage extends CommanderView<
    CounterCommander, CounterIntent, CounterState, CounterEffect> { ... }
```

If a commander does not emit side effects, consider migrating it to **`SimpleCommander<I, S>`** and **`SimpleCommanderView<C, I, S>`**.

---

## 3. Dispatching Intents & System Intents

```dart
// Before (v1.x)
context.dispatch<CounterCommander>(const IncrementIntent());
context.dispatch<CounterCommander>(const UndoIntent());

// After (v2)
context.commander<CounterCommander>().dispatch(const IncrementIntent());
// or:
context.dispatch<CounterCommander, CounterIntent>(const IncrementIntent());

// Undo / Redo system intents:
context.undo<CounterCommander>();
context.redo<CounterCommander>();
// or:
context.commander<CounterCommander>().dispatchSystem(const UndoIntent());
```

---

## 4. Removed Aliases (Find & Replace)

| Removed in v2.0.0 | Canonical Replacement |
| :--- | :--- |
| `ExecutionPolicy.DROP` | `ExecutionPolicy.drop` |
| `ExecutionPolicy.RESTART` | `ExecutionPolicy.restart` |
| `ExecutionPolicy.QUEUE` | `ExecutionPolicy.queue` |
| `ExecutionPolicy.CONCURRENT` | `ExecutionPolicy.concurrent` |
| `scope.withCancellation(future)` | `scope.race(future)` |
| `commanderTest(expect: () => ...)` | `commanderTest(expectStates: () => ...)` |
| `shouldRecordHistory` *(old doc typo)* | `shouldRecordState` |

---

## 5. `commanderTest` Type Arguments & New Features

Add the intent type parameter `I` to `commanderTest`:

```dart
// Before (v1.x)
commanderTest<CounterCommander, CounterState, CounterEffect>(
  'increments',
  build: CounterCommander.new,
  act: (c) => c.dispatch(const IncrementIntent()),
  expect: () => [const CounterState(1)],
);

// After (v2)
commanderTest<CounterCommander, CounterIntent, CounterState, CounterEffect>(
  'increments',
  build: CounterCommander.new,
  act: (c) => c.dispatch(const IncrementIntent()),
  expectStates: () => [const CounterState(1)],
  strictEffects: true,
);
```

Take advantage of `elapse` (`fakeAsync`) for debounced/throttled/retried commands, `TestCommandScope.dispatchedIntents` for command chaining, and `FakeCommander` for widget tests.

---

## 6. Optional v2 Upgrades

* Replace deeply nested `CommanderScope` widgets with **`MultiCommanderScope`** + **`CommanderProvider`** (and `lazy: true` where appropriate).
* Migrate `StatefulWidget` screens that own local controllers to **`CommanderViewMixin<W, C, I, S, E>`**.
* Move constructor-time `dispatch()` calls into **`onInit()`** — v2 executes `onInit()` post-construction so `late final` fields and `dispatch()` are safe.
* Adopt **`CommandMiddleware`**, **`throttle`**, and **`retry` (`RetryPolicy`)** where you previously wrote manual wrappers.
* Check **`listenTo(other, ...)`** and **`listenEffects(other, ...)`** to replace manual cross-commander stream subscriptions.
* Review **`Commander.includeStateDetailsInTracing`** if you relied on state `.toString()` values in profile-mode Timeline traces (it now defaults to `kDebugMode` for zero profile overhead).
* Open the built-in **Flutter DevTools Extension** (**Commander** tab, bundled in `v2.1.0+`) for Live Commanders, Execution Timeline, `State Diff` / `State JSON` / `Commands` inspection, remote Undo/Redo, and **Copy AI Snapshot**.
* Enable **[`commander_lint`](lint.md)** (`custom_lint: ^0.8.1` + `commander_lint: ^2.1.1`) to enforce concurrency, lifecycle, rebuild, and immutability rules in your IDE and CI (`dart run custom_lint`).
