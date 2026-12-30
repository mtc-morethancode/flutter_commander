# Static Analysis Guide (`commander_lint`) 🛡️

[`commander_lint`](https://pub.dev/packages/commander_lint) (published on `pub.dev` under `mtc-flutter.com`) is the official static analysis companion for `flutter_commander`, built on `custom_lint_builder`. It catches common concurrency, lifecycle, rebuild, and immutability mistakes directly in your IDE and CI—for both human engineers and AI coding agents.

---

## 1. Installation

Install `custom_lint` and `commander_lint` as dev dependencies:

```bash
flutter pub add --dev custom_lint commander_lint
```

Or add them directly to `pubspec.yaml`:

```yaml
dev_dependencies:
  custom_lint: ^0.8.1
  commander_lint: ^2.2.0
```

---

## 2. Enable in `analysis_options.yaml`

Enable the `custom_lint` analyzer plugin in your project's `analysis_options.yaml`:

```yaml
analyzer:
  plugins:
    - custom_lint
```

---

## 3. CLI & CI Usage

Run `commander_lint` from your terminal or CI pipeline alongside `dart analyze`:

```bash
dart run custom_lint
```

The command exits with a non-zero status code when warnings or errors are detected, making it easy to enforce in pull request checks.

---

## 4. Rule Reference

| Rule | Severity | Quick Fix | Summary |
| :--- | :---: | :---: | :--- |
| `avoid_dispatch_in_commander_constructor` | `WARNING` | — | Avoid `dispatch()` / `dispatchSystem()` in a `Commander` constructor; move to `onInit()`. |
| `restart_command_missing_cancellation` | `WARNING` | — | Async `ExecutionPolicy.restart` commands (class-based and inline `on<I>`) should reference a `scope` cancellation helper. |
| `avoid_conditional_select_without_aspect_key` | `WARNING` | — | Pass an explicit `aspectKey:` when calling `select()` / `selectState()` inside conditionals or loops. |
| `avoid_in_place_state_mutation` | `WARNING` | — | Avoid mutating state collections or fields in place inside `updateState()`. |
| `prefer_sleep_in_restart_command` | `INFO` | ✅ | Prefer `scope.sleep(...)` over `Future.delayed(...)` in `ExecutionPolicy.restart` commands. |
| `avoid_commander_creation_in_build` | `WARNING` | — | Avoid instantiating a `Commander` inside `build()`; provide it via `CommanderScope(create: ...)`. |
| `avoid_watch_or_select_in_callback` | `WARNING` | ✅ | Avoid `context.watch<C>()` / `context.select(...)` inside UI event callbacks; use `context.commander<C>()` or `context.dispatch<C, I>()`. |

---

### `avoid_dispatch_in_commander_constructor` (`WARNING`)

Calling `dispatch()` or `dispatchSystem()` synchronously inside a `Commander` constructor runs before subclass `late final` fields and listeners are initialized. Move startup dispatches into `onInit()`.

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

---

### `restart_command_missing_cancellation` (`WARNING`)

An `async` `Command` using `ExecutionPolicy.restart` should cooperatively handle cancellation via `isCancelled`, `throwIfCancelled`, `race`, `runCancellable`, `sleep`, `listen`, `forEach`, `attach`, or `cancellationToken`.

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

---

### `avoid_conditional_select_without_aspect_key` (`WARNING`)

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

---

### `avoid_in_place_state_mutation` (`WARNING`)

Mutating `s` (or `s.<field>`) in place and returning `s` directly inside `updateState((s) { ... })` keeps `identical(oldState, newState) == true`, skipping listener notifications and corrupting Undo/Redo history.

```dart
// Avoid
scope.updateState((s) {
  s.items.add(item);
  return s;
});

// Prefer
scope.updateState((s) => s.copyWith(items: [...s.items, item]));
```

---

### `prefer_sleep_in_restart_command` (`INFO`, Quick Fix ✅)

`Future.delayed(...)` cannot be cancelled when an `ExecutionPolicy.restart` command restarts, leaving dangling timers behind. Use `scope.sleep(...)` instead (supports IDE auto-fix for single-argument `Future.delayed(duration)`).

```dart
// Avoid
await Future.delayed(const Duration(milliseconds: 300));

// Prefer
await scope.sleep(const Duration(milliseconds: 300));
```

---

### `avoid_commander_creation_in_build` (`WARNING`)

Instantiating a `Commander` directly inside `build()` (including `CommanderScope.value(value: MyCommander())`) recreates state and leaks resources on every widget rebuild. Provide commanders via `CommanderScope(create: ...)` or `CommanderProvider(create: ...)`.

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

---

### `avoid_watch_or_select_in_callback` (`WARNING`, Quick Fix ✅)

Calling `context.watch<C>()`, `context.select(...)`, `context.selectState(...)`, or `CommanderScope.of<C>(context)` inside UI event callbacks (`onPressed`, `onTap`, `onChanged`, etc.) registers widget rebuild dependencies outside the build phase. Use `context.commander<C>()` or `context.dispatch<C, I>()` instead (includes an IDE Quick Fix converting `context.watch<C>()` → `context.commander<C>()`).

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
