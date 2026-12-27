---
title: Architectural Comparison
description: Objective side-by-side comparison between flutter_commander, BLoC, and Riverpod.
---

This document provides an objective, side-by-side technical comparison between **`flutter_commander` v2.1**, **BLoC (`flutter_bloc`)**, and **Riverpod (`flutter_riverpod`)**.

---

## 📊 Feature & Architecture Matrix

| Architectural Dimension | `flutter_commander` v2.1 | BLoC (`flutter_bloc`) | Riverpod (`flutter_riverpod`) |
| :--- | :---: | :---: | :---: |
| **Architectural Pattern** | MVI + Command Pattern | BLoC / Event-State | Provider / Reactive DI |
| **Type-Safe Intents** | **Built-in**: `Commander<I extends CommandIntent, S, E>` | Event base class (`Bloc<Event, State>`) | Method calls on Notifiers |
| **Separation of Concerns** | Single-responsibility `Command` classes + `CommandMiddleware` | Centralized Bloc class handling multiple events | StateNotifier / AsyncNotifier with multiple methods |
| **Concurrency & Resilience** | **Declarative & Built-in** (`drop`, `restart`, `queue`, `concurrent`) + `debounce`, `throttle`, `retry` (`RetryPolicy`), `concurrencyKey` | Requires external `bloc_concurrency` + RxDart transformers | Manual `CancelToken` handling or custom stream logic |
| **One-Shot Side Effects** | **First-class broadcast channel** with cold-start FIFO buffering & mounted checks (or `SimpleCommander<I, S>` without effects) | State flags or external stream listeners | State flags or `ref.listen` |
| **UI DX & Nesting** | **`CommanderView`**, **`SimpleCommanderView`**, **`CommanderViewMixin`**, `MultiCommanderScope`, `context.watch` / `select` | Often requires nesting `BlocListener` + `BlocBuilder` (`BlocConsumer`) | `ConsumerWidget` / `ref.watch` / `ref.listen` |
| **State Persistence** | Agnostic **`SavedStateMixin<I, S, E>`** (single-read sync restore + serialized async write queue) | Coupled to `hydrated_bloc` (base class subclassing) | Manual notifier serialization or caches |
| **Time-Travel (Undo/Redo)** | Composable **`UndoRedoMixin<I, S, E>`** (`context.undo<C>()`, `dispatchSystem`) | `replay_bloc` (rigid base class inheritance) | Custom state history stack |
| **Code Generation** | ❌ **None** (100% Pure Dart 3) | ❌ Optional | ⚠️ Recommended (`riverpod_generator`) |
| **Unit Testing DX** | Dedicated **`commander_test`** dev package (`commanderTest` with `elapse`/`fakeAsync` & `strictEffects`, `TestCommandScope` with `dispatchedIntents`, `FakeCommander`) | `bloc_test` (stream-based) | `ProviderContainer` overrides & async mocks |
| **Production Dep Footprint** | Zero test deps (`test_api`/`matcher` isolated in `commander_test`) | Runtime + optional `bloc_test` | Runtime + optional generator |
| **Runtime & AI Introspection** | `registeredCommands`, `describe()`, `isRunning`, debug VM Service Extensions (`ext.flutter_commander.*`), `AGENTS.md`, `llms.txt` | `BlocObserver` | `ProviderObserver` |
| **DevTools Extension** | Built-in **Commander** tab (`extension/devtools/`: Live Commanders, Execution Timeline, `State Diff`, remote Undo/Redo, Copy AI Snapshot) | Third-party / IDE extensions | Community / experimental DevTools inspector |
| **Static Analysis (`commander_lint`)** | Dedicated **`commander_lint`** package (5 `custom_lint` rules for humans & AI) | `bloc_lint` / community linters | `riverpod_lint` |
| **Dependency Injection** | `CommanderScope` (`lazy: true`), `MultiCommanderScope`, `CommanderProvider` | `BlocProvider` / `MultiBlocProvider` | Global providers with `ProviderScope` |

---

## 🎯 When to Choose `flutter_commander`

- **Enterprise & Domain-Driven Design (DDD):** Complex business logic isolated into single, reusable, middleware-friendly `Command` classes.
- **Rich User Interactions:** Race conditions, double-tap prevention, type-ahead search with debouncing, throttled actions, automatic retries, or ordered telemetry queues.
- **Clean UI Architecture:** Zero nested listener/builder pyramids across both stateless (`CommanderView`) and controller-owning stateful (`CommanderViewMixin`) screens.
- **Zero Build Fatigue:** 100% pure Dart 3 without `build_runner` overhead.
- **Fast, Deterministic Testing & AI Collaboration:** Executable contracts via `commanderTest` (`fakeAsync` `elapse` + `strictEffects`), live VM introspection, and official `AGENTS.md` / `llms.txt` assets.

---

## 🔄 Migration Guides

* 🚀 [**Migrating from v1.x to v2**](../v1-to-v2/)
* 📦 [**Migrating from BLoC**](../from-bloc/)
* 🌊 [**Migrating from Riverpod**](../from-riverpod/)
* 📖 [**Universal Migration Overview**](../universal-guide/)
