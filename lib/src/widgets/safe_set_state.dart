import 'package:flutter/scheduler.dart';

/// Invokes [setState] safely, deferring to a post-frame callback when called
/// during `SchedulerPhase.persistentCallbacks` (such as widget build/layout).
void scheduleSafeSetState({
  required bool Function() isMounted,
  required void Function(VoidCallback fn) setState,
  required VoidCallback fn,
}) {
  if (!isMounted()) return;
  final phase = SchedulerBinding.instance.schedulerPhase;
  if (phase == SchedulerPhase.persistentCallbacks) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (isMounted()) {
        setState(fn);
      }
    });
  } else {
    setState(fn);
  }
}
