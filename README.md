<p align="center">
  <img src="https://raw.githubusercontent.com/mtc-morethancode/flutter_commander/main/doc/assets/logo.png" alt="flutter_commander logo" width="220" />
</p>

<h1 align="center">flutter_commander</h1>

<p align="center">
  <b>Enterprise MVI + Command Pattern architecture for Flutter.</b><br>
  Strictly typed intents, declarative concurrency, one-shot side effects, and zero code generation.
</p>

<p align="center">
  <a href="https://pub.dev/packages/flutter_commander"><img src="https://img.shields.io/badge/pub-v2.1.0-blue.svg" alt="pub package" /></a>
  <a href="https://dart.dev"><img src="https://img.shields.io/badge/Dart-3.0+-0175C2.svg" alt="Dart SDK" /></a>
  <a href="https://flutter.dev"><img src="https://img.shields.io/badge/Flutter-3.10+-02569B.svg" alt="Flutter" /></a>
  <a href="https://opensource.org/licenses/MIT"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT" /></a>
  <img src="https://img.shields.io/badge/coverage-96%25-brightgreen.svg" alt="Coverage" />
  <a href="https://mtc-morethancode.github.io/flutter_commander/"><img src="https://img.shields.io/badge/docs-GitHub_Pages-blue.svg" alt="Documentation" /></a>
</p>

---

```bash
flutter pub add flutter_commander
flutter pub add --dev commander_test

# Optional: static analysis lint rules for humans & AI coding agents
flutter pub add --dev custom_lint commander_lint
```

> **Upgrading from v1.x?** See the [**v1.x to v2 Migration Guide**](doc/migration_v1_to_v2.md).

---

## ✨ Why `flutter_commander`?

