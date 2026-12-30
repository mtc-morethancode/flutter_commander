## 2.2.0

### Core & Concurrency Hardening

* **FakeAsync-Compatible `throttle` + Leak Fix**: Replaced `DateTime.now()` throttle tracking with auto-evicting `Timer` entries so throttled commands work deterministically under `fakeAsync` / `commanderTest(elapse: ...)` and no longer retain unbounded `_ExecutionKey` entries on long-lived commanders using `concurrencyKey`.
* **Fixed `scope.listen` Token Retention Leak**: Retained `CancellationToken` entries for active `scope.listen` streams are now released automatically when finite streams finish normally (`onDone`) or end on `cancelOnError: true`, preventing memory retention until disposal.
* **Fixed `CancellationToken.combine` Early-Exit Leak**: Detaches already-registered parent listeners if a subsequent input token is already cancelled.
* **Eager Cancellation for `debounce` + `ExecutionPolicy.restart`**: When a new intent arrives while a previous execution is already in flight under `debounce` + `ExecutionPolicy.restart`, the stale in-flight execution is now cancelled immediately rather than waiting for the new debounce window to expire.
* **Polymorphic `isRunning<T>()`**: `commander.isRunning<FeatureIntent>()` now matches active concrete subtype intents (such as `CheckoutIntent extends FeatureIntent`), not only exact runtime types.
* **Safe `RetryPolicy.delayForAttempt` Cap**: Applies `maxDelay` capping before integer rounding to avoid overflow / `UnsupportedError` on high attempt counts.
* **Wired `Commander.debugLogUnhandledErrors`**: Unhandled command errors using default `Commander.onError` now respect `Commander.debugLogUnhandledErrors` in debug mode.
* **Zero-Allocation Synchronous `ExecutionPolicy.restart`**: `_runRestart` now returns `FutureOr<void>` so synchronous restart commands complete without allocating a `Future`.

### Widgets, Persistence & Undo/Redo

* **Fixed `CommanderBuilder.buildWhen` Integrity**: Suppressed updates (`buildWhen == false`) no longer overwrite `_currentValue` (including across parent rebuilds with inline `select` closures), matching `CommanderView` and `CommanderViewMixin`.
* **Fixed `CommanderScope(lazy: true)` First-Update Rebuilds**: The first state update after lazy commander creation no longer forces spurious rebuilds on unaffected `context.select` / `selectState` dependents.
* **Dynamic `listenOnlyWhenActive` / `bufferWhileInactive` Route Sync**: `CommanderListener`, `CommanderView`, and `CommanderViewMixin` now refresh their cached `ModalRoute` whenever `listenOnlyWhenActive` or `bufferWhileInactive` toggles dynamically in `didUpdateWidget`.
* **Serialized `SavedStateHandle.clear()`**: Queues `store.delete(key)` through `_writeQueue` so rapid `set(...)` followed by `clear()` cannot race and resurrect deleted state on async stores.
* **Hardened `SavedStateMixin` Edge Cases**: Avoids double-reading a failing synchronous store in `onInit()` and flushes dirty in-flight mutations if disposed before an async initial read finishes.
* **Fixed `UndoRedoMixin` Notification on Equal Target State**: Always notifies listeners on `undo()` / `redo()` when `canUndo` / `canRedo` changes, even if `shouldRecordState` skipped intermediate transitions and landed on an equal state.
* **Internal `_safeSetState` Deduplication**: Extracted shared `scheduleSafeSetState` helper across `CommanderScope`, `CommanderBuilder`, `CommanderView`, and `CommanderViewMixin`.

### DevTools Extension & Telemetry

* **Live `flutter_commander:command_started` Event**: Emits `command_started` in debug/profile timeline mode so the bundled Flutter DevTools **Commander** extension updates `Running` badges live while long-running commands are in flight (including for non-selected commanders).
* **DevTools Extension v2.2.0**: Memoized `currentStateDiff` LCS computation, added defensive `EventStreams.kExtension` subscription, and updated bundled assets in `extension/devtools/`.

### Companion Packages & Documentation

