# Declarative Concurrency, Middleware & Resilience ⚡

In modern Flutter applications, managing asynchronous race conditions, rapid button taps, debounced searches, rate limits, retries, and sequential queues often leads to brittle stream pipelines or bloated state machines.

`flutter_commander` v2.1 solves these concerns declaratively at the command level using **`ExecutionPolicy`**, **`debounce`**, **`throttle`**, **`retry` (`RetryPolicy`)**, and **`CommandMiddleware`**.

---

## The Execution Policies

Each isolated `Command` declares its concurrency policy via the `policy` getter (lowercase enum values only in v2; uppercase aliases `DROP`/`RESTART`/`QUEUE`/`CONCURRENT` were removed in v2.0):

| Policy | Behavior | Typical Use Case |
| :--- | :--- | :--- |
| `ExecutionPolicy.drop` | If the command is currently executing, incoming intents of this type are **immediately ignored**. | **Checkout / Submit Buttons**: Prevents duplicate charges from double-tapping. |
| `ExecutionPolicy.restart` | Cooperatively cancels the active execution (via `CancellationToken`) and starts the new intent. | **Type-Ahead Live Search**: Cancels in-flight HTTP requests as the user types. |
| `ExecutionPolicy.queue` | Enqueues invocations in strict FIFO order, executing them sequentially one by one. | **Analytics / Audit Log**: Guarantees telemetry events are sent in exact chronological order. |
| `ExecutionPolicy.concurrent` | Executes all invocations in parallel without blocking or dropping. *(Default)* | **Independent Data Queries / Image Downloads**. |

---

## 1. `ExecutionPolicy.drop` (Double-Tap Prevention)

```dart
class CheckoutCommand extends Command<CheckoutIntent, CartState, CartEffect> {
  final PaymentService _paymentService;
  CheckoutCommand(this._paymentService);

  @override
  ExecutionPolicy get policy => ExecutionPolicy.drop;

  @override
  Future<void> execute(
    CommandScope<CartState, CartEffect> scope,
    CheckoutIntent intent,
  ) async {
    scope.updateState((s) => s.copyWith(isCheckingOut: true));
    try {
      final orderId = await _paymentService.pay(scope.state.items);
      scope.updateState((s) => s.copyWith(isCheckingOut: false, items: const []));
      scope.emitSideEffect(OrderConfirmedEffect(orderId));
      // Chain a follow-up intent directly from the command:
      scope.dispatch(TrackAnalyticsIntent('order_completed:$orderId'));
    } catch (e) {
      scope.updateState((s) => s.copyWith(isCheckingOut: false));
      scope.emitSideEffect(ShowToastEffect('Payment failed: $e'));
    }
  }
}
```

---

## 2. `ExecutionPolicy.restart` + `debounce` (Live Search)

Pairing `restart` with `debounce` creates a responsive type-ahead search with cooperative cancellation:

```dart
class SearchProductsCommand
    extends Command<SearchProductsIntent, CartState, CartEffect> {
  final CatalogService _catalog;
  SearchProductsCommand(this._catalog);

  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  // Wait for 300ms of inactivity before firing:
  @override
  Duration? get debounce => const Duration(milliseconds: 300);

  @override
  Future<void> execute(
    CommandScope<CartState, CartEffect> scope,
    SearchProductsIntent intent,
  ) async {
    // Race the future against cooperative cancellation:
    final results = await scope.race(
      _catalog.search(intent.query, token: scope.cancellationToken),
    );
    scope.updateState((s) => s.copyWith(searchResults: results));
  }
}
```

---

## 3. `throttle` & `retry` (`RetryPolicy`)

### Throttling Rapid Events

Use `throttle` to execute immediately on the first invocation and ignore subsequent calls until the cooldown elapses (ideal for refresh buttons, scroll pagination, or haptic events):

```dart
class RefreshFeedCommand extends Command<RefreshIntent, FeedState, FeedEffect> {
  @override
  Duration? get throttle => const Duration(seconds: 2);

  @override
  Future<void> execute(
    CommandScope<FeedState, FeedEffect> scope,
    RefreshIntent intent,
  ) async {
    final items = await _repo.fetchLatest();
    scope.updateState((s) => s.copyWith(items: items));
  }
}
```

### Automatic Retries with `RetryPolicy`

Configure declarative retries with backoff directly on commands that talk to flaky networks:

```dart
class SyncOrdersCommand extends Command<SyncOrdersIntent, CartState, CartEffect> {
  @override
  RetryPolicy? get retry => const RetryPolicy(
    maxAttempts: 3,
    delay: Duration(milliseconds: 500),
  );

  @override
  Future<void> execute(
    CommandScope<CartState, CartEffect> scope,
    SyncOrdersIntent intent,
  ) async {
    await _api.syncOrders();
  }
}
```

---

## 4. Granular Keyed Concurrency (`concurrencyKey`)

Scope an `ExecutionPolicy` per entity ID (e.g., dropping duplicate taps on the **same product** while allowing different products in parallel):

```dart
class AddToCartCommand extends Command<AddToCartIntent, CartState, CartEffect> {
  @override
  ExecutionPolicy get policy => ExecutionPolicy.drop;

  @override
  Object? concurrencyKey(AddToCartIntent intent) => intent.productId;

  @override
  Future<void> execute(
    CommandScope<CartState, CartEffect> scope,
    AddToCartIntent intent,
  ) async {
    await scope.sleep(const Duration(milliseconds: 200));
    scope.updateState((s) => s.copyWith(items: [...s.items, intent.productId]));
    scope.emitSideEffect(ShowToastEffect('Product ${intent.productId} added'));
  }
}
```

