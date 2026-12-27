# Production Integration Recipes 🍳

Copy-paste-ready patterns for integrating **`flutter_commander` v2.1+** with the most common production Flutter stack (`go_router`, `dio`, `get_it`, infinite scroll pagination, and multi-step forms).

---

## 1. `go_router`: Auth Guards, Redirects & Navigation SideEffects

Because every `Commander` mixes in `ChangeNotifier` (and implements `Listenable`), it plugs directly into `GoRouter.refreshListenable` with zero adapters.

```dart
sealed class AuthIntent extends CommandIntent {
  const AuthIntent();
}

final class SignInIntent extends AuthIntent {
  final String email;
  final String password;
  const SignInIntent(this.email, this.password);
}

final class SignOutIntent extends AuthIntent {
  const SignOutIntent();
}

enum AuthStatus { unknown, unauthenticated, authenticated }

final class AuthState {
  final AuthStatus status;
  final String? userId;
  const AuthState({this.status = AuthStatus.unknown, this.userId});
}

sealed class AuthEffect {
  const AuthEffect();
}

final class ShowAuthErrorEffect extends AuthEffect {
  final String message;
  const ShowAuthErrorEffect(this.message);
}

class AuthCommander extends Commander<AuthIntent, AuthState, AuthEffect> {
  AuthCommander(AuthRepository repo) : super(const AuthState()) {
    bind(SignInCommand(repo));
    bind(SignOutCommand(repo));
  }
}
```

Wire `AuthCommander` into `GoRouter` once at app startup:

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

For imperative feature navigation (e.g., after checkout), emit a one-shot `SideEffect` and navigate inside `CommanderView.onEffect`:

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

Instead of letting stale HTTP requests finish and discarding the response, wire Dio's `CancelToken` directly into `scope.attach(...)`. When a new intent restarts the command—or when the user leaves the screen and the `Commander` disposes—the underlying socket request is aborted immediately.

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

Keep repositories and services in `get_it`, and scope feature `Commander` instances to their routes using `MultiCommanderScope` and `CommanderProvider` (with `lazy: true` for tabs or secondary flows).

```dart
final sl = GetIt.instance;

void configureDependencies() {
  // Core singletons
  sl.registerLazySingleton<Dio>(() => Dio(BaseOptions(baseUrl: 'https://api.example.com')));
  sl.registerLazySingleton<AuthRepository>(() => AuthRepository(sl<Dio>()));
  sl.registerLazySingleton<CartRepository>(() => CartRepository(sl<Dio>()));

  // App-wide singleton Commander
  sl.registerLazySingleton<AuthCommander>(
    () => AuthCommander(sl<AuthRepository>()),
    dispose: (c) => c.dispose(),
  );

  // Route-scoped factory Commander (reacts to AuthCommander sign-out)
  sl.registerFactory<CartCommander>(
    () => CartCommander(
      cartRepo: sl<CartRepository>(),
      authCommander: sl<AuthCommander>(),
    ),
  );
}
```

Inside `CartCommander`, subscribe to `AuthCommander` safely with `listenTo` (automatically cleaned up in `dispose()`):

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
```

Provide both cleanly in the widget tree:

```dart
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

Combine `ExecutionPolicy.drop` with leading-edge `throttle` on `LoadNextPageCommand` so rapid scroll bounces never trigger duplicate page requests, and use `CommanderViewMixin` to own the `ScrollController`.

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

Attach the `ScrollController` cleanly with `CommanderViewMixin`:

```dart
class FeedPage extends StatefulWidget {
  const FeedPage({super.key});

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage>
    with CommanderViewMixin<FeedPage, FeedCommander, FeedIntent, FeedState, FeedEffect> {
  final _scrollController = ScrollController();

  @override
  FeedIntent? get initialIntent => const LoadNextPageIntent();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 300) {
      dispatch(const LoadNextPageIntent());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: _scrollController,
      itemCount: state.items.length + (state.isLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == state.items.length) {
          return const Center(child: CircularProgressIndicator());
        }
        return FeedTile(item: state.items[index]);
      },
    );
  }
}
```

---

## 5. Multi-Step Forms & Drafts (`SavedStateMixin` + `UndoRedoMixin` + `CommandMiddleware`)

Combine `SavedStateMixin<I, S, E>`, `UndoRedoMixin<I, S, E>`, and a `CommandMiddleware` guard to build resilient wizards that survive app restarts, support Undo/Redo, and enforce cross-cutting validation/auth policies:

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

class CheckoutWizardCommander
    extends Commander<WizardIntent, WizardState, WizardEffect>
    with
        SavedStateMixin<WizardIntent, WizardState, WizardEffect>,
        UndoRedoMixin<WizardIntent, WizardState, WizardEffect> {
  CheckoutWizardCommander({
    required CheckoutService service,
    required AuthGuardMiddleware authGuard,
  }) : super(const WizardState(), middlewares: [authGuard]) {
    bind(UpdateAddressCommand());
    bind(SubmitWizardCommand(service));
    restoreStateSync();
  }

  @override
  String get savedStateKey => 'checkout_wizard_draft';

  @override
  Duration? get persistDebounce => const Duration(milliseconds: 250);

  @override
  bool shouldRecordState(WizardState oldState, WizardState newState) =>
      !newState.isSubmitting;

  @override
  Map<String, dynamic> stateToJson(WizardState state) => state.toJson();

  @override
  WizardState stateFromJson(Map<String, dynamic> json) =>
      WizardState.fromJson(json);
}
```
