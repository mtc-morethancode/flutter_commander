## 2.1.0

- **Breaking-free parity & widget testing upgrades:**
  - Aligned `TestCommandScope.forEach` with production `CancellationToken.forEach` semantics (completes cleanly on cancellation and when `onError` handles errors with `cancelOnError: true`).
  - Aligned `TestCommandScope.updateState` with `Commander` state deduplication (skips identical or equal `==` states).
  - Hardened `TestCommandScope.listen` to guard `onError` / `onDone` after cancellation and detach cleanly on `cancelOnError: true`.
  - Added `FakeCommander.setRunning<T>()`, `clearRunning()`, `isRunning<T>()`, `activeExecutionCount`, `executionStatus`, `dispatchedSystemIntents`, `clearDispatchedSystemIntents()`, and `handleSystem<T>()` for rich widget testing of loading states and system intents.

## 2.0.1

* Added `example/example.dart` showcasing `commanderTest` (including `strictEffects` and deterministic `elapse`), `TestCommandScope`, and `FakeCommander` for full `pub.dev` documentation coverage.

## 2.0.0

- Initial standalone `commander_test` package for `flutter_commander` v2.0.0.
- Added `commanderTest` with `expectStates`, `expectEffects`, `strictEffects`, `elapse` (`fake_async` deterministic timers), `ensureInitialized()` lifecycle ordering, and identity-deduplicated error capture via `CommandInterceptor` + `runZonedGuarded`.
- Added `TestCommandScope` implementing v2.0.0 `CommandScope` with `dispatch`, `dispatchedIntents`, `onDispatch`, and canonical `race` (removed `withCancellation` alias).
- Added `FakeCommander` with `dispatchedIntents`, `clearDispatchedIntents`, `handle<T>`, `emitState`, and `emitEffect`.
