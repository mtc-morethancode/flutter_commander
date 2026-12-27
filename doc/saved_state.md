# Native State Persistence (`SavedStateMixin` & `SavedStateStore`) 💾

Inspired by native mobile state preservation (Android Jetpack's `SavedStateHandle` and Flutter's `StateRestoration`), `flutter_commander` v2.0.0 provides seamless, database-agnostic state persistence with strict intent typing via `SavedStateMixin<I, S, E>`.

---

## 1. Agnostic Storage Contract (`SavedStateStore`)

Implement the minimal 3-method interface (or use the built-in `InMemorySavedStateStore`):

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

Mix `SavedStateMixin<I, S, E>` onto your `Commander<I, S, E>`. It automatically saves on every state change and restores state on startup:

```dart
class CartCommander extends Commander<CartIntent, CartState, CartEffect>
    with SavedStateMixin<CartIntent, CartState, CartEffect> {
  CartCommander() : super(const CartState()) {
    // Zero-flicker synchronous restoration:
    // For synchronous stores, restoreStateSync() reads once and skips any
    // redundant second read during initialization.
    restoreStateSync();
  }

  @override
  String get savedStateKey => 'cart_state';

  @override
  Map<String, dynamic> stateToJson(CartState state) => state.toJson();

  @override
  CartState stateFromJson(Map<String, dynamic> json) => CartState.fromJson(json);

  // Optional: debounce rapid state updates to save battery and disk I/O
  @override
  Duration? get persistDebounce => const Duration(milliseconds: 100);
}
```

---

## 4. Key Persistence Guarantees in v2.0.0

* **Zero-Flicker, Single-Read Sync Startup**: `restoreStateSync()` restores state during construction and skips the redundant second read when backed by a synchronous store.
* **Serialized Async Write Queue**: Writes are processed through an internal serialized queue so rapid consecutive state updates always persist in exact chronological order—older snapshots can never overwrite newer ones.
* **Debounce Flush on Disposal**: Any pending debounced write is flushed automatically when the commander is disposed.
* **Background Async Fallback**: For asynchronous stores (such as `FlutterSecureStorage`), await `commander.savedStateReady`.
* **Session Clearing**: Call `await commander.clearSavedState();` on logout or reset.
* **Granular Key-Value Handle**: Persist individual fields independently with `SavedStateHandle(key: 'user_draft')`.
