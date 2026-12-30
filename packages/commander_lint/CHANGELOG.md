# Changelog

## 2.2.0

* Added 2 new static analysis rules:
  * `avoid_commander_creation_in_build` (`WARNING`): flags instantiating a `Commander` directly inside `build()` (including `CommanderScope.value(value: MyCommander())` and `CommanderProvider.value(value: MyCommander())`) outside `create:` callbacks.
  * `avoid_watch_or_select_in_callback` (`WARNING`): flags `context.watch()`, `context.select()`, `context.selectState()`, `CommanderScope.of()` (without `listen: false`), `CommanderScope.select()`, and `CommanderScope.selectState()` inside UI event callbacks (`onPressed`, `onTap`, `onChanged`, etc.), with an IDE quick fix converting `context.watch<C>()` to `context.commander<C>()`.
* Added an IDE quick fix to `prefer_sleep_in_restart_command` converting single-argument `Future.delayed(duration)` calls to `<scope>.sleep(duration)`.
* Extended `restart_command_missing_cancellation` and `prefer_sleep_in_restart_command` to also inspect inline `on<I>(..., policy: ExecutionPolicy.restart)` / `onSystem<I>` registrations inside `Commander` and `SimpleCommander` classes.
* Fixed `restart_command_missing_cancellation` so unrelated calls such as `myStream.listen(...)` or local variables named `sleep`/`attach` no longer suppress the warning; only cancellation helpers accessed on `scope` (or forwarding `scope` / `scope.cancellationToken`) satisfy the rule.
* Improved `avoid_in_place_state_mutation`:
  * Verifies `updateState` is called on `CommandScope` / `TestCommandScope` when type/element resolution is available.
  * Detects direct property/index/compound/prefix/postfix mutations (`s.items[0] = x`, `s.map['k'] = v`, `s.count++`, `s.count += 1`, `s.name = 'y'`).
  * Flags in-place mutations on `s.<field>` even when returning `s.copyWith(...)` (while keeping local copies like `List.of(s.items)..add(x)` clean).
  * Expanded recognized mutating collection methods with `putIfAbsent`, `update`, `updateAll`, `addEntries`, `removeLast`, `removeRange`, `retainWhere`, `fillRange`, `setAll`, `setRange`, and `shuffle`.
* Fixed `avoid_dispatch_in_commander_constructor` false positive on cascaded calls to other objects (`otherCommander..dispatch(intent)`).

## 2.1.1

* Added `example/example.dart` demonstrating `custom_lint` configuration and all 5 lint rules for `pub.dev` documentation coverage.

## 2.1.0

- Initial release of `commander_lint` as the official `custom_lint` companion package for `flutter_commander`.
- Added 5 static analysis rules:
  - `avoid_dispatch_in_commander_constructor` (`WARNING`)
  - `restart_command_missing_cancellation` (`WARNING`)
  - `avoid_conditional_select_without_aspect_key` (`WARNING`)
  - `avoid_in_place_state_mutation` (`WARNING`)
  - `prefer_sleep_in_restart_command` (`INFO`)
