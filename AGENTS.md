# AGENTS.md — `flutter_commander` v2.2 Engineering Guide

This guide defines the canonical architecture, API patterns, testing loop, and anti-patterns for AI coding agents working with `flutter_commander` v2.2.

## 1. Core Architectural Rules

* **Unidirectional Flow**: `Intent -> Command -> State / SideEffect`.
* **Persistent State vs. One-Shot Effects**: Put durable UI data in immutable `State`. Put navigation, SnackBars, dialogs, and toasts in a `sealed` `SideEffect` class. If a feature has no effects, use `SimpleCommander<I, S>` and `SimpleCommanderView<C, I, S>`.
* **Strictly Typed Intents**: Always define a `sealed class FeatureIntent extends CommandIntent` per feature and parameterize `Commander<FeatureIntent, FeatureState, FeatureEffect>`.
* **Small, Atomic Commands**: Prefer one `Command<MyIntent, S, E>` class per business use case (with explicit `policy`, `debounce`, `throttle`, `retry`, `concurrencyKey`). Reserve inline `on<I>((scope, intent) => ...)` for trivial synchronous UI mutations.
* **Zero Code Generation**: Pure Dart 3 only. Do not add `build_runner` or generated files for Commander.

## 2. Canonical v2.2 API

| Concern | Canonical API |
| :--- | :--- |
| Commander | `class FooCommander extends Commander<FooIntent, FooState, FooEffect>` |
| Side-effect-free Commander | `class FooCommander extends SimpleCommander<FooIntent, FooState>` |
| Mixins | `SavedStateMixin<I, S, E>`, `UndoRedoMixin<I, S, E>` |
| Stateless Screen | `CommanderView<C, I, S, E>` or `SimpleCommanderView<C, I, S>` |
| Stateful Screen (controllers) | `CommanderViewMixin<W, C, I, S, E>` |
| Multi-scope DI | `MultiCommanderScope` + `CommanderProvider` (`lazy: true` supported on `CommanderScope`) |
| Context reads | `context.watch<C>()`, `context.select((C c) => c.state.slice)` |
| Context dispatch | `context.commander<C>().dispatch(intent)` or `context.dispatch<C, I>(intent)` |
| Undo / Redo | `commander.undo()`, `commander.redo()`, `context.undo<C>()`, `context.redo<C>()`, `dispatchSystem(const UndoIntent())` |
| Undo filter hook | `bool shouldRecordState(S oldState, S newState)` |
| Concurrency policies | `ExecutionPolicy.drop`, `restart`, `queue`, `concurrent` |
| Async racing | `scope.race(future)` |
| Command chaining | `scope.dispatch(followUpIntent)` |
| Rate limiting / Resilience | `debounce`, `throttle`, `retry` (`RetryPolicy`), `CommandMiddleware` |
| Cross-commander | `listenTo(other, ...)`, `listenEffects(other, ...)` |
| Execution status | `commander.isRunning<T>([key])`, `commander.activeExecutionCount`, `commander.executionStatus` |
| Post-construction setup | Override `onInit()` (safe to call `dispatch()` and read `late final` fields) |
| Testing package | `import 'package:commander_test/commander_test.dart';` (in `dev_dependencies`) |
| Linting package | `commander_lint` + `custom_lint` in `dev_dependencies` (`dart run custom_lint`) |

## 3. Anti-Patterns (DO NOT Generate)

* ❌ **v1 untyped signatures**: Never emit `Commander<S, E>`, `SavedStateMixin<S, E>`, `UndoRedoMixin<S, E>`, or `CommanderView<C, S, E>`.
* ❌ **Removed aliases**:
  * Never use `ExecutionPolicy.DROP`, `RESTART`, `QUEUE`, or `CONCURRENT`.
  * Never use `scope.withCancellation(...)` — use `scope.race(...)`.
  * Never use `expect:` in `commanderTest` — use `expectStates:`.
  * Never import `package:flutter_commander/testing.dart` — use `package:commander_test/commander_test.dart`.
