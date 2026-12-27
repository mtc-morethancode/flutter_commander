# Changelog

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
