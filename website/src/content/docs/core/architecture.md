---
title: Architecture & Core Concepts
description: Deep dive into unidirectional MVI flow, strictly typed intents, SimpleCommander, CommanderView, CommanderViewMixin, and MultiCommanderScope.
---

`flutter_commander` v2.0.0 is built on a clean unidirectional **MVI (Model-View-Intent)** + **Command Pattern** architecture with strictly typed intents, composable middleware, and zero code generation.

```
[ User Interaction ] ───> [ I extends CommandIntent ]
                                    │
                                    ▼
                           [ CommandRunner ]
                   (ExecutionPolicy + Middleware +
                    Debounce / Throttle / Retry)
                                    │
                                    ▼
                               [ Command ]
                        (Isolated Single Use-Case)
                               /         \
                              /           \
                             ▼             ▼
                        [ State ]    [ SideEffect ]
                       (Persistent)    (One-Shot)
```

---

## 1. Domain: State, SideEffects & Strictly Typed Intents

State holds exclusively persistent presentation data. Ephemeral events such as navigation, SnackBars, and modal dialogs travel through a dedicated broadcast channel of **SideEffects**.

In v2.0.0, define a `sealed` base intent class per feature so invalid dispatches are caught at compile time:

```dart
// Immutable Presentation State
class CartState {
  final List<String> items;
  final List<String> searchResults;
  final bool isCheckingOut;
  final bool isVip;

  const CartState({
    this.items = const [],
    this.searchResults = const [],
    this.isCheckingOut = false,
    this.isVip = false,
  });

  int get itemCount => items.length;

  CartState copyWith({
    List<String>? items,
    List<String>? searchResults,
    bool? isCheckingOut,
    bool? isVip,
  }) => CartState(
    items: items ?? this.items,
    searchResults: searchResults ?? this.searchResults,
    isCheckingOut: isCheckingOut ?? this.isCheckingOut,
    isVip: isVip ?? this.isVip,
  );
}

// One-Shot SideEffects (SnackBars, Navigation, Dialogs)
sealed class CartEffect {
  const CartEffect();
}

class ShowToastEffect extends CartEffect {
  final String message;
  const ShowToastEffect(this.message);
}

class OrderConfirmedEffect extends CartEffect {
  final String orderId;
  const OrderConfirmedEffect(this.orderId);
}

// Strictly Typed User Intent Hierarchy
sealed class CartIntent extends CommandIntent {
  const CartIntent();
}

class AddToCartIntent extends CartIntent {
  final String productId;
  const AddToCartIntent(this.productId);
}

class SearchProductsIntent extends CartIntent {
  final String query;
  const SearchProductsIntent(this.query);
}

class CheckoutIntent extends CartIntent {
  const CheckoutIntent();
}

class TrackAnalyticsIntent extends CartIntent {
  final String event;
  const TrackAnalyticsIntent(this.event);
}

class ToggleVipIntent extends CartIntent {
  const ToggleVipIntent();
}
```

---

## 2. Orchestrating with `Commander<I, S, E>`

```dart
class CartCommander extends Commander<CartIntent, CartState, CartEffect> {
  CartCommander({
    required PaymentService paymentService,
    required CatalogService catalogService,
    required AnalyticsService analyticsService,
    required AuthCommander authCommander,
  }) : super(
         const CartState(),
         interceptors: const [LoggingCommandInterceptor()],
         middleware: [const TimingMiddleware()],
       ) {
    bind(CheckoutCommand(paymentService));
    bind(SearchProductsCommand(catalogService));
    bind(AddToCartCommand());
    bind(TrackAnalyticsCommand(analyticsService));

    on<ToggleVipIntent>((scope, intent) {
      scope.updateState((s) => s.copyWith(isVip: !s.isVip));
    });

    listenTo(authCommander, (authState) {
      if (!authState.isAuthenticated) {
        updateState((s) => const CartState());
      }
    });

    listenEffects(authCommander, (effect) {
      if (effect is SessionExpiredEffect) {
        emitSideEffect(const ShowToastEffect('Session expired — cart reset'));
      }
    });
  }

  // Safe post-construction hook: can safely dispatch() and access `late final` fields
  @override
  void onInit() {
    super.onInit();
    dispatch(const TrackAnalyticsIntent('cart_opened'));
  }

  @override
  void onError(Object error, StackTrace stackTrace, CommandIntent intent) {
    emitSideEffect(ShowToastEffect('An unexpected error occurred: $error'));
  }
}
```

For side-effect-free features, extend **`SimpleCommander<I, S>`** and pair it with **`SimpleCommanderView<C, I, S>`**.

---

## 3. Reactive Flutter UI Integration

### Widget & Extension Selection Guide