* **`commander_test` `2.1.0`**: Aligned `TestCommandScope.forEach` / `updateState` / `listen` parity with production and added `FakeCommander.setRunning<T>()`, `clearRunning()`, `dispatchedSystemIntents`, and `handleSystem<T>()`.
* **`commander_lint` `2.2.0`**: Fixed false positives/negatives across existing rules, added inline `on<I>(..., policy: ExecutionPolicy.restart)` support, IDE Quick Fixes, and 2 new rules (`avoid_commander_creation_in_build`, `avoid_watch_or_select_in_callback`).
* **Documentation & AI Assets**: Fixed `isRunning<...Intent>()` type parameter examples across `AGENTS.md`, `doc/`, and `website/`.

## 2.1.0

* **Official Flutter DevTools Extension (`extension/devtools/`)**:
  * Adds a built-in **Commander** tab in Flutter DevTools (zero extra install required for consumers):
    * **Live Commanders panel**: live list of active instances with search, active execution counts, and `UndoRedoMixin` status.
    * **Execution Timeline panel**: real-time event stream (`created`, `disposed`, `state_changed`, `effect_emitted`, `intent_dropped`, `command_restarted`, `command_finished`) with filter chips and Clear control.
    * **Inspector panel**: `State Diff`, `State JSON`, and `Commands` tabs (policy, `debounce`, `throttle`, `retry`, `running`), remote **Undo / Redo** buttons, and **Copy AI Snapshot** JSON export.
  * Source lives in `packages/commander_devtools_extension/`; the compiled web bundle is built automatically on release in `.github/workflows/publish.yml` and included via `extension/devtools/.pubignore`.
* **Static Analysis Companion (`packages/commander_lint`)**:
  * Adds `commander_lint` (`custom_lint_builder`) with 5 high-signal rules for humans and AI coding agents:
    * `avoid_dispatch_in_commander_constructor`
    * `restart_command_missing_cancellation`
    * `avoid_conditional_select_without_aspect_key`
    * `avoid_in_place_state_mutation`
    * `prefer_sleep_in_restart_command`
* **Enhanced Debug VM Service Extensions & Telemetry**:
  * Added `commanderDebugId` so `postEvent` payloads include `commanderId` for accurate per-instance filtering.
  * Added `flutter_commander:created`, `flutter_commander:disposed`, and `flutter_commander:command_finished` (with `durationMs` and `status`) events.
  * Added `ext.flutter_commander.undo` and `ext.flutter_commander.redo` VM Service Extensions for `UndoRedoMixin` commanders, and enriched `list`/`inspect`/`snapshot` payloads with undo/redo metadata.
* **CI & Packaging**:
  * Added `packages/commander_lint` and `packages/commander_devtools_extension` checks (including extension web build verification) to `.github/workflows/ci.yml`.
  * Updated `.pubignore` / `.gitignore` / `extension/devtools/.pubignore` so compiled DevTools assets ship in `pub.dev` without committing CanvasKit binaries to git history.

## 2.0.0

Major architectural release introducing strictly typed intent hierarchies, a dedicated `commander_test` dev package, middleware pipelines, runtime introspection, and AI-native developer assets. See [doc/migration_v1_to_v2.md](doc/migration_v1_to_v2.md) for step-by-step upgrade instructions.

### Breaking Changes

* **Strictly Typed Intent Hierarchies**:
  * `Commander` now requires an intent type parameter: `Commander<I extends CommandIntent, S, E>`.
  * Mixins and views updated accordingly: `SavedStateMixin<I, S, E>`, `UndoRedoMixin<I, S, E>`, `CommanderView<C, I, S, E>`, and `CommanderViewMixin<W, C, I, S, E>`.
  * `context.commander<C>().dispatch(intent)` is now strictly typed to `C`'s intent type `I`, and `context.dispatch<C, I>(intent)` accepts both type parameters explicitly.
  * System intents (such as `UndoIntent`, `RedoIntent`, and `ClearHistoryIntent`) are dispatched via `dispatchSystem(...)` when a commander uses a custom intent base type `I`.
* **Testing Harness Extracted to `commander_test`**:
  * Removed `package:flutter_commander/testing.dart` and dropped `test_api` / `matcher` from production dependencies.
  * Add `commander_test` as a `dev_dependency` and import `package:commander_test/commander_test.dart`.
