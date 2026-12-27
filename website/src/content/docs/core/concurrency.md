---
title: Declarative Concurrency Control
description: Master ExecutionPolicy, debounce, throttle, RetryPolicy, CommandMiddleware, scope.race, scope.listen, and command chaining.
---

`flutter_commander` v2.0.0 handles asynchronous race conditions, double taps, debounced searches, throttling, retries, and sequential queues declaratively using **`ExecutionPolicy`**, **`debounce`**, **`throttle`**, **`retry` (`RetryPolicy`)**, and **`CommandMiddleware`**.

---

## The Execution Policies

Each isolated `Command` declares its concurrency policy via `policy` (lowercase enum values only in v2.0.0; uppercase aliases were removed):

| Policy | Behavior | Typical Use Case |
| :--- | :--- | :--- |
| `ExecutionPolicy.drop` | If currently executing, incoming intents are **immediately ignored**. | **Checkout / Submit Buttons**: Prevents duplicate charges. |
| `ExecutionPolicy.restart` | Cooperatively cancels active execution (via `CancellationToken`) and starts the new intent. | **Type-Ahead Live Search**: Cancels in-flight requests. |
| `ExecutionPolicy.queue` | Enqueues invocations in strict FIFO order. | **Analytics / Audit Log**: Preserves chronological order. |
| `ExecutionPolicy.concurrent` | Executes all invocations in parallel. *(Default)* | **Independent Data Queries / Downloads**. |

---

## 1. `ExecutionPolicy.drop` + Command Chaining (`scope.dispatch`)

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
      scope.dispatch(TrackAnalyticsIntent('order_completed:$orderId'));
    } catch (e) {
      scope.updateState((s) => s.copyWith(isCheckingOut: false));
      scope.emitSideEffect(ShowToastEffect('Payment failed: $e'));
    }
  }
}
```

---

## 2. `ExecutionPolicy.restart` + `debounce` + `scope.race`

```dart
class SearchProductsCommand
    extends Command<SearchProductsIntent, CartState, CartEffect> {
  final CatalogService _catalog;
  SearchProductsCommand(this._catalog);

  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Duration? get debounce => const Duration(milliseconds: 300);

  @override
  Future<void> execute(
    CommandScope<CartState, CartEffect> scope,
    SearchProductsIntent intent,
  ) async {
    final results = await scope.race(
      _catalog.search(intent.query, token: scope.cancellationToken),
    );
    scope.updateState((s) => s.copyWith(searchResults: results));
  }
}
```

---

## 3. `throttle`, `retry` (`RetryPolicy`) & `CommandMiddleware`

```dart
class RefreshFeedCommand extends Command<RefreshIntent, FeedState, FeedEffect> {
  @override
  Duration? get throttle => const Duration(seconds: 2);

  @override
  RetryPolicy? get retry => const RetryPolicy(
    maxAttempts: 3,
    delay: Duration(milliseconds: 500),
  );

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

Wrap cross-cutting logic (auth guards, timing, logging) with `CommandMiddleware`:

```dart
class AuthGuardMiddleware extends CommandMiddleware {
  const AuthGuardMiddleware(this.isAuthenticated);
  final bool Function() isAuthenticated;

  @override
  Future<void> call(
    CommandExecutionContext context,
    Future<void> Function() next,
  ) async {
    if (!isAuthenticated()) return;
    await next();
  }
}
```

---

## 4. Keyed Concurrency (`concurrencyKey`) & Execution Status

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

final isAdding = commander.isRunning<AddToCartCommand>('macbook-pro');
final activeCount = commander.activeExecutionCount;
final status = commander.executionStatus;
```

---

## 5. `scope.listen` Lifecycle Under `restart` & `dispose`

Subscriptions created via `scope.listen(...)` are retained by the command execution scope even after `execute()` returns:

* When a new intent triggers **`ExecutionPolicy.restart`**, the previous subscription is cancelled before the new run starts.
* When the owning `Commander` is **disposed**, all retained subscriptions are cancelled automatically.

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

Use `scope.dispatch(intent)` sparingly (**max 1 hop**) for independent follow-ups that belong in business logic rather than the UI:

* **Good fits:** keeping widgets dumb (e.g. `CheckoutCommand` dispatching a `queue` analytics intent or `concurrent` refresh) and post-success lifecycle triggers (`SignInCommand` → `LoadUserProfileIntent`).
* **Avoid:** multi-hop ping-pong chains (`CmdA → CmdB → CmdC`), splitting a single atomic transaction across multiple commands (extract a domain service instead), or assuming a `drop`/`throttle` target always executed.
* **Testing note:** Because `CommandScope.dispatch` validates the target intent at runtime against the commander's registry, always cover chained commands with `commanderTest` in addition to asserting `testScope.dispatchedIntents`.
