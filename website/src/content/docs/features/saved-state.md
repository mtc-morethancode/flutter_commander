---
title: State Persistence (SavedStateMixin)
description: Zero-flicker single-read sync restoration, serialized async write queue, and SavedStateMixin<I, S, E>.
---

Inspired by native mobile state preservation (Android Jetpack's `SavedStateHandle` and Flutter's `StateRestoration`), `flutter_commander` v2.0.0 provides seamless, database-agnostic state persistence with strict intent typing via `SavedStateMixin<I, S, E>`.

---

## 1. Agnostic Storage Contract (`SavedStateStore`)

```dart
class HiveSavedStateStore implements SavedStateStore {
  final Box<dynamic> _box;
  HiveSavedStateStore(this._box);

  @override
  Map<String, dynamic>? read(String key) {
    final data = _box.get(key);
    return data != null ? Map<String, dynamic>.from(data as Map) : null;
  }

  @override
  Future<void> write(String key, Map<String, dynamic> data) async {
    await _box.put(key, data);
  }

  @override
  Future<void> delete(String key) async {
    await _box.delete(key);
  }
}
```

---

## 2. Setup Global Store in `main()`

```dart
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  final box = await Hive.openBox('commander_storage');

  SavedStateStore.defaultStore = HiveSavedStateStore(box);

  runApp(const MyApp());
}
```

---

## 3. Automatic Persistence with `SavedStateMixin<I, S, E>`

```dart
class CartCommander extends Commander<CartIntent, CartState, CartEffect>
    with SavedStateMixin<CartIntent, CartState, CartEffect> {
  CartCommander() : super(const CartState()) {
    // Reads once and skips any redundant second read for synchronous stores:
    restoreStateSync();
  }

  @override
  String get savedStateKey => 'cart_state';

  @override
  Map<String, dynamic> stateToJson(CartState state) => state.toJson();

  @override
  CartState stateFromJson(Map<String, dynamic> json) => CartState.fromJson(json);

  @override
  Duration? get persistDebounce => const Duration(milliseconds: 100);
}
```

---

## 4. Key Persistence Guarantees in v2.0.0

* **Zero-Flicker, Single-Read Sync Startup**: `restoreStateSync()` restores state during construction and skips the redundant second read for synchronous stores.
* **Serialized Async Write Queue**: Rapid updates write strictly in order so older snapshots never overwrite newer ones.
* **Debounce Flush on Disposal**: Pending debounced writes flush automatically when disposed.
* **Background Async Fallback**: For async stores (like `FlutterSecureStorage`), await `commander.savedStateReady`.
* **Session Clearing**: Call `await commander.clearSavedState();` on logout or reset.
* **Granular Key-Value Handle**: Persist individual fields with `SavedStateHandle(key: 'user_draft')`.
