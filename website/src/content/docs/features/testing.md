---
title: Two-Tier Testing Guide
description: Test with package:commander_test — commanderTest (elapse, strictEffects), TestCommandScope (dispatchedIntents), and FakeCommander.
---

In `flutter_commander` v2.0.0, all testing utilities live in a dedicated **`commander_test`** dev package so `test_api` and `matcher` are excluded from production builds:

```bash
flutter pub add --dev commander_test
```

```dart
import 'package:commander_test/commander_test.dart';
```

1. **`commanderTest`**: Declarative orchestrator contracts with `fakeAsync` time control (`elapse`) and `strictEffects`.
2. **`TestCommandScope`**: Isolated, synchronous, stream-free command tests with `dispatchedIntents`.
3. **`FakeCommander`**: Lightweight stub for widget tests.

---

## 1. Orchestrator Testing (`commanderTest`)

> Use `expectStates:` in v2.0.0 (the v1 `expect:` alias was removed).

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

### Virtual Time with `elapse` (`fakeAsync`)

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

### Key Parameters

* `build`: Factory returning the `Commander` instance under test.
* `seed`: Optional initial state applied before `act`.
* `act`: Dispatches intents or calls methods on the commander.
* `elapse`: Advances virtual time via `fakeAsync` for `debounce`, `throttle`, and `retry`.
* `wait`: Optional real async wait for genuine I/O futures.
* `skip`: Number of emitted states to skip before checking `expectStates`.
* `expectStates`: Expected chronological state transitions.
* `expectEffects`: Expected chronological emitted side effects.
* `strictEffects`: Fails the test if any unexpected effect is emitted.
* `errors`: Expected exceptions for error boundary verification.
* `verify`: Post-execution callback for mock verification.

---

## 2. Atomic Command Testing (`TestCommandScope`)

```dart
test('CheckoutCommand processes payment, clears cart, emits confirmation, and chains analytics', () async {
  final fakePayment = FakePaymentService(mockOrderId: 'ORD-777');
  final command = CheckoutCommand(fakePayment);

  final testScope = TestCommandScope<CartState, CartEffect>(
    const CartState(items: ['MacBook Pro', 'Mouse']),
  );

  await command.execute(testScope, const CheckoutIntent());

  expect(testScope.states, [
    const CartState(items: ['MacBook Pro', 'Mouse'], isCheckingOut: true),
    const CartState(items: [], isCheckingOut: false),
  ]);

  expect(testScope.effects, [
    const OrderConfirmedEffect('ORD-777'),
  ]);

  expect(testScope.dispatchedIntents, [
    const TrackAnalyticsIntent('order_completed:ORD-777'),
  ]);
});
```

---

## 3. Widget Testing (`FakeCommander`)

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
});
```