* **Removed Deprecated & Duplicate Aliases**:
  * Removed uppercase `ExecutionPolicy` aliases (`DROP`, `RESTART`, `QUEUE`, `CONCURRENT`). Use lowercase `ExecutionPolicy.drop`, `ExecutionPolicy.restart`, `ExecutionPolicy.queue`, and `ExecutionPolicy.concurrent`.
  * Removed `scope.withCancellation(future)`. Use `scope.race(future)`.
  * Removed the `expect` parameter alias in `commanderTest`. Use `expectStates`.

### Bug Fixes

* **Safe Post-Construction `onInit()`**: `onInit()` now executes safely after field initialization completes, allowing commanders to call `dispatch()` and reference `late final` fields inside `onInit()`.
* **`scope.listen` Lifecycle Under `restart` & `dispose`**: Stream subscriptions registered with `scope.listen` are now reliably retained while active and automatically cancelled when the command is restarted or the commander is disposed.
* **Serialized Async Write Queue in `SavedStateMixin`**: Persistence writes are strictly serialized so rapid updates cannot race or persist stale snapshots out of order.
* **Accurate Documentation**: Fixed `shouldRecordHistory` → `shouldRecordState` in undo/redo docs and aligned Timeline / `postEvent` event names in telemetry docs with runtime behavior.

### Performance

* **Zero Test Dependencies in Production**: Extracting `commander_test` keeps `test_api` and `matcher` out of production application dependency graphs.
* **Zero-Overhead Profile Tracing**: Added `Commander.includeStateDetailsInTracing` (defaults to `kDebugMode`), eliminating expensive state/effect `.toString()` allocations in profile mode while retaining timeline timing bars.
* **Single-Read Sync Restoration**: `restoreStateSync()` skips the redundant second storage read when backed by a synchronous `SavedStateStore`.
* **Lazy Scoping**: Added `lazy: true` support on `CommanderScope` to defer commander instantiation until first read.

### DX & Architecture

* **`MultiCommanderScope` & `CommanderProvider`**: Compose multiple commanders cleanly without deeply nested `CommanderScope` trees.
* **`CommanderViewMixin`**: First-class support for `StatefulWidget` screens that own local controllers (`TextEditingController`, `ScrollController`, `AnimationController`, etc.).
* **`SimpleCommander<I, S>` & `SimpleCommanderView<C, I, S>`**: Streamlined API for features that do not emit one-shot side effects.
* **Context Extensions**: Added `context.watch<C>()`, `context.undo<C>()`, and `context.redo<C>()` alongside `context.select((C c) => ...)`, `context.commander<C>()`, and `context.dispatch<C, I>(intent)`.
* **`CommandMiddleware` Pipeline**: Compose cross-cutting execution logic (auth guards, logging, metrics, rate limiting) across commands.
* **Built-In `throttle` & `retry` (`RetryPolicy`)**: Declarative command throttling and configurable retry policies with backoff.
* **Command Chaining via `scope.dispatch(intent)`**: Commands can dispatch follow-up intents directly through `CommandScope`, recorded in `TestCommandScope.dispatchedIntents` during unit tests.
* **Cross-Commander Coordination**: Added `listenTo(other, ...)` and `listenEffects(other, ...)` helpers with automatic cleanup on disposal.
* **Execution Status Inspection**: Added `commander.isRunning<T>([key])`, `commander.activeExecutionCount`, and `commander.executionStatus`.
* **Enhanced `commanderTest` & `FakeCommander`**: Added deterministic `elapse` support powered by `fakeAsync`, `strictEffects: true` to fail on unexpected emitted effects, and `FakeCommander` for widget testing.

### AI-Native Tooling

* **Runtime Introspection**: Added `commander.registeredCommands` and `commander.describe()` for structured inspection of command registrations and policies.
* **Debug VM Service Extensions**: Added `ext.flutter_commander.list`, `ext.flutter_commander.inspect`, and `ext.flutter_commander.snapshot` in debug mode for live tooling and AI diagnostics.
* **Agent & LLM Documentation**: Added `AGENTS.md`, `website/public/llms.txt`, and `doc/migration_v1_to_v2.md`.

---

## 1.1.0

* **CI/CD & Release Automation**:
  * Automated GitHub release creation upon merging release branches.
  * Automated `pub.dev` publishing pipeline using GitHub Actions OIDC trusted publishing.
  * Upgraded CI/CD GitHub Actions dependencies (`actions/checkout`, `actions/setup-node`, `actions/deploy-pages`, `actions/upload-pages-artifact`).