| Widget / Extension | Purpose | Generics | Rebuilds On |
| :--- | :--- | :---: | :--- |
| `CommanderScope<C>` | Provide and manage a `Commander` lifecycle (`lazy: true` supported) | 1 (`C`) | Commander instance swap |
| `MultiCommanderScope` + `CommanderProvider` | Provide multiple commanders without nested scope pyramids | — | Provider swap |
| `CommanderView<C, I, S, E>` | **Recommended for stateless screens**: Combines state, side-effects, and rebuild filtering | 4 (`C, I, S, E`) | State mutation (or via `shouldRebuild`) |
| `SimpleCommanderView<C, I, S>` | Streamlined screen view for `SimpleCommander<I, S>` | 3 (`C, I, S`) | State mutation |
| `CommanderViewMixin<W, C, I, S, E>` | **Recommended for `StatefulWidget` screens** owning local controllers | 5 (`W, C, I, S, E`) | State mutation (or via `shouldRebuild`) |
| `context.watch<C>()` | Subscribe to a commander and rebuild on any state change | 1 (`C`) | State mutation |
| `context.select((C c) => c.state.slice)` | Read and subscribe to a granular slice with type inference | 0 (or 2: `C, R`) | Value equality (`==`) of slice |
| `CommanderSelector<C, S, R>` | Declarative widget alternative to isolate rebuilds based on slice `R` | 3 (`C, S, R`) | Value equality (`==`) of `R` |
| `CommanderStateBuilder<C, S>` | Rebuild an isolated child sub-tree when state updates | 2 (`C, S`) | Any state mutation (or via `buildWhen`) |
| `CommanderListener<C, E>` | Standalone side-effect execution with optional `bufferWhileInactive` | 2 (`C, E`) | Never (side-effects stream only) |
| `context.commander<C>().dispatch(intent)` | Strictly typed intent dispatch (compile-time checked to `I`) | 1 (`C`) | Never |
| `context.dispatch<C, I>(intent)` | Shorthand typed dispatch from any `BuildContext` | 2 (`C, I`) | Never |
| `context.undo<C>()` / `context.redo<C>()` | Trigger undo/redo on a commander mixing `UndoRedoMixin` | 1 (`C`) | Never |

### Scoping Multiple Commanders (`MultiCommanderScope`)

```dart
MultiCommanderScope(
  providers: [
    CommanderProvider<AuthCommander>(create: (_) => AuthCommander()),
    CommanderProvider<CartCommander>(
      create: (context) => CartCommander(
        paymentService: PaymentService(),
        catalogService: CatalogService(),
        analyticsService: AnalyticsService(),
        authCommander: context.commander<AuthCommander>(),
      ),
      lazy: true,
    ),
  ],
  child: const CartPage(),
);
```

### Stateless Screen (`CommanderView`)

```dart
class CartPage
    extends CommanderView<CartCommander, CartIntent, CartState, CartEffect> {
  const CartPage({super.key});

  @override
  void onEffect(BuildContext context, CartEffect effect) {
    switch (effect) {
      case ShowToastEffect(:final message):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      case OrderConfirmedEffect(:final orderId):
        Navigator.of(context).pushNamed('/order-success/$orderId');
    }
  }

  @override
  bool shouldRebuild(CartState previous, CartState current) {
    return previous.items != current.items ||
        previous.searchResults != current.searchResults ||
        previous.isCheckingOut != current.isCheckingOut;
  }

  @override
  Widget build(BuildContext context, CartState state) {
    final commander = context.commander<CartCommander>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Commander Store'),
        actions: const [CartBadge()],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(labelText: 'Search products'),
              onChanged: (query) =>
                  commander.dispatch(SearchProductsIntent(query)),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView.builder(
                itemCount: state.searchResults.length,
                itemBuilder: (context, index) {
                  final item = state.searchResults[index];
                  return ListTile(
                    title: Text(item),
                    trailing: IconButton(
                      icon: const Icon(Icons.add_shopping_cart),
                      onPressed: () =>
                          context.dispatch<CartCommander, CartIntent>(
                            AddToCartIntent(item),
                          ),
                    ),
                  );
                },
              ),
            ),
            ElevatedButton(
              onPressed: state.isCheckingOut
                  ? null
                  : () => commander.dispatch(const CheckoutIntent()),
              child: state.isCheckingOut
                  ? const CircularProgressIndicator.adaptive()
                  : const Text('Complete Purchase'),
            ),
          ],
        ),
      ),
    );
  }
}

class CartBadge extends StatelessWidget {
  const CartBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final count = context.select((CartCommander c) => c.state.itemCount);
    return Badge(
      label: Text('$count'),
      isLabelVisible: count > 0,
      child: const Icon(Icons.shopping_cart_outlined),
    );
  }
}
```

### Stateful Screen with Controllers (`CommanderViewMixin`)

```dart
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage>
    with CommanderViewMixin<SearchPage, CartCommander, CartIntent, CartState, CartEffect> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget buildView(BuildContext context, CartState state) {
    return TextField(
      controller: _searchController,
      onChanged: (q) =>
          context.commander<CartCommander>().dispatch(SearchProductsIntent(q)),
    );
  }
}
```

---

## 4. Enterprise Reliability Built-In

* **Cold-Start Effect Buffering**: Side effects emitted before the first listener attaches are buffered in a 32-element FIFO queue and flushed automatically.
* **Mounted Context Guard**: `CommanderView`, `CommanderViewMixin`, and `CommanderListener` verify `context.mounted` before invoking `onEffect`.
* **Safe Post-Construction `onInit()`**: Runs after field initialization completes so `dispatch()` and `late final` fields work safely.
* **Dynamic Scope Swapping**: `CommanderScope.dependOnCommander` tracks instance identity for immediate resubscription on runtime swaps.
