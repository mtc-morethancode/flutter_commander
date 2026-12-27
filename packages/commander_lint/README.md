# commander_lint

Official static analysis lint rules for [`flutter_commander`](https://github.com/mtc-morethancode/flutter_commander), designed to catch common concurrency, lifecycle, rebuild, and immutability mistakes for both humans and AI coding agents.

## Installation

Add `custom_lint` and `commander_lint` to your `dev_dependencies`:

```bash
flutter pub add --dev custom_lint commander_lint
```

Or add them directly to `pubspec.yaml`:

```yaml
dev_dependencies:
  custom_lint: ^0.8.1
  commander_lint: ^2.1.1
```

Enable the `custom_lint` analyzer plugin in `analysis_options.yaml`:

```yaml
analyzer:
  plugins:
    - custom_lint
```

Run the checks from your terminal or CI:

```bash
dart run custom_lint
```

## Rules

| Rule | Severity | Summary |
| :--- | :--- | :--- |
| `avoid_dispatch_in_commander_constructor` | WARNING | Avoid `dispatch()` / `dispatchSystem()` in a `Commander` constructor; move to `onInit()`. |
| `restart_command_missing_cancellation` | WARNING | Async `ExecutionPolicy.restart` commands should reference a `CommandScope` cancellation helper. |
| `avoid_conditional_select_without_aspect_key` | WARNING | Pass an explicit `aspectKey:` when calling `select()` / `selectState()` inside conditionals or loops. |
| `avoid_in_place_state_mutation` | WARNING | Avoid mutating state collections in place and returning the same instance in `updateState()`. |
| `prefer_sleep_in_restart_command` | INFO | Prefer `scope.sleep(...)` over `Future.delayed(...)` in `ExecutionPolicy.restart` commands. |

---

### `avoid_dispatch_in_commander_constructor`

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

### `restart_command_missing_cancellation`

An `async` `Command` with `ExecutionPolicy.restart` should cooperatively handle cancellation using `isCancelled`, `throwIfCancelled`, `race`, `runCancellable`, `sleep`, `listen`, `forEach`, `attach`, or `cancellationToken`.

```dart
// Avoid
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(CommandScope<SearchState, SearchEffect> scope, SearchIntent intent) async {
    final results = await repo.search(intent.query);
    scope.updateState((s) => s.copyWith(results: results));
  }
}

// Prefer
class SearchCommand extends Command<SearchIntent, SearchState, SearchEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(CommandScope<SearchState, SearchEffect> scope, SearchIntent intent) async {
    final results = await scope.race(repo.search(intent.query));
    scope.updateState((s) => s.copyWith(results: results));
  }
}
```

### `avoid_conditional_select_without_aspect_key`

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

### `avoid_in_place_state_mutation`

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

### `prefer_sleep_in_restart_command`

`Future.delayed(...)` cannot be cancelled when a command restarts, leaving dangling timers behind.

```dart
// Avoid
await Future.delayed(const Duration(milliseconds: 300));

// Prefer
await scope.sleep(const Duration(milliseconds: 300));
```