* 🔒 **Strictly Typed Intent Hierarchies:** Parameterize `Commander<I extends CommandIntent, S, E>` with a sealed intent base class so invalid dispatches are caught at compile time.
* 🎯 **Atomic Single-Responsibility Commands:** Break complex business domains into isolated, reusable `Command` classes with built-in `CommandMiddleware`, `throttle`, `debounce`, and `retry` (`RetryPolicy`).
* ⚡ **Declarative Concurrency Control:** Solve race conditions, double-tap prevention, debounced live search, and sequential queues natively using `ExecutionPolicy` (`drop`, `restart`, `queue`, `concurrent`) with zero stream boilerplate.
* 🔔 **First-Class One-Shot SideEffects:** Handle dialogs, SnackBars, and navigation via a dedicated broadcast channel with automatic cold-start FIFO buffering and mounted-context verification—or opt out with `SimpleCommander<I, S>` for side-effect-free state.
* 🧼 **Ergonomic UI with `CommanderView` & `CommanderViewMixin`:** Render state, listen to effects, and filter rebuilds in a single clean widget. Use `MultiCommanderScope` with `CommanderProvider` (and `lazy: true`) for clean multi-feature scoping.
* 🧩 **Composable Mixins:** Add zero-flicker state persistence (`SavedStateMixin<I, S, E>`) and undo/redo time-travel (`UndoRedoMixin<I, S, E>`) via idiomatic Dart 3 mixins.
* 🧪 **Dedicated Testing Package (`commander_test`):** Production builds ship with zero test dependencies (`test_api`/`matcher` removed). Test orchestrators with `commanderTest` (including `elapse` via `fakeAsync` and `strictEffects: true`), isolate commands with `TestCommandScope`, and stub widgets with `FakeCommander`.
* 🔍 **Built-In Flutter DevTools Extension:** Ships a native **Commander** tab in DevTools (`extension/devtools/`) with live Commanders, Execution Timeline, `State Diff` / `State JSON` / `Commands` inspector, remote Undo/Redo, and **Copy AI Snapshot**.
* 🛡️ **Static Analysis Companion ([`commander_lint`](https://pub.dev/packages/commander_lint)):** Catch common concurrency, lifecycle, rebuild, and immutability mistakes directly in your IDE and CI (see the [Static Analysis Guide](doc/lint.md)).
* 🔭 **Runtime Introspection & AI-Native Tooling:** Inspect `registeredCommands`, `describe()`, `isRunning<T>([key])`, `activeExecutionCount`, `executionStatus`, and debug VM Service Extensions (`ext.flutter_commander.list`, `inspect`, `snapshot`, `undo`, `redo`). Ships with [`AGENTS.md`](AGENTS.md) and [`llms.txt`](website/public/llms.txt).
* 🚫 **Zero Code Generation:** 100% pure Dart 3. Instant compilation, crystal-clear stack traces, and maximum developer velocity.

---

## ⚡ 3-Minute Quickstart

Here is the complete unidirectional MVI flow in a single, self-contained snippet using strictly typed intents and **`CommanderView`**:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_commander/flutter_commander.dart';

// 1. Presentation State & One-Shot SideEffect
class CounterState {
  final int count;
  const CounterState([this.count = 0]);
}

sealed class CounterEffect {
  const CounterEffect();
}

class ShowToastEffect extends CounterEffect {
  final String message;
  const ShowToastEffect(this.message);
}

// 2. Strictly Typed Sealed Intent Hierarchy
sealed class CounterIntent extends CommandIntent {
  const CounterIntent();
}

class IncrementIntent extends CounterIntent {
  const IncrementIntent();
}

// 3. Commander Orchestrator (Inline DSL)
class CounterCommander
    extends Commander<CounterIntent, CounterState, CounterEffect> {
  CounterCommander() : super(const CounterState()) {
    on<IncrementIntent>((scope, intent) {
      scope.updateState((s) => CounterState(s.count + 1));
      if (state.count % 5 == 0) {
        scope.emitSideEffect(
          ShowToastEffect('Milestone reached: ${state.count}!'),
        );
      }
    });
  }
}

// 4. Reactive UI with CommanderView (Zero nested builders!)
class CounterPage
    extends CommanderView<CounterCommander, CounterIntent, CounterState, CounterEffect> {
  const CounterPage({super.key});

  @override
  void onEffect(BuildContext context, CounterEffect effect) {
    if (effect is ShowToastEffect) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(effect.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context, CounterState state) {
    return Scaffold(
      appBar: AppBar(title: const Text('Commander Counter')),
      body: Center(
        child: Text('Count: ${state.count}', style: const TextStyle(fontSize: 32)),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () =>
            context.commander<CounterCommander>().dispatch(const IncrementIntent()),
        child: const Icon(Icons.add),
      ),
    );
  }
}

void main() {
  runApp(
    MaterialApp(
      home: CommanderScope<CounterCommander>(
        create: (_) => CounterCommander(),
        child: const CounterPage(),
      ),
    ),
  );
}
```

> **Tip:** Don't need one-shot side effects for a feature? Extend `SimpleCommander<I, S>` and pair it with `SimpleCommanderView<C, I, S>`. For `StatefulWidget` screens that own local controllers (`TextEditingController`, `ScrollController`), mix in `CommanderViewMixin<W, C, I, S, E>`.

---

## 🏛️ Engineering Excellence: TDD, SDD, XP & AI Pair-Programming

`flutter_commander` v2.1 is designed for **Test-Driven Development (TDD)**, **Spec-Driven Development (SDD)**, and **AI coding agents**:

```
   ┌────────────────────────────────────────────────────────┐
   │ 1. Spec-Driven Development (SDD)                       │
   │    Human / Architect writes formal commanderTest()     │
   └───────────────────────────┬────────────────────────────┘
                               │ Executable Contract (Red)
                               ▼
   ┌────────────────────────────────────────────────────────┐
   │ 2. Test-Driven Development (TDD)                       │
   │    Developer or AI Agent implements Command (Green)    │
   └───────────────────────────┬────────────────────────────┘
                               │ Verified Execution
                               ▼
   ┌────────────────────────────────────────────────────────┐
   │ 3. Extreme Programming (XP)                            │
   │    Rapid refactoring, small releases, zero side-effects│
   └────────────────────────────────────────────────────────┘
```

### Executable Contracts with `commander_test`

```dart
import 'package:commander_test/commander_test.dart';

commanderTest<ShopCommander, ShopIntent, ShopState, ShopEffect>(
  'Given an active cart, when checkout succeeds, transitions to loading then confirms order',
  build: () => ShopCommander(paymentService: mockPaymentService),
  seed: () => ShopState.cart(items: [itemA]),
  act: (commander) => commander.dispatch(const CheckoutIntent(cartId: '123')),
  expectStates: () => [
    const ShopState.loading(),
    const ShopState.orderConfirmed(orderId: 'ORD-777'),
  ],
  expectEffects: () => [
    const ShopEffect.showSnackBar('Order placed successfully!'),
  ],
  strictEffects: true,
);
```

### AI-Native Developer Assets

* 🤖 [**`AGENTS.md`**](AGENTS.md): Official engineering instructions, canonical v2.1 patterns, anti-patterns, and TDD workflows for AI coding agents.
* 📄 [**`llms.txt`**](website/public/llms.txt): Concise, high-signal v2.1 API reference formatted for LLM context windows.
* 🔬 **Runtime Introspection**: Inspect active commanders, registered commands, and live state snapshots via `commander.describe()` and debug VM Service Extensions (`ext.flutter_commander.list`, `inspect`, `snapshot`).

---

## 📖 In-Depth Feature & Architecture Guides

| Guide | Description |
| :--- | :--- |
| 🏛️ [**Architecture & Core Concepts**](doc/architecture.md) | MVI flow, strictly typed intents, `SimpleCommander`, `CommanderView`, `CommanderViewMixin`, `MultiCommanderScope`, and cross-commander helpers. |
| 🍳 [**Production Integration Recipes**](doc/recipes.md) | Copy-paste patterns for `go_router`, `dio` cancellation & retries, `get_it`, infinite scroll pagination, and multi-step forms. |
| ⚡ [**Declarative Concurrency Control**](doc/concurrency.md) | `ExecutionPolicy` (`drop`, `restart`, `queue`, `concurrent`), `concurrencyKey`, `debounce`, `throttle`, `retry` (`RetryPolicy`), `scope.race`, `scope.listen`, and `scope.dispatch`. |
| 🧪 [**Two-Tier Testing Guide**](doc/testing.md) | `package:commander_test`: `commanderTest` (`elapse`, `strictEffects`), `TestCommandScope` (`dispatchedIntents`), and `FakeCommander`. |
| 💾 [**State Persistence**](doc/saved_state.md) | Zero-flicker startup, `SavedStateMixin<I, S, E>`, serialized async write queue, and `SavedStateHandle`. |
| ⏪ [**Time-Travel & Undo/Redo**](doc/undo_redo.md) | Composable history navigation with `UndoRedoMixin<I, S, E>`, `shouldRecordState`, `context.undo<C>()`, and `dispatchSystem(const UndoIntent())`. |
| 📊 [**Observability & DevTools**](doc/telemetry.md) | Timeline profiling (`Command: <Type>`, `Commander: StateUpdate`, `Commander: EmitEffect`), `includeStateDetailsInTracing`, `CommanderObserver`, built-in DevTools Extension, and VM Service Extensions. |
| 🛡️ [**Static Analysis (`commander_lint`)**](doc/lint.md) | IDE & CI lint rules via `custom_lint` catching concurrency, lifecycle, rebuild, and immutability mistakes. |

---

## 📚 Ecosystem, Comparison & Migration

* 🚀 [**Migrating from v1.x to v2**](doc/migration_v1_to_v2.md): Complete breaking-change checklist and before/after snippets.
* ⚖️ [**Detailed Architectural Comparison**](doc/comparison.md): Side-by-side matrix comparing `flutter_commander` v2.1 with BLoC and Riverpod.
* 📦 [**Migrating from BLoC**](doc/migration_from_bloc.md): Step-by-step migration guide with AI prompts and side-by-side examples.
* 🌊 [**Migrating from Riverpod**](doc/migration_from_riverpod.md): Step-by-step migration guide from Riverpod providers to Commander.
* 📖 [**Universal Migration Guide**](doc/migration_guide.md): Universal MVI core principles and transition overview.

---

## 🛒 Real-World Example App

Explore a complete, production-grade e-commerce application in the [`example`](example) directory:
* **`CheckoutCommand`**: Double-tap prevention via `ExecutionPolicy.drop`.
* **`SearchProductsCommand`**: Debounced type-ahead live search with cooperative cancellation via `ExecutionPolicy.restart`.
* **`TrackAnalyticsCommand`**: Sequential chronological audit logging via `ExecutionPolicy.queue`.
* **`ToggleVipDiscountIntent`**: Fast UI-only state mutations using the inline DSL `on<Intent>()`.
* **`CommanderView` UI**: Clean, non-nested view with mounted effect handling and `context.select` performance optimizations.
* **Testing Suite**: Declarative orchestrator tests (`commanderTest`) and synchronous atomic unit tests (`TestCommandScope`) via `commander_test`.

To run the example app locally:
```bash
cd example
flutter run
```

---

## 📄 License

MIT License. See [LICENSE](LICENSE) for details.
