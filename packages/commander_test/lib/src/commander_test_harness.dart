// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_commander/flutter_commander.dart';
import 'package:matcher/expect.dart' as test_expect;
import 'package:meta/meta.dart';
import 'package:test_api/hooks.dart' show TestFailure;
import 'package:test_api/scaffolding.dart' as test_package;

/// Declares a deterministic test for a [Commander].
///
/// Supports two execution modes:
/// - **Async mode** (default, when [elapse] is `null`): awaits [build], [seed],
///   [act], optional [wait], and a zero-duration turn before asserting results.
/// - **FakeAsync mode** (when [elapse] is provided): runs [build], [seed],
///   [act], and `async.elapse(elapse)` synchronously inside `fakeAsync` so
///   debounces, throttles, and retries execute instantaneously with zero
///   wall-clock waiting. In this mode [build] and [seed] must return
///   synchronously, and [wait] cannot be combined with [elapse].
///
/// Errors are captured both through a temporary [CommandInterceptor] attached
/// to the commander and through `runZonedGuarded`, deduplicated by object
/// identity so fire-and-forget dispatches are reported exactly once.
@isTest
void commanderTest<C extends Commander<I, S, E>, I extends CommandIntent, S, E>(
  String description, {
  FutureOr<void> Function()? setUp,
  required FutureOr<C> Function() build,
  FutureOr<S> Function()? seed,
  FutureOr<void> Function(C commander)? act,
  Duration? wait,
  Duration? elapse,
  int skip = 0,
  dynamic Function()? expectStates,
  dynamic Function()? expectEffects,
  bool strictEffects = false,
  dynamic Function()? errors,
  FutureOr<void> Function(C commander)? verify,
  FutureOr<void> Function(C commander)? tearDown,
  dynamic tags,
  dynamic skipTest,
  test_package.Timeout? timeout,
}) {
  test_package.test(
    description,
    () async {
      if (skip < 0) {
        throw ArgumentError.value(skip, 'skip', 'Must be non-negative.');
      }
      if (wait != null && elapse != null) {
        throw ArgumentError(
          'Cannot specify both `wait` and `elapse`. '
          'Use `elapse` for deterministic FakeAsync timer advancement '
          'or `wait` for real async delays.',
        );
      }

      if (setUp != null) {
        await setUp();
      }

      final List<S> recordedStates = <S>[];
      final List<E> recordedEffects = <E>[];
      final List<Object> recordedErrors = <Object>[];
      final List<StackTrace> recordedStackTraces = <StackTrace>[];
      final Set<Object> seenErrorInstances = Set<Object>.identity();

      void recordError(Object error, StackTrace stackTrace) {
        if (seenErrorInstances.add(error)) {
          recordedErrors.add(error);
          recordedStackTraces.add(stackTrace);
        }
      }

      final _ErrorCaptureInterceptor errorInterceptor =
          _ErrorCaptureInterceptor(recordError);

      C? commander;
      StreamSubscription<E>? effectSubscription;
      void Function()? stateListener;

      void attachObservers(C target) {
        effectSubscription = target.effects.listen(recordedEffects.add);
        void listener() {
          recordedStates.add(target.state);
        }

        stateListener = listener;
        target.addListener(listener);
      }

      try {
        if (elapse != null) {
          Object? setupError;
          StackTrace? setupStackTrace;

          runZonedGuarded<void>(
            () {
              fakeAsync((FakeAsync async) {
                final C target;
                try {
                  final FutureOr<C> built = build();
                  if (built is Future<C>) {
                    throw StateError(
                      'When using `elapse`, `build` must return synchronously '
                      '(not a Future) so it executes inside FakeAsync.',
                    );
                  }
                  target = built;
                  commander = target;
                  target.addInterceptor(errorInterceptor);

                  if (seed != null) {
                    final FutureOr<S> seeded = seed();
                    if (seeded is Future<S>) {
                      throw StateError(
                        'When using `elapse`, `seed` must return synchronously '
                        '(not a Future) so it executes inside FakeAsync.',
                      );
                    }
                    target.testSeed(seeded);
                  }
                } catch (error, stackTrace) {
                  setupError = error;
                  setupStackTrace = stackTrace;
                  return;
                }

                attachObservers(target);

                try {
                  target.ensureInitialized();
                  async.flushMicrotasks();

                  if (act != null) {
                    final FutureOr<void> actResult = act(target);
                    if (actResult is Future<void>) {
                      unawaited(
                        actResult.catchError(
                          (Object error, StackTrace stackTrace) {
                            recordError(error, stackTrace);
                          },
                        ),
                      );
                    }
                  }

                  async.flushMicrotasks();
                  async.elapse(elapse);
                  async.flushMicrotasks();
                } catch (error, stackTrace) {
                  if (error is TestFailure) {
                    setupError = error;
                    setupStackTrace = stackTrace;
                    return;
                  }
                  recordError(error, stackTrace);
                }
              });
            },
            (Object error, StackTrace stackTrace) {
              if (error is TestFailure) {
                setupError ??= error;
                setupStackTrace ??= stackTrace;
                return;
              }
              recordError(error, stackTrace);
            },
          );

          final Object? capturedSetupError = setupError;
          if (capturedSetupError != null) {
            Error.throwWithStackTrace(
              capturedSetupError,
              setupStackTrace ?? StackTrace.current,
            );
          }
        } else {
          final C target = await build();
          commander = target;
          target.addInterceptor(errorInterceptor);

          if (seed != null) {
            final S seedState = await seed();
            target.testSeed(seedState);
          }

          attachObservers(target);

          TestFailure? asyncFailure;
          StackTrace? asyncFailureStackTrace;

          final Future<void>? zonedExecution = runZonedGuarded<Future<void>>(
            () async {
              try {
                target.ensureInitialized();

                if (act != null) {
                  await act(target);
                }

                if (wait != null) {
                  await Future<void>.delayed(wait);
                }

                await Future<void>.delayed(Duration.zero);
              } catch (error, stackTrace) {
                if (error is TestFailure) {
                  rethrow;
                }
                recordError(error, stackTrace);
              }
            },
            (Object error, StackTrace stackTrace) {
              if (error is TestFailure) {
                asyncFailure ??= error;
                asyncFailureStackTrace ??= stackTrace;
                return;
              }
              recordError(error, stackTrace);
            },
          );

          if (zonedExecution != null) {
            await zonedExecution;
          }

          final TestFailure? capturedAsyncFailure = asyncFailure;
          if (capturedAsyncFailure != null) {
            Error.throwWithStackTrace(
              capturedAsyncFailure,
              asyncFailureStackTrace ?? StackTrace.current,
            );
          }
        }

        if (errors != null) {
          final dynamic expectedErrors = errors();
          test_expect.expect(recordedErrors, expectedErrors);
        } else if (recordedErrors.isNotEmpty) {
          Error.throwWithStackTrace(
            recordedErrors.first,
            recordedStackTraces.first,
          );
        }

        if (expectStates != null) {
          final List<S> actualStates = skip == 0
              ? recordedStates
              : skip >= recordedStates.length
                  ? <S>[]
                  : recordedStates.sublist(skip);
          final dynamic expectedStates = expectStates();
          test_expect.expect(actualStates, expectedStates);
        }

        if (expectEffects != null) {
          final dynamic expectedEffects = expectEffects();
          test_expect.expect(recordedEffects, expectedEffects);
        } else if (strictEffects) {
          test_expect.expect(
            recordedEffects,
            test_expect.isEmpty,
            reason: 'Expected no side effects when strictEffects is true.',
          );
        }

        final C? target = commander;
        if (verify != null && target != null) {
          await verify(target);
        }
      } finally {
        await effectSubscription?.cancel();

        final C? target = commander;
        if (target != null) {
          if (!target.isDisposed) {
            final void Function()? listener = stateListener;
            if (listener != null) {
              target.removeListener(listener);
            }
            target.removeInterceptor(errorInterceptor);
          }

          try {
            if (tearDown != null) {
              await tearDown(target);
            }
          } finally {
            if (!target.isDisposed) {
              target.dispose();
            }
          }
        }
      }
    },
    tags: tags,
    skip: skipTest,
    timeout: timeout,
  );
}

class _ErrorCaptureInterceptor extends CommandInterceptor {
  _ErrorCaptureInterceptor(this._onError);

  final void Function(Object error, StackTrace stackTrace) _onError;

  @override
  void onError(
    Object? command,
    Object? intent,
    Object? error,
    StackTrace? stackTrace,
  ) {
    if (error != null) {
      _onError(error, stackTrace ?? StackTrace.current);
    }
  }
}
