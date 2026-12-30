# commander_lint

Official static analysis lint rules and IDE quick fixes for [`flutter_commander`](https://github.com/mtc-morethancode/flutter_commander), designed to catch common concurrency, lifecycle, rebuild, callback, and immutability mistakes for both humans and AI coding agents.

## Installation

Add `custom_lint` and `commander_lint` to your `dev_dependencies`:

```bash
flutter pub add --dev custom_lint commander_lint
```

Or add them directly to `pubspec.yaml`:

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

Run the checks from your terminal or CI:

```bash
dart run custom_lint
```

## Rules

| Rule | Severity | Quick Fix | Summary |
| :--- | :--- | :--- | :--- |
| `avoid_dispatch_in_commander_constructor` | WARNING | — | Avoid `dispatch()` / `dispatchSystem()` on `this` in a `Commander` constructor; move to `onInit()`. |
| `restart_command_missing_cancellation` | WARNING | — | Async `ExecutionPolicy.restart` commands (class & inline `on<I>`) should reference a `scope` cancellation helper. |
| `avoid_conditional_select_without_aspect_key` | WARNING | — | Pass an explicit `aspectKey:` when calling `select()` / `selectState()` inside conditionals or loops. |
| `avoid_in_place_state_mutation` | WARNING | — | Avoid mutating state or its nested collections/fields in place inside `CommandScope.updateState()`. |
| `prefer_sleep_in_restart_command` | INFO | Yes | Prefer `scope.sleep(...)` over `Future.delayed(...)` in `ExecutionPolicy.restart` commands and inline `on<I>` handlers. |
| `avoid_commander_creation_in_build` | WARNING | — | Avoid instantiating a `Commander` directly inside `build()` outside `create:` callbacks. |
| `avoid_watch_or_select_in_callback` | WARNING | Yes | Avoid `watch()`, `select()`, `selectState()`, or listening `CommanderScope.of()` inside UI event callbacks. |

---

### `avoid_dispatch_in_commander_constructor`

Calling `dispatch()` or `dispatchSystem()` synchronously on `this` (including `this..dispatch(...)`) inside a `Commander` constructor runs before subclass `late final` fields and listeners are ready. Cascaded calls to other instances (`otherCommander..dispatch(...)`) are allowed.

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

An `async` `Command` (or inline `on<I>(..., policy: ExecutionPolicy.restart)` / `onSystem<I>` registration) with `ExecutionPolicy.restart` should cooperatively handle cancellation using `scope.isCancelled`, `scope.throwIfCancelled`, `scope.race`, `scope.runCancellable`, `scope.sleep`, `scope.listen`, `scope.forEach`, `scope.attach`, `scope.cancellationToken`, or by passing `scope` / `scope.cancellationToken` to a helper function.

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

Mutating `s` or `s.<field>` in place inside `CommandScope.updateState((s) { ... })` — via collection mutators (`add`, `putIfAbsent`, `update`, `shuffle`, etc.) or direct field/index/increment assignments (`s.items[0] = x`, `s.count++`, `s.name = 'y'`) — corrupts `UndoRedoMixin` history and `select()` equality checks, even when returning `s.copyWith(...)`.

```dart
// Avoid
scope.updateState((s) {
  s.items.add(item);
  return s.copyWith(count: s.count + 1);
});

// Prefer
scope.updateState((s) {
  final next = List.of(s.items)..add(item);
  return s.copyWith(items: next, count: s.count + 1);
});
```

### `prefer_sleep_in_restart_command`

`Future.delayed(...)` cannot be cancelled when a command restarts, leaving dangling timers behind. Applies to both `Command` subclasses and inline `on<I>(..., policy: ExecutionPolicy.restart)` handlers.

**Quick Fix:** Automatically replaces single-argument `Future.delayed(duration)` with `<scope>.sleep(duration)`.

```dart
// Avoid
await Future.delayed(const Duration(milliseconds: 300));

// Prefer
await scope.sleep(const Duration(milliseconds: 300));
```

### `avoid_commander_creation_in_build`

Instantiating a `Commander` directly inside `build(BuildContext context)` — such as `final c = CounterCommander();`, `CommanderScope.value(value: CounterCommander(), ...)`, or `CommanderProvider.value(value: CounterCommander())` — creates a brand-new commander on every widget rebuild, discarding state and leaking resources.

```dart
// Avoid
@override
Widget build(BuildContext context) {
  return CommanderScope.value(
    value: CounterCommander(),
    child: const CounterView(),
  );
}

// Prefer
@override
Widget build(BuildContext context) {
  return CommanderScope<CounterCommander>(
    create: (_) => CounterCommander(),
    child: const CounterView(),
  );
}
```

### `avoid_watch_or_select_in_callback`

Calling `context.watch<C>()`, `context.select(...)`, `context.selectState(...)`, `CommanderScope.of<C>(context)` (with `listen: true` or omitted), `CommanderScope.select(...)`, or `CommanderScope.selectState(...)` inside UI event handlers (`onPressed`, `onTap`, `onChanged`, `onSubmitted`, etc.) subscribes to rebuilds outside `build()`.

**Quick Fix:** Automatically replaces `context.watch<C>()` with `context.commander<C>()`.

```dart
// Avoid
ElevatedButton(
  onPressed: () {
    context.watch<OrderCommander>().dispatch(const SubmitOrderIntent());
  },
  child: const Text('Submit'),
);

// Prefer
ElevatedButton(
  onPressed: () {
    context.commander<OrderCommander>().dispatch(const SubmitOrderIntent());
  },
  child: const Text('Submit'),
);
```
