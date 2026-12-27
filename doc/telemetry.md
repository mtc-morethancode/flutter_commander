# Observability, DevTools Profiling & Runtime Introspection 📊

`flutter_commander` v2.1 provides built-in enterprise observability, zero-overhead profile tracing, native Flutter DevTools integration, and debug VM Service Extensions for live inspection and AI diagnostics.

---

## 1. Global Lifecycle & Crash Reporting (`CommanderObserver`)

Monitor lifecycle events, executions, and crash reports across the entire app by registering a `CommanderObserver` in `main()`:

```dart
void main() {
  Commander.observer = AppStoreObserver();
  runApp(const MyApp());
}

class AppStoreObserver extends CommanderObserver {
  @override
  void onCommanderCreated(Commander<dynamic, dynamic, dynamic> commander) {
    debugPrint('[Lifecycle] Created: ${commander.runtimeType}');
  }

  @override
  void onBeforeExecute(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
  ) {
    debugPrint('[Execute Start] ${command.runtimeType} with $intent');
  }

  @override
  void onAfterExecute(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic> command,
    CommandIntent intent,
  ) {
    debugPrint('[Execute Finish] ${command.runtimeType}');
  }

  @override
  void onStateChanged(
    Commander<dynamic, dynamic, dynamic>? commander,
    dynamic oldState,
    dynamic newState,
  ) {
    debugPrint('[State] ${commander.runtimeType} -> $newState');
  }

  @override
  void onEffectEmitted(
    Commander<dynamic, dynamic, dynamic>? commander,
    dynamic effect,
  ) {
    debugPrint('[Effect] ${commander.runtimeType} -> $effect');
  }

  @override
  void onError(
    Commander<dynamic, dynamic, dynamic>? commander,
    Command<dynamic, dynamic, dynamic>? command,
    CommandIntent? intent,
    Object error,
    StackTrace stackTrace,
  ) {
    FirebaseCrashlytics.instance.recordError(error, stackTrace);
  }

  @override
  void onCommanderDisposed(Commander<dynamic, dynamic, dynamic> commander) {
    debugPrint('[Lifecycle] Disposed: ${commander.runtimeType}');
  }
}
```

> **🛡️ Enterprise Crash Isolation Guarantee:**
> All calls to `CommanderObserver` are protected by internal error boundaries. If an observer callback throws, `flutter_commander` isolates the error so command execution, state updates, and widgets keep running cleanly.

---

## 2. Native Flutter DevTools Timeline Profiling

In debug and profile modes (`!kReleaseMode`), `flutter_commander` automatically emits native `dart:developer` Timeline events and VM Service `postEvent` notifications:

### Exact Timeline Event Names

| Timeline Event | API | Arguments |
| :--- | :--- | :--- |
| `Command: <CommandType>` | `developer.TimelineTask` | `intent`, `policy`, optional `concurrencyKey` |
| `Commander: StateUpdate (<CommanderType>)` | `developer.Timeline.timeSync` | `commander`, plus `oldState`/`newState` when `includeStateDetailsInTracing` is `true` |
| `Commander: EmitEffect (<CommanderType>)` | `developer.Timeline.timeSync` | `commander`, plus `effect` when `includeStateDetailsInTracing` is `true` |

### Exact `developer.postEvent` Event Names

| Event Name | Trigger |
| :--- | :--- |
| `flutter_commander:state_changed` | Emitted after a commander state transition |
| `flutter_commander:effect_emitted` | Emitted when a one-shot side effect is dispatched |
| `flutter_commander:intent_dropped` | Emitted when an intent is ignored under `ExecutionPolicy.drop` |
| `flutter_commander:command_restarted` | Emitted when an active command is cancelled under `ExecutionPolicy.restart` |

### Zero-Overhead Profile Tracing (`includeStateDetailsInTracing`)

```dart
// Enabled in debug & profile modes by default (!kReleaseMode):
Commander.enableTimelineTracing = !kReleaseMode;

// Defaults to kDebugMode so profile mode keeps timing bars with zero .toString() overhead:
Commander.includeStateDetailsInTracing = kDebugMode;
```

### How to Inspect in Flutter DevTools

1. Run your app in debug or profile mode: `flutter run --profile`.
2. Open Flutter DevTools and navigate to the **Performance** tab.
3. Interact with your features to see `Command: <CommandType>`, `Commander: StateUpdate (<CommanderType>)`, and `Commander: EmitEffect (<CommanderType>)` tracks.

---

## 3. Runtime Introspection & Debug VM Service Extensions

### Programmatic Introspection

Inspect any live commander instance at runtime:

```dart
final commands = commander.registeredCommands;
final summary = commander.describe();
final isCheckingOut = commander.isRunning<CheckoutCommand>();
final runningCount = commander.activeExecutionCount;
final status = commander.executionStatus;
```

### Debug VM Service Extensions

In debug builds, `flutter_commander` registers debug VM Service Extensions for DevTools plugins and AI diagnostics:

| Extension | Purpose |
| :--- | :--- |
| `ext.flutter_commander.list` | Lists all currently active `Commander` instances, command counts, active execution counts, and undo/redo metadata. |
| `ext.flutter_commander.inspect` | Returns registered commands, policies, debounce/throttle/retry metadata, execution status, and undo/redo state. |
| `ext.flutter_commander.snapshot` | Returns current state snapshots and metadata for all live commanders. |
| `ext.flutter_commander.undo` / `ext.flutter_commander.redo` | Triggers remote undo/redo on commanders using `UndoRedoMixin` (`id` parameter). |

---

## 4. Official Flutter DevTools Extension (`Commander` Tab)

Starting with **v2.1.0**, `flutter_commander` bundles an official Flutter DevTools extension inside `extension/devtools/` — no extra setup or install needed:

* **Live Commanders:** browse and search active instances, active counts, and `UndoRedoMixin` state.
* **Execution Timeline:** live stream of `flutter_commander:created`, `disposed`, `state_changed`, `effect_emitted`, `intent_dropped`, `command_restarted`, and `command_finished` (with `durationMs` and `status`), filterable by event kind.
* **Inspector:** `State Diff`, `State JSON`, and `Commands` tabs (policy, `debounce`, `throttle`, `retry`, `running`), remote **Undo / Redo** controls, and **Copy AI Snapshot** to export a structured JSON debug summary for AI coding agents.

---

## 5. Static Analysis (`commander_lint`)

The official companion package [`commander_lint`](https://pub.dev/packages/commander_lint) is published on `pub.dev` (`flutter pub add --dev custom_lint commander_lint`) and enforces 5 rules directly in your IDE and CI (see the full [Static Analysis Guide](lint.md)):

* `avoid_dispatch_in_commander_constructor` (warning)
* `restart_command_missing_cancellation` (warning)
* `avoid_conditional_select_without_aspect_key` (warning)
* `avoid_in_place_state_mutation` (warning)
* `prefer_sleep_in_restart_command` (info)