* **Community & Governance**:
  * Added comprehensive `CONTRIBUTING.md` guidelines and Pull Request template.
  * Added `CODE_OF_CONDUCT.md` and `SECURITY.md` policy files.
  * Added structured GitHub issue templates for bug reports and feature requests.
  * Configured `CODEOWNERS` for repository governance and required reviews.
  * Configured Dependabot for automated dependency updates across workflows and website packages.
  * Standardized official contact and security reporting emails to `mtc.morethancode@gmail.com`.
* **Documentation & Website**:
  * Updated documentation website dependencies (`astro`, `@astrojs/starlight`, `sharp`).
  * Updated canonical repository, contributing, and license links.

## 1.0.0

* Initial official production release of `flutter_commander`.
* **Architecture**: Pure Dart 3 enterprise MVI + Command Pattern with strict unidirectional flow (`Intent -> Command -> State / SideEffect`).
* **Declarative Concurrency Policies**: Built-in `ExecutionPolicy` per command:
  * `DROP`: Discards incoming duplicate intents while active (double-tap and duplicate payment protection).
  * `RESTART`: Cooperatively cancels active tasks via `CancellationToken` (autocomplete and live search).
  * `QUEUE`: Sequentially processes intents in strict FIFO order (telemetry, audit trails, and sequential synchronization).
  * `CONCURRENT`: Runs tasks concurrently in parallel.
  * **Keyed Concurrency**: Scopes execution policies per entity ID via `concurrencyKey(intent)`.
  * **Native Debounce**: Declarative `debounce` duration per command.
* **First-Class One-Shot SideEffects**:
  * Dedicated broadcast channel for navigation, SnackBars, toasts, and dialogs.
  * Automatic cold-start FIFO buffering for initialization effects.
  * Route reactivation buffering (`bufferWhileInactive`) to prevent ghost effects while covered by pushed routes.
* **Two-Tier Testing Suite**:
  * `commanderTest`: High-level declarative testing harness for `Commander` orchestrators (states, effects, seed, error verification, auto-disposal) via `package:flutter_commander/testing.dart`.
  * `TestCommandScope`: Deterministic, synchronous, widget-free, and stream-free unit testing for isolated `Command`s.
* **Composable Mixins**:
  * `SavedStateMixin`: Synchronous zero-flicker state restoration + background async fallback with serialized write queue and debounce flush on disposal.
  * `UndoRedoMixin`: Full time-travel history navigation (undo, redo, clear history) with intent-driven commands and automatic persistence synchronization.
* **Observability & DevTools Profiling**:
  * `CommanderObserver` & `LoggingCommandInterceptor` for structured lifecycle and telemetry logging.
  * Enterprise crash isolation: Uncaught exceptions in third-party observers (Sentry, Crashlytics) are safely contained without interrupting command execution, state updates, or widget lifecycles.
  * Native **Flutter DevTools Timeline Profiling** (`TimelineTask`, `postEvent`) for visual execution bars and VM Service event tracking (zero overhead in release builds).
* **Production Hardening & Concurrency Safety**:
  * Complete concurrency token cleanup guaranteeing zero memory or token leaks if a command throws synchronously under `DROP` or `RESTART` policies.
  * Async error symmetry in `Commander.dispatch`: Synchronous and asynchronous command failures return uniform catchable Futures with unhandled zone error suppression.
  * `CommandScope` cooperative cancellation utilities: `isCancelled`, `throwIfCancelled()`, `withCancellation()`, `runCancellable()`, `sleep()`, `listen()`, `forEach()`, and `attach()`.
* **Widgets & Flutter Integration**:
  * `CommanderScope`: InheritedWidget lifecycle manager with automatic disposal and multi-selector slot isolation.
  * `CommanderView`: Unified screen base widget with reactive state access, mounted effect handling, route buffering, and rebuild filtering (`shouldRebuild`).
  * `CommanderBuilder`: Selector-based rebuild optimization.
  * `CommanderSelector`: Declarative slice selector with stable aspect equality.
  * `CommanderStateBuilder`: Simplified full-state builder.
  * `CommanderListener`: Dedicated side-effect listener with active route gating.
  * `CommanderBuildContextX`: Clean extensions (`context.commander`, `context.dispatch`, `context.selectState`, `context.select`).
