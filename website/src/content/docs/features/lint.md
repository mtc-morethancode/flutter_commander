---
title: Static Analysis (commander_lint)
description: Catch common human and AI mistakes with commander_lint's 7 custom_lint rules and IDE Quick Fixes.
---

`commander_lint` is the official static analysis companion package for `flutter_commander`, built on `custom_lint`. It catches common concurrency, lifecycle, rebuild, and state-immutability mistakes at edit time and in CI—for both human engineers and AI coding agents.

---

## Installation

Install `custom_lint` and `commander_lint` from `pub.dev` as dev dependencies:

```bash
flutter pub add --dev custom_lint commander_lint
```

Or add them manually to `pubspec.yaml`:

```yaml
dev_dependencies:
  custom_lint: ^0.8.1
  commander_lint: ^2.2.0
```

Enable the `custom_lint` analyzer plugin in `analysis_options.yaml`:

```yaml
analyzer:
  plugins:
    - custom_lint
```

Run the rules locally or in CI:

```bash
dart run custom_lint
```

---

## Rules Overview

| Rule | Severity | Quick Fix | Summary |
| :--- | :--- | :---: | :--- |
| `avoid_dispatch_in_commander_constructor` | `warning` | — | Avoid `dispatch()` / `dispatchSystem()` in a `Commander` constructor; move to `onInit()`. |
| `restart_command_missing_cancellation` | `warning` | — | Async `ExecutionPolicy.restart` commands (class-based and inline `on<I>`) should reference a `scope` cancellation helper. |
| `avoid_conditional_select_without_aspect_key` | `warning` | — | Pass an explicit `aspectKey:` when calling `select()` / `selectState()` inside conditionals or loops. |
| `avoid_in_place_state_mutation` | `warning` | — | Avoid mutating state collections or fields in place inside `updateState()`. |
| `prefer_sleep_in_restart_command` | `info` | ✅ | Prefer `scope.sleep(...)` over `Future.delayed(...)` in `ExecutionPolicy.restart` commands. |
| `avoid_commander_creation_in_build` | `warning` | — | Avoid instantiating a `Commander` inside `build()`; provide it via `CommanderScope(create: ...)`. |
| `avoid_watch_or_select_in_callback` | `warning` | ✅ | Avoid `context.watch<C>()` / `context.select(...)` inside UI event callbacks; use `context.commander<C>()` or `context.dispatch<C, I>()`. |

---

## Rule Reference

### `avoid_dispatch_in_commander_constructor` *(warning)*

Calling `dispatch()` or `dispatchSystem()` synchronously inside a `Commander` constructor runs before subclass `late final` fields and listeners are ready.

```dart
// Avoid
class OrderCommander extends Commander<OrderIntent, OrderState, OrderEffect> {
  OrderCommander() : super(const OrderState()) {
    dispatch(const LoadOrdersIntent());
  }
}

// Prefer
class OrderCommander extends Commander<OrderIntent, OrderState, OrderEffect> {
  OrderCommander() : super(const OrderState());

  @override
  void onInit() {
    dispatch(const LoadOrdersIntent());
  }
}
```

### `restart_command_missing_cancellation` *(warning)*

An `async` `Command` with `ExecutionPolicy.restart` should cooperatively handle cancellation using `race`, `sleep`, `isCancelled`, `throwIfCancelled`, `runCancellable`, `listen`, `forEach`, `attach`, or `cancellationToken`.

```dart
// Avoid
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(
    CommandScope<SearchState, SearchEffect> scope,
    SearchIntent intent,
  ) async {
    final results = await repo.search(intent.query);
    scope.updateState((s) => s.copyWith(results: results));
  }
}

// Prefer
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(
    CommandScope<SearchState, SearchEffect> scope,
    SearchIntent intent,
  ) async {
    final results = await scope.race(repo.search(intent.query));
    scope.updateState((s) => s.copyWith(results: results));
  }
}
```

### `avoid_conditional_select_without_aspect_key` *(warning)*

Calling `context.select(...)`, `context.selectState(...)`, `CommanderScope.select(...)`, or `CommanderScope.selectState(...)` inside an `if`, `?:`, `switch`, `for`, or `while` without an explicit `aspectKey:` can shift slot-based rebuild tracking when branches change.

```dart
// Avoid
if (showBadge) {
  final count = context.select((CartCommander c) => c.state.count);
}

// Prefer
if (showBadge) {
  final count = context.select(
    (CartCommander c) => c.state.count,
    aspectKey: #cartCount,
  );
}
```

### `avoid_in_place_state_mutation` *(warning)*

Mutating `s` (or `s.<field>`) in place and returning `s` directly inside `updateState((s) { ... })` causes `identical(oldState, newState)` to be `true`, skipping listener notifications and breaking Undo/Redo history.

```dart
// Avoid
scope.updateState((s) {
  s.items.add(item);
  return s;
});

// Prefer
scope.updateState((s) => s.copyWith(items: [...s.items, item]));
```

### `prefer_sleep_in_restart_command` *(info, Quick Fix ✅)*

`Future.delayed(...)` cannot be cancelled when a command restarts, leaving dangling timers behind. Includes an IDE Quick Fix for single-argument `Future.delayed(duration)`.

```dart
// Avoid
await Future.delayed(const Duration(milliseconds: 300));

// Prefer
await scope.sleep(const Duration(milliseconds: 300));
```

### `avoid_commander_creation_in_build` *(warning)*

Instantiating a `Commander` directly inside `build()` (including `CommanderScope.value(value: MyCommander())`) recreates state and leaks resources on every rebuild.

```dart
// Avoid
@override
Widget build(BuildContext context) {
  return CommanderScope.value(
    value: CounterCommander(),
    child: const CounterPage(),
  );
}

// Prefer
@override
Widget build(BuildContext context) {
  return CommanderScope<CounterCommander>(
    create: (_) => CounterCommander(),
    child: const CounterPage(),
  );
}
```

### `avoid_watch_or_select_in_callback` *(warning, Quick Fix ✅)*

Calling `context.watch<C>()`, `context.select(...)`, or `context.selectState(...)` inside UI callbacks (`onPressed`, `onTap`, `onChanged`, etc.) registers widget subscriptions outside the build phase. Includes an IDE Quick Fix converting `context.watch<C>()` → `context.commander<C>()`.

```dart
// Avoid
ElevatedButton(
  onPressed: () => context.watch<CartCommander>().dispatch(const CheckoutIntent()),
  child: const Text('Checkout'),
);

// Prefer
ElevatedButton(
  onPressed: () => context.commander<CartCommander>().dispatch(const CheckoutIntent()),
  child: const Text('Checkout'),
);
```
