---
title: Observability, DevTools & Introspection
description: Native DevTools Timeline profiling, postEvent notifications, includeStateDetailsInTracing, CommanderObserver, and VM Service Extensions.
---

`flutter_commander` v2.0.0 provides enterprise observability, zero-overhead profile tracing, native Flutter DevTools integration, and debug VM Service Extensions for live inspection and AI diagnostics.

---

## 1. Global Lifecycle & Crash Reporting (`CommanderObserver`)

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
}
```

> All observer callbacks are crash-isolated so third-party SDK errors never break command execution or widgets.

---

## 2. Native Flutter DevTools Timeline Profiling

### Timeline Event Names

| Timeline Event | API | Arguments |
| :--- | :--- | :--- |
| `Command: <CommandType>` | `developer.TimelineTask` | `intent`, `policy`, optional `concurrencyKey` |
| `Commander: StateUpdate (<CommanderType>)` | `developer.Timeline.timeSync` | `commander`, plus `oldState`/`newState` when `includeStateDetailsInTracing` is `true` |
| `Commander: EmitEffect (<CommanderType>)` | `developer.Timeline.timeSync` | `commander`, plus `effect` when `includeStateDetailsInTracing` is `true` |

### `developer.postEvent` Event Names

* `flutter_commander:state_changed`
* `flutter_commander:effect_emitted`
* `flutter_commander:intent_dropped`
* `flutter_commander:command_restarted`

### Zero-Overhead Profile Tracing

```dart
// Defaults to !kReleaseMode:
Commander.enableTimelineTracing = !kReleaseMode;

// Defaults to kDebugMode so profile mode has zero .toString() overhead:
Commander.includeStateDetailsInTracing = kDebugMode;
```

---

## 3. Runtime Introspection & Debug VM Service Extensions

```dart
final commands = commander.registeredCommands;
final summary = commander.describe();
final running = commander.isRunning<CheckoutCommand>();
final count = commander.activeExecutionCount;
final status = commander.executionStatus;
```

In debug builds, `flutter_commander` registers:

* `ext.flutter_commander.list` — list active `Commander` instances.
* `ext.flutter_commander.inspect` — inspect registered commands, policies, and execution status.
* `ext.flutter_commander.snapshot` — fetch the current state snapshot and metadata.