* ❌ **Wrong undo/redo hook**: Never override `shouldRecordHistory` — the real hook is `shouldRecordState`.
* ❌ **Unchecked effects in state**: Do not store `String? errorMessage` or `bool shouldNavigate` in `State` for one-shot events; emit a `SideEffect`.
* ❌ **Long `Future.delayed` in tests**: Use `elapse: const Duration(...)` (`fakeAsync`) inside `commanderTest` instead of real wall-clock waits.
* ❌ **Multi-hop command chaining**: Keep `scope.dispatch(intent)` to **at most 1 hop** for independent follow-ups with their own `ExecutionPolicy` (e.g. `queue` analytics, background refresh, post-login load). Never build `CmdA → CmdB → CmdC` ping-pong chains or split a single atomic transaction across commands—extract a domain service instead, and always cover chained flows with `commanderTest`.
* ❌ **Unverified `dispatch()` for system intents**: Use `dispatchSystem(const UndoIntent())` instead of casting system intents to `I`.
* ❌ **Calling `toString()`-heavy tracing in profile mode**: Leave `Commander.includeStateDetailsInTracing` at its default (`kDebugMode`).

## 4. SDD / TDD Workflow Loop

Follow this Red-Green-Refactor loop for every feature:

1. **Contract (Red)**: Write a declarative `commanderTest` using `package:commander_test/commander_test.dart`:
   * Set `strictEffects: true` so unexpected side effects fail the test.
   * Use `elapse` for `debounce`, `throttle`, or `retry` backoff timers.
   * For isolated command unit tests, use `TestCommandScope` and assert `states`, `effects`, and `dispatchedIntents`.
   * For widget tests, provide a `FakeCommander` via `CommanderScope`.
2. **Implement (Green)**: Add or update only the target `Intent`, `Command`, and registration inside the `Commander`. Keep changes minimal and scoped.
3. **Verify & Refactor**: Run `flutter test` and `dart analyze`. Do not leave unused intents, dead commands, or unverified branches.

## 5. Self-Healing Diagnostics & Live Introspection

When diagnosing failures or unexpected runtime behavior:

* **Static inspection**: Call `commander.registeredCommands` or `commander.describe()` to verify every intent has a registered handler, expected `ExecutionPolicy`, debounce/throttle, and retry configuration.
* **Execution checks**: Check `commander.isRunning<MyIntent>([key])` (supports both concrete and `sealed` base intent types), `commander.activeExecutionCount`, and `commander.executionStatus` for stuck `drop` locks or overlapping `concurrent` runs.
* **Debug VM Service Extensions** (available in debug builds and surfaced in the built-in DevTools **Commander** tab with **Copy AI Snapshot**):
  * `ext.flutter_commander.list` — list all live `Commander` instances.
  * `ext.flutter_commander.inspect` — inspect registered commands, policies, execution status, and undo/redo state for a commander.
  * `ext.flutter_commander.snapshot` — fetch the current state snapshot and metadata.
  * `ext.flutter_commander.undo` / `ext.flutter_commander.redo` — trigger remote undo/redo for `UndoRedoMixin` commanders.
* **DevTools Timeline & Events**: Look for `Command: <CommandType>`, `Commander: StateUpdate (<CommanderType>)`, `Commander: EmitEffect (<CommanderType>)`, and `postEvent` notifications (`flutter_commander:created`, `flutter_commander:disposed`, `flutter_commander:command_started`, `flutter_commander:state_changed`, `flutter_commander:effect_emitted`, `flutter_commander:intent_dropped`, `flutter_commander:command_restarted`, `flutter_commander:command_finished`).
* **Static Analysis (`commander_lint`)**: When enabled via `custom_lint`, enforce all 7 rules: `avoid_dispatch_in_commander_constructor`, `restart_command_missing_cancellation`, `avoid_conditional_select_without_aspect_key`, `avoid_in_place_state_mutation`, `prefer_sleep_in_restart_command`, `avoid_commander_creation_in_build`, and `avoid_watch_or_select_in_callback`.
* **Common Root Causes**:
  * Missing `expectEffects` under `strictEffects: true` → command emitted an unexpected effect or state order changed.
  * Dropped tap not firing → previous command still holds a `drop` execution slot (inspect `isRunning<T>([key])`).
  * `scope.listen` stopped receiving events → command restarted or commander disposed, automatically cancelling the subscription.
  * `SavedStateMixin` value mismatch → verify `savedStateKey`, `stateToJson`, and `stateFromJson` symmetry.