Check whether a command (optionally for a specific key) is currently active:

```dart
final isAddingMacBook = commander.isRunning<AddToCartCommand>('macbook-pro');
final activeCount = commander.activeExecutionCount;
final status = commander.executionStatus;
```

---

## 5. `ExecutionPolicy.queue` (Ordered Telemetry Sync)

Guarantees sequential FIFO execution:

```dart
class TrackAnalyticsCommand
    extends Command<TrackAnalyticsIntent, CartState, CartEffect> {
  final AnalyticsService _analytics;
  TrackAnalyticsCommand(this._analytics);

  @override
  ExecutionPolicy get policy => ExecutionPolicy.queue;

  @override
  Future<void> execute(
    CommandScope<CartState, CartEffect> scope,
    TrackAnalyticsIntent intent,
  ) async {
    await _analytics.logEvent(intent.event);
  }
}
```

---

## 6. `CommandMiddleware` Pipeline

Intercept, wrap, guard, or short-circuit command executions cleanly with `CommandMiddleware`:

```dart
class AuthGuardMiddleware extends CommandMiddleware {
  const AuthGuardMiddleware(this.isAuthenticated);
  final bool Function() isAuthenticated;

  @override
  Future<void> call(
    CommandExecutionContext context,
    Future<void> Function() next,
  ) async {
    if (!isAuthenticated()) {
      return; // Short-circuit command execution
    }
    await next();
  }
}
```

---

## 7. Cooperative Cancellation & `CommandScope` Utilities

| Method / Getter | Description |
| :--- | :--- |
| `scope.isCancelled` | `true` once cancellation has been requested (via `restart` or `dispose`). |
| `scope.throwIfCancelled()` | Throws `CancellationException` immediately if cancelled. |
| `scope.race(future)` | Races `future` against cancellation; replaces v1's removed `withCancellation`. Immediately throws `CancellationException` if cancelled without waiting for `future`. |
| `scope.runCancellable(fn)` | Runs sync or async computation, racing async futures against cancellation. |
| `scope.sleep(duration)` | Cancellable delay that aborts immediately on cancellation. |
| `scope.dispatch(intent)` | Chains a follow-up intent through the owning commander (recorded in `TestCommandScope.dispatchedIntents` during tests). |
| `scope.listen(stream, ...)` | Subscribes to a stream while **retaining the subscription for the active command lifetime**, automatically cancelling it on `restart` or commander `dispose`. |
| `scope.forEach(stream, onData: ...)` | Consumes a stream until completed or cancelled, cleaning up automatically. |
| `scope.attach(onCancel)` | Registers a teardown callback invoked when the command is cancelled. |

### `scope.listen` Lifecycle Under `restart` and `dispose`

Unlike manual `StreamSubscription` fields that are easy to leak, subscriptions created via `scope.listen(...)` are owned by the command execution scope:

* The subscription stays **retained and active** even after `execute()` returns (so you do not need to block the command runner with `await`).
* When a new intent triggers **`ExecutionPolicy.restart`**, the previous subscription is automatically cancelled before the new execution begins.
* When the owning `Commander` is **disposed**, all active `scope.listen` subscriptions are automatically cancelled.

```dart
class StreamStockQuotesCommand
    extends Command<WatchQuotesIntent, StockState, StockEffect> {
  final StockRepository _repository;
  StreamStockQuotesCommand(this._repository);

  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Future<void> execute(
    CommandScope<StockState, StockEffect> scope,
    WatchQuotesIntent intent,
  ) async {
    scope.listen<StockQuote>(
      _repository.quoteStream(intent.symbol),
      onData: (quote) {
        scope.updateState((s) => s.copyWith(currentPrice: quote.price));
      },
      onError: (error) {
        scope.emitSideEffect(ShowToastEffect('Stock feed error: $error'));
      },
    );
  }
}
```

### Command Chaining Best Practices (`scope.dispatch`)

`scope.dispatch(intent)` is intentionally designed for **focused, single-hop follow-ups**—not as a general replacement for domain services:

* **Use it when:**
  * Moving multi-intent orchestration out of widgets (e.g. `SearchProductsCommand` dispatching `TrackAnalyticsIntent` instead of the UI dispatching both from `TextField.onChanged`).
  * Triggering a secondary command that needs its **own `ExecutionPolicy`** (e.g. a `drop` checkout command triggering a `queue` analytics log or a `concurrent` background refresh).
  * Starting a post-success lifecycle follow-up (e.g. `SignInCommand` → `LoadUserProfileIntent`).
* **Avoid it when:**
  * Building multi-hop "ping-pong" chains (`CmdA → CmdB → CmdC → CmdD`) that obscure control flow or risk infinite cycles.
  * Splitting a single atomic business transaction across multiple commands—put shared multi-step domain logic in a domain service/use-case invoked by one `Command`.
  * Assuming `await scope.dispatch(...)` always mutated state—if the target command uses `ExecutionPolicy.drop` or `throttle`, the follow-up may have been dropped cleanly.
* **Testing & type-safety note:** `CommandScope.dispatch` accepts `CommandIntent` (resolved against the owning commander's registry at runtime) to keep `CommandScope<S, E>` ergonomic without a third generic parameter. Always verify chained flows with `commanderTest` in addition to asserting `testScope.dispatchedIntents` in isolated command unit tests.
