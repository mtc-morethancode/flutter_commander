# Two-Tier Testing Guide (`commander_test`) 🧪

In `flutter_commander` v2 (`v2.1` + `commander_test ^2.0.1`), all testing utilities live in a dedicated **`commander_test`** package so `test_api` and `matcher` are never pulled into production builds.

```bash
flutter pub add --dev commander_test
```

Import from:

```dart
import 'package:commander_test/commander_test.dart';
```

The package provides three core primitives:

1. **`commanderTest`**: Declarative end-to-end orchestrator tests with `fakeAsync` time control (`elapse`) and strict effect verification (`strictEffects`).
2. **`TestCommandScope`**: Isolated, synchronous, stream-free unit tests for individual `Command`s (including `dispatchedIntents`).
3. **`FakeCommander`**: Lightweight stub for widget tests without running real business logic.

---

## 1. Orchestrator Testing (`commanderTest`)

> **Note:** Use `expectStates:` (the v1 `expect:` alias was removed in v2.0).

```dart
import 'package:commander_test/commander_test.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MockPaymentService mockPaymentService;

  setUp(() {
    mockPaymentService = MockPaymentService();
  });

  commanderTest<CartCommander, CartIntent, CartState, CartEffect>(
    'emits checkout state and OrderConfirmedEffect on checkout',
    build: () => CartCommander(paymentService: mockPaymentService),
    seed: () => const CartState(items: ['MacBook Pro']),
    act: (commander) => commander.dispatch(const CheckoutIntent()),
    expectStates: () => [
      const CartState(items: ['MacBook Pro'], isCheckingOut: true),
      const CartState(items: [], isCheckingOut: false),
    ],
    expectEffects: () => [
      const OrderConfirmedEffect('ORD-777'),
    ],
    strictEffects: true,
    verify: (commander) {
      verify(() => mockPaymentService.pay(any())).called(1);
    },
  );
}
```

### Deterministic Time Control with `elapse` (`fakeAsync`)

Test `debounce`, `throttle`, and `RetryPolicy` backoff deterministically with zero wall-clock delays:

```dart
commanderTest<CartCommander, CartIntent, CartState, CartEffect>(
  'debounces live search queries by 300ms',
  build: () => CartCommander(catalogService: fakeCatalog),
  act: (commander) {
    commander.dispatch(const SearchProductsIntent('m'));
    commander.dispatch(const SearchProductsIntent('ma'));
    commander.dispatch(const SearchProductsIntent('mac'));
  },
  elapse: const Duration(milliseconds: 300),
  expectStates: () => [
    const CartState(searchResults: ['MacBook Pro']),
  ],
);
```

### Key Parameters of `commanderTest`

* `build`: Factory returning the `Commander` instance under test.
* `seed`: Optional initial state applied before `act`.
* `act`: Dispatches intents or invokes methods on the commander.
* `elapse`: Advances virtual clock time via `fakeAsync` for `debounce`, `throttle`, and `retry` timers.
* `wait`: Optional real async wait when testing genuine I/O futures.
* `skip`: Number of emitted states to skip before matching `expectStates`.
* `expectStates`: Expected chronological list of state transitions.
* `expectEffects`: Expected chronological list of emitted one-shot side effects.
* `strictEffects`: When `true`, fails the test if any unexpected side effect is emitted (including when `expectEffects` is omitted).
* `errors`: Expected thrown exceptions when verifying error boundaries.
* `verify`: Post-execution callback for mock verification.

---

## 2. Atomic Command Testing (`TestCommandScope`)

Test individual `Command` classes directly—synchronous, widget-free, and stream-free:

```dart
test('CheckoutCommand processes payment, clears cart, emits confirmation, and chains analytics', () async {
  final fakePayment = FakePaymentService(mockOrderId: 'ORD-777');
  final command = CheckoutCommand(fakePayment);

  final testScope = TestCommandScope<CartState, CartEffect>(
    const CartState(items: ['MacBook Pro', 'Mouse']),
  );

  await command.execute(testScope, const CheckoutIntent());

  // 1. Chronological state transitions:
  expect(testScope.states, [
    const CartState(items: ['MacBook Pro', 'Mouse'], isCheckingOut: true),
    const CartState(items: [], isCheckingOut: false),
  ]);

  // 2. Emitted one-shot side effects:
  expect(testScope.effects, [
    const OrderConfirmedEffect('ORD-777'),
  ]);

  // 3. Chained intents dispatched via scope.dispatch(...):
  expect(testScope.dispatchedIntents, [
    const TrackAnalyticsIntent('order_completed:ORD-777'),
  ]);
});
```

### Inspectable Properties on `TestCommandScope`

* `testScope.states`: All recorded state emissions.
* `testScope.effects`: All emitted one-shot side effects.
* `testScope.dispatchedIntents`: All follow-up intents triggered via `scope.dispatch(intent)`.
* `testScope.cancellationToken`: Inspect `isCancelled` or trigger `cancel()` to test cooperative cancellation with `scope.race`.

---

## 3. Widget Testing with `FakeCommander`

Stub a commander in widget tests to verify UI rendering, effect handling, and dispatched intents without executing real commands:

```dart
testWidgets('CartPage renders items and dispatches CheckoutIntent', (tester) async {
  final fake = FakeCommander<CartIntent, CartState, CartEffect>(
    const CartState(items: ['MacBook Pro']),
  );

  await tester.pumpWidget(
    MaterialApp(
      home: CommanderScope<CartCommander>.value(
        value: fake,
        child: const CartPage(),
      ),
    ),
  );

  await tester.tap(find.text('Complete Purchase'));
  expect(fake.dispatchedIntents, [const CheckoutIntent()]);

  // Simulate state & effect emissions from the fake:
  fake.emitEffect(const OrderConfirmedEffect('ORD-777'));
  await tester.pump();
});
```
