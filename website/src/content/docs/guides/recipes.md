---
title: Production Integration Recipes
description: Copy-paste-ready patterns for integrating flutter_commander with go_router, dio, get_it, infinite scroll pagination, and multi-step forms.
---

Copy-paste-ready patterns for integrating **`flutter_commander` v2.1+** with the most common production Flutter stack (`go_router`, `dio`, `get_it`, infinite scroll pagination, and multi-step forms).

---

## 1. `go_router`: Auth Guards, Redirects & Navigation SideEffects

Because every `Commander` mixes in `ChangeNotifier` (and implements `Listenable`), it plugs directly into `GoRouter.refreshListenable` with zero adapters.

```dart
GoRouter createRouter(AuthCommander authCommander) {
  return GoRouter(
    initialLocation: '/home',
    // Automatically re-runs `redirect` whenever AuthCommander state changes:
    refreshListenable: authCommander,
    redirect: (context, routerState) {
      final isLoggedIn = authCommander.state.status == AuthStatus.authenticated;
      final isLoggingIn = routerState.matchedLocation == '/login';

      if (!isLoggedIn && !isLoggingIn) return '/login';
      if (isLoggedIn && isLoggingIn) return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const LoginPage()),
      GoRoute(path: '/home', builder: (_, __) => const HomePage()),
      GoRoute(
        path: '/orders/:id',
        builder: (_, state) => OrderDetailPage(
          orderId: state.pathParameters['id']!,
        ),
      ),
    ],
  );
}
```

For imperative navigation after a business action, emit a one-shot `SideEffect` and navigate inside `CommanderView.onEffect`:

```dart
@override
void onEffect(BuildContext context, ShopEffect effect) {
  switch (effect) {
    case OrderConfirmedEffect(:final orderId):
      context.go('/orders/$orderId');
    case ShowSnackbarEffect(:final message):
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
  }
}
```

---

## 2. `dio` + `ExecutionPolicy.restart`: True HTTP Request Cancellation & Retries

Wire Dio's `CancelToken` directly into `scope.attach(...)` so restarts and commander disposal abort the underlying HTTP request immediately:

```dart
class SearchCatalogCommand
    extends Command<SearchCatalogIntent, CatalogState, CatalogEffect> {
  final Dio _dio;
  const SearchCatalogCommand(this._dio);

  @override
  ExecutionPolicy get policy => ExecutionPolicy.restart;

  @override
  Duration? get debounce => const Duration(milliseconds: 300);

  @override
  RetryPolicy? get retry => RetryPolicy(
        maxAttempts: 3,
        initialDelay: const Duration(milliseconds: 250),
        shouldRetry: (error, attempt) =>
            error is DioException &&
            error.type != DioExceptionType.cancel &&
            (error.response?.statusCode ?? 500) >= 500,
      );

  @override
  Future<void> execute(
    CommandScope<CatalogState, CatalogEffect> scope,
    SearchCatalogIntent intent,
  ) async {
    final query = intent.query.trim();
    if (query.isEmpty) {
      scope.updateState((s) => s.copyWith(results: const [], isSearching: false));
      return;
    }

    scope.updateState((s) => s.copyWith(query: query, isSearching: true));

    final dioCancelToken = CancelToken();
    final detach = scope.attach(() {
      if (!dioCancelToken.isCancelled) {
        dioCancelToken.cancel('Cancelled by ExecutionPolicy.restart');
      }
    });

    try {
      final response = await scope.race(
        _dio.get<List<dynamic>>(
          '/products',
          queryParameters: {'q': query},
          cancelToken: dioCancelToken,
        ),
      );
      final items = (response.data ?? const [])
          .map((e) => Product.fromJson(e as Map<String, dynamic>))
          .toList();

      scope.updateState((s) => s.copyWith(results: items, isSearching: false));
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel || scope.isCancelled) return;
      scope.updateState((s) => s.copyWith(isSearching: false));
      scope.emitSideEffect(ShowErrorEffect('Search failed: ${e.message}'));
    } finally {
      detach();
    }
  }
}
```

---

## 3. `get_it` / `injectable`: Dependency Injection & Cross-Commander Wiring

Keep repositories in `get_it`, compose commanders with `MultiCommanderScope` / `CommanderProvider(lazy: true)`, and react across commanders using `listenTo`:

```dart
class CartCommander extends Commander<CartIntent, CartState, CartEffect> {
  CartCommander({
    required CartRepository cartRepo,
    required AuthCommander authCommander,
  }) : super(const CartState()) {
    bind(AddItemCommand(cartRepo));
    bind(ClearCartCommand());

    // Automatically unsubscribes when CartCommander is disposed:
    listenTo(authCommander, (previous, current) {
      if (current.status == AuthStatus.unauthenticated) {
        dispatch(const ClearCartIntent());
      }
    });
  }
}

MultiCommanderScope(
  scopes: [
    CommanderProvider<AuthCommander>.value(value: sl<AuthCommander>()),
    CommanderProvider<CartCommander>(
      create: (_) => sl<CartCommander>(),
      lazy: true,
    ),
  ],
  child: const AppShell(),
);
```

---

## 4. Infinite Scroll Pagination (`drop` + `throttle` + `CommanderViewMixin`)

Combine `ExecutionPolicy.drop` with leading-edge `throttle` on `LoadNextPageCommand` and own the `ScrollController` with `CommanderViewMixin`:

```dart
class LoadNextPageCommand
    extends Command<LoadNextPageIntent, FeedState, FeedEffect> {
  final FeedRepository _repo;
  const LoadNextPageCommand(this._repo);

  @override
  ExecutionPolicy get policy => ExecutionPolicy.drop;

  @override
  Duration? get throttle => const Duration(milliseconds: 500);

  @override
  Future<void> execute(
    CommandScope<FeedState, FeedEffect> scope,
    LoadNextPageIntent intent,
  ) async {
    if (!scope.state.hasMore) return;

    scope.updateState((s) => s.copyWith(isLoadingMore: true));
    final nextPage = scope.state.page + 1;
    final batch = await scope.race(_repo.fetchPage(nextPage));

    scope.updateState(
      (s) => s.copyWith(
        items: [...s.items, ...batch.items],
        page: nextPage,
        hasMore: batch.hasMore,
        isLoadingMore: false,
      ),
    );
  }
}
```

---

## 5. Multi-Step Forms & Drafts (`SavedStateMixin` + `UndoRedoMixin` + `CommandMiddleware`)

Compose `SavedStateMixin<I, S, E>`, `UndoRedoMixin<I, S, E>`, and a `CommandMiddleware` guard to build wizards that persist drafts automatically, support Undo/Redo, and enforce cross-cutting rules:

```dart
class AuthGuardMiddleware extends CommandMiddleware {
  final bool Function() isAuthenticated;
  final void Function() onUnauthorized;
  const AuthGuardMiddleware({
    required this.isAuthenticated,
    required this.onUnauthorized,
  });

  @override
  FutureOr<void> intercept(
    CommandExecutionContext<dynamic, dynamic> context,
    FutureOr<void> Function() next,
  ) {
    if (context.intent is SubmitWizardIntent && !isAuthenticated()) {
      onUnauthorized();
      return null; // Short-circuits execution
    }
    return next();
  }
}
```

See the full source recipes in [`doc/recipes.md`](https://github.com/mtc-morethancode/flutter_commander/blob/main/doc/recipes.md).
